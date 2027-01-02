import "package:flutter/services.dart";
import "package:shared_preferences/shared_preferences.dart";
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deutschmeister/models/exam_paper.dart';
import 'package:deutschmeister/models/exam_rules.dart';
import 'package:deutschmeister/screens/exam_paper_screen.dart';
import 'package:deutschmeister/widgets/exam_calculator.dart';
import 'package:deutschmeister/state/app_state.dart';

void main() {
  final bank = jsonDecode(File('assets/exams/papers4.json').readAsStringSync())
      as Map<String, dynamic>;
  final papers = [
    for (final r in ExamRules.all)
      for (final i in [1, 2]) ExamPaper(r, i, bank)
  ];
  test('Independent stimuli and items across all sixteen papers', () {
    expect(bank.length, 16);
    final unique = <String>{};
    final texts = <String>{};
    for (final p in papers) {
      for (final k in p.objective) {
        for (final g in p.groups(k)) {
          if (g['text'] != '') expect(texts.add(g['text']), true);
        }
        for (final q in p.items(k)) {
          expect(unique.add(q['q']), true, reason: q['q']);
        }
      }
    }
    expect(unique.length, 740);
  });
  for (final p in papers) {
    test('Structure, matching, scoring and missing responses ${p.id}', () {
      final r = p.rules;
      final a2 = r.level == 'A2' && r.model == 'A';
      final counts = {
        'Lesen': r.modules
            ? 30
            : r.gaps || a2
                ? 20
                : 15,
        'Hören': r.modules
            ? 30
            : r.gaps || a2
                ? 20
                : 15,
        if (r.gaps) 'Sprachbausteine': 20
      };
      expect(
          p.tasks('Schreiben'),
          hasLength(r.gaps
              ? 1
              : r.modules && r.level == 'B1'
                  ? 3
                  : 2));
      expect(
          p.tasks('Sprechen'), hasLength(r.modules && r.level == 'B2' ? 2 : 3));
      expect(
          p.blocks
              .expand((b) => b.split(' + '))
              .where((s) => s != 'Vorbereitung'),
          unorderedEquals(r.maxima.keys));
      for (final k in p.objective) {
        final answers = <String, String>{};
        final matches = <String>{};
        for (final q in p.items(k)) {
          expect(q['opts'].toSet().length, q['opts'].length);
          expect(q['opts'], contains(q['ans']));
          answers[q['q']] = q['ans'];
          if (q['type'] == 'match') matches.add(q['ans']);
        }
        if (k == 'Lesen') expect(matches.length, greaterThan(1));
        expect(answers.length, counts[k]);
        expect(p.mark(k, answers), r.maxima[k]);
        answers[answers.keys.first] = 'impossible';
        expect(p.mark(k, answers), null);
        answers.remove(answers.keys.first);
        expect(p.mark(k, answers), null);
      }
    });
  }
  testWidgets(
      'Picker loads bundled content; phone layout and calculator start ungraded',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(350, 710));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: PaperPicker(AppState(), 'A1')));
    await tester.pumpAndSettle();
    expect(find.text('Modell A · A1'), findsOneWidget);
    await tester.tap(find.text('B2'));
    await tester.pumpAndSettle();
    expect(find.text('Modell A · B2'), findsOneWidget);
    await tester.tap(find.text('1 · Digitale Pausen'));
    await tester.pumpAndSettle();
    expect(find.text('Lesen · 65 min'), findsOneWidget);
    expect(find.text('مراجعة القراءة'), findsNothing);
    expect(find.text('عرض النصوص'), findsOneWidget);
    await tester.tap(find.text('عرض النصوص'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('readingSources')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const MaterialApp(
        key: ValueKey('calc'),
        home: Scaffold(body: SingleChildScrollView(child: ExamCalculator()))));
    expect(find.text('التقييم غير مكتمل'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'Complete simulation requires listening, both drafts, oral tasks and two manual grades',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    const channel = MethodChannel('flutter_tts');
    final messenger = t.binding.defaultBinaryMessenger;
    int response = 0;
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'getVoices'
            ? []
            : call.method == 'speak'
                ? response
                : 1);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.binding.setSurfaceSize(const Size(600, 12000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final state = AppState();
    final p = papers.first;
    await t.pumpWidget(MaterialApp(home: PaperScreen(p, state)));
    Future<void> next() async {
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull);
      await t.tap(find.text('القسم التالي'));
      await t.pumpAndSettle();
    }

    for (final skill in ['Hören', 'Lesen']) {
      for (final q in p.items(skill)) {
        t
            .widget<ListTile>(find.byKey(ValueKey('${q["q"]}|${q["ans"]}')))
            .onTap!();
      }
      await t.pumpAndSettle();
      if (skill == 'Hören') {
        await t.tap(find.byIcon(Icons.headphones).first);
        await t.pumpAndSettle();
        expect(find.byIcon(Icons.replay), findsNothing);
        expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull);
        response = 1;
        for (final _ in p.groups(skill)) {
          await t.tap(find.byIcon(Icons.headphones).first);
          await t.pumpAndSettle();
        }
        expect(find.byIcon(Icons.replay), findsNWidgets(3));
      }
      await next();
    }
    await t.enterText(find.byType(TextFormField).first, 'Lia Sommer, Bonn');
    await t.pump();
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await t.enterText(find.byType(TextFormField).last,
        'Liebe Eva, komm am Montag um zehn zum Bahnhof! Wir gehen ins Kino.');
    await next();
    expect(find.byType(CheckboxListTile), findsNWidgets(3));
    for (final box
        in t.widgetList<CheckboxListTile>(find.byType(CheckboxListTile))) {
      box.onChanged!(true);
    }
    await t.pump();
    await next();
    expect(state.isTeacherLevelUnlocked('A2'), isFalse);
    t.widget<Slider>(find.byType(Slider).first).onChanged!(24);
    await t.pump();
    expect(find.text('التقييم غير مكتمل'), findsOneWidget);
    t.widget<Slider>(find.byType(Slider).last).onChanged!(20);
    await t.pump();
    await t.tap(find.text('تسجيل النتيجة'));
    await t.pumpAndSettle();
    expect(find.text('اجتزت المحاكاة'), findsOneWidget);
    expect(state.isTeacherLevelUnlocked('A2'), true);
    await t.tap(find.text('مراجعة القراءة'));
    await t.pumpAndSettle();
    expect(find.text('Lesen · 15 / 15'), findsOneWidget);
    await t.tap(find.text(p.items('Lesen').first['q']));
    await t.pumpAndSettle();
    expect(find.text(p.items('Lesen').first['evidence']), findsOneWidget);
    expect(state.exportBackupJson(), isNot(contains('Liebe Eva')));
  });
}
