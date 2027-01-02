import 'exam_paper_screen.dart';
import '../services/ad_service.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/academic_models.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/exam_disclaimer.dart';
import '../widgets/ai_report.dart';

class MockExamScreen extends StatefulWidget {
  final AppState appState;
  final String? level;

  const MockExamScreen({super.key, required this.appState, this.level});

  @override
  State<MockExamScreen> createState() => _MockExamScreenState();
}

class _MockExamScreenState extends State<MockExamScreen> {
  final Random _rng = Random();
  String _selectedLevel = 'A1';
  MockExam? _currentExam;
  late List<SimpleExamQuestion> _reading, _listening;

  // Step-by-step Lesen state (4 questions)
  int _lesenIdx = 0;
  String? _lesenSelected;
  bool _lesenAnswered = false;
  int _lesenScore = 0;
  bool _lesenFinished = false;
  bool _showLesenHint = false;

  // Step-by-step Hoeren state (4 questions)
  int _hoerenIdx = 0;
  String? _hoerenSelected;
  bool _hoerenAnswered = false;
  int _hoerenScore = 0;
  bool _hoerenFinished = false;
  bool _showHoerenHint = false;
  bool _showHoerenScript = false;

  // Optional Exam Countdown Timer
  Timer? _timer;
  int _secondsLeft = 0;
  bool _timerRunning = false;

  // Schreiben + AI Grading & Extra Exam Generation
  final TextEditingController _writingCtrl = TextEditingController();
  int _attempt = 0;
  bool _grading = false;
  String? _aiFeedback;
  bool _generatingExam = false;
  String? _aiGeneratedExamText;
  final Set<String> _sessionSeenExamIds = {};

  @override
  void initState() {
    super.initState();
    _writingCtrl.addListener(_onWritingChanged);
    _selectedLevel = widget.level ?? widget.appState.activeLevel;
    _pickNextRandomExam();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _writingCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    setState(() {
      _timerRunning = false;
      _secondsLeft = 0;
    });
  }

