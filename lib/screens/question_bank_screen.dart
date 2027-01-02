import '../services/study_tools.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../widgets/exam_disclaimer.dart';
import '../services/app_strings.dart';

class QuestionBankScreen extends StatefulWidget {
  final AppState appState;

  const QuestionBankScreen({super.key, required this.appState});

  @override
  State<QuestionBankScreen> createState() => _QuestionBankScreenState();
}

class _QuestionBankScreenState extends State<QuestionBankScreen> {
  String _level = 'ALL';
  int _sessionSize = 15;
  bool _inSession = false;
  bool _finished = false;
  List<QuestionBankItem> _sessionQs = [];
  int _idx = 0;
  int _correct = 0;
  bool _answered = false;
  String? _selectedOpt;
  bool _showHint = false;
  final Map<String, int> _catTotal = {};
  final Map<String, int> _catWrong = {};

  void _startSession() {
    if (_level == 'SAVED') {
      final savedPool = widget.appState.questionBank
          .where((q) => widget.appState.bookmarkedQuestionIds.contains(q.id))
          .toList();
      if (savedPool.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trUi('لا توجد أسئلة محفوظة في المفضلة بعد.'))),
        );
        return;
      }
      savedPool.shuffle(Random());
      setState(() {
        _sessionQs = savedPool.take(_sessionSize).toList();
        _inSession = true;
        _finished = false;
        _idx = 0;
        _correct = 0;
        _answered = false;
        _selectedOpt = null;
        _showHint = false;
        _catTotal.clear();
        _catWrong.clear();
      });
      return;
    }

    final pool = widget.appState.questionBank
        .where((q) => (_level == 'ALL' || q.level == _level) && widget.appState.dueMistake(q.id))
        .toList();
    var unseen = pool.where((q) => !widget.appState.seenBankQuestionIds.contains(q.id)).toList();
    if (unseen.length < _sessionSize) {
      widget.appState.resetSeenBankQuestions(_level);
      unseen = List<QuestionBankItem>.from(pool);
    }
    if (unseen.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('لا توجد أسئلة.'))),
      );
      return;
    }
    unseen.shuffle(Random());
    final buckets=<String,List<QuestionBankItem>>{};
    for(final q in unseen){(buckets[q.category]??=[]).add(q);}
    final balanced=<QuestionBankItem>[];
    while(balanced.length<_sessionSize && balanced.length<unseen.length) {
      for(final bucket in buckets.values) {
        if(bucket.isNotEmpty) balanced.add(bucket.removeLast());
      }
    }
    setState(() {
      _sessionQs = balanced.take(_sessionSize).toList();
      _inSession = true;
      _finished = false;
      _idx = 0;
      _correct = 0;
      _answered = false;
      _selectedOpt = null;
      _showHint = false;
      _catTotal.clear();
      _catWrong.clear();
    });
  }

  void _answer(String opt) {
    if (_answered) return;
    final q = _sessionQs[_idx];
    final ok = opt == q.answer;
    if (ok) {
      widget.appState.clearMistake(q.id);
    } else {
      widget.appState.recordMistake(q.id);
    }
    _catTotal[q.category] = (_catTotal[q.category] ?? 0) + 1;
    if (!ok) {
      _catWrong[q.category] = (_catWrong[q.category] ?? 0) + 1;
      SoundService().playWrong();
    } else {
      _correct++;
      SoundService().playCorrect();
    }
    setState(() {
      _answered = true;
      _selectedOpt = opt;
    });
  }

  void _next() {
    if (_idx + 1 < _sessionQs.length) {
      setState(() {
        _idx++;
        _answered = false;
        _selectedOpt = null;
        _showHint = false;
      });
    } else {
      widget.appState.markBankQuestionsSeen(_sessionQs.map((e) => e.id));
      widget.appState.addXp(_correct * 5 + 20, addMinutes: 4);
      SoundService().playLevelUp();
      setState(() => _finished = true);
    }
  }

  String _catNameAr(String cat) {
    switch (cat) {
      case 'artikel':
        return trUi('أدوات التعريف (der/die/das)');
      case 'plural':
        return trUi('صيغ الجمع (Plural)');
      case 'verben':
        return trUi('تصريف الأفعال والأزمنة');
      case 'wortschatz':
        return trUi('المفردات في السياق');
      case 'kasus':
        return trUi('الحالات الإعرابية (Nom/Akk/Dat/Gen)');
      case 'praepositionen':
        return trUi('حروف الجر');
      case 'satzbau':
        return trUi('بناء الجملة والروابط');
      default:
        return StudySkills.label(cat);
    }
  }

  String _buildDiagnosticAdvice(int pct) {
    final weakCats = _catWrong.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (weakCats.isEmpty) {
      return trUi('أداء استثنائي 100%! مستواك ممتاز جداً — أنصحك بالانتقال للتحدي الأعلى أو تجربة محاكي امتحان DeutschMeister.');
    }
    final topWeak = _catNameAr(weakCats.first.key);
    if (pct >= 80) {
      return trUiFmt('مستوى رائع جداً! استمر على هذا الإيقاع القوي، ومع مراجعة سريعة لـ «{0}» هتوصل للكمال بإذن الله.', [topWeak]);
    } else if (pct >= 55) {
      return trUiFmt('مجهود جميل وبتتقدم بثبات! نصيحتي ليك الآن تركز شوية على «{0}» باستخدام بطاقة القواعد ومراجعة SRS قبل الجلسة الجاية.', [topWeak]);
    } else {
      return trUiFmt('بداية شجاعة — الغلط هو أسرع طريق لتثبيت المعلومة! ركّز اليوم على «{0}» واسأل مساعد Gemini يشرحلك النقاط اللي وقفت فيها.', [topWeak]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalBank = widget.appState.questionBank.length;
    final seenCount = widget.appState.seenBankQuestionIds.length;

    if (!_inSession) {
      return Scaffold(
        appBar: AppBar(title: Text(trUiFmt('بنك الأسئلة العملاق ({0} سؤال)', [totalBank]))),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    const Icon(Icons.quiz_rounded, size: 52, color: Colors.indigo),
                    const SizedBox(height: 10),
                    Text(trUiFmt('{0} سؤال عشوائي بدون تكرار', [totalBank]), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(trUiFmt('حليت حتى الآن: {0} من {1} سؤال', [seenCount, totalBank]), style: TextStyle(color: Colors.grey.shade600)),
                    const SizedBox(height: 6),
                    Text(trUi('ملاحظة: بداية من B1 و B2 الأسئلة والشرح بالألمانية الصافية مع زر تلميح بالعربي.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const ExamDisclaimer(),
            Text(trUi('اختر المستوى:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: ['ALL', 'SAVED', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((l) => ChoiceChip(
                    label: Text(
                      l == 'ALL'
                          ? trUi('كل المستويات')
                          : (l == 'SAVED'
                              ? trUiFmt('⭐ المفضلة ({0})', [widget.appState.bookmarkedQuestionIds.length])
                              : l),
                    ),
                    selected: _level == l,
                    onSelected: (_) => setState(() => _level = l),
                  )).toList(),
            ),
            const SizedBox(height: 16),
            Text(trUi('عدد أسئلة الجلسة:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            Row(
              children: [10, 15, 25, 40].map((n) => Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Center(child: Text('$n')),
                        selected: _sessionSize == n,
                        onSelected: (_) => setState(() => _sessionSize = n),
                      ),
                    ),
                  )).toList(),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: _startSession,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(trUi('ابدأ جلسة أسئلة عشوائية الآن'), style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      );
    }

    if (_finished) {
      final pct = _sessionQs.isEmpty ? 0 : ((_correct / _sessionQs.length) * 100).round();
      final cheer = pct >= 85 ? trUi('ممتاز يا بطل! 🏆') : (pct >= 60 ? trUi('تقدّم رائع! استمر 🔥') : trUi('محاولة شجاعة، كمّل وهتوصل 💪'));
      return Scaffold(
        appBar: AppBar(title: Text(trUi('تقرير التقييم الذكي'))),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Text(cheer, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text('$pct%', style: TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: pct >= 70 ? Colors.green : Colors.orange)),
                    Text(trUiFmt('{0} إجابة صحيحة من {1} (+{2} XP)', [_correct, _sessionQs.length, _correct * 5 + 20])),
                    const Divider(height: 26),
                    Text(_buildDiagnosticAdvice(pct), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.5)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(trUi('تحليل أدائك حسب المهارة:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            ..._catTotal.entries.map((e) {
              final wrong = _catWrong[e.key] ?? 0;
              final ok = e.value - wrong;
              final r = ok / e.value;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(_catNameAr(e.key), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: LinearProgressIndicator(value: r, color: r >= 0.7 ? Colors.green : Colors.orange),
                  trailing: Text('$ok / ${e.value}', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              );
            }),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: _startSession, icon: const Icon(Icons.shuffle), label: Text(trUi('جلسة جديدة بأسئلة مختلفة'))),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: () => setState(() => _inSession = false), child: Text(trUi('العودة لإعدادات البنك'))),
          ],
        ),
      );
    }

    final q = _sessionQs[_idx];
    final isGermanImmersion = q.level.startsWith('B') || q.level.startsWith('C');
    final isListeningQ = q.category == 'hoeren' && (q.word ?? '').isNotEmpty;
    final visiblePrompt = isListeningQ
        ? q.question.replaceFirst(q.word!, '').trim()
        : q.question;

    return Scaffold(
      appBar: AppBar(
        title: Text('${q.level} • ${_idx + 1} / ${_sessionQs.length}'),
        actions: [
          IconButton(
            tooltip: trUi('حفظ السؤال في المفضلة'),
            icon: Icon(
              widget.appState.bookmarkedQuestionIds.contains(q.id) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
              color: Colors.amber,
            ),
            onPressed: () => setState(() => widget.appState.toggleBookmarkedQuestion(q.id)),
          ),
          if (q.hintAr.isNotEmpty)
            TextButton.icon(
              onPressed: () => setState(() => _showHint = !_showHint),
              icon: const Icon(Icons.lightbulb_outline, size: 18),
              label: Text(trUi('تلميح')),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LinearProgressIndicator(value: (_idx + 1) / _sessionQs.length, minHeight: 7),
          const SizedBox(height: 16),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Chip(label: Text('${q.level} • ${_catNameAr(q.category)}', style: const TextStyle(fontSize: 11.5))),
                  const SizedBox(height: 10),
                  if (isListeningQ) ...[
                    FilledButton.icon(
                      onPressed: () => TtsService().speak(q.word!, forceDeviceVoice: true),
                      icon: const Icon(Icons.headphones_rounded),
                      label: Text(trUi('استمع ثم اختر')),
                    ),
                    const SizedBox(height: 10),
                  ],
                  isGermanImmersion
                      ? GermanText(visiblePrompt, style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.bold, height: 1.45))
                      : Text(visiblePrompt, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, height: 1.5)),
                  if (_showHint && q.hintAr.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.amber.withOpacity(0.16), borderRadius: BorderRadius.circular(10)),
                      child: Text('💡 ${q.hintAr}', style: const TextStyle(fontSize: 13.5)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          ...q.options.map((opt) {
            final sel = _selectedOpt == opt;
            Color? bg;
            if (_answered) {
              if (opt == q.answer) bg = Colors.green.withOpacity(0.18);
              else if (sel) bg = Colors.red.withOpacity(0.18);
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _answered ? null : () => _answer(opt),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: q.type == 'article' ? ArticleColors.colorFor(opt) : Colors.grey.shade400),
                  ),
                  child: Row(
                    children: [
                      if (q.type == 'article') ...[ArticleBadge(article: opt), const SizedBox(width: 10)],
                      Expanded(
                        child: isGermanImmersion || q.type == 'article'
                            ? GermanText(opt, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))
                            : Text(opt, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (_answered) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: (_selectedOpt == q.answer ? Colors.green : Colors.red).withOpacity(0.13),
                borderRadius: BorderRadius.circular(12),
              ),
              child: isGermanImmersion
                  ? GermanText(q.explanation, style: const TextStyle(fontSize: 14.5))
                  : Text(q.explanation, style: const TextStyle(fontSize: 14.5)),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _next,
              icon: const Icon(Icons.arrow_forward),
              label: Text(_idx + 1 < _sessionQs.length ? (isGermanImmersion ? 'Nächste Frage' : trUi('السؤال التالي')) : (isGermanImmersion ? 'Auswertung anzeigen' : trUi('عرض التقرير'))),
            ),
          ],
        ],
      ),
    );
  }
}
