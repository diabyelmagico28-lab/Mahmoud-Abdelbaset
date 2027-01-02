import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class AudioCommuteScreen extends StatefulWidget {
  final AppState appState;

  const AudioCommuteScreen({super.key, required this.appState});

  @override
  State<AudioCommuteScreen> createState() => _AudioCommuteScreenState();
}

class _AudioCommuteScreenState extends State<AudioCommuteScreen> {
  String _level = 'A1';
  bool _playing = false;
  int _runToken = 0;
  int _index = 0;
  String _phase = trUi('جاهز للتشغيل أو التدريب بالمايك');

  // Interactive Mic Word-by-Word Pronunciation Evaluation
  bool _listening = false;
  String _spokenText = '';
  List<Map<String, dynamic>> _wordResults = [];
  int _attempts = 0;
  bool _passedSentence = false;

  @override
  void initState() {
    super.initState();
    _level = widget.appState.activeLevel;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context)) {
      _runToken++;
      _playing = false;
      _listening = false;
    }
  }

  @override
  void dispose() {
    _runToken++;
    _playing = false;
    TtsService().stop();
    SpeechService().stopListening();
    super.dispose();
  }

  List<VocabItem> get _list => widget.appState.allVocab.where((v) => v.level == _level).toList();

  String _cleanWord(String w) => w.toLowerCase().replaceAll(RegExp(r'[^a-zäöüß0-9]'), '');

  void _resetSpeechFeedback() {
    _spokenText = '';
    _wordResults = [];
    _attempts = 0;
    _passedSentence = false;
  }

  void _evaluateSpeech(String targetSentence, String spoken) {
    final targetWords = targetSentence.split(RegExp(r'\s+')).where((w) => w.trim().isNotEmpty).toList();
    final spokenClean = spoken.split(RegExp(r'\s+')).map(_cleanWord).where((w) => w.isNotEmpty).toList();

    final results = <Map<String, dynamic>>[];
    int matchedCount = 0;
    final remaining = List<String>.from(spokenClean);

    for (final raw in targetWords) {
      final clean = _cleanWord(raw);
      final idx = remaining.indexOf(clean);
      final ok = clean.isEmpty || idx != -1;
      if (idx != -1) remaining.removeAt(idx);
      if (ok) matchedCount++;
      results.add({'word': raw, 'ok': ok});
    }

    final allCorrect = targetWords.isNotEmpty && matchedCount == targetWords.length;
    setState(() {
      _spokenText = spoken;
      _wordResults = results;
      _attempts++;
      _passedSentence = allCorrect;
      if (allCorrect) {
        _phase = trUi('ممتاز! نطقت الجملة كلها صح 100% 🎉 (+15 XP)');
      } else {
        _phase = trUi('الكلمات الحمراء محتاجة تصحيح — دوس المايك وحاول تاني في الجملة كلها!');
      }
    });

    if (allCorrect) {
      SoundService().playCorrect();
      widget.appState.addXp(15, addMinutes: 1);
    } else {
      SoundService().playWrong();
    }
  }

  Future<void> _toggleMic(VocabItem current) async {
    if (_playing) _stop();
    if (_listening) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listening = false);
      if (_spokenText.trim().isNotEmpty) {
        _evaluateSpeech(current.exampleDe, _spokenText);
      }
      return;
    }

    await TtsService().stop();
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('تأكد من تفعيل صلاحية الميكروفون للتعرف على النطق الألماني.'))),
      );
      return;
    }

    setState(() {
      _listening = true;
      _spokenText = '';
      _phase = trUi('انطق الجملة بالألمانية الآن... 🎙️');
    });

    await SpeechService().startListening(
      localeId: 'de_DE',
      onResult: (txt, isFinal) {
        if (!mounted) return;
        setState(() => _spokenText = txt);
        if (isFinal) {
          setState(() => _listening = false);
          if (txt.trim().isNotEmpty) {
            _evaluateSpeech(current.exampleDe, txt);
          }
        }
      },
    );
  }

  Future<void> _startLoop() async {
    final items = _list;
    if (items.isEmpty) return;
    final token = ++_runToken;
    setState(() {
      _playing = true;
      _resetSpeechFeedback();
    });
    while (_playing && token == _runToken && mounted) {
      final item = items[_index % items.length];
      setState(() => _phase = trUi('استمع للنطق العادي...'));
      await TtsService().speak('${item.fullGerman}. ${item.exampleDe}');
      if (!_playing || token != _runToken || !mounted) break;

      setState(() => _phase = trUi('ردّد الجملة بصوتك الآن (3 ثوانٍ)...'));
      await Future.delayed(const Duration(seconds: 3));
      if (!_playing || token != _runToken || !mounted) break;

      setState(() => _phase = trUi('استمع للنطق البطيء...'));
      await TtsService().speak(item.exampleDe, slow: true);
      if (!_playing || token != _runToken || !mounted) break;

      await Future.delayed(const Duration(seconds: 1));
      if (!_playing || token != _runToken || !mounted) break;
      setState(() {
        _index = (_index + 1) % items.length;
        _resetSpeechFeedback();
      });
    }
  }

  void _stop() {
    _runToken++;
    setState(() {
      _playing = false;
      _phase = trUi('متوقف');
    });
    TtsService().stop();
  }

  void _goNext(int len) {
    _stop();
    setState(() {
      _index = (_index + 1) % len;
      _resetSpeechFeedback();
      _phase = trUi('استمع ثم انطق الجملة بالمايك');
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = _list;
    final current = items.isNotEmpty ? items[_index % items.length] : null;

    return Scaffold(
      appBar: AppBar(title: Text(trUi('وضع المواصلات الصوتي التفاعلي'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((l) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(l),
                    selected: _level == l,
                    onSelected: (_) {
                      _stop();
                      setState(() {
                        _level = l;
                        _index = 0;
                        _resetSpeechFeedback();
                      });
                    },
                  ),
                )).toList(),
          ),
          const SizedBox(height: 16),
          if (current != null)
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text('${_index + 1} / ${items.length}', style: TextStyle(color: Colors.grey.shade600)),
                    const SizedBox(height: 10),
                    if (current.article.isNotEmpty) ArticleBadge(article: current.article, fontSize: 16),
                    const SizedBox(height: 8),
                    GermanText(current.word, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(current.arabic, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const Divider(height: 24),
                    // Show color-coded word feedback if user spoke, otherwise normal German sentence
                    if (_wordResults.isEmpty)
                      GermanText(
                        current.exampleDe,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
                        textAlign: TextAlign.center,
                      )
                    else
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 6,
                          runSpacing: 6,
                          children: _wordResults.map((w) {
                            final ok = w['ok'] as bool;
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: (ok ? Colors.green : Colors.red).withOpacity(0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: ok ? Colors.green : Colors.red),
                              ),
                              child: Text(
                                w['word'] as String,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.bold,
                                  color: ok ? Colors.green.shade800 : Colors.red.shade800,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(current.exampleAr, textAlign: TextAlign.center, style: TextStyle(color: DmTheme.mutedText(context))),
                    if (_spokenText.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          trUiFmt('ما نطقته (المحاولة {0}): {1}', [_attempts, _spokenText]),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Chip(
                      avatar: Icon(_passedSentence ? Icons.check_circle : Icons.graphic_eq_rounded,
                          color: _passedSentence ? Colors.green : null),
                      label: Text(_phase),
                    ),
                    const SizedBox(height: 14),
                    // Interactive Listen + Speak Mic Row
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => TtsService().speak(current.exampleDe),
                          icon: const Icon(Icons.volume_up_rounded),
                          label: Text(trUi('استمع للجملة')),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _listening ? Colors.red : Colors.teal,
                          ),
                          onPressed: () => _toggleMic(current),
                          icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
                          label: Text(_listening
                              ? trUi('إيقاف وتقييم النطق')
                              : (_wordResults.isNotEmpty && !_passedSentence ? trUi('حاول تاني بالمايك') : trUi('انطق الجملة الآن'))),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.filledTonal(
                icon: const Icon(Icons.skip_previous_rounded, size: 28),
                onPressed: items.isEmpty
                    ? null
                    : () {
                        _stop();
                        setState(() {
                          _index = (_index - 1 + items.length) % items.length;
                          _resetSpeechFeedback();
                        });
                      },
              ),
              const SizedBox(width: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14)),
                onPressed: _playing ? _stop : _startLoop,
                icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 26),
                label: Text(_playing ? trUi('إيقاف التشغيل التلقائي') : trUi('تشغيل تلقائي متواصل')),
              ),
              const SizedBox(width: 16),
              IconButton.filledTonal(
                icon: const Icon(Icons.skip_next_rounded, size: 28),
                onPressed: items.isEmpty ? null : () => _goNext(items.length),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
