import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:deutschmeister/screens/personal_teacher_screen.dart';
import 'package:deutschmeister/services/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:deutschmeister/widgets/teacher_coach.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';
import 'package:deutschmeister/models/academic_models.dart';
import 'package:deutschmeister/models/curriculum_models.dart';
import 'package:deutschmeister/services/teacher_memory.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState sample() => AppState()
  ..questionBank = [
    QuestionBankItem.fromJson({
      'id': 'q',
      'level': 'A1',
      'question': 'PRIVATE_TEXT',
      'category': 'artikel',
      'options': ['der', 'die'],
      'answer': 'der',
      'explanation': 'der Tisch'
    })
  ];
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers'
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => 1);
    }
  });

  test('1. Teacher remembers outcomes across restart, restore and reset',
      () async {
    final s = sample();
    await s.recordMistake('q');
    await s.clearMistake('q');
    expect(s.memory.stats('A1')['artikel'], (1, 2));
    final loaded = AppState();
    await loaded.init();
    expect(loaded.memory.stats('A1')['artikel'], (1, 2));
    final backup = s.exportBackupJson();
    expect(backup, isNot(contains('PRIVATE_TEXT')));
    await loaded.resetProgress();
    expect(loaded.memory.stats('A1'), isEmpty);
    expect(await loaded.importBackupJson(backup), true);
    expect(loaded.memory.stats('A1')['artikel'], (1, 2));
    final legacy = jsonDecode(backup)
      ..remove('teacherMemory')
      ..remove('teacherSession');
    expect(await loaded.importBackupJson(jsonEncode(legacy)), true);
    expect(loaded.memory.stats('A1'), isEmpty);
  });
  test('1. Invalid stats rejected without mutation', () async {
    final s = sample()..xp = 3;
    final data = jsonDecode(s.exportBackupJson())
      ..['xp'] = 45
      ..['teacherMemory'] = {
        '2027-01-01': {
          'A1:artikel': [5, 1]
        }
      };
    expect(await s.importBackupJson(jsonEncode(data)), false);
    expect(s.xp, 3);
  });

  test(
      '2. Adaptive priority keeps due items ahead of difficulty and isolates levels',
      () {
    final m = TeacherMemory();
    final rows = [
      for (int i = 0; i < 7; i++)
        {'id': 'q$i', 'opts': List.filled(2 + i, 0), 'topic': 'grammar'}
    ];
    expect(m.order('A1', rows, {}).first, 'q0');
    for (int i = 0; i < 6; i++) {
      m.answer('A1', 'artikel', true);
    }
    expect(m.order('A1', rows, {}).first, 'q6');
    expect(m.order('A1', rows, {'q0'}).first, 'q0');
    expect(m.order('A2', rows, {}).first, 'q0');
  });
  test('2. Quiz IDs survive restart with exact answer positions', () async {
    final s = AppState();
    await s.saveTeacherProgress('A1', 0, 2, {0: 'der'}, ids: ['q', 'q2']);
    final loaded = AppState();
    await loaded.init();
    expect(loaded.teacherSavedProgress['ids'], ['q', 'q2']);
    expect(loaded.teacherSavedProgress['quiz']['0'], 'der');
  });

  test(
      '3. Plan respects the remaining time, recent accuracy and completed goals',
      () {
    final m = TeacherMemory();
    expect(m.plan('A1', 10, 4).reduce((a, b) => a + b), 6);
    expect(m.plan('A1', 10, 11), [0, 0, 0, 0]);
    for (int i = 0; i < 3; i++) {
      m.answer('A1', 'grammar', false);
    }
    expect(m.plan('A1', 10, 0)[2], greaterThan(m.plan('A2', 10, 0)[2]));
  });
  testWidgets('3. Daily plan opens the selected step on a narrow screen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int step = -1;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      TeacherCoach(state: sample(), level: 'A1', onStep: (i) => step = i)
    ]))));
    await tester.tap(find.byType(ActionChip).first);
    expect(step, 0);
  });

  test('4. Grammar review respects level and review dates', () async {
    final s = sample();
    await s.recordMistake('q');
    expect(s.grammarReview('B1'), isNull);
    expect(s.grammarReview('A1')?.id, 'q');
    await s.clearMistake('q');
    expect(s.grammarReview('A1'), isNull);
  });
  testWidgets('4. Reveal explanation only after the answer', (tester) async {
    final s = sample()..mistakeIds.add('q');
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: TeacherCoach(state: s, level: 'A1', onStep: (_) {}))));
    await tester.tap(find.byIcon(Icons.school_outlined));
    await tester.pumpAndSettle();
    expect(find.text('der Tisch'), findsNothing);
    await tester.tap(find.text('der'));
    await tester.pumpAndSettle();
    expect(find.text('der Tisch'), findsOneWidget);
    expect(s.reviewStep['q'], 1);
  });

  test(
      '5. Vocabulary prioritizes due words, excludes locked units, avoids duplicates',
      () {
    final s = AppState()
      ..levels = [
        CefrLevel.fromJson(jsonDecode(
            File('assets/data/curriculum_a1.json').readAsStringSync()))
      ];
    final units = s.levels.first.units;
    for (final id in [
      units[0].vocabulary.last.id,
      units[1].vocabulary.first.id
    ]) {
      s.srsStates[id] = SrsCardState(
          vocabId: id,
          repetitions: 0,
          intervalDays: 0,
          easeFactor: 2,
          nextReview: DateTime(2001));
    }
    final words = s.teacherWords(units.first);
    expect(words.first.id, units.first.vocabulary.last.id);
    expect(words.map((v) => v.id).toSet().length, 5);
    expect(words.every((v) => v.unitId == units.first.id), true);
  });

  test('6. Call totals use the scenario level and exclude transcripts',
      () async {
    final s = sample();
    await s.rememberConversation('B1', 0);
    expect(s.memory.calls('B1'), 0);
    await s.rememberConversation('B1', 4);
    expect(s.memory.calls('A1'), 0);
    expect(s.memory.stats('B1'), isEmpty);
    expect(jsonEncode(s.memory.toJson()), isNot(contains('PRIVATE_TEXT')));
    expect(
        TeacherMemory.decode(jsonDecode(jsonEncode(s.memory.toJson())))
            .calls('B1'),
        1);
    await s.recordMistake('q');
    expect(s.callFocus('A1'), contains('der'));
    expect(s.callFocus('B1'), isEmpty);
  });

  test(
      '7. Skill breakdown weights attempts and ignores stale and unrelated data',
      () {
    final m = TeacherMemory();
    m.answer('A1', 'artikel', false);
    m.answer('A1', 'verben', true);
    m.answer('A1', 'lesen', true);
    m.answer('A1', 'lesen', true, now: DateTime(2001));
    m.answer('A2', 'verben', true);
    expect(m.skills('A1'), {'grammar': (1, 2), 'reading': (1, 1)});
    expect(m.skills('A1').keys.first, 'grammar');
  });

  test('8. History keeps only 60 activity days, newest first and no text', () {
    final m = TeacherMemory();
    for (int i = 0; i < 75; i++) {
      m.answer('A2', 'grammar', true, now: DateTime(2026, 1, 1 + i));
    }
    expect(m.history('A2'), hasLength(60));
    expect(m.history('A2').last.day, '2026-01-16');
    expect(m.history('A1'), isEmpty);
    expect(m.history('A2').first.day, '2026-03-16');
  });
  testWidgets('Teacher loads real curriculum, plan and history at mobile width',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final s = sample()
      ..levels = [
        CefrLevel.fromJson(jsonDecode(
            File('assets/data/curriculum_a1.json').readAsStringSync()))
      ];
    s.memory.answer('A1', 'artikel', true);
    await tester.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: PersonalTeacherScreen(appState: s))));
    await tester.pump();
    expect(find.byType(TeacherCoach), findsOneWidget);
    expect(find.text(trUiFmt('سجل التعلّم · {0}', ['A1'])), findsOneWidget);
  });

  for (final lang in ['ar', 'en', 'fr', 'tr']) {
    testWidgets('Teacher $lang mobile quiz stores only one answer per question',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() => AppStrings.loadUiTranslations(lang));
      final path = lang == 'ar' ? '' : '$lang/';
      final s = AppState()
        ..nativeLanguage = lang
        ..levels = [
          CefrLevel.fromJson(jsonDecode(
              File('assets/data/${path}curriculum_a1.json').readAsStringSync()))
        ];
      await tester.pumpWidget(MaterialApp(
          home: Directionality(
              textDirection:
                  lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
              child: PersonalTeacherScreen(appState: s))));
      await tester.pumpAndSettle();
      await tester.tap(find
          .descendant(
              of: find.byType(TeacherCoach), matching: find.byType(ActionChip))
          .at(2));
      await tester.pumpAndSettle();
      final choice = find.byType(ChoiceChip).first;
      await tester.ensureVisible(choice);
      final handler = tester.widget<ChoiceChip>(choice).onSelected!;
      handler(true);
      handler(true);
      await tester.pumpAndSettle();
      expect(s.memory.stats('A1').values.fold<int>(0, (a, b) => a + b.$2), 1);
      expect(s.teacherSavedProgress['ids'], hasLength(5));
      expect((s.teacherSavedProgress['quiz'] as Map).length, 1);
      await tester.runAsync(() => AppStrings.loadUiTranslations('ar'));
    });
  }

  test('AI coach scopes context by level and respects progress opt-out',
      () async {
    final requests = <String>[];
    final client = MockClient((request) async {
      requests.add(utf8.decode(request.bodyBytes));
      return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
    });
    final s = sample()
      ..groqApiKey = 'test'
      ..aiProviderMode = 'groq';
    await s.recordMistake('q');
    await http.runWithClient(() async {
      for (final l in ['A1', 'B1', 'off']) {
        await s.askAi(
            mode: GeminiTutorMode.explain,
            userText: 'daily plan',
            levelOverride: l == 'off' ? 'A1' : l,
            includeProgress: l != 'off');
      }
    }, () => client);
    expect(requests.first, contains('artikel 0/1'));
    expect(requests[1], isNot(contains('artikel 0/1')));
    expect(requests.last, isNot(contains('artikel 0/1')));
    expect(requests.join(), isNot(contains('PRIVATE_TEXT')));
  });

  testWidgets(
      'Teacher changes language without attaching old choices to new quiz',
      (tester) async {
    final state = sample()
      ..nativeLanguage = 'fr'
      ..levels = [
        CefrLevel.fromJson(jsonDecode(
            File('assets/data/fr/curriculum_a1.json').readAsStringSync()))
      ];
    state.teacherSavedProgress = {
      'level': 'A1',
      'language': 'ar',
      'unitIdx': 0,
      'step': 2,
      'quiz': {'0': 'der'},
      'ids': ['q']
    };
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester
        .pumpWidget(MaterialApp(home: PersonalTeacherScreen(appState: state)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .where((c) => c.selected),
        isEmpty);
    expect(find.byType(ChoiceChip), findsWidgets);
  });
  testWidgets(
      'Teacher keeps at least three lesson questions even with many overdue mistakes',
      (tester) async {
    final state = AppState()
      ..levels = [
        CefrLevel.fromJson(jsonDecode(
            File('assets/data/curriculum_a1.json').readAsStringSync()))
      ]
      ..questionBank =
          (jsonDecode(File('assets/data/question_bank.json').readAsStringSync())
                  as List)
              .take(12)
              .map((q) => QuestionBankItem.fromJson(q))
              .toList();
    state.mistakeIds.addAll(state.questionBank.map((e) => e.id));
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester
        .pumpWidget(MaterialApp(home: PersonalTeacherScreen(appState: state)));
    await tester.pumpAndSettle();
    await tester.tap(find
        .descendant(
            of: find.byType(TeacherCoach), matching: find.byType(ActionChip))
        .at(2));
    await tester.pumpAndSettle();
    final ids = state.teacherSavedProgress['ids'] as List;
    expect(ids.where((id) => !state.mistakeIds.contains(id)).length,
        greaterThanOrEqualTo(3));
  });

  test('Restoring progress clears mismatched in-progress teacher answers',
      () async {
    final state = sample();
    await state.saveTeacherProgress('A1', 0, 2, {0: 'die'}, ids: ['q']);
    expect(await state.importBackupJson(AppState().exportBackupJson()), true);
    expect(state.teacherSavedProgress, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('dm_teacher_progress'), false);
  });

  test('Teacher backup resumes a matching lesson and question sequence',
      () async {
    final state = sample();
    await state.saveTeacherProgress('A1', 0, 2, {0: 'die'},
        ids: ['q', 'q2', 'q3', 'q4', 'q5']);
    final copy = AppState();
    expect(await copy.importBackupJson(state.exportBackupJson()), true);
    expect(copy.teacherSavedProgress['quiz'], {'0': 'die'});
    expect(copy.teacherSavedProgress['ids'], state.teacherSavedProgress['ids']);
  });
}
