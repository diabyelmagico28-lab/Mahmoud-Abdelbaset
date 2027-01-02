import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class WeaknessDrillScreen extends StatefulWidget {
  final AppState appState;

  const WeaknessDrillScreen({super.key, required this.appState});

  @override
  State<WeaknessDrillScreen> createState() => _WeaknessDrillScreenState();
}

class _WeaknessDrillScreenState extends State<WeaknessDrillScreen> {
  List<QuestionBankItem> _items = [];
  int _idx = 0;
  String? _picked;
  int _correct = 0;
  int _secsLeft = 300; // 5 minutes
  Timer? _timer;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _buildSession();
  }

  void _startTimer() {
    _timer?.cancel();
    _secsLeft = 300;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !TickerMode.getNotifier(context).value || ModalRoute.of(context)?.isCurrent == false) return;
      if (!mounted) { t.cancel(); return; }
      if (_secsLeft <= 1) {
        t.cancel();
        setState(() { _secsLeft = 0; _finished = true; });
      } else if (!_finished) {
        setState(() => _secsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    TtsService().stop();
    super.dispose();
  }

  void _buildSession() {
    final bank = widget.appState.questionBank;
    final mistakes = bank.where((q) => widget.appState.mistakeIds.contains(q.id) && widget.appState.dueMistake(q.id)).toList();
    mistakes.shuffle(Random());
    final pool = List<QuestionBankItem>.from(mistakes.take(12));
    if (pool.length < 12) {
      final levelPool = bank.where((q) => q.level == widget.appState.activeLevel && widget.appState.dueMistake(q.id) && !pool.any((p) => p.id == q.id)).toList();
      levelPool.shuffle(Random());
      pool.addAll(levelPool.take(12 - pool.length));
    }
    setState(() {
      _items = pool;
      _idx = 0;
      _picked = null;
      _correct = 0;
      _finished = false;
    });
    _startTimer();
  }

  void _choose(String opt) {
    if (_picked != null || _items.isEmpty) return;
    final q = _items[_idx];
    final ok = opt == q.answer;
    setState(() {
      _picked = opt;
      if (ok) _correct++;
    });
    if (ok) {
      SoundService().playCorrect();
      widget.appState.clearMistake(q.id);
      widget.appState.addXp(15, addMinutes: 1);
    } else {
      SoundService().playWrong();
      widget.appState.recordMistake(q.id);
    }
  }

  void _next() {
    if (_idx + 1 >= _items.length) {
      _timer?.cancel();
      SoundService().playLevelUp();
      setState(() => _finished = true);
    } else {
      setState(() {
        _idx++;
        _picked = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = (_secsLeft ~/ 60).toString().padLeft(2, '0');
    final s = (_secsLeft % 60).toString().padLeft(2, '0');

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('علاج نقاط الضعف (5 دقايق)')),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(child: Chip(avatar: const Icon(Icons.timer_outlined, size: 16), label: Text('$m:$s'))),
          ),
        ],
      ),
      body: _items.isEmpty
          ? Center(child: Text(trUi('لا توجد أسئلة متاحة حالياً.')))
          : _finished
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.healing_rounded, size: 68, color: Colors.green),
                        const SizedBox(height: 12),
                        Text(trUi('أحسنت! أنهيت جلسة علاج نقاط الضعف'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        Text(trUiFmt('النتيجة: {0} / {1}', [_correct, _items.length]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 20),
                        FilledButton.icon(onPressed: _buildSession, icon: const Icon(Icons.refresh), label: Text(trUi('جلسة علاجية جديدة'))),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    LinearProgressIndicator(value: (_idx + 1) / _items.length, borderRadius: BorderRadius.circular(8)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Chip(label: Text(trUiFmt('سؤال {0} / {1}', [_idx + 1, _items.length]))),
                        const SizedBox(width: 8),
                        Chip(label: Text(_items[_idx].level, style: TextStyle(color: ArticleColors.levelColor(_items[_idx].level), fontWeight: FontWeight.bold))),
                        const Spacer(),
                        if (widget.appState.mistakeIds.contains(_items[_idx].id))
                          Chip(label: Text(trUi('من أخطائك 🎯'), style: TextStyle(fontSize: 11.5))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Card(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(_items[_idx].question, style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold, height: 1.5)),
                            const SizedBox(height: 14),
                            ..._items[_idx].options.map((o) {
                              final isSel = _picked == o;
                              final isRight = o == _items[_idx].answer;
                              Color? bg;
                              if (_picked != null) {
                                if (isRight) bg = Colors.green.withOpacity(0.2);
                                else if (isSel) bg = Colors.red.withOpacity(0.2);
                              }
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: bg,
                                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: _picked == null ? () => _choose(o) : null,
                                  child: Align(alignment: Alignment.centerRight, child: Text(o, style: const TextStyle(fontSize: 15.5))),
                                ),
                              );
                            }),
                            if (_picked != null) ...[
                              const SizedBox(height: 8),
                              Text('💡 ${_items[_idx].explanation}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _next, child: Text(_idx + 1 >= _items.length ? trUi('إنهاء الجلسة') : trUi('السؤال التالي'))),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}
