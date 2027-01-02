import '../services/exam_coach.dart';
import 'package:http/http.dart' as http;
import '../services/gemini_service.dart';
import 'ai_report.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';
import '../services/pronunciation.dart';
import '../services/tts_service.dart';

class DrillAudio {
  AudioRecorder? _rec;
  AudioPlayer? _player;
  Directory? _temp;
  Future<bool> permission() => (_rec ??= AudioRecorder()).hasPermission();
  Future<Stream<Uint8List>> start() => _rec!.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
  Future<void> stop() async {
    await _rec?.stop();
  }

  Future<void> quiet() async {
    await TtsService().stop();
    await _player?.stop();
    await _temp?.delete(recursive: true);
    _temp = null;
  }

  Future<void> reference(String text) =>
      TtsService().speak(text, forceDeviceVoice: true, playbackRate: 0.84);
  Future<void> play(Uint8List wav) async {
    final player = _player ??= AudioPlayer();
    if (Platform.isAndroid) {
      await player.play(BytesSource(wav, mimeType: 'audio/wav'));
    } else {
      _temp ??=
          await (await getTemporaryDirectory()).createTemp('dm-practice-');
      final file = await File('${_temp!.path}/sample.wav').writeAsBytes(wav);
      await player.play(DeviceFileSource(file.path));
    }
  }

  Future<void> close() async {
    try {
      await quiet();
    } finally {
      final recorder = _rec;
      final player = _player;
      _rec = null;
      _player = null;
      try {
        await recorder?.dispose();
      } finally {
        try {
          await player?.dispose();
        } finally {
          await _temp?.delete(recursive: true);
        }
      }
    }
  }
}

class PronunciationDrill extends StatefulWidget {
  final AppState state;
  final String level, phrase;
  final bool exam;
  final DrillAudio? audio;
  final http.Client Function()? clientFactory;
  const PronunciationDrill(
      {super.key,
      required this.state,
      required this.level,
      required this.phrase,
      this.exam = false,
      this.audio,
      this.clientFactory});
  static Future<void> open(
      BuildContext context, AppState state, String level, String phrase) async {
    await TtsService().stop();
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    await showDialog<void>(
        context: context,
        builder: (_) =>
            PronunciationDrill(state: state, level: level, phrase: phrase));
  }

  @override
  State<PronunciationDrill> createState() => _DrillState();
}

