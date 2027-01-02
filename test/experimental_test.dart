import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:deutschmeister/services/study_tools.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:deutschmeister/widgets/call_review.dart';
import 'package:deutschmeister/screens/placement_test_screen.dart';
import 'package:deutschmeister/models/academic_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });
  test('Migration verifies the stored value and removes the preference',
      () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('demo', 'legacy');
    expect(await KeyVault.read(prefs, 'demo'), 'legacy');
    expect(prefs.containsKey('demo'), isFalse);
    expect(await KeyVault.read(prefs, 'demo'), 'legacy');
    await KeyVault.write(prefs, 'demo', '');
    expect(await KeyVault.read(prefs, 'demo'), '');
  });
  test('A new secure value wins over stale prefs', () async {
    final prefs = await SharedPreferences.getInstance();
    await KeyVault.write(prefs, 'demo', 'new');
    await prefs.setString('demo', 'old');
    expect(await KeyVault.read(prefs, 'demo'), 'new');
    expect(prefs.containsKey('demo'), isFalse);
  });
  test('Adaptive test moves up or down after blocks of four', () {
    final path = AdaptivePlacement();
    for (var i = 0; i < 8; i++) {
      path.answer('artikel', true);
    }
    expect(path.level, 'B2');
    for (var i = 0; i < 16; i++) {
      path.answer('plural', false);
    }
    expect(path.level, 'A1');
    expect(path.correct['artikel'], 8);
    expect(path.total['plural'], 16);
  });
  test('Every study budget sums exactly to the chosen goal', () {
    for (var i = 1; i <= 120; i++) {
      for (final count in [0, 1, 7]) {
        final p = studyPlan(i, count, count);
        expect(p.lesson + p.cards + p.practice + p.mistakes, i);
        expect(p.lesson, greaterThan(0));
        if (count == 0) expect(p.cards + p.mistakes, 0);
      }
    }
  });
  test('Early review cannot advance the schedule', () async {
    final state = AppState();
    await state.recordMistake('a');
    await state.clearMistake('a');
    await state.clearMistake('a');
    expect(state.reviewStep['a'], 1);
    final restored = AppState()..mistakeIds.add('a');
    restored.restoreSchedule(jsonDecode(jsonEncode(state.schedule)));
    expect(restored.dueMistakes, 0);
    await restored.recordMistake('a');
    expect(restored.dueMistakes, 1);
    expect(restored.reviewStep, isEmpty);
  });
  test('One weakness is fed back to the teacher until scheduled', () async {
    final state = AppState();
    state.questionBank = [
      QuestionBankItem.fromJson({
        'id': 'a',
        'level': 'A2',
        'question': 'Plural?',
        'explanation': 'Plural',
        'category': 'plural',
        'answer': 'Bücher',
        'options': ['Bücher', 'Buchs']
      })
    ];
    await state.recordMistake('a');
    expect(state.teachingFocus, contains('Bücher'));
    await state.clearMistake('a');
    expect(state.teachingFocus, isEmpty);
  });
  test('Short replies use a smaller budget than explanations', () {
    expect(GeminiService.replyBudget('Hallo', false), 140);
    expect(GeminiService.replyBudget('اشرح القاعدة', false), 260);
    expect(GeminiService.replyBudget('', true), 200);
    expect(GeminiService.compact('Ä🎓x', 2), 'Ä🎓');
  });
  test('All languages share units and exercises with populated vocabulary', () {
    for (final level in ['a1', 'a2', 'b1', 'b2']) {
      List<String>? reference;
      for (final locale in ['', 'en/', 'fr/', 'tr/']) {
        final data = jsonDecode(
            File('assets/data/${locale}curriculum_$level.json')
                .readAsStringSync());
        final keys = <String>[];
        for (final unit in data['units']) {
          keys.add(unit['id']);
          for (final v in unit['vocabulary']) {
            expect(v['arabic'].toString().trim(), isNotEmpty);
            keys.add(v['id']);
          }
          for (final ex in unit['exercises']) {
            keys.add(ex['id']);
          }
          for (final rule in unit['grammar']) {
            for (final ex in rule['exercises']) {
              keys.add(ex['id']);
            }
          }
        }
        reference ??= keys;
        expect(keys, reference);
      }
    }
  });
  testWidgets('Report can open offline with no verbatim transcript',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => callReview(
                        context, AppState(), 75, 2, ['Guten Tag!'], []),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Guten Tag!'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Guten Tag!'), findsNothing);
  });
  testWidgets('Adaptive placement begins with an A2 question', (tester) async {
    final state = AppState();
    state.questionBank = [
      QuestionBankItem.fromJson({
        'id': 'a',
        'level': 'A2',
        'category': 'noun',
        'explanation': 'Tag',
        'question': 'Guten ___!',
        'answer': 'Tag',
        'options': ['Tag', 'Tage']
      })
    ];
    await tester
        .pumpWidget(MaterialApp(home: PlacementTestScreen(appState: state)));
    expect(find.text('Guten ___!'), findsOneWidget);
  });
}
