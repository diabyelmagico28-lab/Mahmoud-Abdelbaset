import 'package:disk_space_2/disk_space_2.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import '../models/shadowing_models.dart';
import '../services/ad_service.dart';
import '../services/app_strings.dart';
import '../services/gemini_service.dart';
import '../services/shadowing_audio_service.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/ai_report.dart';

class VideoShadowingScreen extends StatefulWidget {
  final AppState appState;

  const VideoShadowingScreen({super.key, required this.appState});

  @override
  State<VideoShadowingScreen> createState() => _VideoShadowingScreenState();
}

class _VideoShadowingScreenState extends State<VideoShadowingScreen> {
  // Refined Dark Studio Palette
  static const Color _bgDark = Color(0xFF0A0F1E);
  static const Color _surfaceDark = Color(0xFF121A30);
  static const Color _cardDark = Color(0xFF18223D);
  static const Color _accentTeal = Color(0xFF2DD4BF);
  static const Color _accentIndigo = Color(0xFF818CF8);
  static const Color _accentEmerald = Color(0xFF34D399);
  static const Color _accentAmber = Color(0xFFFBBF24);

  // Library state
  final ShadowingAudioService _audioSvc = ShadowingAudioService();
  List<ShadowingSession> _library = [];
  bool _libraryLoading = true;
  String? _libraryError;
  String _selectedSource = 'ALL'; // 'ALL' | 'tatoeba' | 'common_voice' | 'librivox'
  String _selectedLevel = 'ALL'; // 'ALL' | 'A1' | 'A2' | 'B1' | 'B2'
  String _quickFilter = 'ALL'; // 'ALL' | 'CACHED' | 'INCOMPLETE'
  final TextEditingController _libSearchCtrl = TextEditingController();
  String _libQuery = '';
  final Set<String> _cachedSessionIds = {};
  final Map<String, ({int done, int total})> _downloadProgress = {};
  int _cacheSizeBytes = 0;

  // Active mode: 'library' | 'clip_pack' | 'library_track' | 'local' | 'audio'
  String _sourceMode = 'library';
  ShadowingSession? _activeSession;
  String _sessionTitle = 'Audio Shadowing Studio';
  String _mediaKey = '';
  bool _clipCompleted = false;
  bool _trackDownloadError = false;

  // Local Video state
  VideoPlayerController? _localCtrl;
  String? _localPath;

  // Audio player state (shared by clip_pack, library_track, and local MP3)
  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<void>? _completeSub;
  bool _audioReady = false;
  bool _audioPlaying = false;
  Duration _audioPos = Duration.zero;
  Duration _audioDur = Duration.zero;

  // Shared Pro Shadowing Engine State
  static const List<double> _speeds = [0.5, 0.75, 0.85, 1.0, 1.15];
  double _speed = 1.0;
  bool _autoPause = true;
  bool _handsFreeLoop = false;
  bool _handsFreeWaiting = false;
  int _loopToken = 0;
  DateTime? _seekCooldownUntil;
  double? _scrubMs;
  int _targetLoopCount = 3; // 2, 3, 5, 99 (∞)
  int _handsFreeRepeatCount = 0;
  bool _pyramidActive = false;
  int _pyramidStep = 0;
  bool _blindMode = false;
  bool _showTranslation = true;
  int _syncOffsetMs = 0;

  // Subtitles / Cues + Auto-Scroll Controller
  final ScrollController _transcriptScrollCtrl = ScrollController();
  DateTime? _userScrollPauseUntil;
  List<ShadowingCue> _cues = [];
  int _activeIdx = 0;
  bool _cuePausedOnce = false;
  bool _loadingBusy = false;
  String? _statusBanner;

  // Interactive Mic & Accuracy Engine
  bool _listening = false;
  String _spokenText = '';
  List<Map<String, dynamic>> _wordResults = [];
  int _lastAccuracy = -1;
  int _masteredCuesCount = 0;
  int _totalScoreSum = 0;
  int _gradedCount = 0;

  // AI Pronunciation Coach
  bool _coachLoading = false;
  String? _coachAdvice;
  bool _holdToTalk = false;

  // Echo Loop (Hands-free Smart Silence Gap)
  bool _echoLoop = false;
  Timer? _echoTimer;
  int _echoCountdownMs = 0;
  int _echoTotalMs = 0;

  // Record & Compare (A/B Playback)
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _userRecPlayer = AudioPlayer();
  bool _isRecordingUser = false;
  bool _isPlayingAb = false;
  String? _userRecPath;
  int _recCueIdx = -1;
  int _recElapsedSec = 0;
  Timer? _recTimer;

  bool get _isAudioBackedMode =>
      _sourceMode == 'clip_pack' || _sourceMode == 'library_track' || _sourceMode == 'audio';

  @override
  void initState() {
    super.initState();
    _posSub = _audioPlayer.onPositionChanged.listen((p) {
      if (!mounted || !_isAudioBackedMode) return;
      final shouldRebuild = (p - _audioPos).inMilliseconds.abs() >= 250 || p == Duration.zero;
      if (shouldRebuild) {
        setState(() => _audioPos = p);
      } else {
        _audioPos = p;
      }
      if (_sourceMode != 'clip_pack') {
        _handlePositionTick(p);
      }
    });
    _durSub = _audioPlayer.onDurationChanged.listen((d) {
      if (mounted) setState(() => _audioDur = d);
    });
    _stateSub = _audioPlayer.onPlayerStateChanged.listen((st) {
      if (mounted) setState(() => _audioPlaying = st == PlayerState.playing);
    });
    _completeSub = _audioPlayer.onPlayerComplete.listen((_) {
      if (!mounted) return;
      _onAudioComplete();
    });
    _loadLibraryAndCacheInfo();
  }

