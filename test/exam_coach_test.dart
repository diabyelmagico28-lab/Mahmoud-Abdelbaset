import 'dart:convert';
import 'dart:typed_data';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:deutschmeister/services/exam_coach.dart';

void main() {
  final good = {
    'confident': true,
    'relevant': true,
    'audible': true,
    'scores': [4, 3, 2, 5],
    'note': 'Test',
    'revision': 'Beispiel',
    'follow': 'Warum?'
  };
  test('Untrusted and incomplete grades never count', () {
    for (final bad in [
      {'audible': false},
      {'relevant': false},
      {'confident': false},
      {
        'scores': [1, 2, 3, 6]
      },
      {
        'scores': [1, 2]
      },
      {
        'scores': [1, 2, 3, -1]
      },
      {'follow': 'https://example.invalid'}
    ]) {
      expect(() => ExamAdvice.parse(jsonEncode({...good, ...bad}), true),
          throwsFormatException);
    }
  });
  for (final oral in [true, false]) {
    test('Direct single provider request oral=$oral', () async {
      int calls = 0;
      final client = MockClient((req) async {
        calls++;
        expect(req.url.host, 'generativelanguage.googleapis.com');
        expect(req.url.query, isEmpty);
        expect(req.headers['x-goog-api-key'], 'fake');
        expect(req.body.contains('inline_data'), oral);
        expect(req.body.contains('written sample'), !oral);
        return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'finishReason': 'STOP',
                  'content': {
                    'parts': [
                      {'text': jsonEncode(good)}
                    ]
                  }
                }
              ]
            }),
            200);
      });
      final r = await ExamAdvice.request(client,
          key: 'fake',
          model: 'gemini-test',
          level: 'B1',
          language: 'ar',
          task: 'Sprechen',
          answer: oral ? null : 'written sample',
          sound: oral ? Uint8List(6600) : null);
      expect(r.pct, 70);
      expect(calls, 1);
    });
  }
  test('No fallback after rate limit', () async {
    int calls = 0;
    await expectLater(
        ExamAdvice.request(MockClient((req) async {
          calls++;
          return http.Response('blocked', 429);
        }),
            key: 'fake',
            model: 'gemini-test',
            level: 'B2',
            language: 'ar',
            task: 'Essay',
            answer: 'x'),
        throwsStateError);
    expect(calls, 1);
  });
}
