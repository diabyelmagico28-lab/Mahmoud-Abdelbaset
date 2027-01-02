import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';

class EdgeTtsService {
  static const String _trustedToken = String.fromEnvironment('DM_EDGE_PUBLIC_CLIENT_TOKEN');
  static bool get available => _trustedToken.isNotEmpty;
  static const String _chromiumFullVersion = '143.0.3650.75';
  static const String _secMsGecVersion = '1-$_chromiumFullVersion';

  static const Map<String, String> germanVoices = {
    'de-DE-KatjaNeural': 'Katja (ألمانية طبيعية — موصى به)',
    'de-DE-ConradNeural': 'Conrad (ألماني رجالي واضح)',
    'de-DE-AmalaNeural': 'Amala (ألمانية حديثة وهادئة)',
    'de-DE-KillianNeural': 'Killian (ألماني شبابي طبيعي)',
  };

  static const Map<String, String> arabicVoices = {
    'ar-EG-SalmaNeural': 'سلمى (عربي مصري طبيعي)',
    'ar-EG-ShakirNeural': 'شاكر (عربي مصري رجالي)',
  };

  /// Pure-Dart SHA-256 (zero external package dependencies)
  static String sha256HexUpper(String input) {
    final bytes = utf8.encode(input);
    const k = <int>[
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
      0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
      0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
      0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
      0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
      0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
      0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ];
    int h0 = 0x6a09e667;
    int h1 = 0xbb67ae85;
    int h2 = 0x3c6ef372;
    int h3 = 0xa54ff53a;
    int h4 = 0x510e527f;
    int h5 = 0x9b05688c;
    int h6 = 0x1f83d9ab;
    int h7 = 0x5be0cd19;

    final bitLen = bytes.length * 8;
    final padded = <int>[...bytes, 0x80];
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    for (int i = 7; i >= 0; i--) {
      padded.add((bitLen >> (i * 8)) & 0xff);
    }

    int rotr(int x, int n) => ((x & 0xffffffff) >> n) | ((x << (32 - n)) & 0xffffffff);

    final w = List<int>.filled(64, 0);
    for (int offset = 0; offset < padded.length; offset += 64) {
      for (int i = 0; i < 16; i++) {
        w[i] = (padded[offset + i * 4] << 24) |
            (padded[offset + i * 4 + 1] << 16) |
            (padded[offset + i * 4 + 2] << 8) |
            padded[offset + i * 4 + 3];
      }
      for (int i = 16; i < 64; i++) {
        final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ ((w[i - 15] & 0xffffffff) >> 3);
        final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ ((w[i - 2] & 0xffffffff) >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      int a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (int i = 0; i < 64; i++) {
        final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
        final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;
        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }
      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final vals = [h0, h1, h2, h3, h4, h5, h6, h7];
    return vals.map((v) => v.toRadixString(16).padLeft(8, '0')).join().toUpperCase();
  }

  static String _generateSecMsGec() {
    final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    int ticks = nowSec + 11644473600;
    ticks -= ticks % 300;
    final winTicks = ticks * 10000000;
    return sha256HexUpper('$winTicks$_trustedToken');
  }

  static String _randomHex32() {
    final rng = Random.secure();
    final sb = StringBuffer();
    for (int i = 0; i < 32; i++) {
      sb.write(rng.nextInt(16).toRadixString(16));
    }
    return sb.toString();
  }

  static String _xmlEscape(String s) {
    return s
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static Future<Uint8List?> synthesizeToMp3({
    required String text,
    required String voice,
    String rate = '+0%',
    String pitch = '+0Hz',
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final clean = text.trim();
    if (!available || clean.isEmpty) return null;

    WebSocket? ws;
    try {
      final connId = _randomHex32();
      final reqId = _randomHex32();
      final muid = _randomHex32().toUpperCase();
      final secMsGec = _generateSecMsGec();
      final url =
          'wss://api.msedgeservices.com/tts/cognitiveservices/websocket/v1'
          '?Ocp-Apim-Subscription-Key=$_trustedToken'
          '&Sec-MS-GEC=$secMsGec'
          '&Sec-MS-GEC-Version=$_secMsGecVersion'
          '&ConnectionId=$connId';

      ws = await WebSocket.connect(
        url,
        headers: {
          'Pragma': 'no-cache',
          'Cache-Control': 'no-cache',
          'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
          'Cookie': 'MUID=$muid',
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0',
          'Accept-Encoding': 'gzip, deflate, br',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(timeout);

      final ts = '${DateTime.now().toUtc().toIso8601String().replaceAll('Z', '')}Z';
      final configMsg = 'X-Timestamp:$ts\r\n'
          'Content-Type:application/json; charset=utf-8\r\n'
          'Path:speech.config\r\n\r\n'
          '{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}\r\n';
      ws.add(configMsg);

      final langTag = voice.split('-').take(2).join('-');
      final ssml =
          "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='$langTag'>"
          "<voice name='$voice'>"
          "<prosody pitch='$pitch' rate='$rate' volume='+0%'>${_xmlEscape(clean)}</prosody>"
          '</voice></speak>';

      final ssmlMsg = 'X-RequestId:$reqId\r\n'
          'Content-Type:application/ssml+xml\r\n'
          'X-Timestamp:$ts\r\n'
          'Path:ssml\r\n\r\n'
          '$ssml';
      ws.add(ssmlMsg);

      final audioChunks = BytesBuilder(copy: false);
      final completer = Completer<Uint8List?>();
      final audioMarker = utf8.encode('Path:audio\r\n');

      late StreamSubscription sub;
      sub = ws.listen(
        (event) {
          if (event is String) {
            if (event.contains('Path:turn.end')) {
              if (!completer.isCompleted) {
                final bytes = audioChunks.toBytes();
                completer.complete(bytes.isEmpty ? null : bytes);
              }
            }
          } else if (event is List<int>) {
            final data = event is Uint8List ? event : Uint8List.fromList(event);
            if (data.length >= 2) {
              final headerLen = (data[0] << 8) | data[1];
              final audioStart = 2 + headerLen;
              if (audioStart < data.length) {
                final headerStr = utf8.decode(data.sublist(2, audioStart), allowMalformed: true);
                if (headerStr.contains('Path:audio')) {
                  audioChunks.add(data.sublist(audioStart));
                }
              } else {
                final idx = _indexOfBytes(data, audioMarker);
                if (idx != -1 && idx + audioMarker.length < data.length) {
                  audioChunks.add(data.sublist(idx + audioMarker.length));
                }
              }
            }
          }
        },
        onError: (_) {
          if (!completer.isCompleted) completer.complete(null);
        },
        onDone: () {
          if (!completer.isCompleted) {
            final bytes = audioChunks.toBytes();
            completer.complete(bytes.isEmpty ? null : bytes);
          }
        },
        cancelOnError: true,
      );

      final result = await completer.future.timeout(timeout, onTimeout: () => null);
      await sub.cancel();
      await ws.close();
      return result;
    } catch (e) {
      debugPrint('EdgeTtsService unavailable');
      try {
        await ws?.close();
      } catch (_) {}
      return null;
    }
  }

  static int _indexOfBytes(Uint8List haystack, List<int> needle) {
    if (needle.isEmpty || haystack.length < needle.length) return -1;
    for (int i = 0; i <= haystack.length - needle.length; i++) {
      bool match = true;
      for (int j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }
    return -1;
  }
}
