import 'package:deutschmeister/services/shadowing_audio_service.dart';
import 'package:deutschmeister/models/shadowing_models.dart';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deutschmeister/services/gemini_service.dart';
import 'package:deutschmeister/services/speech_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Voice summary never enters the spoken stream', () {
    final turn = VoiceTurnText();
    expect(turn.add('Hallo!§Ich bin '), 'Hallo!');
    expect(turn.add('Lehrer.'), '');
    expect(turn.summary, 'Ich bin Lehrer.');
  });
  test('Normal speech is unchanged without summary', () {
    final turn = VoiceTurnText();
    expect(turn.add('Wie geht es dir?'), 'Wie geht es dir?');
    expect(turn.summary, isEmpty);
  });
  test('Offline lesson survives cache clearing and can be removed', () async {
    final temp = await Directory.systemTemp.createTemp('dm_audio_test_');
    addTearDown(() => temp.delete(recursive: true));
    final service = ShadowingAudioService.forTest(temp);
    final session = ShadowingSession.fromJson({'id': 'demo', 'audioUrl': 'https://example.invalid/demo.mp3'});
    final source = await service.cachedFileFor('track_demo');
    await source.writeAsBytes([255,251,144,0,...List.filled(1020, 1)]);
    expect(await service.isSessionCached(session), isFalse);
    expect((await service.downloadFullSession(session)).downloaded, 1);
    await service.clearCache();
    expect(await service.isSessionCached(session), isTrue);
    expect(await (await service.cachedFileFor('track_demo')).length(), 1024);
    await service.removeDownload(session);
    expect(await service.isSessionCached(session), isFalse);
  });
  test('Repeated mistakes keep one entry and count every miss', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.recordMistake('qb_1');
    await state.recordMistake('qb_1');
    expect(state.mistakeIds, {'qb_1'});
    expect(state.mistakeCounts['qb_1'], 2);
    await state.clearMistake('qb_1');
    expect(state.dueMistakes, 0);
    expect(state.reviewStep['qb_1'], 1);
    for (var i = 0; i < 3; i++) {
      state.reviewAt['qb_1'] = 0;
      await state.clearMistake('qb_1');
    }
    expect(state.mistakeCounts, isEmpty);
    expect(state.mistakeIds, isEmpty);
  });
  test('All localized question prompts are unique', () {
    for (final lang in ['', 'en/', 'tr/', 'fr/']) {
      final rows = jsonDecode(File('assets/data/${lang}question_bank.json').readAsStringSync()) as List;
      expect(rows.map((q) => q['question']).toSet().length, 5000);
    }
  });
  test('Order affects the German sentence score', () {
    expect(SpeechService.calculateAccuracy('Ich bin hier', 'hier bin ich'), lessThan(100));
  });
  test('Repeated words must be spoken twice', () {
    expect(SpeechService.calculateAccuracy('sehr sehr gut', 'sehr gut'), 67);
  });
  test('Extra words lower the score', () {
    expect(SpeechService.calculateAccuracy('ich komme', 'ich komme morgen'), 67);
  });
  test('Server retry duration takes priority', () {
    expect(GeminiService.cooldownFor(429, '42').inSeconds, 42);
  });
  test('Temporary service failure gets a short pause', () {
    expect(GeminiService.cooldownFor(503, null).inSeconds, 5);
  });
  test('Store build has no token monitor by default', () {
    expect(GeminiService.experimentalMetrics, const bool.fromEnvironment('DM_EXPERIMENTAL'));
  });
}
