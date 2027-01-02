import '../services/tts_service.dart';
import '../services/study_tools.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class PlacementTestScreen extends StatefulWidget {
  final AppState appState;

  const PlacementTestScreen({super.key, required this.appState});

  @override
  State<PlacementTestScreen> createState() => _PlacementTestScreenState();
}

class _PlacementTestScreenState extends State<PlacementTestScreen> {
  late List<QuestionBankItem> _qs;
  int _idx = 0;
  int _correct = 0;
  bool _done = false;
  String _recommendedLevel = 'A1';

  @override
  void initState() {
    super.initState();
    _buildFreshTest();
  }

  final _adaptive = AdaptivePlacement();
  final _pool = <QuestionBankItem>[];
  static const _limit = 24;
  bool _heard = false;
  @override
  void dispose() {
    TtsService().stop();
    super.dispose();
  }

  void _buildFreshTest() {
    _pool.addAll(widget.appState.questionBank);
    _pool.shuffle(Random());
    _qs = [];
    _nextQuestion();
  }

  void _nextQuestion() {
    if (_pool.isEmpty) return;
    _heard = false;
    final skill=StudySkills.plan[_qs.length];
    final candidates = _pool.where((q) => q.level == _adaptive.level && StudySkills.group(q.category)==skill).toList();
    if(candidates.isEmpty) candidates.addAll(_pool.where((q)=>StudySkills.group(q.category)==skill));
    if (candidates.isEmpty) candidates.addAll(_pool);
    int seen(String cat) => _qs.where((q)=>q.category==cat).length;
    final best = candidates.reduce((a,b) => seen(a.category)<=seen(b.category)?a:b);
    _pool.remove(best);
    _qs.add(best);
  }

  void _pick(String opt) {
    if (_done) return;
    final q = _qs[_idx];
    final right = opt == q.answer;
    TtsService().stop();
    _adaptive.answer(StudySkills.group(q.category), right);
    if (right) {
      _correct++;
      SoundService().playCorrect();
    } else {
      SoundService().playWrong();
    }
    if (_idx + 1 < _limit && _pool.isNotEmpty) {
      _nextQuestion();
      setState(() => _idx++);
    } else {
      setState(() {
        _done = true;
        _recommendedLevel = _adaptive.level;
      });
      SoundService().playLevelUp();
      widget.appState.applyPlacementResult(_recommendedLevel);
      widget.appState.addXp(60, addMinutes: 3);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_qs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(trUi('تحديد المستوى'))),
        body: Center(child: Text(trUi('لا توجد أسئلة.'))),
      );
    }

    if (_done) {
      final col = ArticleColors.levelColor(_recommendedLevel);
      return Scaffold(
        appBar: AppBar(title: Text(trUi('نتيجة تحديد المستوى'))),
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(radius: 48, backgroundColor: col.withOpacity(0.18), child: Text(_recommendedLevel, style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold, color: col))),
                const SizedBox(height: 18),
                Text(trUiFmt('مستواك المقترح الآن هو {0}', [_recommendedLevel]), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(trUiFmt('أجبت بشكل صحيح على {0} من {1} سؤال عشوائي متدرّج، وتم ضبط مسارك تلقائياً على {2}.', [_correct, _qs.length, _recommendedLevel]), textAlign: TextAlign.center),
                Text(trUi('تقدير تعليمي داخلي وليس شهادة معتمدة'),textAlign:TextAlign.center),
                for (final skill in _adaptive.total.keys)
                  ListTile(
                    title: Text(StudySkills.label(skill)),
                    trailing: Text('${_adaptive.correct[skill] ?? 0}/${_adaptive.total[skill]}'),
                  ),
                const SizedBox(height: 22),
                FilledButton(onPressed: () => Navigator.pop(context), child: Text(trUi('ابدأ التعلم من مستواي الآن'))),
              ],
            ),
          ),
        ),
      );
    }

    final q = _qs[_idx];
    final audio = q.category == 'hoeren' && (q.word ?? '').isNotEmpty;
    final isDe = q.level == 'B1' || q.level == 'B2';
    return Scaffold(
      appBar: AppBar(title: Text(trUiFmt('تحديد المستوى المتدرج ({0}/{1})', [_idx + 1, min(_limit, _pool.length + _qs.length)]))),
      body: Padding(
        padding: const EdgeInsets.all(18),
        child: ListView(
          children: [
            LinearProgressIndicator(value: (_idx + 1) / min(_limit, _pool.length + _qs.length), minHeight: 8),
            const SizedBox(height: 16),
            Chip(label: Text(trUiFmt('سؤال مستوى {0}', [q.level]))),
            const SizedBox(height: 12),
            if (audio)
              FilledButton.icon(
                onPressed: () async {
                  if (mounted && _qs[_idx] == q) setState(() => _heard = true);
                  try {
                    await TtsService()
                        .speak(q.word!, forceDeviceVoice: true, awaitCompletion: true)
                        .timeout(const Duration(seconds: 4));
                  } catch (_) {}
                },
                icon: const Icon(Icons.headphones),
                label: Text(trUi('استمع ثم اختر')),
              ),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: audio
                    ? (isDe
                        ? GermanText(q.question.replaceFirst(q.word!, '').trim(), style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold))
                        : Text(q.question.replaceFirst(q.word!, '').trim(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)))
                    : isDe
                        ? GermanText(q.question, style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold))
                        : Text(q.question, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 16),
            ...q.options.map((opt) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
                    onPressed: audio && !_heard ? null : () => _pick(opt),
                    child: isDe ? GermanText(opt, style: const TextStyle(fontSize: 15.5)) : Text(opt, style: const TextStyle(fontSize: 15.5)),
                  ),
                )),
          ],
        ),
      ),
    );
  }
}
