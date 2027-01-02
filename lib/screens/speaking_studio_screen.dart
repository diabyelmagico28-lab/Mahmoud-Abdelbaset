import 'dart:async';
import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class SpeakingStudioScreen extends StatefulWidget {
  final AppState appState;

  const SpeakingStudioScreen({super.key, required this.appState});

  @override
  State<SpeakingStudioScreen> createState() => _SpeakingStudioScreenState();
}

class _SpeakingStudioScreenState extends State<SpeakingStudioScreen> {
  String _levelFilter = 'A1';
  int _studioMode = 0; // 0 = Speaking, 1 = Shadowing, 2 = Dictation
  int _idx = 0;
  bool _listening = false;
  int _shadowCountdown = 0;
  int _shadowToken = 0;
  final Set<String> _awardedXpKeys = {};
  String _spokenText = '';
  int? _lastScore;
  final TextEditingController _dictController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _levelFilter = widget.appState.activeLevel;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context)) {
      _listening = false;
    }
  }

  @override
  void dispose() {
    _shadowToken++;
    SpeechService().stopListening();
    TtsService().stop();
    _dictController.dispose();
    super.dispose();
  }

  void _cancelActiveSpeech() {
    _shadowToken++;
    SpeechService().stopListening();
    TtsService().stop();
    _listening = false;
    _shadowCountdown = 0;
  }

  List<VocabItem> get _phrases {
    final items = widget.appState.allVocab.where((v) => v.level == _levelFilter && v.exampleDe.isNotEmpty).toList();
    return items.isEmpty ? widget.appState.allVocab : items;
  }

  VocabItem get _current => _phrases[_idx % _phrases.length];

  Future<void> _startShadowing() async {
    final token = ++_shadowToken;
    setState(() {
      _spokenText = '';
      _lastScore = null;
      _shadowCountdown = 3;
    });
    await TtsService().speak(_current.exampleDe);
    if (!mounted || token != _shadowToken || _studioMode != 1) return;
    for (int c = 3; c >= 1; c--) {
      if (!mounted || token != _shadowToken || _studioMode != 1) return;
      setState(() => _shadowCountdown = c);
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted || token != _shadowToken || _studioMode != 1) return;
    }
    if (!mounted || token != _shadowToken || _studioMode != 1) return;
    setState(() => _shadowCountdown = 0);
    await _toggleMic();
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listening = false);
      return;
    }
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('تأكد من السماح بصلاحية الميكروفون على جهازك.'))),
      );
      return;
    }
    setState(() {
      _listening = true;
      _spokenText = '';
      _lastScore = null;
    });
    await SpeechService().startListening(
      onResult: (text, isFinal) {
        if (!mounted) return;
        final score = SpeechService.calculateAccuracy(_current.exampleDe, text);
        setState(() {
          _spokenText = text;
          _lastScore = score;
          if (isFinal) _listening = false;
        });
        if (isFinal) {
          if (score >= 70) {
            SoundService().playCorrect();
            if (_awardedXpKeys.add('${_studioMode}_${_current.id}')) {
              widget.appState.addXp(15);
            }
          } else {
            SoundService().playWrong();
          }
        }
      },
    );
  }

  void _checkDictation() {
    final score = SpeechService.calculateAccuracy(_current.exampleDe, _dictController.text);
    setState(() {
      _spokenText = _dictController.text;
      _lastScore = score;
    });
    if (score >= 75) {
      SoundService().playCorrect();
      if (_awardedXpKeys.add('${_studioMode}_${_current.id}')) {
        widget.appState.addXp(15);
      }
    } else {
      SoundService().playWrong();
    }
  }

  void _nextPhrase() {
    setState(() {
      _cancelActiveSpeech();
      _idx = (_idx + 1) % _phrases.length;
      _spokenText = '';
      _lastScore = null;
      _dictController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = _current;
    return Scaffold(
      appBar: AppBar(title: Text(trUi('استوديو النطق والتظليل الصوتي'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.asset('assets/images/speaking_studio.jpg', height: 140, width: double.infinity, fit: BoxFit.cover),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(label: Text(trUi('🎤 مدرب النطق')), selected: _studioMode == 0, onSelected: (_) => setState(() { _cancelActiveSpeech(); _studioMode = 0; })),
                const SizedBox(width: 8),
                ChoiceChip(label: Text(trUi('🗣️ التظليل الصوتي (Shadowing)')), selected: _studioMode == 1, onSelected: (_) => setState(() { _cancelActiveSpeech(); _studioMode = 1; })),
                const SizedBox(width: 8),
                ChoiceChip(label: Text(trUi('🎧 الإملاء السماعي')), selected: _studioMode == 2, onSelected: (_) => setState(() { _cancelActiveSpeech(); _studioMode = 2; })),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((lvl) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(lvl),
                    selected: _levelFilter == lvl,
                    onSelected: (_) => setState(() {
                      _cancelActiveSpeech();
                      _levelFilter = lvl;
                      _idx = 0;
                      _lastScore = null;
                      _spokenText = '';
                    }),
                  ),
                )).toList(),
          ),
          const SizedBox(height: 12),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => TtsService().speak(item.exampleDe),
                        icon: const Icon(Icons.volume_up),
                        label: Text(trUi('استمع')),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => TtsService().speak(item.exampleDe, slow: true),
                        icon: const Icon(Icons.slow_motion_video, size: 18),
                        label: Text(trUi('بطيء')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_studioMode != 2 || _lastScore != null) ...[
                    GermanText(item.exampleDe, textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                  ] else
                    Text(trUi('اضغط "استمع" واكتب الجملة الألمانية التي سمعتها بالأسفل:'), textAlign: TextAlign.center),
                  Text(item.exampleAr, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (_studioMode == 1) ...[
            if (_shadowCountdown > 0)
              Center(
                child: Text(trUiFmt('استعد للتقليد خلال: {0}...', [_shadowCountdown]), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.amber)),
              )
            else
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: _listening ? _toggleMic : _startShadowing,
                icon: Icon(_listening ? Icons.stop : Icons.record_voice_over_rounded),
                label: Text(_listening ? trUi('إيقاف الاستماع') : trUi('ابدأ التظليل (استمع ← عدّاد 3ث ← قلّد)')),
              ),
          ] else if (_studioMode == 0) ...[
            Center(
              child: GestureDetector(
                onTap: _toggleMic,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: _listening ? 94 : 80,
                  height: _listening ? 94 : 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _listening ? Colors.red : Theme.of(context).colorScheme.primary,
                  ),
                  child: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 40),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(child: Text(_listening ? trUi('تحدث الآن بالألمانية...') : trUi('اضغط الميكروفون وانطق الجملة'))),
          ] else ...[
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _dictController,
                decoration: InputDecoration(hintText: trUi('اكتب الجملة الألمانية...'), border: OutlineInputBorder()),
                onSubmitted: (_) => _checkDictation(),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(onPressed: _checkDictation, icon: const Icon(Icons.check), label: Text(trUi('تحقق من الإملاء'))),
          ],

          if (_lastScore != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: (_lastScore! >= 70 ? Colors.green : Colors.orange).withOpacity(0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _lastScore! >= 70 ? Colors.green : Colors.orange),
              ),
              child: Column(
                children: [
                  Text(trUiFmt('مطابقة الجملة {0}%', [_lastScore]), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  if (_spokenText.isNotEmpty) GermanText(trUiFmt('ما قلته: {0}', [_spokenText]), textAlign: TextAlign.center),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(onPressed: _nextPhrase, icon: const Icon(Icons.skip_next_rounded), label: Text(trUi('الجملة التالية'))),
        ],
      ),
    );
  }
}
