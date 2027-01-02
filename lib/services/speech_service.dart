import 'package:speech_to_text/speech_to_text.dart';

class SpeechService {
  static final SpeechService _instance = SpeechService._internal();
  factory SpeechService() => _instance;
  SpeechService._internal();

  final SpeechToText _stt = SpeechToText();
  bool _available = false;
  void Function(String recognizedText, bool isFinal)? _activeOnResult;
  void Function(String errorMsg, bool permanent)? _activeOnError;
  String _lastRecognized = '';
  bool _deliveredFinal = false;
  bool _hasStartedListening = false;
  int _sessionToken = 0;

  void _finishActiveSession() {
    final cb = _activeOnResult;
    if (!_deliveredFinal && cb != null) {
      _deliveredFinal = true;
      _activeOnResult = null;
      _activeOnError = null;
      cb(_lastRecognized, true);
    }
  }

  Future<bool> init() async {
    if (_available) return true;
    try {
      _available = await _stt.initialize(
        onError: (err) {
          final errCb = _activeOnError;
          if (err.permanent && errCb != null && !_deliveredFinal) {
            _deliveredFinal = true;
            _activeOnResult = null;
            _activeOnError = null;
            errCb(err.errorMsg, true);
            return;
          }
          _finishActiveSession();
        },
        onStatus: (status) {
          if (status == 'listening') {
            _hasStartedListening = true;
            return;
          }
          if (status == 'notListening' || status == 'done') {
            final token = _sessionToken;
            final delayMs = _hasStartedListening ? 220 : 900;
            Future.delayed(Duration(milliseconds: delayMs), () {
              if (token == _sessionToken && !_stt.isListening) {
                _finishActiveSession();
              }
            });
          }
        },
      );
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  bool get isListening => _stt.isListening;

  Future<void> startListening({
    required void Function(String recognizedText, bool isFinal) onResult,
    void Function(String errorMsg, bool permanent)? onError,
    String localeId = 'de_DE',
    Duration listenFor = const Duration(seconds: 60),
    Duration pauseFor = const Duration(seconds: 6),
  }) async {
    final ok = await init();
    if (!ok) {
      if (onError != null) {
        onError('speech_unavailable', true);
      } else {
        onResult('', true);
      }
      return;
    }
    if (_stt.isListening) {
      try {
        await _stt.stop();
      } catch (_) {}
    }
    final myToken = ++_sessionToken;
    _activeOnResult = onResult;
    _activeOnError = onError;
    _lastRecognized = '';
    _deliveredFinal = false;
    _hasStartedListening = false;
    try {
      await _stt.listen(
        localeId: localeId,
        listenFor: listenFor,
        pauseFor: pauseFor,
        listenOptions: SpeechListenOptions(cancelOnError: false),
        onResult: (res) {
          if (myToken != _sessionToken) return;
          _lastRecognized = res.recognizedWords;
          if (res.finalResult) {
            _deliveredFinal = true;
            _activeOnResult = null;
            _activeOnError = null;
          }
          onResult(res.recognizedWords, res.finalResult);
        },
      );
    } catch (_) {
      if (myToken == _sessionToken) _finishActiveSession();
    }
  }

  Future<void> stopListening() async {
    _sessionToken++;
    _deliveredFinal = true;
    _activeOnResult = null;
    _activeOnError = null;
    _hasStartedListening = false;
    try {
      await _stt.stop();
    } catch (_) {}
  }

  /// Calculates word-level German pronunciation match percentage (0..100)
  static int calculateAccuracy(String target, String spoken) {
    final normTarget = _normalize(target);
    final normSpoken = _normalize(spoken);
    if (normTarget.isEmpty || normSpoken.isEmpty) return 0;
    final targetWords = normTarget.split(' ');
    final spokenWords = normSpoken.split(' ');
    var row = List.generate(spokenWords.length + 1, (i) => i);
    for (final word in targetWords) {
      final next = [row.first + 1];
      for (var j = 0; j < spokenWords.length; j++) {
        final replace = row[j] + (word == spokenWords[j] ? 0 : 1);
        final insert = next.last + 1;
        final remove = row[j + 1] + 1;
        final edit = insert < remove ? insert : remove;
        next.add(replace < edit ? replace : edit);
      }
      row = next;
    }
    final size = targetWords.length > spokenWords.length ? targetWords.length : spokenWords.length;
    return (100 * (1 - row.last / size)).round();
  }

  static String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-zäöüß0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
