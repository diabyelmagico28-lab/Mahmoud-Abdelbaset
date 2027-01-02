import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:deutschmeister/services/exam_coach.dart';

/// Only fake data goes to an ephemeral loopback peer, never to the provider.
class LocalPeer extends http.BaseClient {
  final int port;
  final client = IOClient(HttpClient()..findProxy = (_) => 'DIRECT');
  LocalPeer(this.port);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest req) async {
    expect(req.url.host, 'generativelanguage.googleapis.com');
    expect(req.url.scheme, 'https');
    expect(req.headers['x-goog-api-key'], 'fake');
    final copy =
        http.Request('POST', Uri.http('127.0.0.1:$port', req.url.path));
    copy.bodyBytes = await req.finalize().toBytes();
    return client.send(copy);
  }

  @override
  void close() => client.close();
}

void main() {
  for (final fault in [
    'ok',
    'truncated',
    'overload',
    'disconnect',
    'malformed'
  ]) {
    test(
        'Loopback HTTP with simulated provider $fault, one request and shutdown',
        () async {
      final peer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final client = LocalPeer(peer.port);
      var count = 0;
      try {
        peer.listen((req) async {
          count++;
          expect(req.uri.path, '/v1beta/models/gemini-test:generateContent');
          final body = jsonDecode(await utf8.decoder.bind(req).join());
          expect(body['contents'].single['parts'].single['text'],
              contains('Wetter'));
          if (fault == 'disconnect') {
            (await req.response.detachSocket(writeHeaders: false)).destroy();
            return;
          }
          if (fault == 'overload') req.response.statusCode = 503;
          req.response.write(fault == 'malformed'
              ? '{'
              : jsonEncode({
                  'candidates': [
                    {
                      'finishReason':
                          fault == 'truncated' ? 'MAX_TOKENS' : 'STOP',
                      'content': {
                        'parts': [
                          {
                            'text': jsonEncode({
                              'confident': true,
                              'relevant': true,
                              'scores': [2, 3, 4, 5],
                              'note': 'Gut',
                              'revision': 'Beispiel',
                              'follow': 'Warum?'
                            })
                          }
                        ]
                      }
                    }
                  ]
                }));
          await req.response.close();
        });
        final f = ExamAdvice.request(client,
            key: 'fake',
            model: 'gemini-test',
            task: 'Schreiben',
            level: 'A2',
            language: 'ar',
            answer: 'Wetter');
        if (fault == 'ok') {
          expect((await f).pct, 70);
        } else {
          await expectLater(f, throwsA(anything));
        }
        expect(count, 1);
      } finally {
        client.close();
        await peer.close(force: true);
      }
    });
  }
}
