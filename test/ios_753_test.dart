import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' show ConsentStatus;
import 'package:deutschmeister/services/ad_service.dart';
import 'package:deutschmeister/services/study_tools.dart';
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:deutschmeister/services/shadowing_audio_service.dart';
import 'package:deutschmeister/widgets/ai_report.dart';
import 'package:deutschmeister/widgets/dm_chat_ui.dart';
import 'package:deutschmeister/widgets/live_teacher_call_bar.dart';
import 'package:deutschmeister/screens/gemini_tutor_screen.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:deutschmeister/screens/weakness_drill_screen.dart';
import 'package:deutschmeister/screens/unified_tool_hub_screen.dart';
import 'package:deutschmeister/screens/mistake_bank_screen.dart';
import 'package:deutschmeister/theme/dm_theme.dart';
import 'package:deutschmeister/models/academic_models.dart';
import 'package:deutschmeister/models/curriculum_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  test('Unknown and outstanding consent always block requests', () {
    expect(AdService.mayRequest(ConsentStatus.unknown, true), false);
    expect(AdService.mayRequest(ConsentStatus.required, true), false);
    expect(AdService.mayRequest(ConsentStatus.obtained, false), false);
    expect(AdService.mayRequest(ConsentStatus.notRequired, true), true);
  });
  test('Audio is not used with a different selected provider', () {
    for (final name in ['groq', 'openrouter', '']) {
      expect(GeminiService.canUseAudio(name, 'example'), false);
    }
    expect(GeminiService.canUseAudio('auto', 'example'), true);
    expect(GeminiService.canUseAudio('gemini', ' '), false);
  });
  test('Question survives long lesson context', () {
    final value =
        GeminiService.focusContext('${'x' * 900}| Frage: Wie geht es dir?');
    expect(value, contains('Wie geht es dir?'));
    expect(value.runes.length, lessThanOrEqualTo(650));
  });
  test('Spoken reply excludes the transcribed learner utterance', () {
    final turn = VoiceTurnText();
    expect(turn.add('Ja.'), 'Ja.');
    expect(turn.add('§Ich brauche '), '');
    expect(turn.add('Hilfe.'), '');
    expect(turn.summary, 'Ich brauche Hilfe.');
  });
  test('Calls use 1s post-speech silence, 3s STT pause, cancelOnError false, and device voice', () {
    final liveCall = File('lib/widgets/live_teacher_call_bar.dart').readAsStringSync();
    final phoneCall = File('lib/screens/phone_call_sim_screen.dart').readAsStringSync();
    final stt = File('lib/services/speech_service.dart').readAsStringSync();
    final tts = File('lib/services/tts_service.dart').readAsStringSync();
    final gem = File('lib/services/gemini_service.dart').readAsStringSync();
    expect(liveCall, contains('_silenceAutoSendMs = 1000'));
    expect(liveCall, contains('pauseFor: const Duration(seconds: 3)'));
    expect(liveCall, contains('forceDeviceVoice: true'));
    expect(phoneCall, contains('_silenceAutoSendMs = 1000'));
    expect(phoneCall, contains('pauseFor: const Duration(seconds: 3)'));
    expect(phoneCall, contains('forceDeviceVoice: true'));
    expect(stt, contains('cancelOnError: false'));
    expect(tts, isNot(contains('mixWithOthers')));
    expect(gem, contains("'thinkingLevel': 'MINIMAL'"));
    expect(gem, contains("'thinkingLevel': 'LOW'"));
  });
  test('AppState defaults to smart chat model and fast call model', () {
    final state = AppState();
    expect(state.geminiModel, 'gemini-3.8-flash');
    expect(state.geminiCallModel, 'gemini-3.5-flash-lite');
  });
  testWidgets('DmMarkdownText formats headings, bold, and bullets cleanly', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: DmMarkdownText(text: '### 1. يعني إيه haben؟\nكلمة **haben** معناها عنده.\n- Ich habe ein Auto.'),
      ),
    ));
    expect(find.textContaining('يعني إيه'), findsOneWidget);
    expect(find.textContaining('haben'), findsWidgets);
    expect(find.textContaining('Ich habe ein Auto'), findsOneWidget);
  });
  testWidgets('Contextual Gemini screen shows clean chat without extra mode bars', (tester) async {
    final state = AppState();
    await tester.pumpWidget(MaterialApp(
      home: GeminiTutorScreen(
        appState: state,
        onOpenSettings: () {},
        contextualRequest: const GeminiContextRequest(
          sourceBadge: 'الوحدة 1',
          fullContext: 'سياق الدرس',
        ),
      ),
    ));
    expect(find.text('الوحدة 1'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(DmChatComposer), findsOneWidget);
  });
  test('Private data is removed from preview', () {
    expect(AiReport.preview('a@example.org'), isNot(contains('@')));
    expect(AiReport.preview('x' * 1600).length, 1200);
  });
  test('Expired report draft is cleared', () async {
    await AiReport.vault.write(
        key: AiReport.draftKey,
        value: jsonEncode({'body': 'sample', 'expires': '2020-01-01'}));
    expect(await AiReport.draft(), isNull);
    expect(await AiReport.vault.read(key: AiReport.draftKey), isNull);
  });
  test('HTML and truncated ID3 do not count as downloaded audio', () async {
    final tmp = await Directory.systemTemp.createTemp('dm753');
    addTearDown(() => tmp.delete(recursive: true));
    final file = File('${tmp.path}/audio.mp3');
    await file.writeAsString('<html>' * 900);
    expect(await ShadowingAudioService.validAudio(file), false);
    await file.writeAsString('ID3' + 'x' * 1024);
    expect(await ShadowingAudioService.validAudio(file), false);
  });
  test('All levels have enough unique prompts per skill in every locale', () {
    expect(StudySkills.plan.length, 24);
    for (final l in ['', 'en/', 'fr/', 'tr/']) {
      final rows = jsonDecode(
              File('assets/data/${l}question_bank.json').readAsStringSync())
          as List;
      expect(rows.map((x) => x['id']).toSet().length, 5000);
      expect(
          rows.where((x) => x['options'].toSet().length != x['options'].length),
          isEmpty);
      for (final level in AdaptivePlacement.levels) {
        for (final skill in StudySkills.plan.toSet()) {
          final set = rows.where((x) =>
              x['level'] == level && StudySkills.group(x['category']) == skill);
          expect(
              set.length,
              greaterThanOrEqualTo(
                  StudySkills.plan.where((e) => e == skill).length),
              reason: '$level $skill');
          if (skill == 'hoeren')
            expect(set.every((x) => x['question'].startsWith(x['word'])), true);
        }
      }
    }
  });
  test('Mastered mistake goes back to immediate review on relapse', () async {
    final s = AppState();
    await s.recordMistake('x');
    for (var i = 0; i < 4; i++) {
      s.reviewAt['x'] = 0;
      await s.clearMistake('x');
    }
    expect(s.masteredMistakes, contains('x'));
    await s.recordMistake('x');
    expect(s.masteredMistakes, isEmpty);
    expect(s.dueMistakes, 1);
  });
  testWidgets('Journal displays due questions', (tester) async {
    final state = AppState();
    state.questionBank = [
      QuestionBankItem.fromJson({
        'id': 'x',
        'level': 'A2',
        'category': 'verben',
        'question': 'Was fehlt?',
        'answer': 'ist',
        'options': ['ist', 'sein'],
        'explanation': 'sein'
      })
    ];
    await state.recordMistake('x');
    await tester
        .pumpWidget(MaterialApp(home: MistakeBankScreen(appState: state)));
    expect(find.text('Was fehlt?'), findsOneWidget);
  });
  testWidgets('Hidden tabs disable tickers and keep state', (tester) async {
    final state = AppState();
    await tester.pumpWidget(MaterialApp(
        home: UnifiedToolHubScreen(tabs: [
      HubSubTab(
          label: 'A',
          icon: Icons.abc,
          builder: (_) => WeaknessDrillScreen(appState: state)),
      HubSubTab(
          label: 'B', icon: Icons.book, builder: (_) => const Text('second')),
    ])));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    final hidden =
        tester.element(find.byType(WeaknessDrillScreen, skipOffstage: false));
    expect(TickerMode.getNotifier(hidden).value, false);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Voice call waits for choice before starting', (tester) async {
    final state = AppState()..geminiApiKey = 'example';
    final ctrl = LiveTeacherCallController()..startCall();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: LiveTeacherCallHost(
                appState: state,
                controller: ctrl,
                contextProvider: () => '',
                child: const SizedBox()))));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(ctrl.isActive, false);
    await tester.pumpWidget(const SizedBox());
    ctrl.dispose();
  });
  test('DmTheme builds luxury Material 3 light and dark themes', () {
    final light = DmTheme.build(seedColor: DmTheme.emerald, brightness: Brightness.light);
    final dark = DmTheme.build(seedColor: DmTheme.emerald, brightness: Brightness.dark);
    expect(light.useMaterial3, true);
    expect(dark.useMaterial3, true);
    expect(light.scaffoldBackgroundColor, isNot(dark.scaffoldBackgroundColor));
    expect(light.cardTheme.shape, isNotNull);
    expect(dark.cardTheme.shape, isNotNull);
  });
  test('App logo asset exists and is a valid PNG', () {
    final file = File('assets/images/app_logo.png');
    expect(file.existsSync(), true);
    final bytes = file.readAsBytesSync();
    expect(bytes.length, greaterThan(1000));
    expect(bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  });
  test('v7.5.7: Unity Ads init is blocked when consent is not allowed', () {
    expect(AdService.canInitUnity(adsAllowed: false, isAndroid: true, adsLive: true), false);
    expect(AdService.canInitUnity(adsAllowed: true, isAndroid: true, adsLive: true), true);
    expect(AdService.canInitUnity(adsAllowed: true, isAndroid: false, adsLive: true), false);
  });
  test('v7.5.7: Gemini uses header API key, skips thought parts, checks file length first', () {
    final src = File('lib/services/gemini_service.dart').readAsStringSync();
    expect(src, isNot(contains('?key=')));
    expect(src, isNot(contains('&key=')));
    expect(src, contains("'x-goog-api-key'"));
    expect(src.indexOf('await file.length()'), lessThan(src.indexOf('await file.readAsBytes()')));
    final text = GeminiService.extractReplyText([
      {'thought': true, 'text': 'internal reasoning'},
      {'text': 'Hallo '},
      {'text': 'Welt!'},
    ]);
    expect(text, 'Hallo Welt!');
  });
  test('v7.5.7: AppState preserves pronunciationHint, atomic backup import, and call opt-out', () async {
    final state = AppState();
    state.xp = 42;
    state.customSrsVocab.add(VocabItem(
      id: 'c1',
      level: 'A1',
      unitId: 'custom_vault',
      article: 'der',
      word: 'Tisch',
      plural: 'Tische',
      arabic: 'طاولة',
      pronunciationHint: 'تيش',
      exampleDe: 'Der Tisch ist groß.',
      exampleAr: 'الطاولة كبيرة.',
      partOfSpeech: 'اسم',
    ));
    await state.addSentenceToSrs('Guten Tag!', 'نهارك سعيد');
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('dm_custom_srs_vocab')!) as List;
    final tisch = saved.firstWhere((e) => e['id'] == 'c1') as Map;
    expect(tisch['pronunciationHint'], 'تيش');

    final badBackup = jsonEncode({
      'app': 'DeutschMeisterUltimate',
      'xp': 999,
      'unitLastReviewed': {'u1': 'NOT_A_DATE'},
    });
    expect(await state.importBackupJson(badBackup), false);
    expect(state.xp, 42);

    expect(
      AppState.shouldTriggerIncomingCall(notifTeacherCallEnabled: false, hoursAbsent: 30, currentHour: 15),
      false,
    );
    expect(
      AppState.shouldTriggerIncomingCall(notifTeacherCallEnabled: true, hoursAbsent: 30, currentHour: 15),
      true,
    );
  });
  test('v7.5.7: Content quality invariants across all 4 locales', () {
    const boilers = {
      'استعن بسياق الجملة واختر الإجابة المناسبة.',
      'Use the context to choose the best answer.',
      'Bağlama uygun yanıtı seçin.',
      'Choisissez la réponse adaptée au contexte.',
    };
    for (final lang in ['', 'en/', 'tr/', 'fr/']) {
      final stories = jsonDecode(File('assets/data/${lang}stories.json').readAsStringSync()) as List;
      expect(stories.length, 32);
      for (final s in stories) {
        if ((s['id'] as String).startsWith('story_v5_')) {
          final qs = s['questions'] as List;
          expect(qs.length, 30, reason: '$lang ${s['id']}');
          expect(qs.map((q) => q['question']).toSet().length, 30, reason: 'Duplicate Q in $lang ${s['id']}');
          for (final q in qs) {
            final opts = (q['options'] as List).map((e) => e.toString()).toSet();
            expect(opts.containsAll({'Wetter', 'Bahnhof', 'Kalender'}), false, reason: '$lang ${q['id']}');
          }
        }
      }
      final vb = jsonDecode(File('assets/data/${lang}verb_blitz_400.json').readAsStringSync()) as List;
      expect(vb.length, 420);
      for (final r in vb) {
        expect(r['sent'].toString().contains('Im Alltag ('), false, reason: '$lang ${r['id']}');
        expect(r['sent'].toString().contains('Es ist im Alltag ('), false, reason: '$lang ${r['id']}');
      }
      final qb = jsonDecode(File('assets/data/${lang}question_bank.json').readAsStringSync()) as List;
      for (final q in qb) {
        expect(boilers.contains(q['hintAr'].toString().trim()), false, reason: '$lang ${q['id']}');
      }
    }
  });
}
