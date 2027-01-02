import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class QuickRoutineScreen extends StatefulWidget {
  final AppState appState;
  final bool isStreakRescue; // true = 2-min Rescue (4 Qs), false = 5-min Morning Review (8 items)

  const QuickRoutineScreen({super.key, required this.appState, this.isStreakRescue = false});

  @override
  State<QuickRoutineScreen> createState() => _QuickRoutineScreenState();
}

class _QuickRoutineScreenState extends State<QuickRoutineScreen> {
  final Random _rng = Random();
  List<QuestionBankItem> _qs = [];
  int _idx = 0;
  String? _selected;
  bool _answered = false;
  int _score = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final levelQs = widget.appState.questionBank.where((q) => q.level == widget.appState.activeLevel).toList()..shuffle(_rng);
    final pool = levelQs.isNotEmpty ? levelQs : (List<QuestionBankItem>.from(widget.appState.questionBank)..shuffle(_rng));
    _qs = pool.take(widget.isStreakRescue ? 4 : 8).toList();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isStreakRescue ? trUi('🔥 إنقاذ السلسلة (دقيقتين)') : trUi('☀️ المراجعة الصباحية (5 دقائق)');
    if (_qs.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(title)), body: Center(child: Text(trUi('لا توجد أسئلة متاحة.'))));
    }
    if (_done) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.local_fire_department_rounded, size: 78, color: Colors.orange),
                const SizedBox(height: 12),
                Text(
                  widget.isStreakRescue ? trUi('تم إنقاذ سلسلتك اليومية بنجاح! 🔥') : trUi('بداية يوم رائعة! أنهيت مراجعتك الصباحية ☀️'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(trUiFmt('النتيجة: {0} / {1} (+{2} XP)', [_score, _qs.length, widget.isStreakRescue ? 30 : 60]), style: const TextStyle(fontSize: 16)),
                const SizedBox(height: 20),
                FilledButton(onPressed: () => Navigator.pop(context), child: Text(trUi('العودة للرئيسية'))),
              ],
            ),
          ),
        ),
      );
    }

    final q = _qs[_idx];
    return Scaffold(
      appBar: AppBar(title: Text('$title • ${_idx + 1}/${_qs.length}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LinearProgressIndicator(value: (_idx + 1) / _qs.length, minHeight: 7, borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 16),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Chip(label: Text('${q.level} • ${q.category}')),
                      const Spacer(),
                      IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(q.word ?? q.question)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(q.question, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, height: 1.45)),
                  if (q.word != null && q.word!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    GermanText(q.word!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          ...q.options.map((opt) {
            final isSel = _selected == opt;
            final isRight = opt == q.answer;
            Color? bg;
            if (_answered) {
              if (isRight) bg = Colors.green.withOpacity(0.18);
              if (isSel && !isRight) bg = Colors.red.withOpacity(0.18);
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _answered
                    ? null
                    : () {
                        setState(() {
                          _selected = opt;
                          _answered = true;
                          if (isRight) {
                            _score++;
                            HapticFeedback.lightImpact();
                            SoundService().playCorrect();
                          } else {
                            HapticFeedback.heavyImpact();
                            SoundService().playWrong();
                          }
                        });
                      },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(opt, style: const TextStyle(fontSize: 15))),
                      if (_answered && isRight) const Icon(Icons.check_circle, color: Colors.green),
                      if (_answered && isSel && !isRight) const Icon(Icons.cancel, color: Colors.red),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (_answered) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.indigo.withOpacity(0.08), borderRadius: BorderRadius.circular(12)),
              child: Text(q.explanation, style: const TextStyle(fontSize: 13.5, height: 1.45)),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () {
                if (_idx + 1 < _qs.length) {
                  setState(() {
                    _idx++;
                    _selected = null;
                    _answered = false;
                  });
                } else {
                  widget.appState.addXp(widget.isStreakRescue ? 30 : 60, addMinutes: widget.isStreakRescue ? 2 : 5);
                  SoundService().playLevelUp();
                  setState(() => _done = true);
                }
              },
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(_idx + 1 < _qs.length ? trUi('السؤال التالي') : trUi('إنهاء الجلسة')),
            ),
          ],
        ],
      ),
    );
  }
}
