import 'package:deutschmeister/widgets/call_review.dart';
import 'package:deutschmeister/services/app_strings.dart';
import 'package:deutschmeister/services/teacher_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deutschmeister/services/pronunciation.dart';
import 'package:deutschmeister/widgets/pronunciation_drill.dart';
import 'package:deutschmeister/state/app_state.dart';

Uint8List signal([int length = 8000]) =>
    Uint8List.fromList(List.generate(length, (i) => [0, 8, 0, 248][i % 4]));

class FakeAudio extends DrillAudio {
  final stream = StreamController<Uint8List>();
  bool allowed = true, disposed = false;
  int played = 0, starts = 0, stops = 0;
  @override
  Future<bool> permission() async => allowed;
  @override
  Future<void> quiet() async {}
  @override
  Future<Stream<Uint8List>> start() async {
    starts++;
    return stream.stream;
  }

  @override
  Future<void> stop() async {
    stops++;
    await stream.close();
  }

  @override
  Future<void> play(Uint8List wav) async {
    played++;
  }

  @override
  Future<void> close() async {
    disposed = true;
  }
}

void main() {
  testWidgets('Recorder stop failure releases microphone immediately',
      (t) async {
    final a = BrokenStop();
    await t.pumpWidget(MaterialApp(
        home: PronunciationDrill(
            state: AppState(), level: 'B1', phrase: 'Guten Tag.', audio: a)));
    final mic = find.byKey(const Key('drillRecord'));
    await t.tap(mic);
    await t.pump();
    a.stream.add(signal());
    await t.pump();
    await t.tap(mic);
    await t.pumpAndSettle();
    expect(a.disposed, true);
    expect(find.byKey(const Key('drillPlay')), findsNothing);
  });
  testWidgets('Closing while mic permission pending never starts capture',
      (t) async {
    final a = PendingMic();
    await t.pumpWidget(MaterialApp(
        home: PronunciationDrill(
            state: AppState(), level: 'B1', phrase: 'Guten Tag.', audio: a)));
    await t.tap(find.byKey(const Key('drillRecord')));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    a.grant.complete(true);
    await t.pump();
    expect(a.starts, 0);
    expect(a.disposed, true);
  });
  test('Malformed provider response returns no assessment', () async {
    for (final raw in [
      '{}',
      'null',
      '{"candidates":[42]}',
      '{"candidates":[{"finishReason":"STOP","content":true}]}'
    ]) {
      final result = await VoiceCoach.evaluate(
          MockClient((_) async => http.Response(raw, 200)),
          model: 'gemini-test',
          apiKey: 'fake',
          language: 'ar',
          phrase: 'Guten Tag.',
          wav: (VoiceSample()..add(signal())).finish()!);
      expect(result, isNull);
    }
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Full backup, reset and restore retain IDs and counts only', () async {
    final s = AppState();
    await s.recordVoiceAttempt(
        'B1', ['möchte', 'PrivateWord'], ['möchte', 'PrivateWord']);
    final backup = s.exportBackupJson();
    expect(backup, isNot(contains('PrivateWord')));
    await s.resetProgress();
    expect(s.memory.pronunciationReview('B1'), isEmpty);
    expect(await s.importBackupJson(backup), true);
    expect(s.memory.pronunciationReview('B1'), ['möchte']);
    expect(s.memory.stats('B1')['pronunciation'], (0, 1));
  });
  for (final mode in ['success', 'late', 'reset', 'uncertain', 'disabled']) {
    testWidgets('Explicit evaluation and privacy $mode', (t) async {
      final s = AppState()
        ..geminiApiKey = 'fake'
        ..aiProviderMode = mode == 'disabled' ? 'groq' : 'auto';
      final audio = FakeAudio();
      final answer = Completer<http.Response>();
      var sends = 0;
      await t.pumpWidget(MaterialApp(
          home: PronunciationDrill(
              state: s,
              level: 'B1',
              phrase: 'Ich möchte Tee.',
              audio: audio,
              clientFactory: () => MockClient((req) {
                    sends++;
                    return answer.future;
                  }))));
      final mic = find.byKey(const Key('drillRecord'));
      await t.tap(mic);
      await t.pump();
      audio.stream.add(signal());
      await t.pump();
      await t.tap(mic);
      await t.pumpAndSettle();
      final button = find.byKey(const Key('drillEvaluate'));
      expect(sends, 0);
      if (mode == 'disabled') {
        expect(button, findsNothing);
        return;
      }
      final click = t.widget<OutlinedButton>(button).onPressed!;
      click();
      click();
      await t.pump();
      expect(sends, 1);
      if (mode == 'late') await t.pumpWidget(const SizedBox());
      if (mode == 'reset') s.memory = TeacherMemory();
      answer.complete(mode == 'uncertain'
          ? http.Response('{"candidates":[]}', 200)
          : reply());
      await t.pumpAndSettle();
      if (mode == 'success') {
        expect(s.memory.pronunciationReview('B1'), ['möchte']);
        expect(s.memory.stats('B1')['pronunciation'], (0, 1));
        expect(s.aiDailyGeminiCount, 1);
        expect(find.text('دوّر الشفتين'), findsOneWidget);
        expect(button, findsNothing);
      } else {
        expect(s.memory.stats('B1'), isEmpty);
      }
      expect(s.memory.stats('A1'), isEmpty);
      expect(t.takeException(), isNull);
    });
  }
  for (final lang in AppStrings.supportedCodes) {
    testWidgets('Report adapts to past errors on narrow screen $lang',
        (t) async {
      await t.runAsync(() => AppStrings.loadUiTranslations(lang));
      t.view.physicalSize = const Size(320, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = AppState();
      await s.rememberConversation('A2', 5);
      await s.recordVoiceAttempt('A2', ['Köln'], ['Köln']);
      await t.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Builder(
                  builder: (ctx) => TextButton(
                      onPressed: () => callReview(ctx, s, 32, 1, [], [],
                          level: 'A2', practice: ['Guten Tag.', 'Nach Köln.']),
                      child: const Text('open'))))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final next = find.byKey(const Key('nextDrill'));
      expect(find.descendant(of: next, matching: find.text('Nach Köln.')),
          findsOneWidget);
      expect(find.textContaining('5.0'), findsOneWidget);
      await s.recordVoiceAttempt('A2', ['Köln'], []);
      await t.pumpAndSettle();
      expect(find.descendant(of: next, matching: find.text('Guten Tag.')),
          findsOneWidget);
      expect(s.memory.calls('A2'), 2);
      expect(t.takeException(), isNull);
    });
  }

  test('Memory isolates levels, counts attempts once and drops recovered words',
      () {
    final m = TeacherMemory();
    final now = DateTime(2026, 12, 28);
    m.pronunciation('A2', ['Ich', 'möchte', 'Tee'], ['möchte', 'MÖCHTE'],
        now: now);
    final saved = jsonEncode(m.toJson());
    expect(saved, isNot(contains('möchte')));
    final restored = TeacherMemory.decode(jsonDecode(saved));
    expect(restored.stats('A2', now: now), {'pronunciation': (0, 1)});
    expect(restored.history('A2').single.tries, 1);
    expect(restored.pronunciationReview('A1', now: now), isEmpty);
    expect(restored.pronunciationReview('A2', now: DateTime(2027, 1, 10)),
        ['möchte']);
    expect(restored.pronunciationReview('A2', now: DateTime(2027, 1, 11)),
        isEmpty);
    restored.pronunciation('A2', ['möchte'], [], now: DateTime(2026, 12, 29));
    expect(restored.pronunciationReview('A2', now: DateTime(2026, 12, 29)),
        isEmpty);
    expect(restored.stats('A2', now: DateTime(2026, 12, 29))['pronunciation'],
        (1, 2));
  });
  test(
      'No arbitrary text, corrupted IDs or attempt inflation in teacher memory',
      () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.recordVoiceAttempt(
        'A1', ['möchte', 'SecretName'], ['möchte', 'SecretName']);
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('dm_teacher_memory_760')!;
    expect(stored, isNot(contains('SecretName')));
    expect(TeacherMemory.decode(jsonDecode(stored)).pronunciationReview('A1'),
        ['möchte']);
    expect(s.memory.skills('A1'), {'pronunciation': (0, 1)});
    expect(s.memory.plan('A1', 10, 0).last, 4);
    expect(
        () => TeacherMemory.decode({
              '2026-12-01': {
                'A1:sound_99999': [0, 1]
              }
            }),
        throwsFormatException);
    s.memory.pronunciation('A1', ['möchte'], []);
    expect(s.memory.pronunciationReview('A1'), isEmpty);
    expect(s.memory.skills('A1'), {'pronunciation': (1, 2)});
  });

  test('Reject short, silent, DC, clipped and click-only recordings', () {
    for (final bytes in [
      signal(6000),
      Uint8List(8000),
      Uint8List(8000)..fillRange(0, 8000, 5),
      Uint8List(8000)..[33] = 121,
      Uint8List.fromList(List.generate(8000, (i) => [255, 127, 0, 128][i % 4]))
    ]) {
      expect((VoiceSample()..add(bytes)).finish(), isNull);
    }
  });
  test('WAV header, odd boundaries and hard cap', () {
    for (final length in [8001, 400000]) {
      final b = VoiceSample()..add(signal(length));
      final w = b.finish()!;
      expect(w.length, length == 8001 ? 8044 : 384044);
      expect(ByteData.sublistView(w).getUint32(24, Endian.little), 16000);
      expect(String.fromCharCodes(w.take(4)), 'RIFF');
      expect(b.finish(), isNull);
    }
  });
  for (final mode in ['denied', 'play', 'background', 'timeout', 'error']) {
    testWidgets('Audio lifecycle $mode', (t) async {
      final a = FakeAudio()..allowed = mode != 'denied';
      await t.pumpWidget(MaterialApp(
          home: PronunciationDrill(
              state: AppState(),
              level: 'A1',
              phrase: 'Ich möchte Tee.',
              audio: a)));
      final mic = find.byKey(const Key('drillRecord'));
      await t.tap(mic);
      await t.pump();
      if (mode == 'denied') {
        expect(a.starts, 0);
      } else {
        a.stream.add(signal());
        await t.pump();
        if (mode == 'background') {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        } else if (mode == 'timeout') {
          await t.pump(const Duration(seconds: 13));
        } else if (mode == 'error') {
          a.stream.addError(StateError('lost'));
          await t.pump();
        } else {
          await t.tap(mic);
        }
        await t.pumpAndSettle();
        expect(a.stops, 1);
        final play = find.byKey(const Key('drillPlay'));
        if (mode == 'play' || mode == 'timeout') {
          await t.tap(play);
          await t.pump();
          expect(a.played, 1);
        } else {
          expect(play, findsNothing);
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump();
      expect(a.disposed, true);
    });
  }
  test(
      'Reject uncertain, mismatched, out-of-target, malformed or contradictory AI output',
      () {
    for (final raw in [
      '{}',
      'bad',
      '[]',
      jsonEncode({...good, 'confident': false}),
      jsonEncode({...good, 'matches': false}),
      jsonEncode({
        ...good,
        'difficult': ['Zug']
      }),
      jsonEncode({...good, 'verdict': 'clear'}),
      jsonEncode({...good, 'audible': false})
    ]) {
      expect(VoiceFeedback.parse('Ich möchte Tee.', raw), isNull);
    }
    expect(VoiceFeedback.parse('Ich möchte Tee.', jsonEncode(good))!.difficult,
        ['möchte']);
  });
  test('Only Gemini receives WAV with target, no chat history, no fallback',
      () async {
    var n = 0;
    final wav = (VoiceSample()..add(signal())).finish()!;
    final client = MockClient((r) async {
      n++;
      expect(r.url.host, 'generativelanguage.googleapis.com');
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      final parts = body['contents'].single['parts'];
      expect(parts.first['text'], 'Ich möchte Tee.');
      expect(base64Decode(parts.last['inline_data']['data']), wav);
      return n == 1 ? reply() : http.Response('', 429);
    });
    Future<VoiceFeedback?> post() => VoiceCoach.evaluate(client,
        model: 'gemini-test',
        apiKey: 'fake',
        language: 'ar',
        phrase: 'Ich möchte Tee.',
        wav: wav);
    expect((await post())!.difficult, ['möchte']);
    await expectLater(post(), throwsStateError);
    expect(n, 2);
  });
}

const good = {
  'audible': true,
  'matches': true,
  'confident': true,
  'verdict': 'practice',
  'difficult': ['MÖCHTE', 'möchte'],
  'tip': 'دوّر الشفتين'
};
http.Response reply() => http.Response.bytes(
    utf8.encode(jsonEncode({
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
    })),
    200);

class BrokenStop extends FakeAudio {
  @override
  Future<void> stop() async {
    await super.stop();
    throw StateError('mic lost');
  }
}

class PendingMic extends FakeAudio {
  final grant = Completer<bool>();
  @override
  Future<bool> permission() => grant.future;
}
