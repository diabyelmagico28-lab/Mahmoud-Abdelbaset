import "package:deutschmeister/models/exam_paper.dart";
import "package:deutschmeister/models/exam_rules.dart";
import "package:deutschmeister/services/exam_session.dart";
import "package:shared_preferences/shared_preferences.dart";
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all listening groups have bounded playback, timed pauses and scripts',
      () {
    final papers =
        jsonDecode(File('assets/exams/papers4.json').readAsStringSync()) as Map;
    int count = 0;
    for (final p in papers.values) {
      for (final g in p['Hören']) {
        expect(g['turns'], isA<List>());
        expect(g['plays'], anyOf(1, 2));
        expect(g['turns'].join(' '), g['text']);
        expect(g['pause'], greaterThan(0));
        count++;
      }
    }
    expect(count, 66);
  });
  test(
      'Clock, shared blocks, restored writing, corruption and no raw text in report',
      () {
    final bank =
        jsonDecode(File('assets/exams/papers4.json').readAsStringSync());
    for (final r in ExamRules.all) {
      final p = ExamPaper(r, 1, bank);
      final s = ExamSession(p, true, 1000);
      expect(s.seconds(1000), r.minutes.values.first * 60);
      s.answers[p.tasks('Schreiben').first] = 'PRIVATE TEXT';
      final b = ExamSession.restore(p, s.encode());
      expect(b.answers, s.answers);
      expect(b.seconds(b.deadline + 1), 0);
      expect(s.seconds(999), 0);
      expect(jsonEncode(b.report({})), isNot(contains('PRIVATE TEXT')));
      expect(() => ExamSession.restore(p, s.encode()), throwsFormatException);
      for (final _ in p.blocks) {
        expect(b.advance(50000000), true);
      }
      expect(b.advance(50000000), false);
      expect(b.elapsed.length, p.blocks.length);
      expect(() => ExamSession.restore(p, '{}'), throwsA(anything));
    }
  });
  test('Word boundaries and history isolation', () async {
    expect(wordCount('E-Mail,   Grüße! 2026'), 3);
    SharedPreferences.setMockInitialValues({});
    final row = {
      'id': 'x',
      'level': 'B1',
      'model': 'A',
      'pct': {'Lesen': 60, 'Hören': 40}
    };
    await ExamJournal.append(row);
    await ExamJournal.append(row);
    final rows = ExamJournal.history(await SharedPreferences.getInstance());
    expect(rows.length, 1);
    expect(ExamJournal.priorities(rows, 'B1').first, 'Hören');
    expect(ExamJournal.priorities(rows, 'A1'), isEmpty);
  });
}