  @override
  void dispose() {
    _loopToken++;
    if (_mediaKey.isNotEmpty && _sourceMode != 'clip_pack' && _currentPos.inSeconds > 2) {
      widget.appState.saveVideoResume(_mediaKey, _currentPos.inSeconds);
    }
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _completeSub?.cancel();
    _echoTimer?.cancel();
    _recTimer?.cancel();
    _libSearchCtrl.dispose();
    _transcriptScrollCtrl.dispose();
    _localCtrl?.removeListener(_onLocalTick);
    _localCtrl?.dispose();
    _audioPlayer.dispose();
    _userRecPlayer.dispose();
    _recorder.dispose();
    final recPath = _userRecPath;
    if (recPath != null && recPath.isNotEmpty) {
      try {
        final f = File(recPath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    SpeechService().stopListening();
    TtsService().stop();
    super.dispose();
  }

  Future<void> _loadLibraryAndCacheInfo() async {
    setState(() {
      _libraryLoading = true;
      _libraryError = null;
    });
    try {
      final list = await _audioSvc.loadLibrary(lang: widget.appState.nativeLanguage);
      final sizeBytes = await _audioSvc.getCacheSizeBytes();
      final cachedIds = <String>{};
      for (final s in list) {
        if (await _audioSvc.isSessionCached(s)) cachedIds.add(s.id);
      }
      if (!mounted) return;
      setState(() {
        _library = list;
        _cacheSizeBytes = sizeBytes;
        _cachedSessionIds
          ..clear()
          ..addAll(cachedIds);
        _libraryLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _libraryLoading = false;
        _libraryError = trUiFmt('تعذّر تحميل المكتبة الصوتية: {0}', [e]);
      });
    }
  }

  Future<void> _refreshCacheStats() async {
    final sizeBytes = await _audioSvc.getCacheSizeBytes();
    final cachedIds = <String>{};
    for (final s in _library) {
      if (await _audioSvc.isSessionCached(s)) cachedIds.add(s.id);
    }
    if (!mounted) return;
    setState(() {
      _cacheSizeBytes = sizeBytes;
      _cachedSessionIds
        ..clear()
        ..addAll(cachedIds);
    });
  }

  // ==================== PLAYBACK UNIFIED CONTROLS ====================
  Duration get _currentPos {
    if (_sourceMode == 'local') return _localCtrl?.value.position ?? Duration.zero;
    return _audioPos;
  }

  Duration get _syncedPos {
    if (_sourceMode == 'clip_pack') return _audioPos;
    return _currentPos + Duration(milliseconds: _syncOffsetMs);
  }

  Duration get _currentDur {
    if (_sourceMode == 'local') return _localCtrl?.value.duration ?? Duration.zero;
    if (_audioDur > Duration.zero) return _audioDur;
    if (_sourceMode == 'clip_pack' && _cues.isNotEmpty && _activeIdx < _cues.length) {
      return _cues[_activeIdx].end;
    }
    return Duration.zero;
  }

  bool get _isPlaying {
    if (_sourceMode == 'local') return _localCtrl?.value.isPlaying ?? false;
    return _audioPlaying;
  }

  bool get _hasMedia {
    if (_sourceMode == 'local') return _localCtrl != null && _localCtrl!.value.isInitialized;
    if (_isAudioBackedMode) return _audioReady || _activeSession != null;
    return false;
  }

  Future<void> _play() async {
    if (_sourceMode == 'local') {
      await _localCtrl?.play();
      return;
    }
    if (_sourceMode == 'library_track' && !_audioReady && _activeSession != null) {
      await _openLibrarySession(_activeSession!);
      return;
    }
    if (_sourceMode == 'clip_pack' && (!_audioReady || _clipCompleted)) {
      await _playClipCue(_activeIdx);
      return;
    }
    await _audioPlayer.resume();
  }

  Future<void> _pause() async {
    if (_sourceMode == 'local') {
      await _localCtrl?.pause();
    } else {
      await _audioPlayer.pause();
    }
  }

  void _markSeekCooldown([int ms = 650]) {
    _seekCooldownUntil = DateTime.now().add(Duration(milliseconds: ms));
  }

  int _findCueIndexForPosition(Duration pos) {
    if (_cues.isEmpty) return 0;
    for (int i = 0; i < _cues.length; i++) {
      if (pos >= _cues[i].start && pos < _cues[i].end) return i;
    }
    int best = 0;
    for (int i = 0; i < _cues.length; i++) {
      if (_cues[i].start <= pos) {
        best = i;
      } else {
        break;
      }
    }
    return best;
  }

  Future<void> _seekTo(Duration d) async {
    _markSeekCooldown();
    final safe = d < Duration.zero ? Duration.zero : d;
    if (_sourceMode == 'local') {
      await _localCtrl?.seekTo(safe);
    } else if (_audioReady) {
      _clipCompleted = false;
      await _audioPlayer.seek(safe);
    }
  }

  Future<void> _setSpeed(double spd) async {
    setState(() => _speed = spd);
    if (_sourceMode == 'local') {
      await _localCtrl?.setPlaybackSpeed(spd);
    } else {
      await _audioPlayer.setPlaybackRate(spd);
    }
  }

  void _cycleSpeed() {
    final idx = _speeds.indexOf(_speed);
    _setSpeed(_speeds[(idx + 1) % _speeds.length]);
  }

  void _cycleLoopCount() {
    const counts = [2, 3, 5, 99];
    final idx = counts.indexOf(_targetLoopCount);
    setState(() => _targetLoopCount = counts[(idx + 1) % counts.length]);
  }

  void _scrollToActiveCue({bool force = false}) {
    if (_cues.isEmpty) return;
    if (!force && _userScrollPauseUntil != null && DateTime.now().isBefore(_userScrollPauseUntil!)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_transcriptScrollCtrl.hasClients) return;
      final maxExt = _transcriptScrollCtrl.position.maxScrollExtent;
      final target = ((_activeIdx * 72.0) - 42.0).clamp(0.0, maxExt);
      _transcriptScrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _jumpToCue(int idx, {bool autoPlay = true}) async {
    if (_cues.isEmpty) return;
    _loopToken++;
    _handsFreeWaiting = false;
    _cancelEchoTimer();
    final safeIdx = idx.clamp(0, _cues.length - 1);
    setState(() {
      _activeIdx = safeIdx;
      _cuePausedOnce = false;
      _clipCompleted = false;
      _wordResults = [];
      _spokenText = '';
      _lastAccuracy = -1;
      _coachAdvice = null;
      _handsFreeRepeatCount = 0;
      if (_recCueIdx != safeIdx) _userRecPath = null;
    });
    _scrollToActiveCue();
    if (_sourceMode == 'clip_pack') {
      if (autoPlay) {
        await _playClipCue(safeIdx);
      } else {
        setState(() => _audioPos = Duration.zero);
      }
      return;
    }
    await _seekTo(_cues[safeIdx].start);
    if (autoPlay) await _play();
  }

  void _startSpeedPyramid() {
    if (_cues.isEmpty) return;
    setState(() {
      _pyramidActive = true;
      _pyramidStep = 0;
      _autoPause = false;
      _handsFreeLoop = false;
      _statusBanner = trUi('🔺 هرم السرعة: جولة 1/3 (بطيء 0.75x)');
    });
    _setSpeed(0.75);
    _jumpToCue(_activeIdx, autoPlay: true);
  }

  void _onCueBoundaryReached() {
    if (_cues.isEmpty) return;
    final cue = _cues[_activeIdx];

    if (_pyramidActive) {
      if (_pyramidStep == 0) {
        _pyramidStep = 1;
        setState(() => _statusBanner = trUi('🔺 هرم السرعة: جولة 2/3 (طبيعي 1.0x)'));
        _setSpeed(1.0);
        _sourceMode == 'clip_pack' ? _playClipCue(_activeIdx) : _replayTrackCue(cue);
      } else if (_pyramidStep == 1) {
        _pyramidStep = 2;
        setState(() => _statusBanner = trUi('🔺 هرم السرعة: جولة 3/3 (سريع 1.15x)'));
        _setSpeed(1.15);
        _sourceMode == 'clip_pack' ? _playClipCue(_activeIdx) : _replayTrackCue(cue);
      } else {
        setState(() {
          _pyramidActive = false;
          _pyramidStep = 0;
          _statusBanner = trUi('✅ أنهيت هرم السرعة! جرّب تنطق الجملة بالمايك الآن.');
        });
        _setSpeed(1.0);
        if (_sourceMode != 'clip_pack') _pause();
      }
      return;
    }

    if (_handsFreeLoop && !_handsFreeWaiting) {
      _handsFreeWaiting = true;
      final token = ++_loopToken;
      if (_sourceMode != 'clip_pack') _pause();
      final waitSec = ((cue.end - cue.start).inSeconds).clamp(2, 6);
      if (_targetLoopCount == 99 || _handsFreeRepeatCount + 1 < _targetLoopCount) {
        _handsFreeRepeatCount++;
        final label = _targetLoopCount == 99 ? '∞' : '$_handsFreeRepeatCount/$_targetLoopCount';
        setState(() => _statusBanner = trUiFmt('🔁 ردّد الجملة بصوتك ({0})...', [label]));
        Future.delayed(Duration(seconds: waitSec), () {
          if (!mounted || !_handsFreeLoop || token != _loopToken) return;
          _handsFreeWaiting = false;
          if (_sourceMode == 'clip_pack') {
            _playClipCue(_activeIdx);
          } else {
            _replayTrackCue(cue);
          }
        });
      } else if (_activeIdx + 1 < _cues.length) {
        _handsFreeRepeatCount = 0;
        setState(() => _statusBanner = trUi('⏭️ الانتقال تلقائياً للجملة التالية...'));
        Future.delayed(Duration(seconds: waitSec), () {
          if (!mounted || !_handsFreeLoop || token != _loopToken) return;
          _handsFreeWaiting = false;
          if (_activeIdx + 1 < _cues.length) {
            _jumpToCue(_activeIdx + 1, autoPlay: true);
          }
        });
      } else {
        setState(() {
          _handsFreeLoop = false;
          _handsFreeWaiting = false;
          _handsFreeRepeatCount = 0;
        });
      }
      return;
    }

    if (_echoLoop) {
      if (_sourceMode != 'clip_pack') _pause();
      _startEchoGap(cue);
      return;
    }

    if (_autoPause && !_cuePausedOnce) {
      _cuePausedOnce = true;
      if (_sourceMode != 'clip_pack') _pause();
      setState(() => _statusBanner = trUi('⏸️ دورك الآن! دوس المايك وانطق الجملة.'));
      return;
    }

    // Continuous playback in clip_pack advances to the next clip automatically
    if (_sourceMode == 'clip_pack' && !_autoPause && !_pyramidActive && !_handsFreeLoop && !_echoLoop) {
      if (_activeIdx + 1 < _cues.length) {
        _jumpToCue(_activeIdx + 1, autoPlay: true);
      } else {
        setState(() => _statusBanner = trUi('🎉 أنهيت جميع جمل هذا الدرس!'));
        _showSessionSummarySheet();
      }
    }
  }

  Future<void> _replayTrackCue(ShadowingCue cue) async {
    await _seekTo(cue.start);
    await _play();
  }

  void _onAudioComplete() {
    setState(() {
      _audioPlaying = false;
      _clipCompleted = true;
    });
    if (_sourceMode == 'clip_pack') {
      _onCueBoundaryReached();
    }
  }

  void _handlePositionTick(Duration rawPos) {
    final pos = rawPos + Duration(milliseconds: _syncOffsetMs);
    if (_seekCooldownUntil != null && DateTime.now().isBefore(_seekCooldownUntil!)) {
      return;
    }
    if (_cues.isEmpty || _activeIdx >= _cues.length) return;
    final cue = _cues[_activeIdx];

    if ((_pyramidActive || _echoLoop || (_handsFreeLoop && !_handsFreeWaiting) || (_autoPause && !_cuePausedOnce)) &&
        pos >= cue.end &&
        _isPlaying) {
      _onCueBoundaryReached();
      return;
    }

    if (!_autoPause && !_pyramidActive && !_handsFreeLoop && !_echoLoop) {
      for (int i = 0; i < _cues.length; i++) {
        if (pos >= _cues[i].start && pos < _cues[i].end) {
          if (_activeIdx != i) {
            setState(() {
              _activeIdx = i;
              _wordResults = [];
              _spokenText = '';
              _lastAccuracy = -1;
              _coachAdvice = null;
            });
            _scrollToActiveCue();
          }
          break;
        }
      }
    }
  }

  // ==================== OPEN HUMAN-VOICE LIBRARY PLAYBACK ====================
  void _cancelEchoTimer() {
    _echoTimer?.cancel();
    _echoTimer = null;
    if (_echoCountdownMs != 0 || _echoTotalMs != 0) {
      if (mounted) {
        setState(() {
          _echoCountdownMs = 0;
          _echoTotalMs = 0;
        });
      } else {
        _echoCountdownMs = 0;
        _echoTotalMs = 0;
      }
    }
  }

  void _startEchoGap(ShadowingCue cue) {
    _cancelEchoTimer();
    final cueMs = (cue.end - cue.start).inMilliseconds;
    final totalMs = (cueMs * 1.25).round().clamp(2200, 8000);
    final token = ++_loopToken;
    setState(() {
      _echoTotalMs = totalMs;
      _echoCountdownMs = totalMs;
      _statusBanner = trUi('🎙️ دورك دلوقتي — ردّد بصوت عالي!');
    });
    const tickMs = 100;
    _echoTimer = Timer.periodic(const Duration(milliseconds: tickMs), (t) {
      if (!mounted || !_echoLoop || token != _loopToken) {
        t.cancel();
        return;
      }
      final next = _echoCountdownMs - tickMs;
      if (next <= 0) {
        t.cancel();
        _echoTimer = null;
        setState(() {
          _echoCountdownMs = 0;
          _echoTotalMs = 0;
        });
        if (_activeIdx + 1 < _cues.length) {
          _jumpToCue(_activeIdx + 1, autoPlay: true);
        } else {
          setState(() => _echoLoop = false);
          _showSessionSummarySheet();
        }
      } else {
        setState(() => _echoCountdownMs = next);
      }
    });
  }

  Future<void> _removeOffline(ShadowingSession session) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trUi('حذف تنزيل الدرس؟')),
        content: Text(session.titleDe),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(trUi('حذف التنزيل'))),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    try {
      await _audioSvc.removeDownload(session);
    } on FileSystemException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('تعذر حذف التنزيل'))),
      );
    } finally {
      await _refreshCacheStats();
    }
  }

  Future<void> _downloadSessionOffline(ShadowingSession session) async {
    if (_downloadProgress.containsKey(session.id)) return;
    setState(() => _downloadProgress[session.id] = (done: 0, total: session.isClipPack ? session.cues.length : 1));
    final res = await _audioSvc.downloadFullSession(
      session,
      onProgress: (done, total) {
        if (mounted) {
          setState(() => _downloadProgress[session.id] = (done: done, total: total));
        }
      },
    );
    await _refreshCacheStats();
    if (!mounted) return;
    setState(() {
      _downloadProgress.remove(session.id);
      if (res.downloaded >= res.total && res.total > 0) {
        _cachedSessionIds.add(session.id);
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.downloaded >= res.total
              ? trUi('⚡ تم تحميل الدرس كاملاً للتشغيل أوفلاين!')
              : trUiFmt('تم تحميل {0}/{1} مقطع.', [res.downloaded, res.total]),
        ),
        backgroundColor: res.downloaded >= res.total ? _accentEmerald : Colors.orange,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  ({int mastered, int total, int avgBest}) _sessionMastery(ShadowingSession s) {
    final total = s.cues.length;
    if (total == 0) return (mastered: 0, total: 0, avgBest: 0);
    int mastered = 0;
    int sum = 0;
    int scored = 0;
    for (int i = 0; i < total; i++) {
      final sc = widget.appState.videoBestScores['lib_${s.id}_$i'] ?? 0;
      if (sc > 0) {
        sum += sc;
        scored++;
      }
      if (sc >= 75) mastered++;
    }
    return (mastered: mastered, total: total, avgBest: scored > 0 ? (sum ~/ scored) : 0);
  }

  Future<void> _toggleVoiceRecord() async {
    if (_isRecordingUser) {
      _recTimer?.cancel();
      try {
        final path = await _recorder.stop();
        if (!mounted) return;
        setState(() {
          _isRecordingUser = false;
          if (path != null && path.isNotEmpty) {
            _userRecPath = path;
            _recCueIdx = _activeIdx;
          }
          _statusBanner = trUi('✅ تم حفظ تسجيلك! اضغط «قارن» لسماع الأصلي ثم صوتك.');
        });
      } catch (e) {
        if (mounted) {
          setState(() => _isRecordingUser = false);
        }
      }
      return;
    }

    _cancelEchoTimer();
    await _pause();
    await _userRecPlayer.stop();
    await SpeechService().stopListening();
    if (mounted && _listening) setState(() => _listening = false);

    try {
      final ok = await _recorder.hasPermission();
      if (!ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(trUi('تأكد من السماح بصلاحية الميكروفون للتطبيق في إعدادات الجهاز.'))),
          );
        }
        return;
      }
      final tmp = await getTemporaryDirectory();
      final outPath = '${tmp.path}/dm_shadow_rec_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 24000),
        path: outPath,
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _isRecordingUser = true;
        _recElapsedSec = 0;
        _statusBanner = trUi('🔴 جاري تسجيل صوتك... اضغط إيقاف عند الانتهاء.');
      });
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isRecordingUser) return;
        setState(() => _recElapsedSec++);
        if (_recElapsedSec >= 20) _toggleVoiceRecord();
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRecordingUser = false;
          _statusBanner = trUi('⚠️ تعذّر بدء التسجيل الصوتي.');
        });
      }
    }
  }

  Future<void> _playUserRecording() async {
    final path = _userRecPath;
    if (path == null || !File(path).existsSync()) return;
    await _pause();
    await _userRecPlayer.stop();
    await _userRecPlayer.play(DeviceFileSource(path));
  }

  Future<void> _playAbComparison() async {
    final path = _userRecPath;
    if (path == null || !File(path).existsSync() || _cues.isEmpty || _isPlayingAb) return;
    _cancelEchoTimer();
    setState(() {
      _isPlayingAb = true;
      _statusBanner = trUi('🎧 1/2 الصوت الأصلي أولاً...');
    });
    try {
      final cue = _cues[_activeIdx];
      await _userRecPlayer.stop();
      if (_sourceMode == 'clip_pack') {
        await _playClipCue(_activeIdx);
      } else {
        await _replayTrackCue(cue);
      }
      final waitMs = ((cue.end - cue.start).inMilliseconds / _speed).round().clamp(1200, 12000) + 350;
      await Future.delayed(Duration(milliseconds: waitMs));
      if (!mounted || !_isPlayingAb) return;
      await _pause();
      setState(() => _statusBanner = trUi('🗣️ 2/2 والآن تسجيل صوتك للمقارنة...'));
      final done = Completer<void>();
      late StreamSubscription<void> sub;
      sub = _userRecPlayer.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      await _userRecPlayer.play(DeviceFileSource(path));
      await done.future.timeout(const Duration(seconds: 22), onTimeout: () {});
      await sub.cancel();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isPlayingAb = false;
        _statusBanner = trUi('✅ انتهت المقارنة — كرر لو لاحظت فرقاً في النطق أو النغمة!');
      });
    }
  }

  void _showSessionSummarySheet() {
    final avgPct = _gradedCount > 0 ? (_totalScoreSum ~/ _gradedCount) : 0;
    final weakCues = <int>[];
    for (int i = 0; i < _cues.length; i++) {
      final best = widget.appState.videoBestScores['${_mediaKey}_$i'] ?? 0;
      if (best > 0 && best < 75) weakCues.add(i);
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _surfaceDark,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.emoji_events_rounded, color: _accentAmber, size: 28),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trUi('ملخص جلسة الشادوينج'),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white60),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: _cardDark, borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        children: [
                          Text('$_masteredCuesCount / ${_cues.length}', style: const TextStyle(color: _accentEmerald, fontSize: 20, fontWeight: FontWeight.w900)),
                          Text(trUi('جمل متقنة'), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: _cardDark, borderRadius: BorderRadius.circular(14)),
                      child: Column(
                        children: [
                          Text('$avgPct%', style: const TextStyle(color: _accentTeal, fontSize: 20, fontWeight: FontWeight.w900)),
                          Text(trUi('متوسط الدقة'), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (weakCues.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(trUi('جمل تحتاج مراجعة سريعة:'), style: const TextStyle(color: _accentAmber, fontWeight: FontWeight.bold, fontSize: 13.5)),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: ListView(
                    shrinkWrap: true,
                    children: weakCues.take(6).map((idx) {
                      final best = widget.appState.videoBestScores['${_mediaKey}_$idx'] ?? 0;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(_cues[idx].de, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 13)),
                        trailing: Text('$best%', style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
                        onTap: () {
                          Navigator.pop(ctx);
                          _jumpToCue(idx, autoPlay: true);
                        },
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _accentTeal, foregroundColor: _bgDark, padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (weakCues.isNotEmpty) {
                    _jumpToCue(weakCues.first, autoPlay: true);
                  } else {
                    _returnToLibrary();
                  }
                },
                icon: Icon(weakCues.isNotEmpty ? Icons.replay_rounded : Icons.grid_view_rounded),
                label: Text(weakCues.isNotEmpty ? trUi('تدريب على الجمل الصعبة') : trUi('العودة للمكتبة')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _returnToLibrary() async {
    _loopToken++;
    _handsFreeWaiting = false;
    _cancelEchoTimer();
    _recTimer?.cancel();
    if (_isRecordingUser) {
      try {
        await _recorder.stop();
      } catch (_) {}
      _isRecordingUser = false;
    }
    _isPlayingAb = false;
    await _userRecPlayer.stop();
    await SpeechService().stopListening();
    await _pause();
    if (_mediaKey.isNotEmpty && _sourceMode != 'clip_pack' && _currentPos.inSeconds > 2) {
      await widget.appState.saveVideoResume(_mediaKey, _currentPos.inSeconds);
    }
    await _refreshCacheStats();
    if (!mounted) return;
    setState(() {
      _sourceMode = 'library';
      _activeSession = null;
      _listening = false;
      _statusBanner = null;
      _trackDownloadError = false;
      _loadingBusy = false;
    });
  }

  Future<void> _openLibrarySession(ShadowingSession session) async {
    _loopToken++;
    _handsFreeWaiting = false;
    _scrubMs = null;
    await _localCtrl?.pause();
    await _audioPlayer.stop();
    await SpeechService().stopListening();

    setState(() {
      _sourceMode = session.isClipPack ? 'clip_pack' : 'library_track';
      _activeSession = session;
      _sessionTitle = session.title;
      _mediaKey = 'lib_${session.id}';
      _cues = List<ShadowingCue>.from(session.cues);
      _activeIdx = 0;
      _cuePausedOnce = false;
      _clipCompleted = false;
      _audioReady = false;
      _audioPlaying = false;
      _audioPos = Duration.zero;
      _audioDur = Duration.zero;
      _syncOffsetMs = 0;
      _wordResults = [];
      _spokenText = '';
      _lastAccuracy = -1;
      _coachAdvice = null;
      _masteredCuesCount = 0;
      _totalScoreSum = 0;
      _gradedCount = 0;
      _trackDownloadError = false;
      _loadingBusy = true;
      _statusBanner = trUi('⏳ جاري تجهيز الصوت البشري الألماني...');
    });

    if (session.isClipPack) {
      await _playClipCue(0);
      unawaited(_audioSvc.prefetchClipPack(session, startIdx: 1, count: 4));
      return;
    }

    // library_track: download or load cached MP3 atomically
    try {
      final url = session.audioUrl ?? '';
      if (url.isEmpty) throw Exception('Missing audio URL');
      final file = await _audioSvc.getOrDownloadAudio(
        url,
        fallbackUrl: session.fallbackAudioUrl,
        cacheKey: 'track_${session.id}',
      );
      if (!mounted || _activeSession?.id != session.id) return;
      await _audioPlayer.setSource(DeviceFileSource(file.path));
      await _audioPlayer.setPlaybackRate(_speed);
      final resumeSec = widget.appState.videoResumeSeconds[_mediaKey] ?? 0;
      if (resumeSec > 2 && resumeSec < session.durationSec - 3) {
        await _audioPlayer.seek(Duration(seconds: resumeSec));
        _activeIdx = _findCueIndexForPosition(Duration(seconds: resumeSec));
      }
      await _audioPlayer.resume();
      if (!mounted) return;
      setState(() {
        _audioReady = true;
        _loadingBusy = false;
        _trackDownloadError = false;
        _statusBanner = _cachedSessionIds.contains(session.id) ? trUi('محفوظ أوفلاين ⚡') : trUi('⚡ جاهز للتدريب — محفوظ مؤقتاً للتشغيل الفوري!');
      });
    } catch (e) {
      if (!mounted || _activeSession?.id != session.id) return;
      setState(() {
        _audioReady = false;
        _loadingBusy = false;
        _trackDownloadError = true;
        _statusBanner = trUi('⚠️ تعذّر تحميل الصوت. تأكد من الاتصال بالإنترنت واضغط إعادة المحاولة.');
      });
    }
  }

  Future<void> _playClipCue(int idx) async {
    final session = _activeSession;
    if (session == null || !session.isClipPack || idx < 0 || idx >= _cues.length) return;
    final cue = _cues[idx];
    final url = cue.audioUrl;
    if (url == null || url.isEmpty) return;

    setState(() {
      _loadingBusy = true;
      _trackDownloadError = false;
      _clipCompleted = false;
      _statusBanner = trUi('⏳ جاري تحميل مقطع الصوت...');
    });

    try {
      final file = await _audioSvc.getOrDownloadAudio(
        url,
        fallbackUrl: cue.fallbackAudioUrl,
        cacheKey: '${session.id}_$idx',
      );
      if (!mounted || _activeSession?.id != session.id || _activeIdx != idx) return;
      await _audioPlayer.stop();
      await _audioPlayer.setSource(DeviceFileSource(file.path));
      await _audioPlayer.setPlaybackRate(_speed);
      await _audioPlayer.resume();
      if (!mounted) return;
      setState(() {
        _audioReady = true;
        _audioPos = Duration.zero;
        _audioDur = cue.end;
        _loadingBusy = false;
        _statusBanner = _autoPause
            ? trUi('🎧 استمع جيداً ثم ردّد الجملة بالمايك.')
            : null;
      });
      unawaited(_audioSvc.prefetchClipPack(session, startIdx: idx + 1, count: 4));
    } catch (_) {
      if (!mounted || _activeSession?.id != session.id || _activeIdx != idx) return;
      setState(() {
        _audioReady = false;
        _loadingBusy = false;
        _trackDownloadError = true;
        _statusBanner = trUi('⚠️ تعذّر تحميل الصوت. تأكد من الاتصال بالإنترنت واضغط إعادة المحاولة.');
      });
    }
  }

  // ==================== LOCAL VIDEO & AUDIO PICKERS ====================
  void _onLocalTick() {
    final c = _localCtrl;
    if (c == null || !c.value.isInitialized) return;
    _handlePositionTick(c.value.position);
    if (mounted) setState(() {});
  }

  Future<void> _pickLocalVideo() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.video);
    if (res == null || res.files.isEmpty || res.files.first.path == null) return;
    final picked = res.files.first;
    final path = picked.path!;
    final file = File(path);
    final size = await file.length();
    final name = picked.name;

    await _audioPlayer.pause();
    await _localCtrl?.dispose();
    final ctrl = VideoPlayerController.file(file);
    await ctrl.initialize();
    if (!mounted) {
      await ctrl.dispose();
      return;
    }
    ctrl.addListener(_onLocalTick);
    await ctrl.setPlaybackSpeed(_speed);

    final key = '${name}_$size';
    final resumeSec = widget.appState.videoResumeSeconds[key] ?? 0;
    if (resumeSec > 2) await ctrl.seekTo(Duration(seconds: resumeSec));

    final cached = widget.appState.videoTranscriptCache['${key}_${widget.appState.nativeLanguage}'] ??
        widget.appState.videoTranscriptCache[key];
    final loadedCues = cached != null ? _parseCachedTranscript(cached) : <ShadowingCue>[];

    if (!mounted) {
      await ctrl.dispose();
      return;
    }
    _loopToken++;
    _handsFreeWaiting = false;
    _scrubMs = null;
    setState(() {
      _sourceMode = 'local';
      _activeSession = null;
      _mediaKey = key;
      _localCtrl = ctrl;
      _localPath = path;
      _sessionTitle = name;
      _cues = loadedCues;
      _activeIdx = 0;
      _cuePausedOnce = false;
      _wordResults = [];
      _spokenText = '';
      _lastAccuracy = -1;
      _coachAdvice = null;
      _masteredCuesCount = 0;
      _totalScoreSum = 0;
      _gradedCount = 0;
      _statusBanner = cached != null
          ? trUi('✅ تم تحميل التفريغ المحفوظ أوفلاين.')
          : trUi('الفيديو جاهز! المايك شغال حر، أو أرفق .srt / فرّغ بـ Gemini.');
    });
  }

  Future<void> _pickLocalAudio() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'm4a', 'wav', 'aac'],
    );
    if (res == null || res.files.isEmpty || res.files.first.path == null) return;
    final picked = res.files.first;
    final path = picked.path!;
    final name = picked.name;

    await _localCtrl?.pause();
    await _audioPlayer.stop();
    await _audioPlayer.setSource(DeviceFileSource(path));
    await _audioPlayer.setPlaybackRate(_speed);
    if (!mounted) return;
    _loopToken++;
    _handsFreeWaiting = false;
    _scrubMs = null;
    setState(() {
      _sourceMode = 'audio';
      _activeSession = null;
      _mediaKey = 'aud_$name';
      _audioReady = true;
      _audioPlaying = false;
      _audioPos = Duration.zero;
      _audioDur = Duration.zero;
      _sessionTitle = '🎧 $name';
      _cues = [];
      _activeIdx = 0;
      _wordResults = [];
      _spokenText = '';
      _lastAccuracy = -1;
      _coachAdvice = null;
      _masteredCuesCount = 0;
      _totalScoreSum = 0;
      _gradedCount = 0;
      _statusBanner = trUi('🎧 بودكاست جاهز للشادوينج! استخدم المايك الحر أو أرفق ملف .srt.');
    });
  }

  // ==================== SRT / TRANSCRIPT / AI TOOLS ====================
  List<ShadowingCue> _parseCachedTranscript(String raw) {
    final trimmed = raw.trimLeft();
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed) as List<dynamic>;
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(ShadowingCue.fromJson)
            .where((c) => c.de.isNotEmpty)
            .toList();
      } catch (_) {}
    }
    return _parseAiLines(raw);
  }

  Duration _parseSrtTime(String ts) {
    final clean = ts.trim().replaceAll(',', '.');
    final parts = clean.split(':');
    if (parts.length == 3) {
      final h = int.tryParse(parts[0]) ?? 0;
      final m = int.tryParse(parts[1]) ?? 0;
      final sp = parts[2].split('.');
      final s = int.tryParse(sp[0]) ?? 0;
      final ms = sp.length > 1 ? int.tryParse(sp[1].padRight(3, '0').substring(0, 3)) ?? 0 : 0;
      return Duration(hours: h, minutes: m, seconds: s, milliseconds: ms);
    }
    return Duration.zero;
  }

  List<ShadowingCue> _parseSrt(String raw) {
    final cues = <ShadowingCue>[];
    final blocks = raw.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n'));
    for (final b in blocks) {
      final lines = b.trim().split('\n');
      final ti = lines.indexWhere((l) => l.contains('-->'));
      if (ti != -1) {
        final t = lines[ti].split('-->');
        if (t.length == 2) {
          final txt = lines.sublist(ti + 1).join(' ').replaceAll(RegExp(r'<[^>]*>'), '').trim();
          if (txt.isNotEmpty) {
            cues.add(ShadowingCue(start: _parseSrtTime(t[0]), end: _parseSrtTime(t[1]), de: txt));
          }
        }
      }
    }
    if (cues.isEmpty) {
      final plain = raw.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      for (int i = 0; i < plain.length; i++) {
        cues.add(ShadowingCue(
          start: Duration(seconds: i * 5),
          end: Duration(seconds: (i + 1) * 5),
          de: plain[i],
        ));
      }
    }
    return cues;
  }

  List<ShadowingCue> _parseAiLines(String raw) {
    final cues = <ShadowingCue>[];
    for (final line in raw.split('\n').map((e) => e.trim()).where((e) => e.contains('|'))) {
      final p = line.split('|').map((e) => e.trim()).toList();
      if (p.length >= 2) {
        final mmss = p[0].split(':');
        final m = mmss.isNotEmpty ? int.tryParse(mmss[0].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0 : 0;
        final s = mmss.length > 1 ? int.tryParse(mmss[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0 : 0;
        final st = Duration(minutes: m, seconds: s);
        cues.add(ShadowingCue(start: st, end: st + const Duration(seconds: 5), de: p[1], translation: p.length >= 3 ? p[2] : ''));
      }
    }
    for (int i = 0; i + 1 < cues.length; i++) {
      if (cues[i + 1].start > cues[i].start) {
        cues[i] = cues[i].copyWith(end: cues[i + 1].start);
      }
    }
    return cues;
  }

  Future<void> _translateCuesWithAi() async {
    if (_cues.isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات أولاً.'))),
      );
      return;
    }
    final missingIndices = <int>[
      for (int i = 0; i < _cues.length; i++)
        if (_cues[i].translation.trim().isEmpty) i,
    ];
    if (missingIndices.isEmpty) {
      setState(() => _statusBanner = trUi('✅ كل الجمل مترجمة بالفعل!'));
      return;
    }
    final toTranslate = missingIndices.take(240).toList();
    final updated = List<ShadowingCue>.from(_cues);
    int totalTranslated = 0;
    setState(() {
      _loadingBusy = true;
      _statusBanner = trUi('جاري ترجمة الجمل وحفظها محلياً...');
    });
    try {
      for (int offset = 0; offset < toTranslate.length; offset += 40) {
        final batch = toTranslate.skip(offset).take(40).toList();
        if (!mounted) return;
        setState(() {
          _statusBanner = trUiFmt('جاري ترجمة الجمل ({0} / {1})...', [totalTranslated, toTranslate.length]);
        });
        final numbered = List.generate(batch.length, (i) => '${i + 1}|${updated[batch[i]].de}').join('\n');
        final res = await widget.appState.askAi(
          mode: GeminiTutorMode.explain,
          lessonContext: trUi('ترجمة جمل الشادوينج'),
          userText: trUiFmt('ترجم الجمل الألمانية التالية بنفس الترقيم بالضبط (الرقم|الترجمة) بدون أي مقدمات:\n{0}', [numbered]),
        );
        if (!mounted) return;
        for (final line in res.split('\n')) {
          final parts = line.split('|');
          if (parts.length >= 2) {
            final n = int.tryParse(parts[0].replaceAll(RegExp(r'[^0-9]'), ''));
            if (n != null && n >= 1 && n <= batch.length) {
              final cueIdx = batch[n - 1];
              final trText = parts.sublist(1).join('|').trim();
              if (trText.isNotEmpty) {
                updated[cueIdx] = updated[cueIdx].copyWith(translation: trText);
                totalTranslated++;
              }
            }
          }
        }
        setState(() {
          _cues = List<ShadowingCue>.from(updated);
          _showTranslation = true;
        });
      }
      if (_mediaKey.isNotEmpty) {
        final serialized = jsonEncode(updated.map((c) => c.toJson()).toList());
        await widget.appState.saveVideoTranscript('${_mediaKey}_${widget.appState.nativeLanguage}', serialized);
      }
      if (!mounted) return;
      setState(() {
        _statusBanner = trUiFmt('✅ تمت ترجمة {0} جملة وحفظها محلياً للأبد!', [totalTranslated]);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusBanner = trUiFmt('⚠️ تعذر الترجمة: {0}', [e]));
    } finally {
      if (mounted) setState(() => _loadingBusy = false);
    }
  }

  Future<void> _transcribeLocalWithGemini() async {
    if (_localPath == null) return;
    if (widget.appState.geminiApiKey.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini API Key في الإعدادات.'))),
      );
      return;
    }
    setState(() {
      _loadingBusy = true;
      _statusBanner = trUi('جاري تفريغ الفيديو بـ Gemini (سيُحفظ محلياً للأبد)...');
    });
    try {
      final raw = await GeminiService.transcribeVideoWithGemini(
        apiKey: widget.appState.geminiApiKey,
        model: widget.appState.geminiModel,
        videoFilePath: _localPath!,
      );
      await widget.appState.saveVideoTranscript('${_mediaKey}_${widget.appState.nativeLanguage}', raw);
      final parsed = _parseAiLines(raw);
      if (!mounted) return;
      setState(() {
        _cues = parsed;
        _activeIdx = 0;
        _statusBanner = trUiFmt('✅ تم تفريغ وحفظ {0} جملة محلياً!', [parsed.length]);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusBanner = '⚠️ $e');
    } finally {
      if (mounted) setState(() => _loadingBusy = false);
    }
  }

  // ==================== MIC PRONUNCIATION ENGINE ====================
  String _clean(String w) => w.toLowerCase().replaceAll(RegExp(r'[^a-zäöüß0-9]'), '');

  void _gradeSpoken(String target, String spoken) {
    final targetWords = target.split(RegExp(r'\s+')).where((e) => e.trim().isNotEmpty).toList();
    final spokenClean = spoken.split(RegExp(r'\s+')).map(_clean).where((e) => e.isNotEmpty).toList();
    final rem = List<String>.from(spokenClean);
    int okCount = 0;
    final res = <Map<String, dynamic>>[];
    for (final w in targetWords) {
      final c = _clean(w);
      final i = rem.indexOf(c);
      final ok = c.isEmpty || i != -1;
      if (i != -1) rem.removeAt(i);
      if (ok) okCount++;
      res.add({'w': w, 'ok': ok});
    }
    final pct = targetWords.isEmpty ? 0 : ((okCount * 100) ~/ targetWords.length);
    widget.appState.recordVideoBestScore('${_mediaKey}_$_activeIdx', pct);

    setState(() {
      _spokenText = spoken;
      _wordResults = res;
      _lastAccuracy = pct;
      _gradedCount++;
      _totalScoreSum += pct;
    });

    if (pct >= 80) {
      HapticFeedback.mediumImpact();
      SoundService().playCorrect();
      widget.appState.addXp(20, addMinutes: 1);
      setState(() {
        _masteredCuesCount++;
        _statusBanner = trUiFmt('🔥 ممتاز! دقة نطقك {0}% (+20 XP)', [pct]);
      });
      if (_autoPause && _activeIdx + 1 < _cues.length) {
        Future.delayed(const Duration(milliseconds: 1400), () {
          if (mounted && _lastAccuracy >= 80 && _sourceMode != 'library') {
            _jumpToCue(_activeIdx + 1, autoPlay: true);
          }
        });
      }
    } else {
      HapticFeedback.heavyImpact();
      SoundService().playWrong();
      setState(() => _statusBanner = trUiFmt('دقتك {0}% — اضغط على أي كلمة حمراء لسماعها ببطء ثم حاول تاني!', [pct]));
    }
  }

  Future<void> _stopAndGradeMic() async {
    if (!_listening) return;
    await SpeechService().stopListening();
    if (!mounted) return;
    setState(() => _listening = false);
    if (_spokenText.trim().isNotEmpty) {
      if (_cues.isNotEmpty) {
        _gradeSpoken(_cues[_activeIdx].de, _spokenText);
      } else {
        SoundService().playCorrect();
        widget.appState.addXp(10, addMinutes: 1);
        setState(() => _statusBanner = trUi('✅ تم تسجيل جملتك! اضغط "صحّح جملتي بـ AI" لو حابب تصحيح.'));
      }
    }
  }

  Future<void> _startMicListen({bool holdMode = false}) async {
    if (_listening) return;
    await _pause();
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('تأكد من السماح بصلاحية الميكروفون للتطبيق في إعدادات الجهاز.'))),
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _listening = true;
      _spokenText = '';
      _coachAdvice = null;
      _statusBanner = holdMode
          ? trUi('🎙️ استمر بالضغط وتكلم بالألمانية... وأفلت للتقييم فوراً')
          : trUi('🎙️ تكلم بالألمانية براحتك (مهلة صمت 6 ثواني)...');
    });
    await SpeechService().startListening(
      localeId: 'de_DE',
      listenFor: const Duration(seconds: 60),
      pauseFor: Duration(seconds: holdMode ? 15 : 6),
      onResult: (txt, isFinal) {
        if (!mounted) return;
        setState(() => _spokenText = txt);
        if (isFinal) _stopAndGradeMic();
      },
    );
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _stopAndGradeMic();
    } else {
      await _startMicListen(holdMode: false);
    }
  }

  Future<void> _askPronunciationCoach() async {
    final targetText = _cues.isNotEmpty ? _cues[_activeIdx].de : _spokenText.trim();
    if (targetText.isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات.'))),
      );
      return;
    }
    final wrongWords = _wordResults.where((r) => !(r['ok'] as bool)).map((r) => r['w']).join(', ');
    setState(() {
      _coachLoading = true;
      _coachAdvice = null;
    });
    try {
      final prompt = _cues.isEmpty
          ? trUiFmt('سمعت جملة ألمانية وردّدتها وطلعت معايا كده: "{0}". صححلي القواعد والنطق واقترحلي الصيغة الطبيعية الصحيحة.', [targetText])
          : trUiFmt('اشرحلي إزاي أنطق الجملة دي صح، وقسّم الكلمات الصعبة لمقاطع صوتية ووضّح مخارج الحروف:\nالجملة: "{0}"{1}', [
              targetText,
              wrongWords.isNotEmpty ? trUiFmt('\nالكلمات التي أخطأت فيها: {0}', [wrongWords]) : '',
            ]);
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.explain,
        lessonContext: trUi('مدرب النطق والشادوينج (Shadowing Coach)'),
        userText: prompt,
      );
      if (!mounted) return;
      setState(() => _coachAdvice = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _coachAdvice = trUiFmt('تعذر الاتصال بالمدرب: {0}', [e]));
    } finally {
      if (mounted) setState(() => _coachLoading = false);
    }
  }

  // ==================== SHEETS & HELPERS ====================
  Future<void> _openExternalUrl(String url) async {
    try {
      final uri = attributionUri(url);
      if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Show the same visible failure as for a missing browser.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تعذر فتح رابط المصدر'))));
    }
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _fmtBytes(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'A1':
        return _accentEmerald;
      case 'A2':
        return _accentTeal;
      case 'B1':
        return _accentIndigo;
      case 'B2':
        return _accentAmber;
      default:
        return _accentTeal;
    }
  }

  Color _sourceColor(String source) {
    switch (source) {
      case 'tatoeba':
        return _accentEmerald;
      case 'common_voice':
        return _accentIndigo;
      case 'librivox':
        return _accentAmber;
      default:
        return _accentTeal;
    }
  }

  IconData _sourceIcon(String source) {
    switch (source) {
      case 'tatoeba':
        return Icons.record_voice_over_rounded;
      case 'common_voice':
        return Icons.graphic_eq_rounded;
      case 'librivox':
        return Icons.menu_book_rounded;
      default:
        return Icons.headphones_rounded;
    }
  }

  String _sourceLabel(String source) {
    switch (source) {
      case 'tatoeba':
        return 'Tatoeba';
      case 'common_voice':
        return 'Common Voice';
      case 'librivox':
        return 'LibriVox';
      default:
        return trUi('ملف محلي');
    }
  }

  void _showWordLookupSheet(String rawWord) {
    final vocab = widget.appState.lookupWord(rawWord);
    TtsService().speak(rawWord, slow: true);
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheetCtx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    vocab != null ? vocab.fullGerman : rawWord,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.volume_up_rounded, color: _accentTeal),
                  onPressed: () => TtsService().speak(vocab?.fullGerman ?? rawWord),
                ),
                IconButton(
                  icon: const Icon(Icons.slow_motion_video_rounded, color: _accentIndigo),
                  onPressed: () => TtsService().speak(vocab?.fullGerman ?? rawWord, playbackRate: 0.75),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              vocab != null ? '${vocab.arabic}  (${vocab.level})' : trUi('اضغط السماعة للاستماع لنطق الكلمة ببطء وتكرارها.'),
              style: const TextStyle(color: Colors.white70, fontSize: 16),
            ),
            if (vocab != null) ...[
              const SizedBox(height: 8),
              Text(vocab.exampleDe, textDirection: TextDirection.ltr, style: const TextStyle(color: _accentTeal, fontSize: 14)),
              Text(vocab.exampleAr, style: const TextStyle(color: Colors.white60, fontSize: 13)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  await widget.appState.addSentenceToSrs(
                    vocab?.fullGerman ?? rawWord,
                    vocab?.arabic ?? trUi('كلمة من الشادوينج'),
                    level: _activeSession?.level ?? widget.appState.activeLevel,
                  );
                  if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(trUiFmt('⭐ تم حفظ "{0}" في المراجعة اليومية (SRS)!', [rawWord]))),
                    );
                  }
                },
                icon: const Icon(Icons.star_rounded, color: _accentAmber),
                label: Text(trUi('حفظ في SRS')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAttributionSheet({ShadowingSession? focusSession}) {
    final activeCue = (focusSession != null && focusSession.id == _activeSession?.id &&
        _activeIdx >= 0 && _activeIdx < _cues.length) ? _cues[_activeIdx] : null;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(Icons.verified_user_rounded, color: _accentEmerald, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trUi('المصادر الصوتية والتراخيص المفتوحة'),
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  trUi('هنا بيانات المصدر والمتحدث والترخيص المسجّلة لكل درس صوتي.'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
                ),
                if (focusSession != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _cardDark,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _sourceColor(focusSession.source).withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(trUi('الدرس الحالي'), style: TextStyle(color: _sourceColor(focusSession.source), fontSize: 11.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(focusSession.titleDe, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(
                          '${trUi('المتحدث / المصدر')}: ${(focusSession.isClipPack && activeCue?.speaker != null) ? activeCue!.speaker! : focusSession.speaker}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        Text(
                          '${trUi('الرخصة')}: ${activeCue?.license ?? focusSession.license}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: () => _openExternalUrl(
                                (focusSession.isClipPack && activeCue?.sourceUrl != null && activeCue!.sourceUrl!.isNotEmpty)
                                    ? activeCue.sourceUrl!
                                    : focusSession.sourceUrl,
                              ),
                              icon: const Icon(Icons.open_in_new_rounded, size: 15, color: _accentTeal),
                              label: Text(trUi('صفحة المصدر'), style: const TextStyle(color: _accentTeal, fontSize: 12)),
                            ),
                            if (focusSession.isClipPack && activeCue?.speakerUrl != null)
                              TextButton.icon(
                                onPressed: () => _openExternalUrl(activeCue!.speakerUrl!),
                                icon: const Icon(Icons.person_outline, size: 15, color: _accentTeal),
                                label: Text(trUi('المتحدث / المصدر'), style: const TextStyle(color: _accentTeal, fontSize: 12)),
                              ),
                            TextButton.icon(
                              onPressed: () => _openExternalUrl(focusSession.licenseUrl),
                              icon: const Icon(Icons.gavel_rounded, size: 15, color: _accentAmber),
                              label: Text(trUi('نص الرخصة'), style: const TextStyle(color: _accentAmber, fontSize: 12)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _attributionRow(
                  color: _accentEmerald,
                  icon: Icons.record_voice_over_rounded,
                  title: 'Tatoeba (CC BY 4.0)',
                  desc: trUi('جمل يومية ألمانية مسجّلة بصوت ناطقين أصليين (MisterTrouser وYeti) — تم اختيار رخصة CC BY 4.0 فقط واستبعاد أي ترخيص غير تجاري.'),
                  url: 'https://tatoeba.org/en/downloads',
                ),
                const SizedBox(height: 8),
                _attributionRow(
                  color: _accentIndigo,
                  icon: Icons.graphic_eq_rounded,
                  title: 'Mozilla Common Voice (CC0 1.0)',
                  desc: trUi('تسجيلات مفتوحة ملك عام من متطوعين ناطقين بالألمانية لتدريب الأذن على لهجات وسرعات طبيعية.'),
                  url: 'https://commonvoice.mozilla.org/de',
                ),
                const SizedBox(height: 8),
                _attributionRow(
                  color: _accentAmber,
                  icon: Icons.menu_book_rounded,
                  title: 'LibriVox & Internet Archive (Public Domain)',
                  desc: trUi('حكايات ألمانية بصوت متطوعين. راجع بيانات كل تسجيل في صفحة المصدر.'),
                  url: 'https://archive.org/details/kinder_und_hausmaerchen_2003_librivox',
                ),
                const Divider(color: Colors.white12, height: 24),
                Row(
                  children: [
                    const Icon(Icons.storage_rounded, color: _accentTeal, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        trUiFmt('الكاش الصوتي المحفوظ: {0}', [_fmtBytes(_cacheSizeBytes)]),
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _cacheSizeBytes == 0
                          ? null
                          : () async {
                              await _audioSvc.clearCache();
                              await _refreshCacheStats();
                              setSheetState(() {});
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(trUi('✅ تم مسح الكاش الصوتي المؤقت.'))),
                                );
                              }
                            },
                      icon: const Icon(Icons.delete_outline_rounded, size: 17, color: Colors.redAccent),
                      label: Text(trUi('مسح الكاش'), style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _attributionRow({
    required Color color,
    required IconData icon,
    required String title,
    required String desc,
    required String url,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: color.withValues(alpha: 0.16),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 3),
                Text(desc, style: const TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.4)),
              ],
            ),
          ),
          IconButton(
            tooltip: trUi('فتح الرابط'),
            icon: const Icon(Icons.open_in_new_rounded, size: 16, color: Colors.white54),
            onPressed: () => _openExternalUrl(url),
          ),
        ],
      ),
    );
  }

  void _showSubtitlesToolsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(trUi('📝 أدوات الترجمة والتزامن'), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              if (_sourceMode != 'clip_pack') ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _syncOffsetMs -= 500);
                        setSheetState(() {});
                      },
                      child: Text(trUi('-0.5s تزامن')),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        '${(_syncOffsetMs / 1000).toStringAsFixed(1)}s',
                        style: const TextStyle(color: _accentTeal, fontWeight: FontWeight.bold),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _syncOffsetMs += 500);
                        setSheetState(() {});
                      },
                      child: Text(trUi('+0.5s تزامن')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (_sourceMode == 'local' || _sourceMode == 'audio') ...[
                ListTile(
                  leading: const Icon(Icons.subtitles_rounded, color: _accentTeal),
                  title: Text(trUi('إرفاق ملف ترجمة .srt أوفلاين'), style: const TextStyle(color: Colors.white)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['srt', 'txt']);
                    if (res != null && res.files.isNotEmpty && res.files.first.path != null) {
                      final raw = await File(res.files.first.path!).readAsString();
                      if (!mounted) return;
                      setState(() {
                        _cues = _parseSrt(raw);
                        _activeIdx = 0;
                        _statusBanner = trUiFmt('✅ تم تحميل {0} جملة من ملف .srt', [_cues.length]);
                      });
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.paste_rounded, color: _accentIndigo),
                  title: Text(trUi('لصق نص ألماني للتدريب'), style: const TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    final ctrl = TextEditingController();
                    showDialog(
                      context: context,
                      builder: (dCtx) => AlertDialog(
                        title: Text(trUi('لصق النص الألماني')),
                        content: TextField(controller: ctrl, maxLines: 6, textDirection: TextDirection.ltr),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(dCtx), child: Text(trUi('إلغاء'))),
                          FilledButton(
                            onPressed: () {
                              setState(() {
                                _cues = _parseSrt(ctrl.text);
                                _activeIdx = 0;
                              });
                              Navigator.pop(dCtx);
                            },
                            child: Text(trUi('تأكيد')),
                          ),
                        ],
                      ),
                    ).whenComplete(ctrl.dispose);
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.translate_rounded, color: _accentAmber),
                title: Text(trUi('ترجمة أي جمل ناقصة بـ AI (وحفظها محلياً)'), style: const TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  _translateCuesWithAi();
                },
              ),
              if (_sourceMode == 'local' && _localPath != null)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_rounded, color: Colors.purpleAccent),
                  title: Text(trUi('استخراج النص من الفيديو المحلي بـ Gemini (≤15MB)'), style: const TextStyle(color: Colors.white)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _transcribeLocalWithGemini();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showVaultSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceDark,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trUiFmt('⭐ بنك الجمل الصعبة ({0})', [widget.appState.shadowingVault.length]),
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (widget.appState.shadowingVault.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  trUi('اضغط على نجمة ⭐ بجانب أي جملة صعبة لحفظها هنا أو تحويلها لبطاقات المراجعة الذكية SRS.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white60),
                ),
              )
            else
              SizedBox(
                height: 300,
                child: ListView.builder(
                  itemCount: widget.appState.shadowingVault.length,
                  itemBuilder: (_, i) {
                    final item = widget.appState.shadowingVault[i];
                    return ListTile(
                      title: Text(item['de'] ?? '', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white)),
                      subtitle: Text(item['ar'] ?? '', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: trUi('أضف للمراجعة الذكية SRS'),
                            icon: const Icon(Icons.add_card_rounded, color: _accentIndigo),
                            onPressed: () {
                              widget.appState.exportVaultSentenceToSrs(item['de'] ?? '', item['ar'] ?? '');
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(trUi('✅ تمت إضافة الجملة إلى بطاقات المراجعة الذكية SRS!'))),
                              );
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.volume_up_rounded, color: _accentTeal),
                            onPressed: () => TtsService().speak(item['de'] ?? ''),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ==================== BUILD ====================
  @override
  Widget build(BuildContext context) {
    return AdPassGateWidget(
      appState: widget.appState,
      sectionKey: AdService.passShadowing,
      sectionTitleAr: trUi('استوديو الشادوينج'),
      benefitDescriptionAr: trUi('استمتع باستوديو الشادوينج بالأصوات الألمانية الحقيقية (Tatoeba وCommon Voice وLibriVox) مع الكاريوكي والمايك لمدة 3 ساعات بدون إعلانات.'),
      icon: Icons.graphic_eq_rounded,
      child: Theme(
        data: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: _bgDark,
          colorScheme: const ColorScheme.dark(primary: _accentTeal, secondary: _accentIndigo),
        ),
        child: PopScope(
          canPop: _sourceMode == 'library',
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _sourceMode != 'library') {
              _returnToLibrary();
            }
          },
          child: _sourceMode == 'library' ? _buildLibraryView(context) : _buildPlayerView(context),
        ),
      ),
    );
  }

  // ==================== VIEW A: LUXURY LIBRARY BROWSER ====================
  Widget _buildLibraryView(BuildContext context) {
    final filtered = _library.where((s) {
      if (_selectedSource != 'ALL' && s.source != _selectedSource) return false;
      if (_selectedLevel != 'ALL' && s.level != _selectedLevel) return false;
      if (_quickFilter == 'CACHED' && !_cachedSessionIds.contains(s.id)) return false;
      if (_quickFilter == 'INCOMPLETE') {
        final m = _sessionMastery(s);
        if (m.total > 0 && m.mastered >= m.total) return false;
      }
      final q = _libQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hay = '${s.title} ${s.titleDe} ${s.topic} ${s.speaker}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    final countTat = _library.where((s) => s.source == 'tatoeba').length;
    final countCv = _library.where((s) => s.source == 'common_voice').length;
    final countLv = _library.where((s) => s.source == 'librivox').length;

    return Scaffold(
      backgroundColor: _bgDark,
      appBar: AppBar(
        backgroundColor: _bgDark,
        elevation: 0,
        title: Text(trUi('استوديو الشادوينج الصوتي'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: trUi('إدارة التنزيلات'),
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: _library.isEmpty || _downloadProgress.isNotEmpty ? null : () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => _LessonDownloads(_library)));
              if (mounted) await _refreshCacheStats();
            },
          ),
          IconButton(
            tooltip: trUi('المصادر والتراخيص وكاش الصوتيات'),
            icon: const Icon(Icons.verified_user_outlined, color: _accentEmerald),
            onPressed: () => _showAttributionSheet(),
          ),
          IconButton(
            tooltip: trUi('بنك الجمل الصعبة'),
            icon: const Icon(Icons.star_rounded, color: _accentAmber),
            onPressed: _showVaultSheet,
          ),
        ],
      ),
      body: _libraryLoading
          ? const Center(child: CircularProgressIndicator(color: _accentTeal))
          : _libraryError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 48, color: Colors.white54),
                        const SizedBox(height: 12),
                        Text(_libraryError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: _accentTeal, foregroundColor: _bgDark),
                          onPressed: _loadLibraryAndCacheInfo,
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(trUi('إعادة المحاولة')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  children: [
                    // Hero Banner Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF152347), Color(0xFF0E1B33)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: _accentTeal.withValues(alpha: 0.28)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [_accentTeal, _accentIndigo]),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(Icons.graphic_eq_rounded, color: _bgDark, size: 26),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      trUi('أصوات ألمان حقيقية 100%'),
                                      style: const TextStyle(color: Colors.white, fontSize: 17.5, fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      trUiFmt('{0} درساً منسقاً • بث مباشر + كاش تلقائي', [_library.length]),
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            trUi('اختر جمل يومية من Tatoeba أو لهجات أصلية من Common Voice أو حكايات الأخوين جريم من LibriVox، وتدرّب بالكاريوكي الحي وتقييم المايك.'),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: _pickLocalVideo,
                                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                                  label: Text(trUi('فيديو الهاتف'), style: const TextStyle(fontSize: 12.5)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _accentTeal,
                                    side: BorderSide(color: _accentTeal.withValues(alpha: 0.45)),
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: _pickLocalAudio,
                                  icon: const Icon(Icons.podcasts_rounded, size: 17),
                                  label: Text(trUi('ملف MP3'), style: const TextStyle(fontSize: 12.5)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Source Filter Cards
                    SizedBox(
                      height: 66,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _sourceCard(
                            keyVal: 'ALL',
                            title: trUi('الكل'),
                            subtitle: trUiFmt('{0} درس', [_library.length]),
                            icon: Icons.apps_rounded,
                            color: _accentTeal,
                          ),
                          _sourceCard(
                            keyVal: 'tatoeba',
                            title: 'Tatoeba',
                            subtitle: trUiFmt('{0} حزمة يومية', [countTat]),
                            icon: Icons.record_voice_over_rounded,
                            color: _accentEmerald,
                          ),
                          _sourceCard(
                            keyVal: 'common_voice',
                            title: 'Common Voice',
                            subtitle: trUiFmt('{0} جلسة لهجات', [countCv]),
                            icon: Icons.graphic_eq_rounded,
                            color: _accentIndigo,
                          ),
                          _sourceCard(
                            keyVal: 'librivox',
                            title: 'LibriVox',
                            subtitle: trUiFmt('{0} حكايات', [countLv]),
                            icon: Icons.menu_book_rounded,
                            color: _accentAmber,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // CEFR Level Filter Pills (strictly using 'ALL' sentinel!)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ['ALL', 'A1', 'A2', 'B1', 'B2'].map((lvl) {
                          final active = _selectedLevel == lvl;
                          final c = lvl == 'ALL' ? _accentTeal : _levelColor(lvl);
                          return Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ChoiceChip(
                              label: Text(
                                lvl == 'ALL' ? trUi('الكل') : lvl,
                                style: TextStyle(
                                  color: active ? _bgDark : Colors.white70,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                ),
                              ),
                              selected: active,
                              selectedColor: c,
                              backgroundColor: _surfaceDark,
                              side: BorderSide(color: active ? c : Colors.white12),
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _selectedLevel = lvl),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Library Search + Quick Offline/Incomplete Filters
                    TextField(
                      controller: _libSearchCtrl,
                      onChanged: (v) => setState(() => _libQuery = v),
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _surfaceDark,
                        prefixIcon: const Icon(Icons.search_rounded, color: _accentTeal, size: 19),
                        suffixIcon: _libQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                                onPressed: () {
                                  _libSearchCtrl.clear();
                                  setState(() => _libQuery = '');
                                },
                              )
                            : null,
                        hintText: trUi('ابحث في دروس الشادوينج...'),
                        hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final qf in [
                            ('ALL', trUi('الكل')),
                            ('CACHED', trUi('محفوظ أوفلاين ⚡')),
                            ('INCOMPLETE', trUi('غير مكتمل')),
                          ])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(
                                label: Text(
                                  qf.$2,
                                  style: TextStyle(
                                    color: _quickFilter == qf.$1 ? _bgDark : Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                selected: _quickFilter == qf.$1,
                                selectedColor: _accentEmerald,
                                backgroundColor: _surfaceDark,
                                side: BorderSide(color: _quickFilter == qf.$1 ? _accentEmerald : Colors.white12),
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() => _quickFilter = qf.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Session Cards
                    if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Text(
                            trUi('لا توجد دروس مطابقة لهذا الفلتر.'),
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ),
                      )
                    else
                      ...filtered.map(_buildSessionCard),

                    const SizedBox(height: 10),
                    // Attribution Footer Button
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _showAttributionSheet(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: _surfaceDark,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.verified_user_rounded, color: _accentEmerald, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                trUiFmt('المصادر والتراخيص المفتوحة • الكاش: {0}', [_fmtBytes(_cacheSizeBytes)]),
                                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 15),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _sourceCard({
    required String keyVal,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    final active = _selectedSource == keyVal;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _selectedSource = keyVal),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.18) : _surfaceDark,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: active ? color : Colors.white12, width: active ? 1.4 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: color.withValues(alpha: active ? 0.28 : 0.14),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 9),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: active ? Colors.white : Colors.white70, fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(subtitle, style: TextStyle(color: active ? color : Colors.white54, fontSize: 10.5)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSessionCard(ShadowingSession s) {
    final lc = _levelColor(s.level);
    final sc = _sourceColor(s.source);
    final isCached = _cachedSessionIds.contains(s.id);
    final dl = _downloadProgress[s.id];
    final mastery = _sessionMastery(s);
    final ratio = mastery.total > 0 ? (mastery.mastered / mastery.total).clamp(0.0, 1.0) : 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: _surfaceDark,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _openLibrarySession(s),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Level badge
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: lc.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: lc.withValues(alpha: 0.5)),
                      ),
                      child: Center(
                        child: Text(s.level, style: TextStyle(color: lc, fontWeight: FontWeight.w900, fontSize: 14)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.title,
                            style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold, height: 1.25),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            s.titleDe,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(color: _accentTeal, fontSize: 12.2, fontWeight: FontWeight.w600),
                          ),
                          if (s.topic.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(s.topic, style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: _accentTeal.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: _accentTeal, size: 22),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _miniTag(icon: _sourceIcon(s.source), label: _sourceLabel(s.source), color: sc),
                    _miniTag(icon: Icons.verified_outlined, label: s.license, color: Colors.white70),
                    _miniTag(icon: Icons.format_list_numbered_rounded, label: trUiFmt('{0} جملة', [s.cues.length]), color: Colors.white60),
                    _miniTag(icon: Icons.timer_outlined, label: s.durationLabel, color: _accentTeal),
                    if (isCached)
                      InkWell(
                        onTap: () => _removeOffline(s),
                        child: _miniTag(icon: Icons.delete_outline, label: trUi('محفوظ'), color: _accentEmerald),
                      )
                    else if (dl != null)
                      _miniTag(icon: Icons.downloading_rounded, label: '${dl.done}/${dl.total}', color: _accentAmber)
                    else
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _downloadSessionOffline(s),
                        child: _miniTag(icon: Icons.download_rounded, label: trUi('تحميل'), color: _accentTeal),
                      ),
                  ],
                ),
                if (mastery.mastered > 0 || mastery.avgBest > 0) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 5,
                            backgroundColor: Colors.white12,
                            color: mastery.mastered >= mastery.total ? _accentEmerald : _accentTeal,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${mastery.mastered}/${mastery.total}${mastery.avgBest > 0 ? ' • ${mastery.avgBest}%' : ''}',
                        style: TextStyle(
                          color: mastery.mastered >= mastery.total ? _accentEmerald : Colors.white70,
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniTag({required IconData icon, required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: color, fontSize: 10.8, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // ==================== VIEW B: ACTIVE PRO SHADOWING STAGE ====================
  Widget _buildPlayerView(BuildContext context) {
    final activeCue = (_cues.isNotEmpty && _activeIdx < _cues.length) ? _cues[_activeIdx] : null;
    final avgPct = _gradedCount > 0 ? (_totalScoreSum ~/ _gradedCount) : 0;
    final videoBookmarks = widget.appState.videoBookmarks[_mediaKey] ?? [];
    final bestForCue = widget.appState.videoBestScores['${_mediaKey}_$_activeIdx'] ?? 0;
    final sess = _activeSession;

    return Scaffold(
      backgroundColor: _bgDark,
      appBar: AppBar(
        backgroundColor: _bgDark,
        elevation: 0,
        leading: IconButton(
          tooltip: trUi('العودة لمكتبة الشادوينج'),
          icon: const Icon(Icons.arrow_back_rounded, color: _accentTeal),
          onPressed: _returnToLibrary,
        ),
        title: Text(
          _sessionTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_hasMedia && _mediaKey.isNotEmpty && _sourceMode != 'clip_pack')
            IconButton(
              tooltip: trUi('حفظ علامة مرجعية عند هذه الثانية'),
              icon: const Icon(Icons.bookmark_add_outlined, color: _accentIndigo),
              onPressed: () {
                widget.appState.addVideoBookmark(_mediaKey, _currentPos.inSeconds);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(trUiFmt('🔖 تم حفظ علامة عند {0}', [_fmt(_currentPos)])),
                    duration: const Duration(seconds: 1),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: trUi('المصادر والتراخيص وكاش الصوتيات'),
            icon: const Icon(Icons.verified_user_outlined, color: _accentEmerald),
            onPressed: () => _showAttributionSheet(focusSession: sess),
          ),
          IconButton(
            tooltip: trUi('بنك الجمل الصعبة'),
            icon: const Icon(Icons.star_rounded, color: _accentAmber),
            onPressed: _showVaultSheet,
          ),
          IconButton(
            tooltip: trUi('أدوات الترجمة والتزامن'),
            icon: const Icon(Icons.subtitles_rounded, color: _accentTeal),
            onPressed: _showSubtitlesToolsSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. MEDIA STAGE (Local 16:9 video OR Sleek Native Audio Stage Card)
          if (_sourceMode == 'local' && _localCtrl != null && _localCtrl!.value.isInitialized)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: Colors.black,
                child: VideoPlayer(_localCtrl!),
              ),
            )
          else
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    (sess != null ? _sourceColor(sess.source) : _accentTeal).withValues(alpha: 0.16),
                    _surfaceDark,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: (sess != null ? _sourceColor(sess.source) : _accentTeal).withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: (sess != null ? _sourceColor(sess.source) : _accentTeal).withValues(alpha: _isPlaying ? 0.3 : 0.16),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          _isPlaying
                              ? Icons.graphic_eq_rounded
                              : (sess != null ? _sourceIcon(sess.source) : Icons.podcasts_rounded),
                          color: sess != null ? _sourceColor(sess.source) : _accentTeal,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sess?.titleDe ?? _sessionTitle,
                              textDirection: TextDirection.ltr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                            ),
                            const SizedBox(height: 4),
                            if (sess != null)
                              GestureDetector(
                                onTap: () => _showAttributionSheet(focusSession: sess),
                                child: Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    _miniTag(
                                      icon: Icons.person_outline_rounded,
                                      label: (sess.isClipPack && activeCue?.speaker != null)
                                          ? activeCue!.speaker!
                                          : _sourceLabel(sess.source),
                                      color: _sourceColor(sess.source),
                                    ),
                                    _miniTag(icon: Icons.verified_outlined, label: sess.license, color: Colors.white70),
                                    if (_cachedSessionIds.contains(sess.id))
                                      _miniTag(icon: Icons.bolt_rounded, label: trUi('محفوظ'), color: _accentEmerald),
                                  ],
                                ),
                              )
                            else
                              Text(trUi('ملف صوتي محلي من هاتفك'), style: const TextStyle(color: Colors.white60, fontSize: 12)),
                          ],
                        ),
                      ),
                      if (sess != null && !_cachedSessionIds.contains(sess.id))
                        IconButton(
                          tooltip: trUi('تحميل الدرس أوفلاين'),
                          icon: _downloadProgress.containsKey(sess.id)
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _accentTeal))
                              : const Icon(Icons.download_for_offline_outlined, color: _accentTeal, size: 22),
                          onPressed: _downloadProgress.containsKey(sess.id) ? null : () => _downloadSessionOffline(sess),
                        ),
                      if (_gradedCount > 0)
                        GestureDetector(
                          onTap: _showSessionSummarySheet,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _accentTeal.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('⭐ $_masteredCuesCount • $avgPct%', style: const TextStyle(color: _accentTeal, fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ],
                  ),
                  if (_trackDownloadError) ...[
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        if (sess == null) return;
                        if (sess.isClipPack) {
                          _playClipCue(_activeIdx);
                        } else {
                          _openLibrarySession(sess);
                        }
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(trUi('إعادة المحاولة')),
                    ),
                  ],
                ],
              ),
            ),

          // Progress Slider
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Row(
              children: [
                Text(
                  _fmt(Duration(milliseconds: (_scrubMs ?? _currentPos.inMilliseconds.toDouble()).round())),
                  style: const TextStyle(color: _accentTeal, fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    ),
                    child: Slider(
                      activeColor: _accentTeal,
                      inactiveColor: Colors.white12,
                      value: (_scrubMs ??
                              _currentPos.inMilliseconds
                                  .clamp(0, _currentDur.inMilliseconds > 0 ? _currentDur.inMilliseconds : 1)
                                  .toDouble())
                          .clamp(0.0, (_currentDur.inMilliseconds > 0 ? _currentDur.inMilliseconds : 1).toDouble()),
                      max: (_currentDur.inMilliseconds > 0 ? _currentDur.inMilliseconds : 1).toDouble(),
                      onChanged: (v) => setState(() => _scrubMs = v),
                      onChangeEnd: (v) async {
                        final target = Duration(milliseconds: v.round());
                        _loopToken++;
                        _handsFreeWaiting = false;
                        setState(() {
                          _scrubMs = null;
                          if (_cues.isNotEmpty && _sourceMode != 'clip_pack') {
                            _activeIdx = _findCueIndexForPosition(target + Duration(milliseconds: _syncOffsetMs));
                            _cuePausedOnce = false;
                            _wordResults = [];
                            _spokenText = '';
                            _lastAccuracy = -1;
                            _coachAdvice = null;
                          }
                        });
                        await _seekTo(target);
                        _scrollToActiveCue(force: true);
                      },
                    ),
                  ),
                ),
                Text(_fmt(_currentDur), style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
              ],
            ),
          ),

          if (videoBookmarks.isNotEmpty && _sourceMode != 'clip_pack')
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: videoBookmarks
                    .map(
                      (sec) => Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ActionChip(
                          backgroundColor: _cardDark,
                          label: Text('🔖 ${_fmt(Duration(seconds: sec))}', style: const TextStyle(color: _accentIndigo, fontSize: 11)),
                          onPressed: () {
                            _seekTo(Duration(seconds: sec));
                            _play();
                          },
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),

          // 2. PRO MODE CHIPS
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                _proPill(
                  label: _autoPause ? trUi('توقف كل جملة') : trUi('تشغيل متواصل'),
                  icon: _autoPause ? Icons.pause_circle_outline : Icons.play_arrow_rounded,
                  active: _autoPause,
                  onTap: () => setState(() {
                    _autoPause = !_autoPause;
                    if (_autoPause) {
                      _handsFreeLoop = false;
                      _pyramidActive = false;
                    }
                    _statusBanner = _autoPause
                        ? trUi('⏸ سيقف الصوت بعد كل جملة للترديد')
                        : trUi('▶ تشغيل متواصل بدون توقف');
                  }),
                ),
                _proPill(
                  label: _holdToTalk ? trUi('اضغط مطوّلاً') : trUi('مايك حر 6ث'),
                  icon: _holdToTalk ? Icons.touch_app_rounded : Icons.mic_none_rounded,
                  active: _holdToTalk,
                  onTap: () => setState(() {
                    _holdToTalk = !_holdToTalk;
                    _statusBanner = _holdToTalk
                        ? trUi('🎙️ وضع الضغط المستمر: اضغط مطوّلاً على المايك وأنت بتتكلم وأفلت للتقييم')
                        : trUi('🎙️ وضع المايك الحر: اضغط مرة وتكلم براحتك (مهلة صمت 6 ثواني)');
                  }),
                ),
                _proPill(
                  label: trUiFmt('تكرار {0}', [_targetLoopCount == 99 ? '∞' : '${_targetLoopCount}x']),
                  icon: Icons.repeat_rounded,
                  active: _handsFreeLoop,
                  onTap: () => setState(() {
                    if (_handsFreeLoop) {
                      _cycleLoopCount();
                    } else {
                      _handsFreeLoop = true;
                      _autoPause = false;
                      _pyramidActive = false;
                    }
                  }),
                ),
                _proPill(
                  label: trUi('Echo Loop'),
                  icon: Icons.spatial_audio_rounded,
                  active: _echoLoop,
                  onTap: () {
                    _cancelEchoTimer();
                    setState(() {
                      _echoLoop = !_echoLoop;
                      if (_echoLoop) {
                        _autoPause = false;
                        _handsFreeLoop = false;
                        _pyramidActive = false;
                      }
                      _statusBanner = _echoLoop
                          ? trUi('🎙️ Echo Loop: هيقف تلقائياً بعد كل جملة ويديك وقت تردّد!')
                          : null;
                    });
                  },
                ),
                _proPill(
                  label: trUi('هرم السرعة'),
                  icon: Icons.trending_up_rounded,
                  active: _pyramidActive,
                  onTap: _startSpeedPyramid,
                ),
                _proPill(
                  label: _blindMode ? trUi('كشف النص') : trUi('استماع أعمى'),
                  icon: _blindMode ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                  active: _blindMode,
                  onTap: () => setState(() => _blindMode = !_blindMode),
                ),
                _proPill(
                  label: trUi('الترجمة'),
                  icon: Icons.translate_rounded,
                  active: _showTranslation,
                  onTap: () => setState(() => _showTranslation = !_showTranslation),
                ),
                if (_sourceMode != 'clip_pack')
                  _proPill(
                    label: _syncOffsetMs == 0
                        ? trUi('تزامن 0s')
                        : trUiFmt('تزامن {0}{1}s', [_syncOffsetMs > 0 ? '+' : '', (_syncOffsetMs / 1000).toStringAsFixed(1)]),
                    icon: Icons.sync_rounded,
                    active: _syncOffsetMs != 0,
                    onTap: () {
                      setState(() {
                        const steps = [0, 500, 1000, -500, -1000];
                        final idx = steps.indexOf(_syncOffsetMs);
                        _syncOffsetMs = steps[(idx + 1) % steps.length];
                        _statusBanner = trUiFmt('⏱ تزامن التظليل: {0}{1} ثانية', [
                          _syncOffsetMs > 0 ? '+' : '',
                          (_syncOffsetMs / 1000).toStringAsFixed(1),
                        ]);
                      });
                    },
                  ),
              ],
            ),
          ),

          if (_echoTotalMs > 0 && _echoCountdownMs > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (_echoCountdownMs / _echoTotalMs).clamp(0.0, 1.0),
                  minHeight: 5,
                  color: _accentAmber,
                  backgroundColor: Colors.white12,
                ),
              ),
            ),

          if (_statusBanner != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_loadingBusy)
                    const Padding(
                      padding: EdgeInsetsDirectional.only(end: 6),
                      child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: _accentTeal)),
                    ),
                  Flexible(
                    child: Text(
                      _statusBanner!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 11.8),
                    ),
                  ),
                ],
              ),
            ),

          // 3A. PINNED LIVE KARAOKE SUBTITLE STAGE
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: activeCue != null
                    ? Container(
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: _cardDark,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _lastAccuracy >= 80
                                ? Colors.greenAccent
                                : (_listening ? Colors.redAccent : _accentIndigo.withValues(alpha: 0.35)),
                            width: 1.5,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Text('${_activeIdx + 1} / ${_cues.length}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                                const Spacer(),
                                if (bestForCue > 0)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(end: 6),
                                    child: Text(
                                      trUiFmt('الأفضل: {0}%', [bestForCue]),
                                      style: const TextStyle(color: _accentAmber, fontSize: 11.5, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                if (_lastAccuracy >= 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (_lastAccuracy >= 80 ? Colors.green : Colors.orange).withValues(alpha: 0.22),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      trUiFmt('دقتك: {0}%', [_lastAccuracy]),
                                      style: TextStyle(
                                        color: _lastAccuracy >= 80 ? Colors.greenAccent : Colors.orangeAccent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  tooltip: trUi('حفظ في بنك الجمل الصعبة'),
                                  icon: Icon(
                                    widget.appState.isInShadowingVault(activeCue.de) ? Icons.star_rounded : Icons.star_border_rounded,
                                    color: _accentAmber,
                                    size: 22,
                                  ),
                                  onPressed: () async {
                                    final already = widget.appState.isInShadowingVault(activeCue.de);
                                    await widget.appState.toggleShadowingVault(activeCue.de, activeCue.translation, _sessionTitle);
                                    if (!already) {
                                      await widget.appState.addSentenceToSrs(activeCue.de, activeCue.translation);
                                      if (mounted) {
                                        setState(() => _statusBanner = trUi('⭐ حُفظت الجملة وأُضيفت تلقائياً لبطاقات المراجعة (SRS)!'));
                                      }
                                    } else if (mounted) {
                                      setState(() {});
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (_blindMode)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                child: Text(
                                  trUi('🎧 وضع الاستماع الأعمى — استمع وردد ثم اكشف النص'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white54),
                                ),
                              )
                            else if (_wordResults.isNotEmpty)
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: _wordResults.map((r) {
                                    final ok = r['ok'] as bool;
                                    final w = r['w'] as String;
                                    return GestureDetector(
                                      onTap: () => _showWordLookupSheet(w),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: (ok ? Colors.green : Colors.red).withValues(alpha: 0.22),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: ok ? Colors.greenAccent : Colors.redAccent),
                                        ),
                                        child: Text(
                                          w,
                                          style: TextStyle(
                                            color: ok ? Colors.greenAccent : Colors.redAccent,
                                            fontSize: 17.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              )
                            else
                              _buildKaraokeText(activeCue),
                            if (!_blindMode && _showTranslation && activeCue.translation.isNotEmpty) ...[
                              const SizedBox(height: 9),
                              Text(
                                activeCue.translation,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: _accentTeal, fontSize: 14, height: 1.35),
                              ),
                            ],
                            const SizedBox(height: 8),
                            // Record & Compare (A/B Playback) Row
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              alignment: WrapAlignment.center,
                              children: [
                                ActionChip(
                                  backgroundColor: _isRecordingUser ? Colors.red.withValues(alpha: 0.25) : _bgDark,
                                  side: BorderSide(color: _isRecordingUser ? Colors.redAccent : Colors.white12),
                                  avatar: Icon(
                                    _isRecordingUser ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
                                    size: 15,
                                    color: _isRecordingUser ? Colors.redAccent : _accentTeal,
                                  ),
                                  label: Text(
                                    _isRecordingUser ? trUiFmt('إيقاف ({0}ث)', [_recElapsedSec]) : trUi('سجّل صوتك'),
                                    style: const TextStyle(color: Colors.white, fontSize: 11.5),
                                  ),
                                  onPressed: _toggleVoiceRecord,
                                ),
                                if (_userRecPath != null && _recCueIdx == _activeIdx) ...[
                                  ActionChip(
                                    backgroundColor: _bgDark,
                                    side: const BorderSide(color: Colors.white12),
                                    avatar: const Icon(Icons.play_arrow_rounded, size: 16, color: _accentEmerald),
                                    label: Text(trUi('اسمع صوتي'), style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                                    onPressed: _playUserRecording,
                                  ),
                                  ActionChip(
                                    backgroundColor: _isPlayingAb ? _accentIndigo.withValues(alpha: 0.25) : _bgDark,
                                    side: BorderSide(color: _isPlayingAb ? _accentIndigo : _accentTeal.withValues(alpha: 0.45)),
                                    avatar: const Icon(Icons.compare_arrows_rounded, size: 16, color: _accentAmber),
                                    label: Text(trUi('قارن (الأصلي ← صوتك)'), style: const TextStyle(color: _accentAmber, fontSize: 11.5, fontWeight: FontWeight.w600)),
                                    onPressed: _isPlayingAb ? null : _playAbComparison,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              alignment: WrapAlignment.center,
                              children: [
                                TextButton.icon(
                                  onPressed: _coachLoading ? null : _askPronunciationCoach,
                                  icon: _coachLoading
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.psychology_alt_rounded, size: 17, color: _accentIndigo),
                                  label: Text(trUi('اشرحلي نطق الجملة (AI)'), style: const TextStyle(color: _accentIndigo, fontSize: 12.2)),
                                ),
                                if (activeCue.translation.isEmpty)
                                  TextButton.icon(
                                    onPressed: _loadingBusy ? null : _translateCuesWithAi,
                                    icon: const Icon(Icons.translate_rounded, size: 16, color: _accentAmber),
                                    label: Text(trUi('ترجم الجملة'), style: const TextStyle(color: _accentAmber, fontSize: 12.2)),
                                  ),
                              ],
                            ),
                            if (_coachAdvice != null)
                              Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(color: _bgDark, borderRadius: BorderRadius.circular(12)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SelectableText(_coachAdvice!, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: AiReportButton(text: _coachAdvice!),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      )
                    : Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: _cardDark,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _listening ? Colors.redAccent : Colors.white12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              trUi('🎙️ وضع الشادوينج الحر (بدون ترجمة)'),
                              style: const TextStyle(color: _accentTeal, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _spokenText.isEmpty
                                  ? trUi('اضغط زر المايك بالأسفل وردّد الجملة اللي سمعتها بالألماني — هكتبلك كلامك وتقدر تصحّحه بالذكاء الاصطناعي فوراً!')
                                  : _spokenText,
                              textAlign: TextAlign.center,
                              textDirection: _spokenText.isEmpty ? AppStrings.textDirection(AppStrings.currentLang) : TextDirection.ltr,
                              style: TextStyle(
                                color: _spokenText.isEmpty ? Colors.white60 : Colors.white,
                                fontSize: _spokenText.isEmpty ? 13.5 : 18,
                                fontWeight: _spokenText.isEmpty ? FontWeight.normal : FontWeight.bold,
                              ),
                            ),
                            if (_spokenText.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              FilledButton.tonalIcon(
                                onPressed: _coachLoading ? null : _askPronunciationCoach,
                                icon: _coachLoading
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.auto_awesome_rounded, size: 17),
                                label: Text(trUi('صحّح جملتي بـ AI')),
                              ),
                            ],
                            if (_coachAdvice != null)
                              Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 10),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(color: _bgDark, borderRadius: BorderRadius.circular(12)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SelectableText(_coachAdvice!, style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.5)),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: AiReportButton(text: _coachAdvice!),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          ),

          // 3B. SCROLLABLE INTERACTIVE TRANSCRIPT LIST
          Expanded(
            child: _cues.isEmpty
                ? const SizedBox.shrink()
                : NotificationListener<UserScrollNotification>(
                    onNotification: (_) {
                      _userScrollPauseUntil = DateTime.now().add(const Duration(seconds: 4));
                      return false;
                    },
                    child: ListView.builder(
                      controller: _transcriptScrollCtrl,
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                      itemCount: _cues.length,
                      itemBuilder: (context, i) {
                        final c = _cues[i];
                        final active = i == _activeIdx;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: active ? _accentTeal.withValues(alpha: 0.16) : _surfaceDark,
                            borderRadius: BorderRadius.circular(14),
                            border: active ? Border.all(color: _accentTeal.withValues(alpha: 0.65)) : Border.all(color: Colors.white.withValues(alpha: 0.04)),
                          ),
                          child: ListTile(
                            dense: true,
                            leading: Container(
                              width: 42,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                              decoration: BoxDecoration(
                                color: active ? _accentTeal.withValues(alpha: 0.22) : _bgDark,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _sourceMode == 'clip_pack' ? '#${(i + 1).toString().padLeft(2, '0')}' : _fmt(c.start),
                                style: TextStyle(
                                  color: active ? _accentTeal : Colors.white54,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              c.de,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: active ? Colors.white : Colors.white70, fontSize: 13.5, fontWeight: active ? FontWeight.w600 : FontWeight.normal),
                            ),
                            subtitle: (_showTranslation && c.translation.isNotEmpty)
                                ? Text(c.translation, style: const TextStyle(color: Colors.white54, fontSize: 11.5))
                                : null,
                            trailing: active
                                ? const Icon(Icons.volume_up_rounded, color: _accentTeal, size: 18)
                                : null,
                            onTap: () => _jumpToCue(i, autoPlay: true),
                          ),
                        );
                      },
                    ),
                  ),
          ),

          // 4. SLEEK BOTTOM THUMB DOCK
          Container(
            decoration: BoxDecoration(
              color: _surfaceDark,
              border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: trUi('الجملة السابقة'),
                  icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 28),
                  onPressed: _cues.isEmpty ? () => _seekTo(_currentPos - const Duration(seconds: 5)) : () => _jumpToCue(_activeIdx - 1),
                ),
                IconButton(
                  tooltip: trUi('إعادة الجملة'),
                  icon: const Icon(Icons.replay_rounded, color: _accentTeal, size: 26),
                  onPressed: _cues.isEmpty ? () => _seekTo(_currentPos - const Duration(seconds: 3)) : () => _jumpToCue(_activeIdx),
                ),
                GestureDetector(
                  onTap: _holdToTalk
                      ? () => setState(() => _statusBanner = trUi('🎙️ اضغط مطوّلاً على زر المايك أثناء الكلام وأفلت للتقييم'))
                      : _toggleMic,
                  onLongPressStart: _holdToTalk ? (_) => _startMicListen(holdMode: true) : null,
                  onLongPressEnd: _holdToTalk ? (_) => _stopAndGradeMic() : null,
                  onLongPressCancel: _holdToTalk ? () => _stopAndGradeMic() : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: _listening ? [Colors.redAccent, Colors.deepOrange] : [_accentTeal, _accentIndigo],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (_listening ? Colors.redAccent : _accentTeal).withValues(alpha: 0.45),
                          blurRadius: _listening ? 18 : 10,
                        ),
                      ],
                    ),
                    child: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: _bgDark, size: 30),
                  ),
                ),
                IconButton(
                  tooltip: _isPlaying ? trUi('إيقاف مؤقت') : trUi('تشغيل'),
                  icon: Icon(
                    _isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                  onPressed: _hasMedia ? () => _isPlaying ? _pause() : _play() : _returnToLibrary,
                ),
                IconButton(
                  tooltip: trUi('الجملة التالية'),
                  icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 28),
                  onPressed: _cues.isEmpty ? () => _seekTo(_currentPos + const Duration(seconds: 5)) : () => _jumpToCue(_activeIdx + 1),
                ),
                GestureDetector(
                  onTap: _cycleSpeed,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: _bgDark,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text('${_speed}x', style: const TextStyle(color: _accentTeal, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
              ],
            ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKaraokeText(ShadowingCue cue) {
    final words = cue.de.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const SizedBox.shrink();
    final totalMs = (cue.end - cue.start).inMilliseconds;
    final elapsedMs = (_syncedPos - cue.start).inMilliseconds;
    int activeWordIdx = -1;
    if (totalMs > 0 && elapsedMs >= 0 && elapsedMs <= totalMs) {
      if (cue.wordOffsetsMs.length == words.length) {
        activeWordIdx = 0;
        for (int i = 0; i < cue.wordOffsetsMs.length; i++) {
          if (elapsedMs >= cue.wordOffsetsMs[i]) {
            activeWordIdx = i;
          } else {
            break;
          }
        }
      } else {
        final weights = words.map((w) => (w.length + 2)).toList();
        final totalW = weights.fold<int>(0, (a, b) => a + b);
        final target = (elapsedMs / totalMs) * totalW;
        int acc = 0;
        activeWordIdx = words.length - 1;
        for (int i = 0; i < weights.length; i++) {
          acc += weights[i];
          if (target <= acc) {
            activeWordIdx = i;
            break;
          }
        }
      }
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 5,
        runSpacing: 6,
        children: words.asMap().entries.map((entry) {
          final wi = entry.key;
          final w = entry.value;
          final isNow = wi == activeWordIdx && _isPlaying;
          final isPast = activeWordIdx >= 0 && wi < activeWordIdx;
          return GestureDetector(
            onTap: () => _showWordLookupSheet(w),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: EdgeInsets.symmetric(horizontal: isNow ? 6 : 2, vertical: isNow ? 2 : 0),
              decoration: BoxDecoration(
                color: isNow ? _accentTeal.withValues(alpha: 0.28) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                w,
                style: TextStyle(
                  color: isNow ? _accentTeal : (isPast ? Colors.white : Colors.white70),
                  fontSize: 18.5 * widget.appState.readingFontScale,
                  fontWeight: isNow ? FontWeight.w900 : FontWeight.bold,
                  height: 1.45,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _proPill({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active ? _accentTeal.withValues(alpha: 0.22) : _surfaceDark,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: active ? _accentTeal : Colors.white12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? _accentTeal : Colors.white70),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(color: active ? _accentTeal : Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}


class _LessonDownloads extends StatefulWidget {
  final List<ShadowingSession> items;
  const _LessonDownloads(this.items);
  @override
  State<_LessonDownloads> createState() => _LessonDownloadsState();
}

class _LessonDownloadsState extends State<_LessonDownloads> {
  final svc = ShadowingAudioService();
  final sizes = <String,int>{};
  bool wifi=false;
  double? free;
  double? progress;
  final estimates=<String,String>{};
  Future<void> _estimate(ShadowingSession item) async {
    setState(()=>estimates[item.id]='…');
    int? value;
    try {value=await svc.estimate(item);} catch(_){}
    if(mounted) setState(()=>estimates[item.id]=value==null?'—':_mb(value));
  }
  final ready = <String>{};
  bool busy = true;
  bool stop = false;
  String status = '';
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      wifi=await svc.wifiOnly;
      try {free=await DiskSpace.getFreeDiskSpace;} catch(_){}
      for (final s in widget.items) {
        if (!mounted) return;
        sizes[s.id] = await svc.savedSize(s);
        if (await svc.isSessionCached(s)) {
          ready.add(s.id);
        } else {
          ready.remove(s.id);
        }
      }
    } catch (_) {
      status = trUi('تعذر إكمال العملية');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _run(List<ShadowingSession> group, bool remove) async {
    if (busy) return;
    if (remove) {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(title: Text(trUi('حذف التنزيل')), content: Text(group.length == 1 ? group.first.titleDe : group.first.level),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx,false), child: Text(trUi('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx,true), child: Text(trUi('حذف التنزيل'))),
          ]));
      if (!mounted || confirmed != true) return;
    }
    setState(() { busy = true; stop = false; });
    var failed = 0;
    var completed=0;
    progress=0;
    try {
      for (final s in group) {
        if (!mounted || stop) break;
        setState(() => status = s.titleDe);
        if (remove) {
          await svc.removeDownload(s);
        } else if (!ready.contains(s.id)) {
          final result = await svc.downloadFullSession(s, onProgress: (n,total) {
            if (mounted) setState(() {
              progress=(completed+(total>0?n/total:0))/group.length;
              status = '${s.titleDe} · $n/$total · ${(progress!*100).round()}%';
            });
          });
          if (result.downloaded < result.total) failed++;
        }
        completed++;
      }
    } catch (_) {
      failed++;
    } finally {
      status = failed == 0 ? '' : trUi('تعذر إكمال العملية');
      if (mounted) await _refresh();
    }
  }

  String _mb(int bytes) => '${(bytes/1048576).toStringAsFixed(1)} MB';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(trUi('إدارة التنزيلات'))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Text('${ready.length}/${widget.items.length} · ${_mb(sizes.values.fold<int>(0,(a,b)=>a+b))}',
        style: Theme.of(context).textTheme.titleLarge),
      if(free!=null) Text(trUiFmt('المتاح {0}', ['${free!.toStringAsFixed(0)} MB'])),
      SwitchListTile(title:Text(trUi('تحميل الصوتيات عبر واي فاي فقط')),value:wifi,onChanged:busy?null:(v) async {
        final prefs=await SharedPreferences.getInstance();
        if(await prefs.setBool(ShadowingAudioService.wifiKey,v) && mounted) setState(()=>wifi=v);
      }),
      if (busy) LinearProgressIndicator(value:progress),
      if (status.isNotEmpty) Text(status),
      if (busy && status.isNotEmpty)
        TextButton(onPressed: stop ? null : () => setState(() => stop = true),
          child: Text(trUi('توقف بعد الدرس الحالي'))),
      for (final level in ['A1','A2','B1','B2']) _level(level),
    ]),
  );

  Widget _level(String level) {
    final group = widget.items.where((s) => s.level == level).toList();
    final n = group.where((s) => ready.contains(s.id)).length;
    final bytes = group.fold<int>(0,(sum,s) => sum + (sizes[s.id] ?? 0));
    return Card(child: ExpansionTile(
      title: Text('$level · $n/${group.length}'),
      subtitle: Text(_mb(bytes)),
      children: [
        Wrap(children: [
          TextButton.icon(onPressed: busy || n == group.length ? null : () => _run(group,false),
            icon: const Icon(Icons.download), label: Text(trUi('تحميل المستوى'))),
          IconButton(tooltip: trUi('حذف التنزيل'), onPressed: busy || bytes == 0 ? null : () => _run(group,true),
            icon: const Icon(Icons.delete_outline)),
        ]),
        for (final item in group)
          ListTile(title: Text(item.titleDe), subtitle: ready.contains(item.id) ? Text(_mb(sizes[item.id] ?? 0)) :
              TextButton(onPressed:busy?null:()=>_estimate(item), child:Text(estimates[item.id]??trUi('معرفة حجم التحميل'))),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!ready.contains(item.id))
                IconButton(icon: const Icon(Icons.download), onPressed: busy ? null : () => _run([item],false)),
              if ((sizes[item.id] ?? 0)>0)
                IconButton(icon: const Icon(Icons.delete_outline), onPressed: busy ? null : () => _run([item],true)),
            ])),
      ],
    ));
  }
}

Uri? attributionUri(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      uri.port != 443 || !const {'tatoeba.org', 'commonvoice.mozilla.org', 'archive.org',
        'creativecommons.org', 'librivox.org'}.contains(uri.host)) {
    return null;
  }
  return uri;
}
