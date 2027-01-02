import "package:flutter/material.dart";
import "package:deutschmeister/widgets/reading_material.dart";
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:deutschmeister/models/exam_rules.dart';
import 'package:deutschmeister/models/exam_paper.dart';

void main() {
  final bank = jsonDecode(File('assets/exams/papers4.json').readAsStringSync());
  for (final rule in ExamRules.all) {
    test('Reading passages and grounded questions ${rule.name}', () {
      for (final n in [1, 2]) {
        final p = ExamPaper(rule, n, bank);
        final types = <String>{}, skills = <String>{};
        final titles = p.groups('Lesen').map((g) => g['title']).toSet();
        for (final g in p.groups('Lesen')) {
          expect(g['genre'], isNotNull, reason: g['title']);
          types.add(g['genre']);
          for (final q in g['items']) {
            skills.add(q['skill']);
            expect(q['evidence'], isNotEmpty);
            expect(g['text'], contains(q['evidence']));
            if (q['type'] == 'match') {
              expect(q['opts'], unorderedEquals(titles));
              expect(q['ans'], g['title']);
              expect(q['q'], isNot(contains(g['title'])));
            }
          }
        }
        expect(types.length, greaterThanOrEqualTo(3));
        expect(skills, containsAll(['Global', 'Detail', 'Zuordnung']));
        if (rule.advanced) expect(skills, contains('Haltung'));
      }
    });
  }
  testWidgets(
      'Review distinguishes weighted points from answer counts and filters mistakes',
      (tester) async {
    final paper = ExamPaper(ExamRules.get('B', 'B2'), 1, bank);
    final items = paper.items('Lesen').toList();
    final a = <String, String>{
      for (final item in items) item['q']: item['ans']
    };
    final miss = items.firstWhere((q) => q['weight'] == 2.5);
    a[miss['q']] = miss['opts'].firstWhere((v) => v != miss['ans']);
    await tester.pumpWidget(MaterialApp(home: ReadingReview(paper, a)));
    expect(find.text('Lesen · 19 / 20'), findsOneWidget);
    expect(find.text('الدرجة الموزونة: 72.5 / 75'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(find.byType(ExpansionTile), findsOneWidget);
    await tester.tap(find.text(miss['q']));
    await tester.pumpAndSettle();
    expect(find.text(miss['evidence']), findsOneWidget);
    expect(find.text('الإجابة الصحيحة: ${miss["ans"]}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Schedules wrap on small displays in RTL host', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final data in bank.values) {
      for (final g in data['Lesen']) {
        if (g['layout'] != 'schedule') continue;
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Directionality(
                    textDirection: TextDirection.rtl,
                    child: SingleChildScrollView(child: ReadingMaterial(g))))));
        expect(find.byType(Wrap), findsNWidgets(3));
        expect(tester.takeException(), isNull);
      }
    }
  });
}
