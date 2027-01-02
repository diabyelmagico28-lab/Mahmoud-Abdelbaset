import 'call_review.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/curriculum_models.dart';
import '../services/app_strings.dart';
import 'ai_report.dart';
import 'dm_chat_ui.dart';
import '../services/gemini_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';

class LiveTeacherCallController extends ChangeNotifier {
  VoidCallback? finishWithReview;
  bool _active = false;
  bool get isActive => _active;

  void startCall() {
    if (!_active) {
      _active = true;
      notifyListeners();
    }
  }

  void endCall() {
    if (_active) {
      _active = false;
      notifyListeners();
    }
  }

  void toggle() {
    _active = !_active;
    notifyListeners();
  }
}

class LiveTeacherCallAction extends StatelessWidget {
  final LiveTeacherCallController controller;
  final String? tooltip;

  const LiveTeacherCallAction({
    super.key,
    required this.controller,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final active = controller.isActive;
        return IconButton(
          tooltip: active ? trUi('إنهاء المكالمة مع المدرس') : (tooltip ?? trUi('اتصال صوتي حي بالمدرس')),
          icon: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: active ? Colors.redAccent.withOpacity(0.22) : const Color(0xFF0E9F6E).withOpacity(0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(
              active ? Icons.call_end_rounded : Icons.call_rounded,
              color: active ? Colors.redAccent : const Color(0xFF0E9F6E),
              size: 20,
            ),
          ),
          onPressed: active ? () => (controller.finishWithReview ?? controller.endCall)() : controller.startCall,
        );
      },
    );
  }
}

class LiveTeacherCallHost extends StatelessWidget {
  final Widget child;
  final AppState appState;
  final LiveTeacherCallController controller;
  final String Function() contextProvider;
  final String? levelOverride;
  final VoidCallback? onOpenTextChat;
  final double bottomPadding;