  void _startTimer(int minutes) {
    _timer?.cancel();
    setState(() {
      _secondsLeft = minutes * 60;
      _timerRunning = true;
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
          _timerRunning = false;
        });
        SoundService().playWrong();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trUi('⏰ انتهى وقت القسم! يمكنك المتابعة أو تسليم إجابتك.'))),
        );
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  String _formatTimer(int secs) {
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _pickNextRandomExam() {
    _timer?.cancel();
    final all = widget.appState.mockExams.where((e) => e.level == _selectedLevel).toList();
    if (all.isEmpty) return;
    final unseen = all
        .where((e) => !widget.appState.practiced(e.id) && !_sessionSeenExamIds.contains(e.id))
        .toList();
    final sessionUnseen = all.where((e) => !_sessionSeenExamIds.contains(e.id)).toList();
    final pool = unseen.isNotEmpty
        ? unseen
        : (sessionUnseen.isNotEmpty ? sessionUnseen : all);
    if (unseen.isEmpty && sessionUnseen.isEmpty) {
      _sessionSeenExamIds.removeWhere((id) => all.any((e) => e.id == id));
    }
    final picked = pool[_rng.nextInt(pool.length)];
    _sessionSeenExamIds.add(picked.id);
    setState(() {
      _attempt++;
      _grading = false;
      _currentExam = picked;
      _reading = SimpleExamQuestion.attempt(picked.lesenQuestions, _rng);
      _listening = SimpleExamQuestion.attempt(picked.hoerenQuestions, _rng);
      _lesenIdx = 0;
      _lesenSelected = null;
      _lesenAnswered = false;
      _lesenScore = 0;
      _lesenFinished = false;
      _showLesenHint = false;

      _hoerenIdx = 0;
      _hoerenSelected = null;
      _hoerenAnswered = false;
      _hoerenScore = 0;
      _hoerenFinished = false;
      _showHoerenHint = false;
      _showHoerenScript = false;

      _timerRunning = false;
      _secondsLeft = 0;
      _aiFeedback = null;
      _writingCtrl.clear();
    });
  }

  void _checkExamCompletion() {
    final exam = _currentExam;
    if (exam == null || !_lesenFinished || !_hoerenFinished) return;
    final totalQs = exam.lesenQuestions.length + exam.hoerenQuestions.length;
    final totalScore = _lesenScore + _hoerenScore;
    final pct = totalQs == 0 ? 0 : ((totalScore / totalQs) * 100).round();
    if (totalQs > 0 && totalScore * 100 >= totalQs * 60) {
      final isFirstAward = !widget.appState.practiced(exam.id);
      widget.appState.markMockExamCompleted(exam.id);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(trUi('أتممت التدريب القصير. لا يفتح مستوى جديدًا.'))));
      if (isFirstAward) {
        widget.appState.addXp(80, addMinutes: 5);
        AdService().maybeShowInterstitial(widget.appState);
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.orange.shade800,
          content: Text(
            trUiFmt('⚠️ تحتاج 60% لإكمال التدريب القصير (نتيجتك: {0}%).', [pct]),
          ),
        ),
      );
    }
  }

  String _lastDraft = '';
  void _onWritingChanged() {
    if (_writingCtrl.text == _lastDraft) return;
    _lastDraft = _writingCtrl.text;
    if (!_grading && _aiFeedback == null) return;
    setState(() {
      _attempt++;
      _grading = false;
      _aiFeedback = null;
    });
  }

  Future<void> _gradeWriting(MockExam exam) async {
    if (_grading || exam != _currentExam) return;
    final attempt = _attempt;
    if (_writingCtrl.text.trim().isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات لتصحيح الكتابة بالذكاء الاصطناعي.'))),
      );
      return;
    }
    setState(() {
      _grading = true;
      _aiFeedback = null;
    });
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.writing,
        levelOverride: exam.level,
        lessonContext: trUiFmt('تصحيح امتحان DeutschMeister ({0}): {1}', [exam.level, exam.schreibenPromptAr]),
        userText: trUiFmt('قيّم إجابتي حسب معايير DeutschMeister الأربعة (Aufgabenerfüllung, Kohärenz, Wortschatz, Strukturen) وأعطني درجة من 25 ثم النسخة المصححة والمحسّنة:\n\n{0}', [_writingCtrl.text.trim()]),
      );
      if (!mounted || attempt != _attempt) return;
      setState(() => _aiFeedback = res);
    } catch (e) {
      if (!mounted || attempt != _attempt) return;
      setState(() => _aiFeedback = trUiFmt('تعذر التصحيح: {0}', [e]));
    } finally {
      if (mounted && attempt == _attempt) setState(() => _grading = false);
    }
  }

  Future<void> _generateExtraExamWithAi() async {
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات لتوليد نموذج امتحان إضافي.'))),
      );
      return;
    }
    setState(() {
      _generatingExam = true;
      _aiGeneratedExamText = null;
    });
    final isGermanOnly = _selectedLevel == 'B1' || _selectedLevel == 'B2';
    final prompt = isGermanOnly
        ? 'Erstelle einen komplett neuen DeutschMeister Modelltest auf Niveau $_selectedLevel auf Deutsch mit: 1. Einem längeren Lesetext + 4 Multiple-Choice-Fragen + Lösungen, 2. Einem Hörtext-Skript + 4 Fragen + Lösungen, 3. Einer konkreten Schreibaufgabe, 4. Einer Sprechaufgabe mit Redemitteln.'
        : trUiFmt('أنشئ نموذج امتحان DeutschMeister جديد ومختلف تماماً لمستوى {0} يشمل: 1. نص قراءة ألماني متوسط + 4 أسئلة اختيار من متعدد مع الإجابات، 2. نص استماع ألماني + 4 أسئلة مع الإجابات، 3. سؤال كتابة واضح، 4. سؤال محادثة مع جمل مساعدة.', [_selectedLevel]);
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.quiz,
        levelOverride: _selectedLevel,
        lessonContext: trUiFmt('توليد نموذج امتحان DeutschMeister إضافي لمستوى {0}', [_selectedLevel]),
        userText: prompt,
      );
      if (!mounted) return;
      setState(() => _aiGeneratedExamText = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _aiGeneratedExamText = trUiFmt('تعذر توليد النموذج: {0}', [e]));
    } finally {
      if (mounted) setState(() => _generatingExam = false);
    }
  }

  Widget _buildStepQuestionCard({
    required List<SimpleExamQuestion> questions,
    required int currentIndex,
    required String? selectedOpt,
    required bool answered,
    required bool finished,
    required int score,
    required bool isGermanImmersion,
    required bool showHint,
    required VoidCallback onToggleHint,
    required void Function(String opt) onSelect,
    required VoidCallback onNext,
    required VoidCallback onRestart,
  }) {
    if (finished) {
      final pct = questions.isEmpty ? 0 : (score * 100 ~/ questions.length);
      return Card(
        color: (pct >= 75 ? Colors.green : Colors.orange).withOpacity(0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Icon(pct >= 75 ? Icons.emoji_events_rounded : Icons.fact_check_rounded,
                  size: 46, color: pct >= 75 ? Colors.green : Colors.orange),
              const SizedBox(height: 8),
              Text(
                isGermanImmersion
                    ? 'Teil abgeschlossen: $score / ${questions.length} ($pct%)'
                    : trUiFmt('أنهيت هذا القسم: {0} من {1} ({2}%)', [score, questions.length, pct]),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: onRestart,
                icon: const Icon(Icons.replay_rounded),
                label: Text(isGermanImmersion ? 'Noch einmal üben' : trUi('إعادة الأسئلة')),
              ),
            ],
          ),
        ),
      );
    }

    final q = questions[currentIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Chip(
              label: Text(
                isGermanImmersion
                    ? 'Frage ${currentIndex + 1} von ${questions.length}'
                    : trUiFmt('السؤال {0} من {1}', [currentIndex + 1, questions.length]),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const Spacer(),
            if (isGermanImmersion && q.hintAr.isNotEmpty)
              TextButton.icon(
                onPressed: onToggleHint,
                icon: const Icon(Icons.translate_rounded, size: 17),
                label: Text(showHint ? trUi('إخفاء التلميح') : trUi('تلميح بالعربي')),
              ),
          ],
        ),
        LinearProgressIndicator(
          value: (currentIndex + 1) / questions.length,
          minHeight: 6,
          borderRadius: BorderRadius.circular(6),
        ),
        const SizedBox(height: 10),
        Text(q.q, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.4)),
        if (showHint && q.hintAr.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: Colors.amber.withOpacity(0.14), borderRadius: BorderRadius.circular(10)),
            child: Text('💡 ${q.hintAr}', style: const TextStyle(fontSize: 13.5)),
          ),
        ],
        const SizedBox(height: 10),
        ...q.opts.map((opt) {
          final isSel = selectedOpt == opt;
          final isCorrect = opt == q.ans;
          Color? bg;
          Color border = Colors.grey.shade400;
          if (answered) {
            if (isCorrect) {
              bg = Colors.green.withOpacity(0.16);
              border = Colors.green;
            } else if (isSel && !isCorrect) {
              bg = Colors.red.withOpacity(0.16);
              border = Colors.red;
            }
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: answered ? null : () => onSelect(opt),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: border, width: isSel || (answered && isCorrect) ? 2 : 1),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(opt, style: const TextStyle(fontSize: 14.5))),
                    if (answered && isCorrect) const Icon(Icons.check_circle, color: Colors.green),
                    if (answered && isSel && !isCorrect) const Icon(Icons.cancel, color: Colors.red),
                  ],
                ),
              ),
            ),
          );
        }),
        if (answered) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (selectedOpt == q.ans ? Colors.green : Colors.red).withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              q.exp.isNotEmpty
                  ? q.exp
                  : (selectedOpt == q.ans ? trUi('✅ إجابة صحيحة!') : trUiFmt('❌ الإجابة الصحيحة: {0}', [q.ans])),
              style: const TextStyle(fontSize: 13.5, height: 1.45),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: onNext,
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(
              currentIndex + 1 < questions.length
                  ? (isGermanImmersion ? 'Nächste Frage' : trUi('السؤال التالي'))
                  : (isGermanImmersion ? 'Ergebnis anzeigen' : trUi('عرض نتيجة القسم')),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AdPassGateWidget(
      appState: widget.appState,
      sectionKey: AdService.passExams,
      sectionTitleAr: trUi('امتحانات DeutschMeister'),
      benefitDescriptionAr: trUi('افتح كل نماذج محاكاة امتحانات CEFR (A1–B2) لمدة 3 ساعات كاملة بدون أي إعلانات داخل الامتحان.'),
      icon: Icons.workspace_premium_rounded,
      child: _buildUnlockedContent(context),
    );
  }

  Widget _buildUnlockedContent(BuildContext context) {
    if(_selectedLevel.startsWith('C'))return PaperPicker(widget.appState,_selectedLevel);
    final exam = _currentExam;
    final totalForLevel = widget.appState.mockExams.where((e) => e.level == _selectedLevel).length;
    final doneForLevel = widget.appState.mockExams
        .where((e) => e.level == _selectedLevel && widget.appState.practiced(e.id))
        .length;
    final isGermanImmersion = _selectedLevel == 'B1' || _selectedLevel == 'B2';

    final hasStartedExam = (_lesenIdx > 0 || _hoerenIdx > 0 || _lesenAnswered || _hoerenAnswered || _writingCtrl.text.trim().isNotEmpty) &&
        !(_lesenFinished && _hoerenFinished);

    return PopScope(
      canPop: !hasStartedExam,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !hasStartedExam) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(trUi('تأكيد الخروج من الامتحان')),
            content: Text(trUi('تقدمك في هذا النموذج سيُفقد إذا خرجت الآن. هل تريد الخروج؟')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('استمرار في الامتحان'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(trUi('خروج'))),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          _stopTimer();
          Navigator.pop(context);
        }
      },
      child: DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('تدريبات DeutschMeister')),
          actions: [
            if (_timerRunning)
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _secondsLeft < 60 ? Colors.red : Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '⏱️ ${_formatTimer(_secondsLeft)}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _secondsLeft < 60 ? Colors.white : null,
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: trUi('نموذج عشوائي جديد'),
              icon: const Icon(Icons.shuffle_rounded),
              onPressed: _pickNextRandomExam,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Lesen (4)'),
              Tab(text: 'Hören (4)'),
              Tab(text: 'Schreiben'),
              Tab(text: 'Sprechen'),
            ],
          ),
        ),
        body: Column(
          children: [
            const ExamDisclaimer(),
            OutlinedButton.icon(icon:const Icon(Icons.assignment_outlined),label:Text(trUi('نماذج كاملة')),onPressed:(){
              TtsService().stop();
              Navigator.push(context,MaterialPageRoute(builder:(_)=>PaperPicker(widget.appState,_selectedLevel)));
            }),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: ['A1', 'A2', 'B1', 'B2'].map((lvl) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Text(lvl),
                          selected: _selectedLevel == lvl,
                          onSelected: (_) {
                            _selectedLevel = lvl;
                            _pickNextRandomExam();
                          },
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          trUiFmt('المنجز في {0}: {1} / {2} نموذج (عشوائي بدون تكرار)', [_selectedLevel, doneForLevel, totalForLevel]),
                          style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context), fontWeight: FontWeight.w600),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _generatingExam ? null : _generateExtraExamWithAi,
                        icon: _generatingExam
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.auto_awesome_rounded, size: 17),
                        label: Text(trUi('توليد نموذج AI')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_aiGeneratedExamText != null)
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                constraints: const BoxConstraints(maxHeight: 210),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.deepPurple.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.deepPurple.withOpacity(0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(trUi('✨ نموذج امتحان إضافي مولّد بالذكاء الاصطناعي'),
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _aiGeneratedExamText = null),
                        ),
                      ],
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(_aiGeneratedExamText!, style: const TextStyle(fontSize: 13.5, height: 1.5)),
                            AiReportButton(
                              text: _aiGeneratedExamText!,
                              onHide: () => setState(() => _aiGeneratedExamText = null),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (exam == null)
              Expanded(child: Center(child: Text(trUi('لا توجد نماذج متاحة.'))))
            else
              Expanded(
                child: TabBarView(
                  children: [
                    // TAB 1: LESEN (Bigger passage + 4 step-by-step Qs + Timer)
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(exam.titleAr, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold))),
                            OutlinedButton.icon(
                              onPressed: () => _timerRunning ? _stopTimer() : _startTimer(exam.lesenMinutes),
                              icon: Icon(_timerRunning ? Icons.timer_off_rounded : Icons.timer_rounded, size: 17),
                              label: Text(_timerRunning ? trUi('إيقاف') : trUiFmt('{0} د', [exam.lesenMinutes])),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Card(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('📖 Lesetext', style: TextStyle(fontWeight: FontWeight.bold)),
                                    const Spacer(),
                                    IconButton(
                                      tooltip: trUi('استماع للنص'),
                                      icon: const Icon(Icons.volume_up_rounded),
                                      onPressed: () => TtsService().speak(exam.lesenText),
                                    ),
                                  ],
                                ),
                                GermanText(exam.lesenText, style: TextStyle(fontSize: 15 * widget.appState.readingFontScale, height: 1.65)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildStepQuestionCard(
                          questions: _reading,
                          currentIndex: _lesenIdx,
                          selectedOpt: _lesenSelected,
                          answered: _lesenAnswered,
                          finished: _lesenFinished,
                          score: _lesenScore,
                          isGermanImmersion: isGermanImmersion,
                          showHint: _showLesenHint,
                          onToggleHint: () => setState(() => _showLesenHint = !_showLesenHint),
                          onSelect: (opt) {
                            if (_lesenAnswered || _lesenFinished) return;
                            final q = _reading[_lesenIdx];
                            final ok = opt == q.ans;
                            if (ok) {
                              SoundService().playCorrect();
                              _lesenScore++;
                            } else {
                              SoundService().playWrong();
                            }
                            setState(() {
                              _lesenSelected = opt;
                              _lesenAnswered = true;
                            });
                          },
                          onNext: () {
                            if (!_lesenAnswered || _lesenFinished) return;
                            if (_lesenIdx + 1 < exam.lesenQuestions.length) {
                              setState(() {
                                _lesenIdx++;
                                _lesenSelected = null;
                                _lesenAnswered = false;
                                _showLesenHint = false;
                              });
                            } else {
                              setState(() => _lesenFinished = true);
                              _checkExamCompletion();
                            }
                          },
                          onRestart: () {
                            setState(() {
                              _reading = SimpleExamQuestion.attempt(exam.lesenQuestions, _rng);
                              _lesenIdx = 0;
                              _lesenSelected = null;
                              _lesenAnswered = false;
                              _lesenScore = 0;
                              _lesenFinished = false;
                              _showLesenHint = false;
                            });
                          },
                        ),
                      ],
                    ),

                    // TAB 2: HOEREN (Audio + 4 step-by-step Qs + Timer)
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(exam.titleAr, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold))),
                            OutlinedButton.icon(
                              onPressed: () => _timerRunning ? _stopTimer() : _startTimer(exam.hoerenMinutes),
                              icon: Icon(_timerRunning ? Icons.timer_off_rounded : Icons.timer_rounded, size: 17),
                              label: Text(_timerRunning ? trUi('إيقاف') : trUiFmt('{0} د', [exam.hoerenMinutes])),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Card(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () => TtsService().speak(exam.hoerenText),
                                      icon: const Icon(Icons.headphones_rounded),
                                      label: Text(trUi('تشغيل التسجيل الصوتي')),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => TtsService().speak(exam.hoerenText, slow: true),
                                      icon: const Icon(Icons.slow_motion_video_rounded),
                                      label: Text(trUi('بطيء')),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  onPressed: () => setState(() => _showHoerenScript = !_showHoerenScript),
                                  icon: Icon(_showHoerenScript ? Icons.visibility_off : Icons.article_outlined, size: 17),
                                  label: Text(_showHoerenScript ? trUi('إخفاء نص الاستماع') : trUi('إظهار نص الاستماع (للمراجعة)')),
                                ),
                                if (_showHoerenScript)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: GermanText(exam.hoerenText, style: const TextStyle(fontSize: 14, height: 1.55)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildStepQuestionCard(
                          questions: _listening,
                          currentIndex: _hoerenIdx,
                          selectedOpt: _hoerenSelected,
                          answered: _hoerenAnswered,
                          finished: _hoerenFinished,
                          score: _hoerenScore,
                          isGermanImmersion: isGermanImmersion,
                          showHint: _showHoerenHint,
                          onToggleHint: () => setState(() => _showHoerenHint = !_showHoerenHint),
                          onSelect: (opt) {
                            if (_hoerenAnswered || _hoerenFinished) return;
                            final q = _listening[_hoerenIdx];
                            final ok = opt == q.ans;
                            if (ok) {
                              SoundService().playCorrect();
                              _hoerenScore++;
                            } else {
                              SoundService().playWrong();
                            }
                            setState(() {
                              _hoerenSelected = opt;
                              _hoerenAnswered = true;
                            });
                          },
                          onNext: () {
                            if (!_hoerenAnswered || _hoerenFinished) return;
                            if (_hoerenIdx + 1 < exam.hoerenQuestions.length) {
                              setState(() {
                                _hoerenIdx++;
                                _hoerenSelected = null;
                                _hoerenAnswered = false;
                                _showHoerenHint = false;
                              });
                            } else {
                              setState(() => _hoerenFinished = true);
                              _checkExamCompletion();
                            }
                          },
                          onRestart: () {
                            setState(() {
                              _listening = SimpleExamQuestion.attempt(exam.hoerenQuestions, _rng);
                              _hoerenIdx = 0;
                              _hoerenSelected = null;
                              _hoerenAnswered = false;
                              _hoerenScore = 0;
                              _hoerenFinished = false;
                              _showHoerenHint = false;
                            });
                          },
                        ),
                      ],
                    ),

                    // TAB 3: SCHREIBEN
                    ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(16),
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(exam.schreibenPromptAr, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, height: 1.5))),
                            OutlinedButton.icon(
                              onPressed: () => _timerRunning ? _stopTimer() : _startTimer(exam.schreibenMinutes),
                              icon: Icon(_timerRunning ? Icons.timer_off_rounded : Icons.timer_rounded, size: 17),
                              label: Text(_timerRunning ? trUi('إيقاف') : trUiFmt('{0} د', [exam.schreibenMinutes])),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _writingCtrl,
                          onChanged: (_) => setState(() {}),
                          maxLines: 7,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            hintText: 'Schreiben Sie Ihre Antwort auf Deutsch...',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          alignment: WrapAlignment.center,
                          children: ['ä', 'ö', 'ü', 'ß', 'Ä', 'Ö', 'Ü'].map((ch) => ActionChip(
                                label: Text(ch, style: const TextStyle(fontWeight: FontWeight.bold)),
                                onPressed: () {
                                  final t = _writingCtrl.text;
                                  final sel = _writingCtrl.selection;
                                  final p = sel.isValid ? sel.start : t.length;
                                  _writingCtrl.value = TextEditingValue(text: t.substring(0, p) + ch + t.substring(p), selection: TextSelection.collapsed(offset: p + 1));
                                },
                              )).toList(),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _grading ? null : () => _gradeWriting(exam),
                          icon: _grading
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.auto_awesome_rounded),
                          label: Text(trUi('تصحيح وتقييم بالذكاء الاصطناعي (درجة / 25)')),
                        ),
                        if (_aiFeedback != null) ...[
                          const SizedBox(height: 14),
                          Card(
                            color: Colors.indigo.withOpacity(0.08),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SelectableText(_aiFeedback!, style: const TextStyle(fontSize: 14, height: 1.55)),
                                  AiReportButton(
                                    text: _aiFeedback!,
                                    onHide: () => setState(() => _aiFeedback = null),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),

                    // TAB 4: SPRECHEN
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text(exam.sprechenPromptAr, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, height: 1.5)),
                        const SizedBox(height: 12),
                        ...exam.examDialogue.map((line) => Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              child: ListTile(
                                title: GermanText('${line.speaker}: ${line.de}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(line.ar),
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.volume_up_rounded),
                                  onPressed: () => TtsService().speak(line.de),
                                ),
                              ),
                            )),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _pickNextRandomExam,
                          icon: const Icon(Icons.shuffle_rounded),
                          label: Text(trUi('الانتقال لنموذج امتحان عشوائي جديد')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}
