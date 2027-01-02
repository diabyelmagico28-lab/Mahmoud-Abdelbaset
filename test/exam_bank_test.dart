import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final lang in ['', 'en/', 'tr/', 'fr/']) {
    test('Distinct content, no answer leakage in $lang drills', () {
      final exams = jsonDecode(
              File('assets/data/${lang}mock_exams.json').readAsStringSync())
          as List;
      expect(exams.map((e) => e['id']).toSet(), hasLength(52));
      final seen = <String>{};
      for (final e in exams) {
        for (final k in ['lesenQuestions', 'hoerenQuestions']) {
          expect(e[k], hasLength(4));
          for (final q in e[k]) {
            expect(q['opts'].toSet(), hasLength(4));
            expect(q['opts'], contains(q['ans']));
            expect(seen.add(q['q']), true, reason: q['q']);
          }
        }
      }
      expect(seen, hasLength(416));
    });
  }
}
