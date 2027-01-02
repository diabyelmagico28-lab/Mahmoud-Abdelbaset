import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class QuizRunnerWidget extends StatefulWidget {
  final List<ExerciseItem> exercises;
  final int xpReward;
  final String titleAr;
  final VoidCallback onCompleted;
  final void Function(String exerciseId)? onMistake;
  final void Function(String exerciseId)? onCorrect;
  final void Function(ExerciseItem exercise, String? userAnswer, bool isCorrect)? onAskGeminiQuestion;
  final void Function(ExerciseItem exercise, int index)? onCurrentExerciseChanged;
  final bool compact;

  const QuizRunnerWidget({
    super.key,
    required this.exercises,
    required this.xpReward,
    required this.titleAr,
    required this.onCompleted,
    this.onMistake,
    this.onCorrect,
    this.onAskGeminiQuestion,
    this.onCurrentExerciseChanged,
    this.compact = false,
  });

  @override
  State<QuizRunnerWidget> createState() => _QuizRunnerWidgetState();
}

class _QuizRunnerWidgetState extends State<QuizRunnerWidget> {
  int _index = 0;
  int _score = 0;
  bool _answered = false;
  bool _isCorrect = false;
  String? _selectedOption;
  String? _lastSubmittedAnswer;
  final List<int> _chosenWordIndices = [];
  final TextEditingController _fillController = TextEditingController();
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.exercises.isNotEmpty) {
        widget.onCurrentExerciseChanged?.call(widget.exercises[_index], _index);
      }
    });
  }

  @override
  void dispose() {
    _fillController.dispose();
    super.dispose();
  }

  ExerciseItem get _current => widget.exercises[_index];

  static String _normalizeAnswer(String s) {
    return s
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[.!?،,]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _checkAnswer(String userAnswer) {
    if (_answered) return;
    final cleanUser = (_current.type == 'sentence_order' || _current.type == 'fill_blank')
        ? _normalizeAnswer(userAnswer)
        : userAnswer.trim().toLowerCase();
    final cleanTarget = (_current.type == 'sentence_order' || _current.type == 'fill_blank')
        ? _normalizeAnswer(_current.answer)
        : _current.answer.trim().toLowerCase();
    final ok = cleanUser == cleanTarget;
    setState(() {
      _answered = true;
      _isCorrect = ok;
      _lastSubmittedAnswer = userAnswer.trim();
      if (ok) {
        _score++;
      }
    });
    if (ok) {
      SoundService().playCorrect();
      widget.onCorrect?.call(_current.id);
    } else {
      SoundService().playWrong();
      widget.onMistake?.call(_current.id);
    }
  }

  void _next() {
    if (_index + 1 < widget.exercises.length) {
      setState(() {
        _index++;
        _answered = false;
        _isCorrect = false;
        _selectedOption = null;
        _lastSubmittedAnswer = null;
        _chosenWordIndices.clear();
        _fillController.clear();
      });
      widget.onCurrentExerciseChanged?.call(widget.exercises[_index], _index);
    } else {
      setState(() => _finished = true);
      if (_score >= (widget.exercises.length * 0.6).ceil()) {
        SoundService().playLevelUp();
        widget.onCompleted();
      }
    }
  }

  void _restart() {
    setState(() {
      _index = 0;
      _score = 0;
      _answered = false;
      _isCorrect = false;
      _selectedOption = null;
      _lastSubmittedAnswer = null;
      _chosenWordIndices.clear();
      _fillController.clear();
      _finished = false;
    });
    if (widget.exercises.isNotEmpty) {
      widget.onCurrentExerciseChanged?.call(widget.exercises[_index], _index);
    }
  }

  String _categoryLabel(String category) {
    switch (category) {
      case 'grammar':
        return trUi('📐 قواعد الوحدة');
      case 'vocab':
        return trUi('📚 مفردات وأدوات');
      case 'dialogue':
        return trUi('🗣️ فهم المحادثة');
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.exercises.isEmpty) {
      return Center(child: Text(trUi('لا توجد تمارين متاحة حالياً.')));
    }

    if (_finished) {
      final total = widget.exercises.length;
      final passed = _score >= (total * 0.6).ceil();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                passed ? Icons.emoji_events : Icons.refresh_rounded,
                size: 72,
                color: passed ? Colors.amber : Colors.blueGrey,
              ),
              const SizedBox(height: 16),
              Text(
                passed ? trUiFmt('أحسنت! أتممت {0}', [widget.titleAr]) : trUi('محاولة جيدة! جرّب مرة تانية'),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(trUiFmt('نتيجتك: {0} من {1}', [_score, total]), style: Theme.of(context).textTheme.titleLarge),
              if (passed) ...[
                const SizedBox(height: 8),
                Chip(avatar: const Icon(Icons.bolt, color: Colors.amber), label: Text('+${widget.xpReward} XP')),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _restart,
                icon: const Icon(Icons.replay),
                label: Text(trUi('إعادة التمارين')),
              ),
            ],
          ),
        ),
      );
    }

    final ex = _current;
    final progress = (_index + 1) / widget.exercises.length;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(widget.compact ? 0 : 16, widget.compact ? 4 : 16, widget.compact ? 0 : 16, widget.compact ? 8 : 96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: progress, minHeight: 8),
                ),
              ),
              const SizedBox(width: 12),
              Text('${_index + 1} / ${widget.exercises.length}', style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            elevation: 1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ex.category.isNotEmpty || ex.grammarRef.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (ex.category.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: (ex.category == 'grammar'
                                      ? Colors.indigo
                                      : ex.category == 'dialogue'
                                          ? Colors.teal
                                          : Colors.orange)
                                  .withOpacity(0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _categoryLabel(ex.category),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: ex.category == 'grammar'
                                    ? Colors.indigo
                                    : ex.category == 'dialogue'
                                        ? Colors.teal.shade700
                                        : Colors.orange.shade800,
                              ),
                            ),
                          ),
                        if (ex.grammarRef.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              ex.grammarRef,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(ex.questionAr, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, height: 1.5)),
                  if (ex.type == 'article' && ex.word != null) ...[
                    const SizedBox(height: 14),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: GermanText('___ ${ex.word}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (ex.type == 'mcq' || ex.type == 'article')
            ...ex.options.map((opt) {
              final isSelected = _selectedOption == opt;
              Color? tileColor;
              if (_answered) {
                if (opt == ex.answer) tileColor = Colors.green.withOpacity(0.18);
                else if (isSelected && !_isCorrect) tileColor = Colors.red.withOpacity(0.18);
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _answered
                      ? null
                      : () {
                          _selectedOption = opt;
                          _checkAnswer(opt);
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: tileColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ex.type == 'article'
                            ? ArticleColors.colorFor(opt)
                            : (isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        if (ex.type == 'article') ...[
                          ArticleBadge(article: opt, fontSize: 15),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: ex.type == 'article'
                              ? GermanText('$opt ${ex.word ?? ''}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))
                              : Text(opt, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500)),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

          if (ex.type == 'sentence_order') ...[
            Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _chosenWordIndices.isEmpty
                      ? [Text(trUi('اضغط على الكلمات بالأسفل لترتيب الجملة...'), textDirection: AppStrings.textDirection(AppStrings.currentLang))]
                      : _chosenWordIndices
                          .map((wi) => InputChip(
                                label: Text(ex.words[wi]),
                                onPressed: _answered ? null : () => setState(() => _chosenWordIndices.remove(wi)),
                              ))
                          .toList(),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (int wi = 0; wi < ex.words.length; wi++)
                    if (!_chosenWordIndices.contains(wi))
                      ActionChip(
                        label: Text(ex.words[wi], style: const TextStyle(fontSize: 15)),
                        onPressed: _answered ? null : () => setState(() => _chosenWordIndices.add(wi)),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!_answered)
              FilledButton(
                onPressed: _chosenWordIndices.isEmpty
                    ? null
                    : () => _checkAnswer(_chosenWordIndices.map((wi) => ex.words[wi]).join(' ')),
                child: Text(trUi('تحقق من الإجابة')),
              ),
          ],

          if (ex.type == 'fill_blank') ...[
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _fillController,
                enabled: !_answered,
                decoration: InputDecoration(hintText: trUi('اكتب الكلمة الألمانية هنا...'), border: OutlineInputBorder()),
                onSubmitted: _checkAnswer,
              ),
            ),
            const SizedBox(height: 12),
            if (!_answered)
              FilledButton(onPressed: () => _checkAnswer(_fillController.text), child: Text(trUi('تحقق من الإجابة'))),
          ],

          if (_answered) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _isCorrect ? Colors.green.withOpacity(0.14) : Colors.red.withOpacity(0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _isCorrect ? Colors.green : Colors.red),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(_isCorrect ? Icons.check_circle : Icons.cancel, color: _isCorrect ? Colors.green : Colors.red),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isCorrect ? trUi('إجابة صحيحة!') : trUiFmt('الإجابة الصحيحة: {0}', [ex.answer]),
                          style: TextStyle(fontWeight: FontWeight.bold, color: _isCorrect ? Colors.green.shade800 : Colors.red.shade800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(ex.explanationAr, style: const TextStyle(height: 1.4)),
                  if (widget.onAskGeminiQuestion != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => widget.onAskGeminiQuestion!(ex, _lastSubmittedAnswer, _isCorrect),
                      icon: const Icon(Icons.auto_awesome, size: 17),
                      label: Text(trUi('اسأل Gemini عن هذا السؤال')),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _next,
              icon: const Icon(Icons.arrow_forward),
              label: Text(_index + 1 < widget.exercises.length ? trUi('السؤال التالي') : trUi('عرض النتيجة')),
            ),
          ],
        ],
      ),
    );
  }
}
