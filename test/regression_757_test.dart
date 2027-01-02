import 'dart:math';
import 'package:deutschmeister/models/curriculum_models.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:deutschmeister/services/ad_service.dart';
import 'dart:async';
import 'package:deutschmeister/screens/mock_exam_screen.dart';
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:deutschmeister/screens/settings_screen.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/models/academic_models.dart';
import 'package:deutschmeister/state/app_state.dart';

class CancelledPicker extends FilePicker {
  bool called = false;
  @override
  Future<String?> saveFile(
      {String? dialogTitle,
      String? fileName,
      String? initialDirectory,
      FileType type = FileType.any,
      List<String>? allowedExtensions,
      Uint8List? bytes,
      bool lockParentWindow = false}) async {
    called = true;
    return null;
  }
}

Future<void> openExport(WidgetTester tester, AppState state) async {
  await tester.binding.setSurfaceSize(const Size(900, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: SettingsScreen(appState: state)));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.tune_rounded));
  await tester.pumpAndSettle();
  final button = find.byIcon(Icons.cloud_upload_outlined).first;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

class ExamState extends AppState {
  ExamState() {
    mockExams = [exams().first];
    geminiApiKey = 'test';
  }
  final reply = Completer<String>();
  @override
  Future<void> addXp(int amount, {int addMinutes = 1}) async {
    xp += amount;
  }

  @override
  Future<String> askAi(
          {bool includeProgress = true,
          required GeminiTutorMode mode,
          required String userText,
          List<dynamic> history = const [],
          String? levelOverride,
          String? lessonContext}) =>
      reply.future;
}

Future<void> openExam(WidgetTester tester, ExamState s) async {
  await tester.binding.setSurfaceSize(const Size(1000, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(home: MockExamScreen(appState: s)));
  await tester.pumpAndSettle();
}

Completer<void>? pendingGroq;
final mockClient = MockClient((req) async {
  if (req.url.host.contains('groq')) await pendingGroq?.future;
  return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
});
Future<String> fakeChat(AppState state) => http.runWithClient(
    () => state.askAi(
        includeProgress: false,
        mode: GeminiTutorMode.explain,
        userText: 'test'),
    () => mockClient);

class LargePicker extends FilePicker {
  bool unknownSize = false;
  bool readPastLimit = false;
  bool? eager;
  bool read = false;
  Stream<List<int>> payload() async* {
    read = true;
    if (unknownSize) {
      final block = Uint8List(1024 * 1024);
      for (int i = 0; i < 17; i++) {
        yield block;
      }
      readPastLimit = true;
    }
    yield [123, 125];
  }

  @override
  Future<FilePickerResult?> pickFiles(
      {String? dialogTitle,
      String? initialDirectory,
      FileType type = FileType.any,
      List<String>? allowedExtensions,
      Function(FilePickerStatus)? onFileLoading,
      bool allowCompression = true,
      int compressionQuality = 30,
      bool allowMultiple = false,
      bool withData = false,
      bool withReadStream = false,
      bool lockParentWindow = false,
      bool readSequential = false}) async {
    eager = withData;
    return FilePickerResult([
      PlatformFile(
          name: 'large.json',
          size: unknownSize ? 0 : 64 * 1024 * 1024,
          readStream: payload())
    ]);
  }
}

class FailOnceStore extends InMemorySharedPreferencesStore {
  FailOnceStore() : super.empty();
  String failureKey = 'dm_xp';
  bool fail = false;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (fail && key.endsWith(failureKey)) {
      fail = false;
      return false;
    }
    return super.setValue(type, key, value);
  }
}