  const LiveTeacherCallHost({
    super.key,
    required this.child,
    required this.appState,
    required this.controller,
    required this.contextProvider,
    this.levelOverride,
    this.onOpenTextChat,
    this.bottomPadding = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        AnimatedBuilder(
          animation: controller,
          builder: (_, __) {
            if (!controller.isActive) return const SizedBox.shrink();
            return Positioned(
              left: 12,
              right: 12,
              bottom: bottomPadding,
              child: SafeArea(
                top: false,
                child: _LiveTeacherCallPill(
                  appState: appState,
                  controller: controller,
                  contextProvider: contextProvider,
                  levelOverride: levelOverride,
                  onOpenTextChat: onOpenTextChat,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _LiveTeacherCallPill extends StatefulWidget {
  final AppState appState;
  final LiveTeacherCallController controller;
  final String Function() contextProvider;
  final String? levelOverride;
  final VoidCallback? onOpenTextChat;

  const _LiveTeacherCallPill({
    required this.appState,
    required this.controller,
    required this.contextProvider,
    this.levelOverride,
    this.onOpenTextChat,
  });

  @override
  State<_LiveTeacherCallPill> createState() => _LiveTeacherCallPillState();
}

class _LiveTeacherCallPillState extends State<_LiveTeacherCallPill> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const int _maxHistoryMessages = 16;
  static const int _silenceAutoSendMs = 1000;
  static const int _calibrationSamples = 3; // 3 x 100ms = 300ms noise floor calibration
  static const int _minVoiceStreak = 2; // 200ms voice streak avoids click false triggers
  static const String _kCloudConsentPref = 'dm_call_cloud_consent_v1';
  static const String _kDeviceConsentPref = 'dm_call_device_consent_v1';
  static final RegExp _arabicRe = RegExp(r'[\u0600-\u06FF]');

  static const Set<String> _germanAbbreviations = {
    'z', 'b', 'd', 'h', 'u', 'a', 'usw', 'bzw', 'ca', 'evtl', 'vgl', 'inkl',
    'nr', 'dr', 'prof', 'hr', 'fr', 'st', 'str', 'mio', 'mrd', 'std', 'min',
    'sek', 'ggf', 'o', 'ä', 's', 'abs', 'bsp', 'etc', 'jhr', 'tel', 'mo', 'di',
    'mi', 'do', 'sa', 'so', 'jan', 'feb', 'apr', 'aug', 'sep', 'okt', 'nov', 'dez',
  };

  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Amplitude>? _ampSub;
  StreamSubscription<String>? _streamSub;
  Completer<void>? _pendingTurn;
  void _finishPendingTurn() {
    final pending = _pendingTurn;
    _pendingTurn = null;
    if (pending != null && !pending.isCompleted) pending.complete();
  }
  Timer? _recordCapTimer;
  Timer? _silenceTimer;
  Timer? _callTimer;
  final ScrollController _subtitleScrollCtrl = ScrollController();

  final List<ChatMessage> _history = [];
  final List<String> _ttsQueue = [];
  int? _drainingEpoch;
  bool _streamDone = false;
  int _turnEpoch = 0;

  String _phase = 'listening'; // listening | thinking | speaking | muted | error
  late String _voiceMode; // 'bilingual' | 'de_DE' | native locale
  bool _muted = false;
  bool _showSubtitles = true;
  bool _slowMode = false;
  bool _isRecordingAudio = false;

  // Adaptive Noise Floor + VAD state (with hysteresis so mid-speech dips never cut the user off)
  int _calibCount = 0;
  double _calibSum = 0.0;
  double _noiseFloorDb = -48.0;
  double _speechThresholdDb = -41.0;
  double _speechKeepThresholdDb = -44.0;
  int _voiceStreak = 0;
  int _speechFrames = 0;
  bool _heardSpeech = false;
  int _silenceElapsedMs = 0;
  double _silenceProgress = 0.0;
  final List<double> _waveLevels = [0.16, 0.22, 0.16, 0.22, 0.16];

  String? _activeRecordPath;
  String _liveTranscript = '';
  String _lastReply = '';
  int _elapsedSec = 0;
  int _emptyRestartCount = 0;
  final _answers = <String>[];
  int _turnCount = 0;
  void _endWithReview() {
    if (!mounted || !widget.controller.isActive) return;
    final samples = _history.where((m) => m.role == 'model').map((m) => m.text).toList();
    callReview(context, widget.appState, _elapsedSec, _turnCount, samples, _answers,level:widget.levelOverride);
    widget.controller.endCall();
  }
  bool _disposed = false;
  bool _processing = false;

  late final AnimationController _pulseCtrl;

  bool get _hasGeminiKey => GeminiService.canUseAudio(widget.appState.aiProviderMode,widget.appState.geminiApiKey) && !GeminiService.isGeminiInCooldown;
  bool _cloudAccepted = false;
  bool _choiceOpen = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (mounted) {
        setState(() {
          _muted = true;
          _phase = 'muted';
        });
      } else {
        _muted = true;
        _phase = 'muted';
      }
      _turnEpoch++;
      _finishPendingTurn();
      _streamSub?.cancel();
      _streamSub = null;
      _processing = false;
      _silenceTimer?.cancel();
      _ttsQueue.clear();
      _stopRecorderQuietly();
      SpeechService().stopListening();
      TtsService().stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context)) {
      _muted = true;
      _phase = 'muted';
      _turnEpoch++;
      _finishPendingTurn();
      _streamSub?.cancel();
      _processing = false;
      _ttsQueue.clear();
      _stopRecorderQuietly();
      SpeechService().stopListening();
      TtsService().stop();
    }
  }

  Future<bool> _chooseInput() async {
    if (_choiceOpen) return false;
    final cloud = _hasGeminiKey && _voiceMode == 'bilingual';
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCloud = prefs.getBool(_kCloudConsentPref) ?? false;
      final savedDevice = prefs.getBool(_kDeviceConsentPref) ?? false;
      if (cloud && savedCloud) {
        _cloudAccepted = true;
        return true;
      }
      if (!cloud && savedDevice) {
        _cloudAccepted = false;
        return true;
      }
    } catch (_) {}
    if (!mounted || _disposed) return false;
    _choiceOpen = true;
    final result = await showDialog<String>(context:context, builder:(ctx)=>AlertDialog(
      title:Text(trUi('خصوصية المكالمة')),
      content:SingleChildScrollView(child:Text([
        if(cloud) trUi('الوضع الثنائي يرسل تسجيل كل دور إلى Google Gemini لفهمه والرد عليه.'),
        trUi('وضع الجهاز يحوّل الكلام لنص وقد يستخدم خدمة النظام الإنترنت. يرسل التطبيق النص وسياق الدرس ونقطة ضعف للمزوّد المختار أو البديل في الوضع التلقائي.'),
      ].join('\n\n'))),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx), child:Text(trUi('إلغاء'))),
        TextButton(onPressed:()=>Navigator.pop(ctx,'device'), child:Text(trUi('التعرف بالجهاز'))),
        if(cloud) FilledButton(onPressed:()=>Navigator.pop(ctx,'cloud'),child:Text(trUi('أوافق على إرسال الصوت'))),
      ],
    ));
    _choiceOpen = false;
    if(!mounted || _disposed) return false;
    if(result == null) { widget.controller.endCall(); return false; }
    _cloudAccepted = result == 'cloud';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_cloudAccepted) {
        await prefs.setBool(_kCloudConsentPref, true);
      } else {
        await prefs.setBool(_kDeviceConsentPref, true);
      }
    } catch (_) {}
    if(!_cloudAccepted && _voiceMode=='bilingual') _voiceMode='de_DE';
    return true;
  }

  @override
  void initState() {
    super.initState();
    _voiceMode = _hasGeminiKey
        ? 'bilingual'
        : AppStrings.speechLocaleForNative(widget.appState.nativeLanguage);
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
    _callTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSec++);
    });
    widget.controller.finishWithReview = _endWithReview;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if(mounted && await _chooseInput() && mounted) await _startCallGreetingAndListen();
    });
  }

  @override
  void dispose() {
    widget.controller.finishWithReview = null;
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _turnEpoch++;
    _callTimer?.cancel();
    _silenceTimer?.cancel();
    _recordCapTimer?.cancel();
    _ampSub?.cancel();
    _finishPendingTurn();
    _streamSub?.cancel();
    _ttsQueue.clear();
    _pulseCtrl.dispose();
    _subtitleScrollCtrl.dispose();
    unawaited(_stopRecorderQuietly().whenComplete(_recorder.dispose));
    SpeechService().stopListening();
    TtsService().stop();
    super.dispose();
  }

  /// Extracts one complete sentence from [buffer] while ignoring German abbreviations
  /// like `z. B.`, `d. h.`, `Dr.`, `Nr.`, `usw.`, and ordinal numbers (`1.`, `24.`).
  static ({String sentence, String rest})? _popCompleteSentence(String buffer) {
    final nlIdx = buffer.indexOf('\n');
    for (int i = 0; i < buffer.length; i++) {
      final ch = buffer[i];
      if (nlIdx == i) {
        final s = buffer.substring(0, i).trim();
        final rest = buffer.substring(i + 1);
        return (sentence: s, rest: rest);
      }
      if (ch == '!' || ch == '?') {
        final hasBoundary = (i + 1 < buffer.length && (buffer[i + 1] == ' ' || buffer[i + 1] == '\n'));
        if (hasBoundary) {
          final s = buffer.substring(0, i + 1).trim();
          final rest = buffer.substring(i + 1).trimLeft();
          return (sentence: s, rest: rest);
        }
      } else if (ch == '.') {
        final hasBoundary = (i + 1 < buffer.length && (buffer[i + 1] == ' ' || buffer[i + 1] == '\n'));
        if (!hasBoundary) continue;
        // Ignore ellipses (...)
        if ((i > 0 && buffer[i - 1] == '.') || (i + 1 < buffer.length && buffer[i + 1] == '.')) continue;

        final before = buffer.substring(0, i);
        final tokenMatch = RegExp(r'([A-Za-zÄÖÜäöüß0-9]+)$').firstMatch(before);
        if (tokenMatch != null) {
          final tok = tokenMatch.group(1)!;
          final lower = tok.toLowerCase();
          // Skip ordinal numbers like "1.", "24." or known German abbreviations ("Dr.", "z.", "B.", "usw.")
          if (RegExp(r'^\d+$').hasMatch(tok)) continue;
          if (_germanAbbreviations.contains(lower)) continue;
          // Skip single-letter initials followed by dot ("d.", "h.", "u.", "a.")
          if (tok.length == 1 && RegExp(r'[A-Za-zÄÖÜäöüß]').hasMatch(tok)) continue;
        }
        final s = buffer.substring(0, i + 1).trim();
        final rest = buffer.substring(i + 1).trimLeft();
        return (sentence: s, rest: rest);
      }
    }
    return null;
  }

  Future<void> _stopRecorderQuietly() async {
    final oldPath = _activeRecordPath;
    _activeRecordPath = null;
    _silenceTimer?.cancel();
    _recordCapTimer?.cancel();
    _recordCapTimer = null;
    await _ampSub?.cancel();
    _ampSub = null;
    _isRecordingAudio = false;
    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (_) {} finally { await _deleteTempAudio(oldPath); }
  }

  Future<void> _deleteTempAudio(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _startCallGreetingAndListen() async {
    if (!widget.appState.hasAnyAiKey) {
      if (mounted) {
        setState(() {
          _phase = 'error';
          _lastReply = trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني من الإعدادات أولاً.');
        });
      }
      return;
    }
    HapticFeedback.mediumImpact();
    await _beginListening();
  }

  Future<void> _beginListening() async {
    if (_disposed || _choiceOpen || _muted || !widget.controller.isActive) return;
    await TtsService().stop();
    if (_voiceMode == 'bilingual' && _hasGeminiKey && !_cloudAccepted && !await _chooseInput()) return;
    if (_disposed || _muted || !widget.controller.isActive) return;
    if (_voiceMode == 'bilingual' && _hasGeminiKey && _cloudAccepted) {
      await _beginBilingualRecording();
    } else {
      await _beginDeviceSttListening();
    }
  }

  /// Records compact AAC/m4a (16kHz mono 24kbps) for bilingual AR+DE Gemini audio understanding
  /// with adaptive room-noise calibration, live 5-bar waveform, and 1.0s silence auto-send.
  Future<void> _beginBilingualRecording() async {
    if (_disposed || _muted || !widget.controller.isActive) return;
    await _stopRecorderQuietly();
    await SpeechService().stopListening();

    bool ok = false;
    try {
      ok = await _recorder.hasPermission();
    } catch (_) {
      ok = false;
    }
    if (_disposed || _muted || !mounted) return;
    if (!ok) {
      setState(() {
        _phase = 'error';
        _lastReply = trUi('تأكد من صلاحية الميكروفون للتحدث مع المدرس.');
      });
      return;
    }

    try {
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/dm_call_turn_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _deleteTempAudio(outPath);
      _activeRecordPath = outPath;

      _calibCount = 0;
      _calibSum = 0.0;
      _noiseFloorDb = -48.0;
      _speechThresholdDb = -41.0;
      _speechKeepThresholdDb = -44.0;
      _voiceStreak = 0;
      _speechFrames = 0;
      _heardSpeech = false;
      _silenceElapsedMs = 0;
      _silenceProgress = 0.0;
      _waveLevels
        ..[0] = 0.16
        ..[1] = 0.22
        ..[2] = 0.16
        ..[3] = 0.22
        ..[4] = 0.16;

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          bitRate: 24000,
          numChannels: 1,
        ),
        path: outPath,
      );
      if (_disposed || _muted || !_cloudAccepted || !widget.controller.isActive || _voiceMode != 'bilingual') {
        await _stopRecorderQuietly();
        await _deleteTempAudio(outPath);
        return;
      }
      _isRecordingAudio = true;
      HapticFeedback.lightImpact();

      if (mounted) {
        setState(() {
          _phase = 'listening';
          _liveTranscript = '';
          _silenceProgress = 0.0;
        });
      }

      _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((amp) {
        if (_disposed || !_isRecordingAudio || _processing) return;
        final db = amp.current.isFinite ? amp.current : -60.0;

        // Step 1: Adaptive ambient noise calibration (~300ms, capped so early speech never lifts floor)
        if (_calibCount < _calibrationSamples) {
          _calibCount++;
          _calibSum += db;
          if (_calibCount == _calibrationSamples) {
            _noiseFloorDb = (_calibSum / _calibrationSamples).clamp(-58.0, -38.0);
            _speechThresholdDb = (_noiseFloorDb + 7.0).clamp(-48.0, -30.0);
            _speechKeepThresholdDb = (_noiseFloorDb + 4.0).clamp(-51.0, -33.0);
          }
        }

        // Update live 5-bar waveform relative to calibrated room floor
        final normLevel = ((db - _noiseFloorDb) / 28.0).clamp(0.14, 1.0);
        _waveLevels.removeAt(0);
        _waveLevels.add(normLevel);

        final isVoice = _heardSpeech
            ? (db > _speechKeepThresholdDb)
            : (db > _speechThresholdDb);
        if (isVoice) {
          _voiceStreak++;
          if (_heardSpeech || _voiceStreak >= _minVoiceStreak) {
            _heardSpeech = true;
            _speechFrames++;
          }
          _silenceElapsedMs = 0;
          _silenceProgress = 0.0;
        } else {
          _voiceStreak = 0;
          if (_heardSpeech) {
            _silenceElapsedMs += 100;
            _silenceProgress = (_silenceElapsedMs / _silenceAutoSendMs).clamp(0.0, 1.0);
          }
        }

        if (mounted) setState(() {});

        if (_heardSpeech && _speechFrames >= 4 && _silenceElapsedMs >= _silenceAutoSendMs) {
          HapticFeedback.mediumImpact();
          _sendRecordedAudioNow();
        }


      });

      _recordCapTimer = Timer(const Duration(seconds: 35), () {
        if (!_disposed && _isRecordingAudio && !_processing) {
          _sendRecordedAudioNow();
        }
      });
    } catch (_) {
      await _stopRecorderQuietly();
      await _beginDeviceSttListening();
    }
  }

  Future<void> _sendRecordedAudioNow() async {
    if (_disposed || _muted || _processing || !_isRecordingAudio) return;
    _processing = true;
    _silenceTimer?.cancel();
    _recordCapTimer?.cancel();
    await _ampSub?.cancel();
    _ampSub = null;
    _isRecordingAudio = false;

    String? path = _activeRecordPath;
    try {
      final stoppedPath = await _recorder.stop();
      if (stoppedPath != null && stoppedPath.isNotEmpty) path = stoppedPath;
    } catch (_) {}

    if (_disposed || !mounted) {
      await _deleteTempAudio(path);
      return;
    }

    if (!_heardSpeech) {
      _processing = false;
      await _deleteTempAudio(path);
      if (mounted) setState(() => _silenceProgress = 0.0);
      if (!_muted && widget.controller.isActive && !_disposed) {
        await Future.delayed(const Duration(milliseconds: 220));
        await _beginListening();
      }
      return;
    }

    Uint8List? bytes;
    try {
      if (path != null) {
        final f = File(path);
        if (await f.exists()) {
          final raw = await f.readAsBytes();
          if (raw.length > 900) bytes = raw;
        }
      }
    } catch (_) {}
    await _deleteTempAudio(path);

    _activeRecordPath = null;
    if (_muted || _disposed || !widget.controller.isActive || _voiceMode != 'bilingual') { _processing=false; return; }
    if (bytes == null) {
      _processing = false;
      if (!_muted && widget.controller.isActive && !_disposed) {
        await _beginListening();
      }
      return;
    }

    await _streamTurn(
      displayUserLabel: trUi('[🎤 سؤال صوتي ثنائي اللغة]'),
      promptText: 'Höre die Sprachnachricht des Lernenden (sie kann Muttersprache und Deutsch mischen) und antworte sofort.',
      audioBytes: bytes,
      audioMimeType: 'audio/mp4',
    );
  }

  Future<void> _beginDeviceSttListening() async {
    if (_disposed || _muted || !widget.controller.isActive) return;
    final ok = await SpeechService().init();
    if (_disposed || _muted || !mounted) return;
    if (!ok) {
      setState(() {
        _phase = 'error';
        _lastReply = trUi('تأكد من صلاحية الميكروفون للتحدث مع المدرس.');
      });
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _phase = 'listening';
      _liveTranscript = '';
      _silenceProgress = 0.0;
    });

    final locale = _voiceMode == 'bilingual'
        ? AppStrings.speechLocaleForNative(widget.appState.nativeLanguage)
        : _voiceMode;

    String latestRecognized = '';
    String lastNonEmpty = '';
    _silenceTimer?.cancel();
    await SpeechService().startListening(
      localeId: locale,
      listenFor: const Duration(seconds: 40),
      pauseFor: const Duration(seconds: 3),
      onError: (errMsg, permanent) {
        if (_disposed || _muted || !widget.controller.isActive || !permanent) return;
        _silenceTimer?.cancel();
        if (mounted) {
          setState(() {
            _muted = true;
            _phase = 'error';
            _lastReply = trUi('تأكد من صلاحية الميكروفون للتحدث مع المدرس.');
          });
        }
      },
      onResult: (txt, isFinal) {
        if (_disposed || _muted || !widget.controller.isActive) return;
        latestRecognized = txt.trim();
        if (latestRecognized.isNotEmpty) _emptyRestartCount = 0;
        if (mounted) setState(() => _liveTranscript = latestRecognized);
        if (isFinal) {
          _silenceTimer?.cancel();
          if (latestRecognized.isNotEmpty && !_processing) {
            _sendSpokenQuestion(latestRecognized);
          } else if (latestRecognized.isEmpty && !_muted && !_processing) {
            _emptyRestartCount++;
            if (_emptyRestartCount >= 3) {
              if (mounted) {
                setState(() {
                  _muted = true;
                  _phase = 'muted';
                });
              }
              return;
            }
            Future.delayed(const Duration(milliseconds: 350), () {
              if (!_disposed && !_muted && !_processing && _phase == 'listening') {
                _beginListening();
              }
            });
          }
          return;
        }
        if (latestRecognized.isNotEmpty && latestRecognized != lastNonEmpty && !_processing) {
          lastNonEmpty = latestRecognized;
          _silenceTimer?.cancel();
          _silenceTimer = Timer(const Duration(milliseconds: _silenceAutoSendMs), () {
            if (!_disposed && !_muted && !_processing && widget.controller.isActive && lastNonEmpty.isNotEmpty) {
              _sendSpokenQuestion(lastNonEmpty);
            }
          });
        }
      },
    );
  }

  Future<void> _sendSpokenQuestion(String question) async {
    if (_disposed || _processing || question.trim().isEmpty) return;
    _silenceTimer?.cancel();
    _processing = true;
    await SpeechService().stopListening();
    HapticFeedback.mediumImpact();
    await _streamTurn(
      displayUserLabel: question.trim(),
      promptText: question.trim(),
    );
  }

  void _autoScrollSubtitle() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_subtitleScrollCtrl.hasClients) {
        _subtitleScrollCtrl.jumpTo(_subtitleScrollCtrl.position.maxScrollExtent);
      }
    });
  }

  /// Streams reply via Gemini SSE, splits cleanly ignoring German abbreviations,
  /// and speaks each sentence immediately using German or Arabic TTS as needed.
  Future<void> _streamTurn({
    required String displayUserLabel,
    required String promptText,
    Uint8List? audioBytes,
    String audioMimeType = 'audio/mp4',
  }) async {
    final int myEpoch = ++_turnEpoch;
    _finishPendingTurn();
    await _streamSub?.cancel();
    if (_disposed || myEpoch != _turnEpoch) return;
    _streamSub = null;
    _ttsQueue.clear();
    _streamDone = false;

    if (mounted) {
      setState(() {
        _phase = 'thinking';
        _silenceProgress = 0.0;
        _liveTranscript = displayUserLabel;
        _lastReply = '';
      });
    }

    final callSystemContext = GeminiService.focusContext(widget.contextProvider());
    final trimmedHistory = _history.length > 6
        ? _history.sublist(_history.length - 6)
        : List<ChatMessage>.from(_history);

    final memory = VoiceTurnText();
    final turnClock = Stopwatch()..start();
    final fullBuf = StringBuffer();
    String sentenceBuf = '';

    void enqueueSentence(String raw) {
      final clean = raw.replaceAll(RegExp(r'[*#`_]'), '').trim();
      if (clean.length < 2) return;
      if(GeminiService.experimentalMetrics && turnClock.isRunning) {
        turnClock.stop();
        GeminiService.firstVoiceMs = turnClock.elapsedMilliseconds;
      }
      _ttsQueue.add(clean);
      if (mounted && _phase != 'speaking') {
        setState(() => _phase = 'speaking');
      }
      _drainTtsQueue(myEpoch);
    }

    try {
      final completer = Completer<void>();
      _pendingTurn = completer;
      _streamSub = widget.appState
          .streamAi(
            mode: GeminiTutorMode.liveCall,
            userText: promptText,
            audioBytes: audioBytes,
            audioMimeType: audioMimeType,
            history: trimmedHistory,
            lessonContext: callSystemContext,
            levelOverride: widget.levelOverride ?? widget.appState.activeLevel,
          )
          .listen(
            (chunk) {
              if (_disposed || myEpoch != _turnEpoch) return;
              final spoken = audioBytes == null ? chunk : memory.add(chunk);
              if (spoken.isEmpty) return;
              fullBuf.write(spoken);
              sentenceBuf += spoken;

              if (mounted) {
                setState(() {
                  _lastReply = fullBuf.toString().trim();
                  if (_phase == 'thinking' && _lastReply.isNotEmpty) {
                    _phase = 'speaking';
                  }
                });
                _autoScrollSubtitle();
              }

              // Abbreviation-safe sentence extraction
              while (true) {
                final res = _popCompleteSentence(sentenceBuf);
                if (res == null) break;
                sentenceBuf = res.rest;
                if (res.sentence.isNotEmpty) enqueueSentence(res.sentence);
              }
            },
            onError: (e) {
              if (!completer.isCompleted) completer.completeError(e);
            },
            onDone: () {
              if (!completer.isCompleted) completer.complete();
            },
            cancelOnError: true,
          );

      await completer.future;
      if (_disposed || myEpoch != _turnEpoch) return;

      final tail = sentenceBuf.trim();
      if (tail.isNotEmpty) {
        enqueueSentence(tail);
      }
      _streamDone = true;

      final finalReply = fullBuf.toString().trim();
      if (finalReply.isNotEmpty) {
        _turnCount++;
        if (audioBytes == null || memory.summary.isNotEmpty) {
          _answers.add(audioBytes == null ? displayUserLabel : memory.summary);
          if (_answers.length > 6) _answers.removeAt(0);
        }
        _history.add(ChatMessage(role: 'user', text: memory.summary.isEmpty ? displayUserLabel : memory.summary, timestamp: DateTime.now()));
        _history.add(ChatMessage(role: 'model', text: finalReply, timestamp: DateTime.now()));
        if (_history.length > _maxHistoryMessages) {
          _history.removeRange(0, _history.length - _maxHistoryMessages);
        }
      }

      if (mounted) {
        setState(() => _lastReply = finalReply);
        _autoScrollSubtitle();
      }

      if (_drainingEpoch != myEpoch && _ttsQueue.isEmpty) {
        _finishSpeakingTurn(myEpoch);
      }
    } catch (e) {
      if (_disposed || myEpoch != _turnEpoch) return;
      _processing = false;
      _ttsQueue.clear();
      if (!mounted) return;
      setState(() {
        _phase = 'error';
        _lastReply = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  static bool _isMostlyArabic(String text) {
    final ar = _arabicRe.allMatches(text).length;
    if (ar < 4) return false;
    final de = RegExp(r'[A-Za-zÄÖÜäöüß]').allMatches(text).length;
    return ar >= de;
  }

  Future<void> _drainTtsQueue(int epoch) async {
    if (_drainingEpoch == epoch) return;
    _drainingEpoch = epoch;
    try {
      while (_ttsQueue.isNotEmpty) {
        if (_disposed || epoch != _turnEpoch) {
          return;
        }
        final nextSentence = _ttsQueue.removeAt(0);
        final rate = _slowMode ? 0.84 : 1.0;
        // Force offline device voice during calls for instant zero-latency single-voice replies.
        if (_isMostlyArabic(nextSentence)) {
          await TtsService().speakArabic(
            nextSentence,
            playbackRate: rate,
            forceDeviceVoice: true,
            awaitCompletion: true,
          );
        } else {
          await TtsService().speak(
            nextSentence,
            playbackRate: rate,
            forceDeviceVoice: true,
            awaitCompletion: true,
          );
        }
      }
    } finally {
      if (_drainingEpoch == epoch) {
        _drainingEpoch = null;
        if (_streamDone && _ttsQueue.isEmpty && epoch == _turnEpoch && !_disposed) {
          _finishSpeakingTurn(epoch);
        }
      }
    }
  }

  Future<void> _finishSpeakingTurn(int epoch) async {
    if (_disposed || epoch != _turnEpoch) return;
    _processing = false;
    if (!_muted && widget.controller.isActive) {
      await Future.delayed(const Duration(milliseconds: 180));
      if (!_disposed && epoch == _turnEpoch && !_muted && widget.controller.isActive) {
        await _beginListening();
      }
    } else if (mounted) {
      setState(() => _phase = 'muted');
    }
  }

  Future<void> _interruptAndSpeak() async {
    _turnEpoch++;
    _processing = false;
    _streamDone = false;
    _ttsQueue.clear();
    _finishPendingTurn();
    await _streamSub?.cancel();
    _streamSub = null;
    await _stopRecorderQuietly();
    await TtsService().stop();
    await SpeechService().stopListening();
    if (!mounted || _disposed) return;
    if (_muted) {
      setState(() => _muted = false);
    }
    await _beginListening();
  }

  Future<void> _sendNowTapped() async {
    if (_voiceMode == 'bilingual' && _isRecordingAudio) {
      _heardSpeech = true;
      HapticFeedback.mediumImpact();
      await _sendRecordedAudioNow();
    } else if (_liveTranscript.trim().isNotEmpty && !_processing) {
      await _sendSpokenQuestion(_liveTranscript.trim());
    }
  }

  Future<void> _repeatSlowly() async {
    if (_lastReply.trim().isEmpty) return;
    final myEpoch = ++_turnEpoch;
    _processing = true;
    _finishPendingTurn();
    await _streamSub?.cancel();
    _streamSub = null;
    _ttsQueue.clear();
    await _stopRecorderQuietly();
    await SpeechService().stopListening();
    if (mounted) setState(() => _phase = 'speaking');
    if (_isMostlyArabic(_lastReply)) {
      await TtsService().speakArabic(_lastReply, playbackRate: 0.85, forceDeviceVoice: true, awaitCompletion: true);
    } else {
      await TtsService().speak(_lastReply, playbackRate: 0.74, forceDeviceVoice: true, awaitCompletion: true);
    }
    if (_disposed || myEpoch != _turnEpoch) return;
    _processing = false;
    if (!_muted && widget.controller.isActive) {
      await _beginListening();
    }
  }

  void _toggleMute() async {
    final next = !_muted;
    setState(() {
      _muted = next;
      if (next) {
        _phase = 'muted';
        _silenceProgress = 0.0;
      }
    });
    if (next) {
      _silenceTimer?.cancel();
      await _stopRecorderQuietly();
      await SpeechService().stopListening();
    } else if (!_processing) {
      await _beginListening();
    }
  }

  void _toggleLang() async {
    final nativeLoc = AppStrings.speechLocaleForNative(widget.appState.nativeLanguage);
    setState(() {
      if (_hasGeminiKey) {
        if (_voiceMode == 'bilingual') {
          _voiceMode = 'de_DE';
        } else if (_voiceMode == 'de_DE') {
          _voiceMode = nativeLoc;
        } else {
          _voiceMode = 'bilingual';
        }
      } else {
        _voiceMode = _voiceMode == nativeLoc ? 'de_DE' : nativeLoc;
      }
    });
    if (!_muted && _phase == 'listening') {
      await _stopRecorderQuietly();
      await SpeechService().stopListening();
      await _beginListening();
    }
  }

  void _saveLastReplyToSrs() {
    if (_lastReply.trim().isEmpty) return;
    final deOnly = GeminiService.extractGermanOnly(_lastReply);
    final toSave = deOnly.isNotEmpty ? deOnly : _lastReply.trim();
    widget.appState.addSentenceToSrs(
      toSave,
      _lastReply.trim(),
      level: widget.levelOverride ?? widget.appState.activeLevel,
    );
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(duration: const Duration(seconds: 2), content: Text(trUi('⭐ تم حفظ الجملة في «جُمَلي المحفوظة» للمراجعة!'))),
    );
  }

  Future<void> _openQuickTextChatSheet() async {
    if (widget.onOpenTextChat != null) {
      widget.controller.endCall();
      widget.onOpenTextChat!();
      return;
    }
    final wasMuted = _muted;
    if (!wasMuted) {
      _turnEpoch++;
      _finishPendingTurn();
      _streamSub?.cancel();
      _streamSub = null;
      _processing = false;
      _silenceTimer?.cancel();
      _ttsQueue.clear();
      await _stopRecorderQuietly();
      await SpeechService().stopListening();
      await TtsService().stop();
      if (mounted) {
        setState(() {
          _muted = true;
          _phase = 'muted';
        });
      }
    }
    if (!mounted) return;
    final inputCtrl = TextEditingController();
    final scrollCtrl = ScrollController();
    final itemKeys = <int, GlobalKey>{};
    bool busy = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          void scrollToMessageStart(int idx) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final k = itemKeys[idx];
              if (k?.currentContext != null) {
                Scrollable.ensureVisible(k!.currentContext!, alignment: 0.05, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
              } else if (scrollCtrl.hasClients) {
                scrollCtrl.animateTo(scrollCtrl.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
              }
            });
          }

          Future<void> sendTxt(String raw) async {
            final q = raw.trim();
            if (q.isEmpty || busy) return;
            inputCtrl.clear();
            setModal(() {
              _history.add(ChatMessage(role: 'user', text: q, timestamp: DateTime.now()));
              busy = true;
            });
            scrollToMessageStart(_history.length - 1);
            try {
              final r = await widget.appState.askAi(
                mode: GeminiTutorMode.explain,
                userText: q,
                history: _history.length > 1 ? _history.sublist(0, _history.length - 1) : const [],
                lessonContext: widget.contextProvider(),
                levelOverride: widget.levelOverride ?? widget.appState.activeLevel,
              );
              if (!ctx.mounted) return;
              setModal(() {
                _history.add(ChatMessage(role: 'model', text: r, timestamp: DateTime.now()));
                _lastReply = r;
                busy = false;
              });
              scrollToMessageStart(_history.length - 1);
            } catch (e) {
              if (!ctx.mounted) return;
              setModal(() {
                _history.add(ChatMessage(role: 'model', text: '⚠️ ${e.toString().replaceFirst('Exception: ', '')}', timestamp: DateTime.now()));
                busy = false;
              });
              scrollToMessageStart(_history.length - 1);
            }
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.68,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(trUi('💬 شات المدرس السريع'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollCtrl,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      itemCount: _history.length,
                      itemBuilder: (_, i) {
                        final m = _history[i];
                        itemKeys[i] ??= GlobalKey();
                        return KeyedSubtree(
                          key: itemKeys[i],
                          child: DmChatMessageView(
                            text: m.text,
                            isUser: m.role == 'user',
                            nativeLanguage: widget.appState.nativeLanguage,
                            forceDeviceVoice: true,
                          ),
                        );
                      },
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  DmChatComposer(
                    controller: inputCtrl,
                    hintText: trUi('اكتب سؤالك للمدرس...'),
                    isSending: busy,
                    onSend: () => sendTxt(inputCtrl.text),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      inputCtrl.dispose();
      scrollCtrl.dispose();
      if (!wasMuted && !_disposed && mounted && widget.controller.isActive) {
        setState(() {
          _muted = false;
          _phase = 'listening';
          _emptyRestartCount = 0;
        });
        _beginListening();
      }
    });
  }

  String _fmtTime(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _modeBadgeLabel() {
    if (_voiceMode == 'bilingual') return '✨ ${widget.appState.nativeLanguage.toUpperCase()}+DE';
    if (_voiceMode == 'de_DE') return '🇩🇪 DE';
    return AppStrings.nativeFlagLabel(widget.appState.nativeLanguage);
  }

  Widget _buildLiveWaveform() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: _waveLevels.map((lvl) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: 3.2,
          height: 5 + lvl * 15,
          margin: const EdgeInsets.symmetric(horizontal: 1.3),
          decoration: BoxDecoration(
            color: _heardSpeech ? const Color(0xFF34D399) : Colors.white38,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusText = switch (_phase) {
      'listening' => _voiceMode == 'bilingual'
          ? (_heardSpeech
              ? trUi('🎙️ بيسمعك...')
              : trUi('🎙️ اتكلم عربي وألماني مع بعض عادي...'))
          : (_liveTranscript.isNotEmpty ? _liveTranscript : trUi('🎙️ بيسمعك الآن... اتكلم عادي')),
      'thinking' => trUi('🤔 المدرس بيفكر في الرد...'),
      'speaking' => trUi('🔊 المدرس بيتكلم (دوس المايك للمقاطعة)'),
      'muted' => trUi('🔇 المايك مكتوم'),
      _ => trUi('⚠️ اضغط المايك للمحاولة تاني'),
    };

    final dotColor = switch (_phase) {
      'listening' => const Color(0xFF10B981),
      'thinking' => Colors.amber,
      'speaking' => Colors.lightBlueAccent,
      'muted' => Colors.grey,
      _ => Colors.redAccent,
    };

    final showSendNow = _phase == 'listening' &&
        ((_voiceMode == 'bilingual' && _isRecordingAudio) || _liveTranscript.trim().isNotEmpty);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showSubtitles && _lastReply.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xF0111827),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF0E9F6E).withOpacity(0.55)),
              boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 4))],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 135),
                    child: SingleChildScrollView(
                      controller: _subtitleScrollCtrl,
                      child: SelectableText(
                        _lastReply,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.48),
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: trUi('إبلاغ عن هذا الرد'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.flag_outlined, color: Colors.white54, size: 17),
                      onPressed: () => AiReport.report(
                        context,
                        aiText: _lastReply,
                        onHide: () => setState(() => _lastReply = ''),
                      ),
                    ),
                    IconButton(
                      tooltip: trUi('احفظ في جُمَلي المحفوظة'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.star_border_rounded, color: Colors.amber, size: 19),
                      onPressed: _saveLastReplyToSrs,
                    ),
                  ],
                ),
              ],
            ),
          ),

        Material(
          elevation: 10,
          borderRadius: BorderRadius.circular(22),
          color: const Color(0xF50F172A),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: dotColor.withOpacity(0.7), width: 1.4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (_phase == 'listening' && _voiceMode == 'bilingual' && _isRecordingAudio)
                      _buildLiveWaveform()
                    else
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dotColor.withOpacity(0.55 + _pulseCtrl.value * 0.45),
                            boxShadow: [BoxShadow(color: dotColor.withOpacity(0.6), blurRadius: 6)],
                          ),
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (showSendNow) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: _sendNowTapped,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0E9F6E),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.send_rounded, color: Colors.white, size: 13),
                              const SizedBox(width: 3),
                              Text(trUi('ابعت فوراً'), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    if (GeminiService.experimentalMetrics)
                      IconButton(
                        icon: const Icon(Icons.analytics_outlined, color: Colors.white70),
                        tooltip: 'Gemini',
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: const Text('Gemini · SSE'),
                            content: Text('Input: ${GeminiService.inputTokens ?? "—"}\n'
                                'Output: ${GeminiService.outputTokens ?? "—"}\n'
                                'First text: ${GeminiService.firstTextMs ?? "—"} ms\n'
                                'TTS queue: ${GeminiService.firstVoiceMs ?? "—"} ms\n'
                                'Measured: ${GeminiService.measured}/${GeminiService.requests}\n'
                                'Σ in/out: ${GeminiService.totalIn}/${GeminiService.totalOut}'),
                          ),
                        ),
                      ),
                    Text(
                      _fmtTime(_elapsedSec),
                      style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                    ),
                  ],
                ),
                if (_phase == 'listening' && _voiceMode == 'bilingual' && _silenceProgress > 0.0) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _silenceProgress,
                      minHeight: 3.5,
                      backgroundColor: Colors.white12,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _pillBtn(
                      icon: Icons.mic_rounded,
                      color: _phase == 'listening' ? const Color(0xFF10B981) : Colors.blueAccent,
                      tooltip: trUi('مقاطعة / اتكلم الآن'),
                      onTap: _interruptAndSpeak,
                    ),
                    _pillBtn(
                      icon: _muted ? Icons.mic_off_rounded : Icons.hearing_rounded,
                      color: _muted ? Colors.orange : Colors.white24,
                      tooltip: _muted ? trUi('إلغاء الكتم') : trUi('كتم المايك'),
                      onTap: _toggleMute,
                    ),
                    InkWell(
                      onTap: _toggleLang,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: _voiceMode == 'bilingual' ? const Color(0xFF0E9F6E).withOpacity(0.45) : Colors.white12,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _modeBadgeLabel(),
                          style: const TextStyle(color: Colors.white, fontSize: 11.2, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    _pillBtn(
                      icon: Icons.slow_motion_video_rounded,
                      color: Colors.white12,
                      tooltip: trUi('كرّر آخر رد ببطء 🐢'),
                      onTap: _repeatSlowly,
                    ),
                    InkWell(
                      onTap: () => setState(() => _slowMode = !_slowMode),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                        decoration: BoxDecoration(
                          color: _slowMode ? Colors.teal.withOpacity(0.45) : Colors.white12,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_slowMode ? '0.85x' : '1.0x', style: const TextStyle(color: Colors.white, fontSize: 11)),
                      ),
                    ),
                    _pillBtn(
                      icon: _showSubtitles ? Icons.subtitles_rounded : Icons.subtitles_off_rounded,
                      color: _showSubtitles ? Colors.teal.withOpacity(0.4) : Colors.white12,
                      tooltip: trUi('إظهار/إخفاء سطر الترجمة'),
                      onTap: () => setState(() => _showSubtitles = !_showSubtitles),
                    ),
                    _pillBtn(
                      icon: Icons.chat_bubble_outline_rounded,
                      color: Colors.white12,
                      tooltip: trUi('فتح الشات الكتابي'),
                      onTap: _openQuickTextChatSheet,
                    ),
                    _pillBtn(
                      icon: Icons.call_end_rounded,
                      color: Colors.redAccent,
                      tooltip: trUi('إنهاء المكالمة'),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        _endWithReview();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _pillBtn({required IconData icon, required Color color, required String tooltip, required VoidCallback onTap}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Icon(icon, color: Colors.white, size: 17),
        ),
      ),
    );
  }
}