class _DrillState extends State<PronunciationDrill>
    with WidgetsBindingObserver {
  late final audio = widget.audio ?? DrillAudio();
  VoiceFeedback? result;
  ExamAdvice? advice;
  String? follow;
  http.Client? client;
  bool sending = false;
  bool get eligible =>
      GeminiService.canUseAudio(
          widget.state.aiProviderMode, widget.state.geminiApiKey) &&
      !GeminiService.isGeminiInCooldown;
  Timer? cap;
  StreamSubscription<Uint8List>? sub;
  VoiceSample? sample;
  Uint8List? wav;
  bool recording = false, working = false, closed = false;
  String error = '';
  int epoch = 0;
  Future<void> pending = Future.value();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      discard();
    }
  }

  Future<void> stopCapture() async {
    try {
      await audio.stop();
    } catch (_) {
      sample = null;
      await audio.close();
      rethrow;
    } finally {
      recording = false;
      final subscription = sub;
      sub = null;
      await subscription?.cancel();
    }
  }

  void discard() {
    final id = ++epoch;
    final closing = closed;
    follow = null;
    client?.close();
    client = null;
    sending = false;
    result = null;
    advice = null;
    cap?.cancel();
    wav = null;
    sample = null;
    working = true;
    pending = pending
        .then((_) async {
          try {
            if (recording) await stopCapture();
          } catch (_) {}
          recording = false;
          await sub?.cancel();
          sub = null;
          if (closing) {
            await audio.close();
          } else {
            await audio.quiet();
          }
        })
        .catchError((Object _) {})
        .whenComplete(() {
          if (!closed && id == epoch) setState(() => working = false);
        });
    if (!closed) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    closed = true;
    discard();
    super.dispose();
  }

  void run(Future<void> Function(int) action) {
    if (working || closed) return;
    final id = epoch;
    setState(() {
      working = true;
      error = '';
    });
    pending = Future.sync(() => action(id)).catchError((Object _) {
      if (id == epoch) error = 'تعذر إكمال العملية';
    }).whenComplete(() {
      if (id == epoch) setState(() => working = false);
    });
  }

  void record() => run((id) async {
        await audio.quiet();
        if (id != epoch) return;
        if (!await audio.permission()) {
          error = 'اسمح باستخدام الميكروفون ثم حاول مجددًا';
          return;
        }
        if (id != epoch) return;
        late Stream<Uint8List> stream;
        try {
          stream = await audio.start();
        } catch (_) {
          await audio.close();
          rethrow;
        }
        recording = true;
        if (id != epoch) return;
        wav = null;
        result = null;
        advice = null;
        final buffer = sample = VoiceSample();
        sub = stream.listen((chunk) {
          if (id != epoch) return;
          buffer.add(chunk);
          if (buffer.full) finish();
        }, onError: (Object _) {
          if (id == epoch) {
            error = 'تعذر إكمال العملية';
            discard();
          }
        }, onDone: () {
          sub = null;
          if (id == epoch && recording && !working) finish();
        });
        cap = Timer(const Duration(seconds: 12), finish);
      });
  Future<void> evaluate() async {
    if (sending || working || wav == null || result != null || !eligible) {
      return;
    }
    final id = epoch;
    final memory = widget.state.memory;
    final request = client = widget.clientFactory?.call() ?? http.Client();
    setState(() {
      sending = true;
      error = '';
    });
    try {
      if (widget.exam) {
        final response = await ExamAdvice.request(request,
            key: widget.state.geminiApiKey,
            model: widget.state.geminiModel,
            task: follow ?? widget.phrase,
            level: widget.level,
            language: widget.state.nativeLanguage,
            sound: wav!);
        if (mounted &&
            id == epoch &&
            ModalRoute.of(context)?.isCurrent == true) {
          advice = response;
          unawaited(widget.state.countVoiceRequest());
        }
        return;
      }
      final answer = await VoiceCoach.evaluate(request,
          model: widget.state.geminiModel,
          apiKey: widget.state.geminiApiKey,
          language: widget.state.nativeLanguage,
          phrase: widget.phrase,
          wav: wav!);
      if (id != epoch ||
          !mounted ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      unawaited(widget.state.countVoiceRequest());
      if (!identical(memory, widget.state.memory)) return;
      if (answer == null) {
        error = 'التقييم غير مؤكد. أعد التسجيل بوضوح';
        return;
      }
      result = answer;
      await widget.state.recordVoiceAttempt(
          widget.level, VoiceFeedback.tokens(widget.phrase), answer.difficult);
    } catch (_) {
      if (id == epoch) error = 'تعذر إكمال العملية';
    } finally {
      request.close();
      if (id == epoch) {
        client = null;
        setState(() => sending = false);
      }
    }
  }

  void finish() {
    if (!recording || working) return;
    cap?.cancel();
    run((id) async {
      await stopCapture();
      if (id != epoch) return;
      wav = sample?.finish();
      sample = null;
      if (wav == null) error = 'الصوت غير واضح. سجّل مرة أخرى في مكان هادئ';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: Text(widget.exam ? 'Sprechen · 12 s' : trUi('تدريب النطق')),
          content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(follow ?? widget.phrase,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.titleMedium),
                Text(trUi(
                    'التسجيل مؤقت لمدة 12 ثانية بحد أقصى. يُحذف عند الإغلاق')),
                OutlinedButton.icon(
                    icon: const Icon(Icons.volume_up),
                    label: Text(trUi('استمع')),
                    onPressed: working || recording
                        ? null
                        : () => run((id) async {
                              await audio.quiet();
                              if (id == epoch) {
                                await audio.reference(follow ?? widget.phrase);
                              }
                            })),
                FilledButton.icon(
                    key: const Key('drillRecord'),
                    icon: Icon(recording ? Icons.stop : Icons.mic),
                    label: Text(trUi(recording ? 'إيقاف' : 'سجّل صوتك')),
                    onPressed: working || sending
                        ? null
                        : recording
                            ? finish
                            : record),
                if (wav != null)
                  OutlinedButton.icon(
                      key: const Key('drillPlay'),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(trUi('تشغيل التسجيل الصوتي')),
                      onPressed: working || sending
                          ? null
                          : () => run((id) async {
                                await audio.quiet();
                                if (id == epoch) await audio.play(wav!);
                              })),
                if (wav != null && result == null && advice == null) ...[
                  Text(trUi(eligible
                      ? 'عند طلب التقييم يُرسل هذا التسجيل والجملة إلى Gemini فقط. النتيجة تقديرية'
                      : 'التقييم الصوتي يحتاج Gemini ومفتاحًا متاحًا. يمكنك المقارنة بالسماع')),
                  if (eligible)
                    OutlinedButton(
                        key: const Key('drillEvaluate'),
                        onPressed: sending || working ? null : evaluate,
                        child: Text(trUi('أرسل التسجيل إلى Gemini للتقييم'))),
                  if (sending) const LinearProgressIndicator()
                ],
                if (advice != null) ...[
                  const Text(
                      'Aufgabe · Sprache · Redefluss · Aussprache (0–5)'),
                  Text(advice!.display(true)),
                  AiReportButton(text: advice!.display(true), onHide: discard),
                  TextButton(
                      onPressed: () => setState(() {
                            follow = advice!.follow;
                            advice = null;
                            wav = null;
                          }),
                      child: Text(trUi('أجب عن سؤال المتابعة')))
                ],
                if (result != null) ...[
                  Text(trUi(result!.difficult.isEmpty
                      ? 'النطق واضح في هذه المحاولة'
                      : 'كلمات تحتاج تدريبًا')),
                  for (final word in result!.difficult)
                    TextButton.icon(
                        icon: const Icon(Icons.volume_up),
                        label: Text(word),
                        onPressed: working
                            ? null
                            : () => run((id) async {
                                  await audio.quiet();
                                  if (id == epoch) await audio.reference(word);
                                })),
                  Text(result!.tip),
                  AiReportButton(text: result!.tip),
                ],
                if (error.isNotEmpty) Text(trUi(error)),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(MaterialLocalizations.of(context).closeButtonLabel))
          ]);
}