List<MockExam> exams([String locale = '']) =>
    (jsonDecode(File('assets/data/${locale}mock_exams.json').readAsStringSync())
            as List)
        .map((e) => MockExam.fromJson(e))
        .toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Restore can be the first test to initialize the native audio singleton.
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events', 'xyz.luan/audioplayers']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'create') {
          final id = call.arguments['playerId'];
          messenger.setMockMethodCallHandler(MethodChannel('xyz.luan/audioplayers/events/$id'), (_) async => null);
        }
        return 1;
      });
    }
  });

  test('R01 exam choices preserve answers without fixed slot', () {
    for (final locale in ['', 'en/', 'tr/', 'fr/']) {
      final all = exams(locale);
      expect(all.length, 52);
      for (final exam in all) {
        for (final section in [exam.lesenQuestions, exam.hoerenQuestions]) {
          final slots = <int>[];
          for (final q in section) {
            expect(q.opts.where((o) => o == q.ans), hasLength(1));
            slots.add(q.opts.indexOf(q.ans));
          }
          expect(slots.toSet().length, greaterThan(1),
              reason: '$locale ${exam.id}');
        }
      }
    }
  });

  test('R02 truncated and incompatible backups cannot erase progress',
      () async {
    final state = AppState()
      ..completedUnits.add('a1_u1')
      ..xp = 51;
    final good = jsonDecode(state.exportBackupJson()) as Map<String, dynamic>;
    for (final data in [
      {'app': 'DeutschMeisterUltimate'},
      {...good}..remove('completedUnits'),
      {...good, 'version': 99},
      {...good, 'dailyGoalMinutes': 0}
    ]) {
      expect(await state.importBackupJson(jsonEncode(data)), false);
      expect(state.completedUnits, contains('a1_u1'));
      expect(state.xp, 51);
    }
  });

  test('R03 rejected preference write rolls back memory and disk', () async {
    final store = FailOnceStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('dm_xp', 7);
    await prefs.setString('dm_student_name', 'old');
    final state = AppState()
      ..xp = 7
      ..studentName = 'old';
    final incoming = AppState()
      ..xp = 200
      ..studentName = 'new';
    store.fail = true;
    expect(await state.importBackupJson(incoming.exportBackupJson()), isFalse);
    expect(store.fail, isFalse);
    expect(state.xp, 7);
    expect(state.studentName, 'old');
    await prefs.reload();
    expect(prefs.getInt('dm_xp'), 7);
    expect(prefs.getString('dm_student_name'), 'old');
    expect(prefs.containsKey('dm_restore_rollback_v1'), false);
  });

  testWidgets('R04 cancelled save must not mark backup exported',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async => null);
    final picker = CancelledPicker();
    FilePicker.platform = picker;
    final state = AppState();
    await openExport(tester, state);
    await tester.tap(find.byIcon(Icons.phone_android_rounded));
    await tester.pumpAndSettle();
    expect(picker.called, true);
    expect(state.lastBackupIso, isNull);
  });

  testWidgets('R05 opening export must not copy personal data', (tester) async {
    int writes = 0;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') writes++;
      return null;
    });
    await openExport(tester, AppState()..studentName = 'Private');
    expect(writes, 0);
  });

  test('R06 exam readiness only counts the active level', () {
    final s = AppState()
      ..mockExams = exams()
      ..activeLevel = 'B2';
    s.completedMockExamIds.addAll(
        s.mockExams.where((x) => x.level == 'A1').take(4).map((e) => e.id));
    expect(s.computeExamReadinessPct(), 0);
    s.activeLevel = 'A1';
    expect(s.computeExamReadinessPct(), 15);
  });

  testWidgets('R07 repeat pass after reopening earns no duplicate XP',
      (tester) async {
    final s = ExamState();
    final exam = s.mockExams.first;
    s.completedMockExamIds.add(exam.id);
    await openExam(tester, s);
    for (final section in [exam.lesenQuestions, exam.hoerenQuestions]) {
      if (section == exam.hoerenQuestions) {
        await tester.tap(find.text('Hören (4)'));
        await tester.pumpAndSettle();
      }
      for (final q in section) {
        await tester.tap(find.text(q.ans).last);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_forward_rounded).last);
        await tester.pumpAndSettle();
      }
    }
    expect(s.xp, 0);
  });

  testWidgets('R08 stale AI feedback cannot cross exam attempts',
      (tester) async {
    final s = ExamState();
    await openExam(tester, s);
    await tester.tap(find.text('Schreiben'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Guten Tag');
    await tester.tap(find.byIcon(Icons.auto_awesome_rounded).last);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.tap(find.byIcon(Icons.shuffle_rounded).first);
    await tester.pump();
    s.reply.complete('STALE_FEEDBACK');
    await tester.pumpAndSettle();
    expect(find.text('STALE_FEEDBACK'), findsNothing);
  });

  test('R09 revoke consent after async load must guard both native show calls',
      () {
    final gate = AdConsentWindow()..update(true);
    final load = gate.epoch;
    expect(gate.allows(load), true);
    gate.update(false);
    expect(gate.allows(load), false);
    gate.update(true);
    expect(gate.allows(load), false);
    expect(gate.allows(gate.epoch), true);
    final src = File('lib/services/ad_service.dart').readAsStringSync();
    for (final show in ['await readyAd.show(', 'await UnityAds.showVideoAd(']) {
      final prefix = src.substring(0, src.lastIndexOf(show));
      final afterLoad = prefix
          .substring(prefix.lastIndexOf('await loadCompleter.future.timeout'));
      expect(afterLoad, contains('_canPresent('), reason: show);
    }
  });

  test('R10 next day clears all persisted counters even after restart',
      () async {
    SharedPreferences.setMockInitialValues({
      'dm_ai_daily_date': '2001-01-01',
      'dm_ai_daily_gemini': 7,
      'dm_ai_daily_openrouter': 9
    });
    final s = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'mock';
    await fakeChat(s);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(prefs.getInt('dm_ai_daily_gemini'), 0);
    expect(prefs.getInt('dm_ai_daily_openrouter'), 0);
    expect(prefs.getInt('dm_ai_daily_groq'), 1);
  });

  test('R11 out-of-order replies counted against their own provider', () async {
    final s = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'mock'
      ..openRouterApiKey = 'mock';
    pendingGroq = Completer<void>();
    final slow = fakeChat(s);
    s.aiProviderMode = 'openrouter';
    await fakeChat(s);
    pendingGroq!.complete();
    await slow;
    expect(s.aiDailyOpenRouterCount, 1);
    expect(s.aiDailyGroqCount, 1);
  });

  testWidgets('R12 reject large backups before reading bytes', (tester) async {
    final picker = LargePicker();
    FilePicker.platform = picker;
    final s = AppState();
    await tester.binding.setSurfaceSize(const Size(900, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: SettingsScreen(appState: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.cloud_download_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.folder_open_rounded).last);
    await tester.pumpAndSettle();
    expect(picker.eager, false);
    expect(picker.read, false);
    expect(s.xp, 0);
  });

  test(
      'Recover interrupted restore on app startup without losing prior progress',
      () async {
    SharedPreferences.setMockInitialValues({
      'dm_xp': 999,
      'dm_restore_rollback_v1': jsonEncode({
        'dm_xp': 41,
        'dm_completed_units': ['a1_u1']
      })
    });
    final state = AppState();
    await state.init();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('dm_restore_rollback_v1'), false);
    expect(prefs.getInt('dm_xp'), 41);
    expect(state.completedUnits, contains('a1_u1'));
  });
  test('A valid backup keeps completed units and the review schedule',
      () async {
    final a = AppState()
      ..completedUnits.add('a1_u1')
      ..mistakeIds.add('x')
      ..reviewAt['x'] = 1234
      ..reviewStep['x'] = 2;
    final b = AppState();
    expect(await b.importBackupJson(a.exportBackupJson()), true);
    expect(b.completedUnits, contains('a1_u1'));
    expect(b.reviewStep['x'], 2);
    expect(b.reviewAt['x'], 1234);
  });
  test('Stream fallback credits the actual provider once', () async {
    final s = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'mock';
    final response = await http.runWithClient(
        () =>
            s.streamAi(mode: GeminiTutorMode.explain, userText: 'test').join(),
        () => mockClient);
    expect(response, 'ok');
    expect(s.aiDailyGroqCount, 1);
    expect(s.aiDailyGeminiCount, 0);
  });
  testWidgets('Edge R12 unknown length stops at limit', (tester) async {
    final picker = LargePicker()..unknownSize = true;
    FilePicker.platform = picker;
    final s = AppState();
    await tester.binding.setSurfaceSize(const Size(900, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: SettingsScreen(appState: s)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.cloud_download_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.folder_open_rounded).last);
    await tester.pumpAndSettle();
    expect(picker.eager, false);
    expect(picker.read, true);
    expect(picker.readPastLimit, false);
    expect(s.xp, 0);
  });

  testWidgets('Edge R08 editing an answer invalidates pending feedback',
      (tester) async {
    final s = ExamState();
    await openExam(tester, s);
    await tester.tap(find.text('Schreiben'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Guten Tag');
    await tester.tap(find.byIcon(Icons.auto_awesome_rounded).last);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.enterText(find.byType(TextField).last, 'Andere Antwort');
    await tester.pump();
    s.reply.complete('STALE_FEEDBACK');
    await tester.pumpAndSettle();
    expect(find.text('STALE_FEEDBACK'), findsNothing);
  });

  testWidgets('Edge R07 repeated next callback cannot skip an exam question',
      (tester) async {
    final s = ExamState();
    await openExam(tester, s);
    final qs = s.mockExams.first.lesenQuestions;
    await tester.tap(find.text(qs.first.ans).last);
    await tester.pumpAndSettle();
    final next = tester
        .widget<FilledButton>(find
            .ancestor(
                of: find.byIcon(Icons.arrow_forward_rounded).last,
                matching: find.byWidgetPredicate((w) => w is FilledButton))
            .first)
        .onPressed!;
    next();
    next();
    await tester.pumpAndSettle();
    expect(find.textContaining(qs[1].q), findsWidgets);
  });
  test('Edge R02 invalid nested review data cannot erase a valid schedule',
      () async {
    final s = AppState()
      ..mistakeIds.add('x')
      ..reviewAt['x'] = 123
      ..reviewStep['x'] = 2;
    final data = jsonDecode(s.exportBackupJson());
    data['reviewSchedule']['step']['x'] = 77;
    expect(await s.importBackupJson(jsonEncode(data)), isFalse);
    expect(s.reviewStep['x'], 2);
  });
  test('Edge R02 invalid placement and exam dates rejected', () async {
    final s = AppState();
    final data = jsonDecode(s.exportBackupJson());
    for (final update in [
      {'placementUnlockedLevel': 'INVALID'},
      {'examTargetDateIso': 'nonsense'},
      {'weeklyUnitsDone': -1}
    ]) {
      expect(await s.importBackupJson(jsonEncode({...data, ...update})), false,
          reason: update.toString());
    }
  });
  test('Edge R04 failed timestamp write preserves the last saved date',
      () async {
    final store = FailOnceStore()
      ..failureKey = 'dm_last_backup_iso'
      ..fail = true;
    SharedPreferencesStorePlatform.instance = store;
    final s = AppState()..lastBackupIso = 'previous';
    await s.markBackupExportedNow();
    expect(s.lastBackupIso, 'previous');
  });
  test('Edge R10 two active states share durable usage totals', () async {
    final a = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'fake';
    final b = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'fake';
    await Future.wait([fakeChat(a), fakeChat(b)]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(prefs.getInt('dm_ai_daily_groq'), 2);
  });
  test('Edge R09 do not keep pending ads active while privacy is changing', () {
    final src = File('lib/services/ad_service.dart').readAsStringSync();
    final form = src.substring(src.indexOf('Future<void> showPrivacyOptions'),
        src.indexOf('await ConsentForm.showPrivacyOptionsForm'));
    expect(form, contains('_setAdsAllowed(false)'));
  });
  test('Edge R03 late failure restores previous lists and counts', () async {
    final store = FailOnceStore()..failureKey = 'dm_srs_map';
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('dm_completed_units', ['first']);
    await prefs.setInt('dm_xp', 3);
    final state = AppState()
      ..xp = 3
      ..completedUnits.add('first');
    final next = AppState()
      ..xp = 100
      ..completedUnits.add('other');
    store.fail = true;
    expect(await state.importBackupJson(next.exportBackupJson()), false);
    await prefs.reload();
    expect(prefs.getInt('dm_xp'), 3);
    expect(prefs.getStringList('dm_completed_units'), ['first']);
    expect(state.xp, 3);
  });

  test('Edge R01 repeated shuffles preserve source options and answers', () {
    final section = exams().first.lesenQuestions;
    final original = [for (final q in section) List<String>.of(q.opts)];
    final orders = <String>{};
    for (int i = 0; i < 64; i++) {
      final next = SimpleExamQuestion.attempt(section, Random(i));
      orders.add(next.first.opts.join('|'));
      for (int n = 0; n < next.length; n++) {
        expect(next[n].opts, unorderedEquals(original[n]));
        expect(next[n].ans, section[n].ans);
        expect(section[n].opts, original[n]);
      }
    }
    expect(orders.length, greaterThan(1));
  });
  testWidgets('Edge R05 cancelling export leaves the clipboard untouched',
      (tester) async {
    final state = AppState();
    int writes = 0;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') writes++;
      return null;
    });
    await openExport(tester, state);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(writes, 0);
    expect(state.lastBackupIso, isNull);
  });
  test('Edge R06 scenes and vocabulary isolated by active level', () {
    final s = AppState()..activeLevel = 'A1';
    s.levels = [
      CefrLevel.fromJson(
          jsonDecode(File('assets/data/curriculum_a1.json').readAsStringSync()))
    ];
    s.pictureScenes =
        (jsonDecode(File('assets/data/picture_scenes.json').readAsStringSync())
                as List)
            .map((v) => PictureScene.fromJson(v))
            .toList();
    s.seenSceneIds
        .addAll(s.pictureScenes.where((p) => p.level == 'A1').map((p) => p.id));
    for (final v in s.allVocab) {
      s.srsStates[v.id] = SrsCardState(
          vocabId: v.id,
          repetitions: 3,
          intervalDays: 7,
          easeFactor: 2,
          nextReview: DateTime(2030));
    }
    expect(s.computeExamReadinessPct(), 35);
    s.activeLevel = 'B2';
    expect(s.computeExamReadinessPct(), 0);
  });
  test('Edge R11 mixed streaming and regular replies retain their own provider',
      () async {
    final s = AppState()
      ..aiProviderMode = 'groq'
      ..groqApiKey = 'mock'
      ..openRouterApiKey = 'mock';
    final pending = Completer<void>();
    pendingGroq = pending;
    addTearDown(() {
      pendingGroq = null;
    });
    final stream = http.runWithClient(
        () =>
            s.streamAi(mode: GeminiTutorMode.explain, userText: 'test').join(),
        () => mockClient);
    await Future<void>.delayed(Duration.zero);
    s.aiProviderMode = 'openrouter';
    await fakeChat(s);
    pending.complete();
    expect(await stream, 'ok');
    expect(s.aiDailyGroqCount, 1);
    expect(s.aiDailyOpenRouterCount, 1);
  });

  test('Edge R09 old banner callbacks must not alter a replacement ad', () {
    final src = File('lib/services/ad_service.dart').readAsStringSync();
    final callbacks = src.substring(src.indexOf('listener: BannerAdListener('),
        src.indexOf('_bannerAd = ad;'));
    expect(callbacks, contains('identical(_bannerAd, loadedAd)'));
    expect(callbacks, contains('identical(_bannerAd, failedAd)'));
  });
}
