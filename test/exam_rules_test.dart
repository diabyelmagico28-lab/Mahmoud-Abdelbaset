import 'package:deutschmeister/models/exam_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:deutschmeister/models/academic_models.dart';
import 'dart:convert';
import 'dart:io';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Quick drills never unlock teacher levels', () async {
    final s = AppState()
      ..mockExams = [
        MockExam.fromJson(jsonDecode(
            File('assets/data/mock_exams.json').readAsStringSync())[0])
      ];
    await s.markMockExamCompleted(s.mockExams.first.id);
    expect(s.isTeacherLevelUnlocked('A2'), false);
  });
  for (final r in ExamRules.all) {
    test('Thresholds, partial marks, backup and reset ${r.name}', () async {
      final m = <String, num?>{
        for (final e in r.maxima.entries) e.key: e.value * 0.6
      };
      expect(r.evaluate(m), Verdict.passed);
      expect(
          r.evaluate({...m, 'Sprechen': m['Sprechen']! - 0.5}), Verdict.retry);
      expect(r.evaluate({...m, 'Lesen': m['Lesen']! - 0.5}), Verdict.retry);
      expect(r.evaluate({...m, 'Hören': null}), Verdict.incomplete);
      expect(r.evaluate({...m, 'Lesen': double.nan}), Verdict.incomplete);
      expect(r.evaluate({...m, 'Schreiben': 101}), Verdict.incomplete);
      expect(
          r.evaluate({
            ...m,
            'Sprechen': 0,
            'Lesen': r.maxima['Lesen'],
            'Hören': r.maxima['Hören']
          }),
          !r.advanced && (r.model == 'B' || r.level == 'A1')
              ? Verdict.passed
              : Verdict.retry);
      final s = AppState();
      expect(await s.recordSimulation(r, 1, {...m, 'Schreiben': null}), false);
      expect(s.hasPassedLevelExam(r.level), false);
      expect(await s.recordSimulation(r, 1, m), true);
      expect(s.hasPassedLevelExam(r.level), true);
      final b = AppState();
      expect(await b.importBackupJson(s.exportBackupJson()), true);
      expect(b.hasPassedLevelExam(r.level), true);
      await b.resetLevelMockExams(r.level);
      expect(b.hasPassedLevelExam(r.level), false);
    });
  }
  test('Eight different schedules, shared blocks counted once', () {
    expect(ExamRules.all.map((r) => r.minutes.values.reduce((a, b) => a + b)),
        [80, 105, 195, 210, 80, 85, 185, 175]);
  });
  test('Legacy credit preserves access without claiming simulation', () {
    final s = AppState()
      ..mockExams = [
        MockExam.fromJson(jsonDecode(
            File('assets/data/mock_exams.json').readAsStringSync())[0])
      ];
    s.completedMockExamIds.add(s.mockExams.first.id);
    expect(s.hasPassedLevelExam('A1'), false);
    expect(s.isTeacherLevelUnlocked('A2'), true);
  });
}
