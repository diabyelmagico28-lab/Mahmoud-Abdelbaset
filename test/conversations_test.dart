import 'package:deutschmeister/widgets/call_review.dart';
import 'package:deutschmeister/services/call_practice.dart';
import 'package:deutschmeister/screens/phone_call_sim_screen.dart';
import 'package:deutschmeister/services/app_strings.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final lang in AppStrings.supportedCodes) {
    testWidgets('Filter calls by CEFR at mobile width in $lang', (t) async {
      t.view.physicalSize = const Size(340, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(() => AppStrings.loadUiTranslations(lang));
      final state = AppState()
        ..devUnlockAll = true
        ..activeLevel = 'B2';
      await t
          .pumpWidget(MaterialApp(home: PhoneCallSimScreen(appState: state)));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('calls-A1')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('calls-A1')));
      await t.pump();
      expect(find.text('Apotheke am Markt'), findsOneWidget);
      expect(find.text('Praxis Dr. Weber'), findsNothing);
      await t.tap(find.byKey(const ValueKey('calls-B2')));
      await t.pump();
      expect(find.text('Apotheke am Markt'), findsNothing);
      expect(find.text('Personalabteilung GmbH'), findsOneWidget);
      expect(state.activeLevel, 'B2');
      await t.pumpWidget(const SizedBox());
    });
  }
  test('CEFR speed and conversational prompts', () {
    var last = 0.0;
    final prompts = <String>{};
    for (final level in CallPractice.levels) {
      final rate = CallPractice.rate(level);
      expect(rate, greaterThan(last));
      last = rate;
      expect(CallPractice.rate(level, slow: true), lessThan(rate));
      prompts.add(CallPractice.instruction(level, 1));
      expect(CallPractice.instruction(level, 5), contains('zusammen'));
    }
    expect(prompts.length, 6);
    expect(CallPractice.rate('unknown'), 1.0);
  });
  testWidgets('Save at call level even if learner is studying another level',
      (t) async {
    final s = AppState()..activeLevel = 'A1';
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () => callReview(
                        ctx, s, 33, 1, ['Guten Abend'], [],
                        level: 'B2'),
                    child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.bookmark_add_outlined));
    await t.pumpAndSettle();
    expect(s.customSrsVocab.single.level, 'B2');
  });
  test('Extract distinct sound examples without punctuation', () {
    expect(CallPractice.focusWords([]), isEmpty);
    expect(CallPractice.focusWords(['Für mich, bitte!', 'KÖLN! für mich.']),
        ['Für', 'KÖLN', 'mich']);
    expect(CallPractice.focusWords(['Bücher, Bücher!']), ['Bücher']);
  });
  testWidgets('Practice uses hints, not learner text, and saves only once',
      (t) async {
    final s = AppState();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () => callReview(
                        ctx, s, 15, 1, [], ['Privatgespräch'],
                        level: 'A2', practice: ['Ich möchte nach Köln.']),
                    child: const Text('open'))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('möchte'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Privatgespräch'), findsNothing);
    expect(find.byIcon(Icons.slow_motion_video), findsOneWidget);
    await t.tap(find.byIcon(Icons.playlist_add));
    await t.pumpAndSettle();
    expect(s.customSrsVocab.single.word, 'Ich möchte nach Köln.');
    expect(s.customSrsVocab.single.level, 'A2');
    expect(find.byIcon(Icons.playlist_add), findsNothing);
  });
  testWidgets(
      'Double tap opens a single consent dialog, cancellation keeps filter',
      (t) async {
    await t.runAsync(() => AppStrings.loadUiTranslations('ar'));
    final s = AppState()..devUnlockAll = true;
    await t.pumpWidget(MaterialApp(home: PhoneCallSimScreen(appState: s)));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const ValueKey('calls-A1')));
    await t.pump();
    final pharmacy = find.text('Apotheke am Markt');
    await t.ensureVisible(pharmacy);
    await t.pump();
    final start = t
        .widget<InkWell>(
            find.ancestor(of: pharmacy, matching: find.byType(InkWell)).first)
        .onTap!;
    start();
    start();
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog, skipOffstage: false), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    expect(pharmacy, findsOneWidget);
    expect(s.memory.calls('A1'), 0);
    await t.pumpWidget(const SizedBox());
  });
}
