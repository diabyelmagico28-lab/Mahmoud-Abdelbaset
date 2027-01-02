import 'package:deutschmeister/screens/video_shadowing_screen.dart'
    show attributionUri;
import 'package:deutschmeister/services/plus_progress.dart';
import 'dart:convert';
import 'dart:io';
import 'package:deutschmeister/models/exam_paper.dart';
import 'package:deutschmeister/models/exam_rules.dart';
import 'package:deutschmeister/screens/exam_paper_screen.dart';
import 'package:deutschmeister/screens/plus_course.dart';
import 'package:deutschmeister/services/exam_session.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
      'Attribution links allow only actual catalog sources and reject unsafe addresses',
      () {
    for (final language in ['', 'en/', 'tr/', 'fr/']) {
      final data = jsonDecode(
          File('assets/data/${language}shadowing_library.json')
              .readAsStringSync());
      for (final item in data) {
        for (final row in [item, ...item['cues']]) {
          for (final field in ['speakerUrl', 'sourceUrl', 'licenseUrl']) {
            if (row[field] != null)
              expect(attributionUri(row[field]), isNotNull, reason: row[field]);
          }
        }
      }
    }
    for (final bad in [
      'file:///etc/passwd',
      'http://tatoeba.org',
      'https://tatoeba.org.fake.invalid/',
      'https://u@archive.org',
      'https://archive.org:4040',
      'javascript:alert(1)'
    ]) {
      expect(attributionUri(bad), isNull);
    }
  });

  final bank = jsonDecode(File('assets/exams/papers4.json').readAsStringSync());
  final paper = ExamPaper(ExamRules.get('A', 'A1'), 1, bank);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  testWidgets(
      'Expired paper with unreadable history can exit without erasing the draft',
      (t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(ExamJournal.key, 'broken');
    final s = ExamSession(paper, true, 1000);
    await ExamJournal.save(s.encode());
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () => Navigator.push(
                    c,
                    MaterialPageRoute(
                        builder: (_) =>
                            PaperScreen(paper, AppState(), session: s))),
                child: const Text('Start')))));
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(find.text('تعذر الحفظ، حاول مجددًا'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(await ExamJournal.read(), isNotNull);
    expect(prefs.getString(ExamJournal.key), 'broken');
  });
  test('Unanswered items are separate from wrong answers in history', () {
    final s = ExamSession(paper, true, 1000);
    final q = paper.items('Hören').first;
    s.answers[q['q']] = q['opts'].firstWhere((o) => o != q['ans']);
    final row = s.report({});
    expect(row['mistakes']['Hören'], [0]);
    expect(row['skipped']['Hören'], paper.items('Hören').length - 1);
  });
  testWidgets(
      'Listening in short tests needs completed playback and locks first choice',
      (t) async {
    int status = 0;
    const channel = MethodChannel('flutter_tts');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'getVoices'
            ? []
            : c.method == 'speak'
                ? status
                : 1);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await t.binding.setSurfaceSize(const Size(600, 1800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(home: PlusCourse()));
    await t.pumpAndSettle();
    await t.tap(find.text('Kurztests · 2'));
    await t.pumpAndSettle();
    await t.tap(find.text('A1 · 1'));
    await t.pumpAndSettle();
    await t.tap(find.text('Am Fenster'));
    await t.pumpAndSettle();
    expect(find.text('Tee'), findsNothing);
    await t.tap(find.text('Hören'));
    await t.pumpAndSettle();
    expect(find.text('Tee'), findsNothing);
    status = 1;
    await t.tap(find.text('Hören'));
    await t.pumpAndSettle();
    await t.tap(find.text('Milch'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tee'));
    await t.pumpAndSettle();
    expect(find.text('Lesen + Hören · 1 / 2'), findsOneWidget);

    await t.tap(find.text('Ergebnis speichern'));
    await t.pumpAndSettle();
    expect(find.text('Bitte alle Aufgaben bearbeiten und prüfen.'),
        findsOneWidget);
    await t.enterText(find.byType(TextField), 'Privater Inhalt');
    await t.tap(find.byType(CheckboxListTile));
    await t.pumpAndSettle();
    await t.tap(find.text('Ergebnis speichern'));
    await t.pumpAndSettle();
    expect(find.text('Gespeichert ✓'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(PlusProgress.id('A1', 'tests', 0, 0)), 50);
    expect(prefs.getKeys().map((s) => prefs.get(s)).join(),
        isNot(contains('Privater Inhalt')));
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Beste Ergebnisse · 50 %'), findsOneWidget);
  });
  test('Best score survives reload, separates levels and modes, and resets',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final key = PlusProgress.id('C1', 'words', 10, 1);
    await PlusProgress.record(key, 9, 10);
    await PlusProgress.record(key, 3, 10);
    await prefs.reload();
    expect(PlusProgress.best(prefs, key), 90);
    expect(PlusProgress.best(prefs, PlusProgress.id('C2', 'words', 10, 1)),
        isNull);
    expect(PlusProgress.best(prefs, PlusProgress.id('C1', 'words', 10, 0)),
        isNull);
    await AppState().resetProgress();
    expect(PlusProgress.best(prefs, key), isNull);
  });
  test('Malformed score, unsupported level and invalid totals are rejected',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final key = PlusProgress.id('A2', 'stories', 1, 0);
    await prefs.setInt(key, 999);
    expect(() => PlusProgress.best(prefs, key), throwsFormatException);
    expect(() => PlusProgress.id('Z9', 'verbs', 1, 0), throwsFormatException);
    expect(() => PlusProgress.id('A2', 'stories', 1, 2), throwsFormatException);
    await expectLater(PlusProgress.record(key, 4, 3), throwsFormatException);
  });
}
