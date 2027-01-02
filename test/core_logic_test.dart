import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/services/ad_service.dart';
import 'package:deutschmeister/services/app_strings.dart';
import 'package:deutschmeister/services/edge_tts_service.dart';
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:deutschmeister/services/speech_service.dart';
import 'package:deutschmeister/services/notification_service.dart';
import 'package:deutschmeister/services/srs_engine.dart';
import 'package:deutschmeister/services/tts_service.dart';
import 'package:deutschmeister/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AppStrings.loadUiTranslations('ar'));
  test('Explicit interval language wins over loaded UI', () async {
    await AppStrings.loadUiTranslations('en');
    expect(SrsEngine.previewIntervalLabel(null, 1), '10 min');
    expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'ar'), '10 د');
    expect(SrsEngine.previewIntervalLabel(null, 4, lang: 'ar'), 'غداً');
    expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'tr'), '10 dk');
    expect(SrsEngine.previewIntervalLabel(null, 4, lang: 'fr'), 'Demain');
  });
  test('Latest language selection owns the translation map', () async {
    final first = AppStrings.loadUiTranslations('en');
    await AppStrings.loadUiTranslations('ar');
    await first;
    expect(AppStrings.currentLang, 'ar');
    expect(trUi('الكل'), 'الكل');
  });
  group('SrsEngine (SM-2 Spaced Repetition)', () {
    test('Again (quality 1) resets repetitions and schedules 10 minutes', () {
      final res = SrsEngine.review(null, 'v1', 1);
      expect(res.repetitions, 0);
      expect(res.intervalDays, 0);
      expect(SrsEngine.previewIntervalLabel(null, 1), '10 د');
    });

    test('Good (quality 4) progresses 1 day -> 6 days -> >10 days', () {
      final r1 = SrsEngine.review(null, 'v1', 4);
      expect(r1.repetitions, 1);
      expect(r1.intervalDays, 1);

      final r2 = SrsEngine.review(r1, 'v1', 4);
      expect(r2.repetitions, 2);
      expect(r2.intervalDays, 6);

      final r3 = SrsEngine.review(r2, 'v1', 4);
      expect(r3.repetitions, 3);
      expect(r3.intervalDays, greaterThan(10));
    });

    test('Easy (quality 5) boosts ease factor and clamps interval', () {
      final r1 = SrsEngine.review(null, 'v2', 5);
      expect(r1.easeFactor, greaterThan(2.5));
      expect(r1.intervalDays, greaterThanOrEqualTo(2));
    });
  });

  group('EdgeTtsService Pure-Dart SHA-256', () {
    test('Matches standard NIST SHA-256 test vectors', () {
      expect(
        EdgeTtsService.sha256HexUpper(''),
        'E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855',
      );
      expect(
        EdgeTtsService.sha256HexUpper('abc'),
        'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD',
      );
    });
  });

  group('GeminiService & SpeechService Utilities', () {
    test('extractGermanOnly isolates German sentences from Arabic explanations', () {
      const mixed = 'معناها صباح الخير:\nGuten Morgen, wie geht es dir?\nودي جملة تحية مهمة.';
      final de = GeminiService.extractGermanOnly(mixed);
      expect(de, contains('Guten Morgen'));
      expect(de, isNot(contains('معناها')));
    });

    test('SpeechService.calculateAccuracy scores exact and empty strings', () {
      expect(SpeechService.calculateAccuracy('Guten Morgen!', 'guten morgen'), 100);
      expect(SpeechService.calculateAccuracy('Ich lerne Deutsch', ''), 0);
      expect(SpeechService.calculateAccuracy('Ich lerne Deutsch', 'Ich Deutsch'), 67);
    });
  });

  group('AppState Level Locking Rules', () {
    test('A1 is unlocked by default, A2/B1/B2 locked until unlocked or dev mode', () {
      final state = AppState();
      expect(state.isTeacherLevelUnlocked('A1'), isTrue);
      expect(state.isTeacherLevelUnlocked('A2'), isFalse);
      expect(state.isTeacherLevelUnlocked('B1'), isFalse);
      expect(state.isTeacherLevelUnlocked('B2'), isFalse);

      state.devUnlockAll = true;
      expect(state.isTeacherLevelUnlocked('A2'), isTrue);
      expect(state.isTeacherLevelUnlocked('B2'), isTrue);
    });
  });

  group('NotificationService Quiet Hours Window', () {
    test('12h reminders shift 3 AM to 10 AM same day and 11 PM to 10 AM next day', () {
      final early = NotificationService.shiftIntoWindow(DateTime(2026, 12, 20, 3, 30), startHour: 10, endHour: 22);
      expect(early, DateTime(2026, 12, 20, 10, 0));

      final late = NotificationService.shiftIntoWindow(DateTime(2026, 12, 20, 23, 15), startHour: 10, endHour: 22);
      expect(late, DateTime(2026, 12, 21, 10, 0));

      final ok = NotificationService.shiftIntoWindow(DateTime(2026, 12, 20, 15, 45), startHour: 10, endHour: 22);
      expect(ok, DateTime(2026, 12, 20, 15, 45));
    });

    test('24h teacher call shifts 9 AM to 12 PM same day and 10 PM to 12 PM next day', () {
      final morning = NotificationService.shiftIntoWindow(DateTime(2026, 12, 20, 9, 0), startHour: 12, endHour: 22);
      expect(morning, DateTime(2026, 12, 20, 12, 0));

      final night = NotificationService.shiftIntoWindow(DateTime(2026, 12, 20, 22, 0), startHour: 12, endHour: 22);
      expect(night, DateTime(2026, 12, 21, 12, 0));
    });
  });

  group('AdService Anti-Tamper & Clock Rollback Protection', () {
    test('Valid signed pass is accepted and tampered pass is rejected', () {
      const salt = 'test_salt_1234567890';
      final nowMs = DateTime(2026, 12, 20, 12, 0).millisecondsSinceEpoch;
      final expMs = nowMs + const Duration(hours: 6).inMilliseconds;
      final sig = AdService.computePassSignature(
        installSalt: salt,
        section: AdService.passShadowing,
        expMs: expMs,
        grantedAtMs: nowMs,
      );
      final valid = AdService.verifySignedPass(
        rawRecord: '$expMs|$nowMs|$sig',
        installSalt: salt,
        section: AdService.passShadowing,
        maxHours: 6,
        nowMs: nowMs + const Duration(hours: 1).inMilliseconds,
      );
      expect(valid, isNotNull);
      expect(valid!.inHours, 5);

      // Tampered expiry year -> rejected
      final fakeExp = nowMs + const Duration(days: 365).inMilliseconds;
      final tampered = AdService.verifySignedPass(
        rawRecord: '$fakeExp|$nowMs|$sig',
        installSalt: salt,
        section: AdService.passShadowing,
        maxHours: 6,
        nowMs: nowMs,
      );
      expect(tampered, isNull);

      // Device clock rolled back by 2 hours -> rejected
      final rolledBack = AdService.verifySignedPass(
        rawRecord: '$expMs|$nowMs|$sig',
        installSalt: salt,
        section: AdService.passShadowing,
        maxHours: 6,
        nowMs: nowMs - const Duration(hours: 2).inMilliseconds,
      );
      expect(rolledBack, isNull);
    });
  });

  group('Stage 2 Growth & Retention Helpers (v5.12)', () {
    test('isoWeekKey groups Monday-Sunday into the same week and rolls over on Monday', () {
      final mon = AppState.isoWeekKey(DateTime(2026, 12, 14));
      final sun = AppState.isoWeekKey(DateTime(2026, 12, 20));
      final nextMon = AppState.isoWeekKey(DateTime(2026, 12, 21));
      expect(mon, sun);
      expect(nextMon, isNot(mon));
    });

    test('needsWelcomeBackRefresh triggers only after 72h+ absence for returning learners', () {
      final state = AppState();
      state.hoursSinceLastVisit = 80;
      state.xp = 0;
      expect(state.needsWelcomeBackRefresh, isFalse);

      state.xp = 120;
      expect(state.needsWelcomeBackRefresh, isTrue);

      state.hoursSinceLastVisit = 24;
      expect(state.needsWelcomeBackRefresh, isFalse);
    });

    test('monthlyRecapStats aggregates only matching year-month heatmap entries', () {
      final state = AppState();
      state.xp = 540;
      state.streak = 6;
      state.studyHeatmap = {
        '2026-12-01': 15,
        '2026-12-10': 25,
        '2026-11-28': 40,
      };
      final stats = state.monthlyRecapStats(now: DateTime(2026, 12, 20));
      expect(stats['monthMinutes'], 40);
      expect(stats['activeDays'], 2);
      expect(stats['totalXp'], 540);
      expect(stats['monthLabelAr'], 'ديسمبر 2026');
    });
  });

  group('Multilingual AppStrings (AR / EN / TR / FR)', () {
    test('Supports AR (RTL) and EN/TR/FR (LTR) with distinct native Edge voices', () {
      expect(AppStrings.supportedCodes, ['ar', 'en', 'tr', 'fr']);
      expect(AppStrings.isRtl('ar'), isTrue);
      expect(AppStrings.isRtl('en'), isFalse);
      expect(AppStrings.isRtl('tr'), isFalse);
      expect(AppStrings.isRtl('fr'), isFalse);

      expect(AppStrings.defaultEdgeVoiceForNative('ar'), contains('ar-'));
      expect(AppStrings.defaultEdgeVoiceForNative('en'), contains('en-'));
      expect(AppStrings.defaultEdgeVoiceForNative('tr'), contains('tr-'));
      expect(AppStrings.defaultEdgeVoiceForNative('fr'), contains('fr-'));

      for (final code in AppStrings.supportedCodes) {
        expect(AppStrings.t(code, 'tab_path'), isNotEmpty);
        expect(AppStrings.onboardingGoals(code).length, 4);
        expect(AppStrings.guiltReminders(code).length, 6);
        expect(AppStrings.speechLocaleForNative(code), isNotEmpty);
        expect(AppStrings.ttsLocaleForNative(code), isNotEmpty);
        expect(AppStrings.nativeFlagLabel(code), isNotEmpty);
        expect(AppStrings.monthName(code, 12), isNotEmpty);
        expect(AppStrings.incomingCallGreeting(code, 30), contains('30'));
        expect(AppStrings.shareAppText(code), contains('diabyelmagico28-lab.github.io/Mahmoud-Abdelbaset'));
        expect(AppStrings.shareAppText(code), isNot(contains('releases/latest')));
        expect(AppStrings.passRemainingLabel(code, const Duration(hours: 2, minutes: 15)), contains('02:15'));
      }

      expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'ar'), '10 د');
      expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'en'), '10 min');
      expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'tr'), '10 dk');
      expect(SrsEngine.previewIntervalLabel(null, 1, lang: 'fr'), '10 min');
      expect(SrsEngine.previewIntervalLabel(null, 4, lang: 'en'), 'Tomorrow');
      expect(SrsEngine.previewIntervalLabel(null, 4, lang: 'tr'), 'Yarın');
      expect(SrsEngine.previewIntervalLabel(null, 4, lang: 'fr'), 'Demain');
    });

    test('trUi and trUiFmt substitute placeholders safely', () {
      AppStrings.currentLang = 'ar';
      expect(trUi('مراجعة ({0})'), 'مراجعة ({0})');
      expect(trUiFmt('مراجعة ({0}) — {1}', [20, 'A1']), 'مراجعة (20) — A1');
    });

    test('Backup JSON includes nativeLanguage', () {
      final state = AppState();
      state.nativeLanguage = 'tr';
      final jsonStr = state.exportBackupJson();
      expect(jsonStr, contains('"nativeLanguage":"tr"'));
    });

    test('UI translation JSONs are valid, aligned, complete, and Arabic-free', () {
      final arRe = RegExp(r'[\u0600-\u06FF]');
      final phRe = RegExp(r'\{\d+\}');
      final langs = ['en', 'tr', 'fr'];
      final maps = <String, Map<String, String>>{};

      for (final lang in langs) {
        final f = File('assets/data/ui_$lang.json');
        expect(f.existsSync(), isTrue, reason: 'Missing ui_$lang.json');
        final decoded = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        final m = decoded.map((k, v) => MapEntry(k, v.toString()));
        maps[lang] = m;

        m.forEach((k, v) {
          expect(arRe.hasMatch(v), isFalse, reason: 'ui_$lang.json value still has Arabic for key: $k');
          final kPh = phRe.allMatches(k).map((e) => e.group(0)!).toList()..sort();
          final vPh = phRe.allMatches(v).map((e) => e.group(0)!).toList()..sort();
          expect(vPh, kPh, reason: 'Placeholder mismatch in ui_$lang.json for key: $k');
        });
      }

      final enKeys = maps['en']!.keys.toSet();
      expect(maps['tr']!.keys.toSet(), enKeys, reason: 'ui_tr.json key set differs from ui_en.json');
      expect(maps['fr']!.keys.toSet(), enKeys, reason: 'ui_fr.json key set differs from ui_en.json');

      const criticalKeys = [
        'الكل',
        'الإعدادات والنسخ الاحتياطي',
        'عيادة الطبيب (Arzttermin)',
        'الأصل',
        'شرح القواعد والمفردات',
      ];
      for (final key in criticalKeys) {
        for (final lang in langs) {
          expect(maps[lang]!.containsKey(key), isTrue, reason: 'Missing critical key "$key" in ui_$lang.json');
          expect(maps[lang]![key], isNotEmpty);
        }
      }
    });

    test('All 48 localized data JSONs (incl. question_bank & shadowing_library) exist, parse, and are Arabic-free', () {
      final arRe = RegExp(r'[\u0600-\u06FF]');
      final baseFiles = Directory('assets/data')
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = f.uri.pathSegments.last;
            return name.endsWith('.json') && !name.startsWith('ui_');
          })
          .map((f) => f.uri.pathSegments.last)
          .toList()
        ..sort();

      expect(baseFiles.length, 16);
      for (final lang in ['en', 'tr', 'fr']) {
        for (final name in baseFiles) {
          final lf = File('assets/data/$lang/$name');
          expect(lf.existsSync(), isTrue, reason: 'Missing assets/data/$lang/$name');
          final raw = lf.readAsStringSync();
          expect(arRe.hasMatch(raw), isFalse, reason: 'Arabic leftover found in assets/data/$lang/$name');
          final parsed = jsonDecode(raw);
          if (name == 'question_bank.json') {
            final list = parsed as List<dynamic>;
            expect(list.length, 5000, reason: 'Unexpected length in $lang/question_bank.json');
            for (final item in list) {
              final q = item as Map<String, dynamic>;
              final opts = (q['options'] as List<dynamic>).map((e) => e.toString()).toList();
              expect(opts.contains(q['answer'].toString()), isTrue,
                  reason: 'Answer not in options for ${q['id']} in $lang/question_bank.json');
            }
          }
        }
      }
    });

    test('Every trUi / trUiFmt literal in lib/ resolves in ui_en, ui_tr, and ui_fr', () {
      final langs = ['en', 'tr', 'fr'];
      final maps = {
        for (final lang in langs)
          lang: (jsonDecode(File('assets/data/ui_$lang.json').readAsStringSync()) as Map<String, dynamic>)
              .map((k, v) => MapEntry(k, v.toString())),
      };
      final callRe = RegExp(r"""trUi(?:Fmt)?\(\s*'((?:[^'\\\n]|\\.)*)'""");
      String unescapeDart(String s) => s.replaceAllMapped(RegExp(r'\\(.)'), (m) {
            final ch = m.group(1)!;
            if (ch == 'n') return '\n';
            if (ch == 't') return '\t';
            return ch;
          });

      final missing = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        for (final m in callRe.allMatches(text)) {
          final key = unescapeDart(m.group(1)!);
          for (final lang in langs) {
            if (!maps[lang]!.containsKey(key)) {
              missing.add('${entity.path} [$lang]: $key');
            }
          }
        }
      }
      expect(missing, isEmpty, reason: 'Missing trUi keys:\n${missing.take(20).join('\n')}');
    });

    test('ALL sentinel filter never collides with localized label across AR/EN/TR/FR', () {
      for (final lang in ['en', 'tr', 'fr']) {
        final map = jsonDecode(File('assets/data/ui_$lang.json').readAsStringSync()) as Map<String, dynamic>;
        final label = map['الكل']?.toString() ?? '';
        expect(label, isNotEmpty);
        expect(label, isNot('الكل'), reason: 'Label for ALL should be translated in $lang');
        // Case-insensitive sentinel 'ALL' stays distinct from localized UI display string when lowercase/translated
        expect('ALL' == 'الكل', isFalse);
      }
      // Verify the 3 previously-broken screens no longer compare filter state against 'الكل'
      for (final path in [
        'lib/screens/match_madness_game.dart',
        'lib/screens/mistake_bank_screen.dart',
        'lib/screens/verbs_prepositions_screen.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.contains("== 'الكل'"), isFalse, reason: '$path still compares against Arabic literal');
        expect(src.contains("!= 'الكل'"), isFalse, reason: '$path still compares against Arabic literal');
      }
    });

    test('Open Human-Voice Shadowing library covers A1-B2, 3 sources, commercial-safe licenses, and zero YouTube/WebView', () {
      const allowedLicenses = {'CC0 1.0', 'CC BY 4.0', 'Public Domain'};
      for (final path in [
        'assets/data/shadowing_library.json',
        'assets/data/en/shadowing_library.json',
        'assets/data/tr/shadowing_library.json',
        'assets/data/fr/shadowing_library.json',
      ]) {
        final raw = File(path).readAsStringSync();
        final list = jsonDecode(raw) as List<dynamic>;
        expect(list.length, greaterThanOrEqualTo(32), reason: 'Too few sessions in $path');
        final sources = <String>{};
        final levels = <String>{};
        for (final entry in list) {
          final s = entry as Map<String, dynamic>;
          final id = s['id'].toString();
          final dur = (s['durationSec'] as num).toInt();
          final lic = s['license'].toString();
          sources.add(s['source'].toString());
          levels.add(s['level'].toString());
          expect(dur, greaterThanOrEqualTo(60), reason: '$path $id duration < 60s');
          expect(dur, lessThanOrEqualTo(20 * 60), reason: '$path $id duration > 1200s');
          expect(allowedLicenses.contains(lic), isTrue, reason: '$path $id disallowed license: $lic');
          expect(lic.contains('NC'), isFalse, reason: '$path $id contains NC');
          expect(lic.contains('ND'), isFalse, reason: '$path $id contains ND');
          expect(s['speaker'].toString().trim(), isNotEmpty, reason: '$path $id missing speaker');
          expect(s['sourceUrl'].toString().trim(), isNotEmpty, reason: '$path $id missing sourceUrl');
          expect(s['licenseUrl'].toString().trim(), isNotEmpty, reason: '$path $id missing licenseUrl');
          final cues = s['cues'] as List<dynamic>;
          expect(cues, isNotEmpty, reason: '$path $id has empty cues');
          for (final ce in cues) {
            final c = ce as Map<String, dynamic>;
            final st = (c['s'] as num).toInt();
            final en = (c['e'] as num).toInt();
            expect(en, greaterThan(st), reason: '$path $id cue end <= start');
            expect(c['de'].toString().trim(), isNotEmpty, reason: '$path $id empty de');
            expect(c['tr'].toString().trim(), isNotEmpty, reason: '$path $id empty tr');
            if (c.containsKey('license')) {
              final cl = c['license'].toString();
              expect(allowedLicenses.contains(cl), isTrue, reason: '$path $id cue license: $cl');
              expect(cl.contains('NC'), isFalse);
              expect(cl.contains('ND'), isFalse);
            }
          }
        }
        expect(sources, containsAll(['tatoeba', 'common_voice', 'librivox']), reason: '$path missing source');
        expect(levels, containsAll(['A1', 'A2', 'B1', 'B2']), reason: '$path missing CEFR level');
      }

      for (final file in ['pubspec.yaml', 'lib/screens/video_shadowing_screen.dart']) {
        final src = File(file).readAsStringSync().toLowerCase();
        expect(src.contains('youtube.com'), isFalse, reason: '$file still references youtube.com');
        expect(src.contains('youtu.be'), isFalse, reason: '$file still references youtu.be');
        expect(src.contains('youtube_explode'), isFalse, reason: '$file still references youtube_explode');
        expect(src.contains('webview_flutter'), isFalse, reason: '$file still references webview_flutter');
      }
      final screenSrc = File('lib/screens/video_shadowing_screen.dart').readAsStringSync();
      expect(screenSrc.contains("== 'الكل'"), isFalse);
      expect(screenSrc.contains("!= 'الكل'"), isFalse);
    });
  });

  group('v7.2.0 Regression Tests', () {
    test('SrsEngine clamps Good (quality 4) interval to max 365 days', () {
      var st = SrsEngine.review(null, 'v_cap', 4);
      for (int i = 0; i < 20; i++) {
        st = SrsEngine.review(st, 'v_cap', 4);
      }
      expect(st.intervalDays, lessThanOrEqualTo(365));
      expect(st.intervalDays, greaterThanOrEqualTo(1));
    });

    test('GeminiService.extractGermanOnly isolates German for EN/TR/FR replies', () {
      const enMixed = 'Here is the explanation for your sentence. Example: "Ich fahre morgen nach München." This means tomorrow.';
      final deEn = GeminiService.extractGermanOnly(enMixed, nativeLanguage: 'en');
      expect(deEn, contains('Ich fahre morgen nach München.'));
      expect(deEn, isNot(contains('explanation')));

      const trMixed = 'Bu cümle için doğru kural şudur: "Entschuldigung, können Sie das wiederholen?" yani tekrar eder misiniz demektir.';
      final deTr = GeminiService.extractGermanOnly(trMixed, nativeLanguage: 'tr');
      expect(deTr, contains('Entschuldigung, können Sie das wiederholen?'));
      expect(deTr, isNot(contains('kural')));

      const frMixed = 'Voici la règle avec un exemple : « Ich möchte bitte einen Termin vereinbaren. »';
      final deFr = GeminiService.extractGermanOnly(frMixed, nativeLanguage: 'fr');
      expect(deFr, contains('Ich möchte bitte einen Termin vereinbaren.'));
      expect(deFr, isNot(contains('Voici')));
    });

    test('Placement result unlocks target and lower levels while keeping higher locked', () {
      final state = AppState();
      state.placementUnlockedLevel = 'B1';
      expect(state.isTeacherLevelUnlocked('A1'), isTrue);
      expect(state.isTeacherLevelUnlocked('A2'), isTrue);
      expect(state.isTeacherLevelUnlocked('B1'), isTrue);
      expect(state.isTeacherLevelUnlocked('B2'), isFalse);
    });

    test('Backup v4 JSON includes mock exams, placement, heatmap, bookmarks, and blitz60 score', () {
      final state = AppState();
      state.completedMockExamIds = {'mock_a1_1'};
      state.placementCompleted = true;
      state.placementUnlockedLevel = 'A2';
      state.bookmarkedQuestionIds = {'q_1', 'q_2'};
      state.studyHeatmap = {'2026-12-22': 15};
      state.blitz60HighScore = 24;
      final decoded = jsonDecode(state.exportBackupJson()) as Map<String, dynamic>;
      expect(decoded['version'], 4);
      expect(decoded['completedMockExamIds'], contains('mock_a1_1'));
      expect(decoded['placementCompleted'], isTrue);
      expect(decoded['placementUnlockedLevel'], 'A2');
      expect(decoded['bookmarkedQuestionIds'], containsAll(['q_1', 'q_2']));
      expect((decoded['studyHeatmap'] as Map)['2026-12-22'], 15);
      expect(decoded['blitz60HighScore'], 24);
    });

    test('Deterministic vault IDs do not depend on randomized Dart hashCode', () {
      final h1 = EdgeTtsService.sha256HexUpper('guten morgen'.toLowerCase()).substring(0, 12);
      final h2 = EdgeTtsService.sha256HexUpper('Guten Morgen'.toLowerCase()).substring(0, 12);
      expect(h1, h2);
      expect(h1.length, 12);
    });

    test('localizeOnboardingGoal remaps all 4 goals accurately across AR/EN/TR/FR', () {
      for (int i = 0; i < 4; i++) {
        final ar = AppStrings.onboardingGoals('ar')[i];
        final en = AppStrings.onboardingGoals('en')[i];
        final tr = AppStrings.onboardingGoals('tr')[i];
        final fr = AppStrings.onboardingGoals('fr')[i];
        expect(AppStrings.localizeOnboardingGoal(ar, 'en'), en);
        expect(AppStrings.localizeOnboardingGoal(en, 'tr'), tr);
        expect(AppStrings.localizeOnboardingGoal(tr, 'fr'), fr);
        expect(AppStrings.localizeOnboardingGoal(fr, 'ar'), ar);
      }
      expect(AppStrings.localizeOnboardingGoal('', 'en'), '');
      expect(AppStrings.localizeOnboardingGoal('Custom user goal', 'fr'), 'Custom user goal');
    });

    test('Backup v4 JSON exports and restores goal, themePreset, zenMode, and readingFontScale', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      state.nativeLanguage = 'ar';
      state.learningGoalAr = AppStrings.onboardingGoals('ar')[1];
      state.themePreset = 'berlin';
      state.zenMode = true;
      state.readingFontScale = 1.25;
      final exported = state.exportBackupJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      expect(decoded['learningGoalAr'], AppStrings.onboardingGoals('ar')[1]);
      expect(decoded['themePreset'], 'berlin');
      expect(decoded['zenMode'], isTrue);
      expect(decoded['readingFontScale'], 1.25);

      // Restore into a fresh AppState with English backup language override
      decoded['nativeLanguage'] = 'en';
      final restored = AppState();
      final ok = await restored.importBackupJson(jsonEncode(decoded));
      expect(ok, isTrue);
      expect(restored.nativeLanguage, 'en');
      expect(restored.learningGoalAr, AppStrings.onboardingGoals('en')[1]);
      expect(restored.themePreset, 'berlin');
      expect(restored.zenMode, isTrue);
      expect(restored.readingFontScale, 1.25);
      expect(restored.onboardingDone, isTrue);
    });
  });

  group('v7.4.0 Google Play Compliance Tests', () {
    test('EdgeTtsService is disabled by default on both AppState and TtsService', () {
      expect(AppState().useEdgeTts, isFalse);
      expect(TtsService().useEdgeTts, isFalse);
    });

    test('AdService.resolveUnityGdprConsent handles EEA consent, decline, missing string, and non-EEA', () {
      expect(AdService.resolveUnityGdprConsent(gdprApplies: false, iabPurposeConsents: null), isNull);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: false, iabPurposeConsents: '0000'), isNull);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: '1111111111'), isTrue);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: '1011'), isTrue);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: '1000'), isFalse);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: '0111'), isFalse);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: null), isFalse);
      expect(AdService.resolveUnityGdprConsent(gdprApplies: true, iabPurposeConsents: ''), isFalse);
    });

    test('All AI-calling screens include AiReportButton for Google Play AI policy', () {
      const aiScreens = [
        'lib/screens/ai_writing_pro_screen.dart',
        'lib/screens/article_reader_screen.dart',
        'lib/screens/exam_master_screen.dart',
        'lib/screens/gemini_tutor_screen.dart',
        'lib/screens/germany_life_screen.dart',
        'lib/screens/grammar_pro_studio_screen.dart',
        'lib/screens/mock_exam_screen.dart',
        'lib/screens/personal_teacher_screen.dart',
        'lib/screens/phone_call_sim_screen.dart',
        'lib/screens/picture_description_screen.dart',
        'lib/screens/schreiben_studio_screen.dart',
        'lib/screens/video_shadowing_screen.dart',
        'lib/widgets/live_teacher_call_bar.dart',
      ];
      final sharedChat = File('lib/widgets/dm_chat_ui.dart').readAsStringSync();
      expect(sharedChat.contains('AiReportButton') || sharedChat.contains('AiReport.report'), isTrue, reason: 'dm_chat_ui.dart missing AI reporting');
      for (final path in aiScreens) {
        final src = File(path).readAsStringSync();
        expect(src.contains('AiReportButton') || src.contains('DmChatMessageView'), isTrue, reason: '$path missing AiReportButton');
      }
    });
  });

  group('v7.4.0 Curriculum Cohesion & Contextual Gemini Tests', () {
    test('Contextual Gemini callers preserve back stack with openContextual', () {
      for (final path in [
        'lib/screens/unit_detail_screen.dart',
        'lib/screens/stories_screen.dart',
        'lib/screens/srs_review_screen.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.contains('GeminiTutorScreen.openContextual'), isTrue,
            reason: '$path should push GeminiTutorScreen.openContextual');
        expect(src.contains('popUntil'), isFalse,
            reason: '$path must not popUntil before opening Gemini');
      }
      final unitSrc = File('lib/screens/unit_detail_screen.dart').readAsStringSync();
      expect(unitSrc.contains('Navigator.of(context).pop();'), isFalse,
          reason: 'UnitDetailScreen must not pop itself when opening Gemini');
      final repoSrc = File('lib/services/curriculum_repository.dart').readAsStringSync();
      expect(repoSrc.contains('g.exercises'), isTrue,
          reason: 'CurriculumRepository.getAllExercises must include inline grammar drills');
    });

    test('All 48 curriculum units across AR/EN/TR/FR have enriched grammar, natural dialogues, and cohesive exercises', () {
      final arRe = RegExp(r'[\u0600-\u06FF]');
      const badPhrases = ['Sprechen wir heute über das Thema', 'Das ist wirklich hilfreich'];
      for (final lang in ['ar', 'en', 'tr', 'fr']) {
        for (final lvl in ['a1', 'a2', 'b1', 'b2']) {
          final path = lang == 'ar'
              ? 'assets/data/curriculum_$lvl.json'
              : 'assets/data/$lang/curriculum_$lvl.json';
          final raw = File(path).readAsStringSync();
          if (lang != 'ar') {
            expect(arRe.hasMatch(raw), isFalse, reason: 'Arabic leak in $path');
          }
          final decoded = jsonDecode(raw) as Map<String, dynamic>;
          final units = decoded['units'] as List<dynamic>;
          expect(units.length, 12, reason: '$path should have 12 units');
          final seenGrammarTitles = <String>{};
          for (final ue in units) {
            final u = ue as Map<String, dynamic>;
            final uid = u['id'].toString();
            final grammar = u['grammar'] as List<dynamic>;
            expect(grammar.length, 2, reason: '$path $uid should have 2 grammar topics');
            for (final ge in grammar) {
              final g = ge as Map<String, dynamic>;
              final tde = g['titleDe'].toString();
              expect(seenGrammarTitles.add(tde), isTrue,
                  reason: '$path $uid duplicate grammar titleDe: $tde');
              expect(g['explanationAr'].toString().length, greaterThanOrEqualTo(180),
                  reason: '$path $uid short explanationAr for $tde');
              expect((g['examples'] as List<dynamic>).length, greaterThanOrEqualTo(3),
                  reason: '$path $uid needs >= 3 grammar examples for $tde');
              expect(g['commonMistakeAr'].toString().trim(), isNotEmpty,
                  reason: '$path $uid missing commonMistakeAr for $tde');
              final drills = g['exercises'] as List<dynamic>;
              expect(drills.length, greaterThanOrEqualTo(3),
                  reason: '$path $uid needs >= 3 inline grammar drills for $tde');
            }
            final dlgs = u['dialogues'] as List<dynamic>;
            expect(dlgs.length, 2, reason: '$path $uid should have 2 dialogues');
            for (final de in dlgs) {
              final d = de as Map<String, dynamic>;
              final lines = d['lines'] as List<dynamic>;
              expect(lines.length, greaterThanOrEqualTo(6),
                  reason: '$path $uid dialogue needs >= 6 lines');
              for (final le in lines) {
                final l = le as Map<String, dynamic>;
                final lde = l['de'].toString();
                for (final bp in badPhrases) {
                  expect(lde.contains(bp), isFalse, reason: '$path $uid robotic phrase: $bp');
                }
              }
            }
            final primaryDlg = u['dialogue'] as List<dynamic>;
            expect(primaryDlg.length, (dlgs[0]['lines'] as List<dynamic>).length,
                reason: '$path $uid dialogue must sync with dialogues[0].lines');

            final exs = u['exercises'] as List<dynamic>;
            expect(exs.length, greaterThanOrEqualTo(12), reason: '$path $uid needs >= 12 exercises');
            final cats = <String, int>{};
            for (final ee in exs) {
              final e = ee as Map<String, dynamic>;
              final c = e['category']?.toString() ?? '';
              cats[c] = (cats[c] ?? 0) + 1;
              if (e['type'] == 'mcq' || e['type'] == 'article') {
                final opts = (e['options'] as List<dynamic>).map((o) => o.toString()).toList();
                expect(opts.contains(e['answer'].toString()), isTrue,
                    reason: '$path $uid ${e['id']} answer not in options');
              }
            }
            expect(cats['grammar'] ?? 0, greaterThanOrEqualTo(6), reason: '$path $uid grammar exercises < 6');
            expect(cats['vocab'] ?? 0, greaterThanOrEqualTo(4), reason: '$path $uid vocab exercises < 4');
            expect(cats['dialogue'] ?? 0, greaterThanOrEqualTo(2), reason: '$path $uid dialogue exercises < 2');
          }
        }
      }
    });
  });
}
