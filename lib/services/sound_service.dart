import 'package:audioplayers/audioplayers.dart';

class SoundService {
  static final SoundService _instance = SoundService._internal();
  factory SoundService() => _instance;
  SoundService._internal();

  final AudioPlayer _player = AudioPlayer();
  bool enabled = true;

  Future<void> _play(String assetPath) async {
    if (!enabled) return;
    try {
      await _player.stop();
      await _player.play(AssetSource(assetPath));
    } catch (_) {}
  }

  Future<void> playCorrect() => _play('audio/correct.wav');
  Future<void> playWrong() => _play('audio/wrong.wav');
  Future<void> playLevelUp() => _play('audio/level_up.wav');
  Future<void> playFlip() => _play('audio/card_flip.wav');
  Future<void> playCombo() => _play('audio/combo.wav');
}
