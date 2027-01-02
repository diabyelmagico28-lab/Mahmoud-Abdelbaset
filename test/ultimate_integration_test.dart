import 'package:deutschmeister/services/edge_tts_service.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/models/exam_paper.dart';
import 'package:deutschmeister/models/exam_rules.dart';
import 'package:deutschmeister/screens/exam_paper_screen.dart';
import 'package:deutschmeister/screens/exam_progress.dart';
import 'package:deutschmeister/screens/plus_course.dart';
import 'package:deutschmeister/services/exam_session.dart';
import 'package:deutschmeister/state/app_state.dart';

void main() {
  final bank = jsonDecode(File('assets/exams/papers4.json').readAsStringSync());
  final p = ExamPaper(ExamRules.get('A', 'A1'), 1, bank);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  test('Unconfigured experimental speech cannot send text or persist enabled',
      () async {
    expect(EdgeTtsService.available, isFalse);
    final state = AppState();
    await state.setUseEdgeTts(true);
    expect(state.useEdgeTts, isFalse);
    expect(await EdgeTtsService.synthesizeToMp3(text: 'Test', voice: 'test'),
        isNull);
  });
  test('Secure draft serializes latest revision and reset removes both stores',
      () async {
    final s = ExamSession(p, true, 1000);
    final t = p.tasks('Schreiben').first;
    s.answers[t] = 'secret1';
    final a = ExamJournal.save(s.encode());
    s.answers[t] = 'secret2';
    await Future.wait([a, ExamJournal.save(s.encode())]);
    expect(ExamSession.restore(p, (await ExamJournal.read())!).answers[t],
        'secret2');
    await ExamJournal.append(s.report({}));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('${ExamJournal.plan}_A1_A', 14);
    for (final k in prefs.getKeys()) {
      expect(prefs.get(k).toString(), isNot(contains('secret')));
    }
    await AppState().resetProgress();
    expect(await ExamJournal.read(), isNull);
    expect(prefs.getKeys().where((s) => s.startsWith('dm_exam_')), isEmpty);
  });
  test(
      'Tampered revisions, choice, budget, invalid clock and forged review fail closed',
      () {
    final s = ExamSession(p, true, 1000);
    final raw = jsonDecode(s.encode());
    for (final m in [
      {'rev': 'stale'},
      {'deadline': 0},
      {'step': -1},
      {
        'answers': {'unknown': 'value'}
      },
      {
        'plays': {p.groups('Hören').first['title']: 99}
      },
      {'step': p.blocks.length, 'deadline': 1000}
    ]) {
      expect(() => ExamSession.restore(p, jsonEncode({...raw, ...m})),
          throwsA(anything),
          reason: m.toString());
    }
  });
  testWidgets(
      'Expired attempt never unlocks or retains draft and is logged once',
      (t) async {
    final s = ExamSession(p, true, 1000);
    final state = AppState();
    await ExamJournal.save(s.encode());
    await t.pumpWidget(MaterialApp(home: PaperScreen(p, state, session: s)));
    await t.pumpAndSettle();
    expect(find.text('انتهى الوقت. المحاولة غير مكتملة.'), findsOneWidget);
    expect(state.isTeacherLevelUnlocked('A2'), isFalse);
    expect(await ExamJournal.read(), isNull);
    expect(
        ExamJournal.history(await SharedPreferences.getInstance())
            .single['verdict'],
        'incomplete');
  });
  testWidgets(
      'Mock TTS automatic play, no hints, pause/resume, cap and disposal',
      (t) async {
    const channel = MethodChannel('flutter_tts');
    int calls = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (c) async {
      if (c.method == 'getVoices') return [];
      if (c.method == 'speak') calls++;
      return 1;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final s = ExamSession(p, true, DateTime.now().millisecondsSinceEpoch);
    final g = p.groups('Hören').first;
    await t
        .pumpWidget(MaterialApp(home: PaperScreen(p, AppState(), session: s)));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Transkript'), findsNothing);
    expect(find.text('Langsam'), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 40));
    expect(calls, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(calls, 2);
    expect(s.canPlay(g), isFalse);
    expect(
        ExamSession.restore(p, (await ExamJournal.read())!).plays[g['title']],
        2);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
    expect(calls, 2);
  });
  testWidgets('Teacher plan stays scoped by model and opens a targeted drill',
      (t) async {
    final s = ExamSession(p, false, 1000);
    await ExamJournal.append(s.report({'Lesen': 20, 'Hören': 5}));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: ExamProgressButton(AppState(), 'A1'))));
    await t.tap(find.byIcon(Icons.insights));
    await t.pumpAndSettle();
    await t.tap(find.text('14 Tage'));
    await t.pumpAndSettle();
    expect(
        (await SharedPreferences.getInstance())
            .getInt('${ExamJournal.plan}_A1_A'),
        14);
    await t.tap(find.text('Trainingsplan · Hören'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tag 1 · Hören'));
    await t.pumpAndSettle();
    expect(find.text('Transkript'), findsWidgets);
    expect(find.text('القسم التالي'), findsNothing);
  });
  testWidgets('Small RTL viewport reaches C2 story and a checked verb answer',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: PlusCourse())));
    await t.pumpAndSettle();
    await t.tap(find.text('C2'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kurzgeschichten · 8'));
    await t.pumpAndSettle();
    await t.tap(find.text('Die Fußnote'));
    await t.pumpAndSettle();
    expect(find.text('Welcher Befund ist gemeint?'), findsOneWidget);
    final correct = find.text('Die im Umfang erkennbare Wertung');
    await t.ensureVisible(correct);
    await t.pumpAndSettle();
    await t.tap(correct);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Perspektivierung'), 150);
    final second = find.text('Der Revolte hingegen widmet er nur eine Zeile.');
    await t.scrollUntilVisible(second, 150);
    await t.pumpAndSettle();
    await t.tap(second);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byType(TextField), 150,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Beispielantwort'), findsNothing);
    await t.enterText(find.byType(TextField), 'Meine Antwort');
    await t.pump();
    expect(find.text('Beispielantwort'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Kurzgeschichten · 8'));
    await t.pumpAndSettle();
    await t.tap(find.text('Verbformen · 100'));
    await t.pumpAndSettle();
    final entry = find.textContaining('1 – 10 · relativieren');
    await t.ensureVisible(entry);
    await t.pumpAndSettle();
    await t.tap(entry);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'relativiere');
    await t.tap(find.text('Prüfen').first);
    await t.pump();
    expect(find.text('✓ relativiere'), findsOneWidget);
  });
}
