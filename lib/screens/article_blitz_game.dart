import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class ArticleBlitzGame extends StatefulWidget {
  final AppState appState;

  const ArticleBlitzGame({super.key, required this.appState});

  @override
  State<ArticleBlitzGame> createState() => _ArticleBlitzGameState();
}

class _ArticleBlitzGameState extends State<ArticleBlitzGame> {
  final Random _rng = Random();
  late List<VocabItem> _nouns;
  VocabItem? _current;
  Timer? _timer;
  int _secondsLeft = 60;
  int _score = 0;
  int _combo = 0;
  bool _running = false;
  bool _finished = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _nouns = widget.appState.allVocab
        .where((v) => v.article == 'der' || v.article == 'die' || v.article == 'das')
        .toList();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startGame() {
    _timer?.cancel();
    setState(() {
      _secondsLeft = 60;
      _score = 0;
      _combo = 0;
      _running = true;
      _finished = false;
      _feedback = null;
      _current = _nouns[_rng.nextInt(_nouns.length)];
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !TickerMode.getNotifier(context).value || ModalRoute.of(context)?.isCurrent == false) return;
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        t.cancel();
        setState(() {
          _secondsLeft = 0;
          _running = false;
          _finished = true;
        });
        SoundService().playLevelUp();
        widget.appState.updateBlitzHighScore(_score);
        if (_score > 0) widget.appState.addXp((_score / 2).round().clamp(10, 150));
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _answer(String chosen) {
    if (!_running || _current == null) return;
    final correct = chosen == _current!.article;
    if (correct) {
      _combo++;
      final mult = _combo >= 5 ? 3 : (_combo >= 3 ? 2 : 1);
      _score += 10 * mult;
      if (_combo >= 3) {
        SoundService().playCombo();
      } else {
        SoundService().playCorrect();
      }
      _feedback = '✅ ${_current!.fullGerman} (+${10 * mult})';
    } else {
      _combo = 0;
      SoundService().playWrong();
      _feedback = trUiFmt('❌ الصحيح: {0}', [_current!.fullGerman]);
    }
    setState(() {
      _current = _nouns[_rng.nextInt(_nouns.length)];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('تحدي الأدوات السريع (Blitz)')),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(
              child: Text(trUiFmt('🏆 الأعلى: {0}', [widget.appState.blitzHighScore]),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: !_running
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.asset('assets/images/arcade_arena.jpg', height: 170, width: double.infinity, fit: BoxFit.cover),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      _finished ? trUiFmt('انتهى الوقت! نتيجتك: {0} نقطة', [_score]) : trUi('تحدي الـ 60 ثانية: Der / Die / Das'),
                      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _finished
                          ? trUiFmt('أعلى رقم مسجل لك: {0} نقطة', [widget.appState.blitzHighScore])
                          : trUi('اختبر سرعة بديهتك في أدوات التعريف الألمانية واجمع نقاط Combo مضاعفة!'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _startGame,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(_finished ? trUi('العب مرة أخرى') : trUi('ابدأ التحدي الآن')),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.timer, color: Colors.red),
                        label: Text(trUiFmt('{0} ث', [_secondsLeft]), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      if (_combo >= 2)
                        Chip(
                          avatar: const Icon(Icons.local_fire_department, color: Colors.orange),
                          label: Text('Combo x$_combo', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      Chip(
                        avatar: const Icon(Icons.star, color: Colors.amber),
                        label: Text('$_score', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (_feedback != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(_feedback!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 22),
                      child: Column(
                        children: [
                          GermanText(
                            _current?.word ?? '',
                            style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _current?.arabic ?? '',
                            style: TextStyle(fontSize: 18, color: Colors.grey.shade600),
                          ),
                          const SizedBox(height: 8),
                          IconButton(
                            icon: const Icon(Icons.volume_up_rounded),
                            onPressed: () {
                              if (_current != null) TtsService().speak(_current!.word);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      _artBtn('der', const Color(0xFF2563EB)),
                      const SizedBox(width: 10),
                      _artBtn('die', const Color(0xFFDC2626)),
                      const SizedBox(width: 10),
                      _artBtn('das', const Color(0xFF16A34A)),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ),
      ),
    );
  }

  Widget _artBtn(String art, Color color) {
    return Expanded(
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: () => _answer(art),
        child: Text(art, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      ),
    );
  }
}
