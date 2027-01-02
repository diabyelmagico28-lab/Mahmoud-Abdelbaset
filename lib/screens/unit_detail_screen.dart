import '../widgets/live_teacher_call_bar.dart';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/curriculum_models.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../services/ad_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import 'gemini_tutor_screen.dart';
import 'quiz_runner_widget.dart';
import '../services/app_strings.dart';

class UnitDetailScreen extends StatefulWidget {
  final LessonUnit unit;
  final AppState appState;
  final VoidCallback onJumpToGemini;

  const UnitDetailScreen({
    super.key,
    required this.unit,
    required this.appState,
    required this.onJumpToGemini,
  });

  @override
  State<UnitDetailScreen> createState() => _UnitDetailScreenState();
}

class _UnitDetailScreenState extends State<UnitDetailScreen> with SingleTickerProviderStateMixin {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  late final TabController _tabController;
  final Set<String> _revealedArabicIds = {};
  final Set<int> _passedGrammarDrillIndices = {};
  bool _showPassageAr = false;
  bool _hideDialogueTranslation = false;

  int _currentTabIdx = 0;
  ExerciseItem? _currentUnitExercise;

  bool _playingDialogue = false;
  int _activeDialogueIdx = -1;
  int _activeLineIdx = -1;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_onTabChanged);
    if (widget.unit.exercises.isNotEmpty) {
      _currentUnitExercise = widget.unit.exercises.first;
    }
  }

  void _onTabChanged() {
    if (_tabController.index != _currentTabIdx && mounted) {
      setState(() => _currentTabIdx = _tabController.index);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    TtsService().stop();
    _callCtrl.dispose();
    super.dispose();
  }

  String _unitGrammarSummary({int maxTopics = 2}) {
    final unit = widget.unit;
    return unit.grammar.take(maxTopics).map((g) {
      final f = g.formula.isNotEmpty ? ' | Formula: ${g.formula}' : '';
      final err = g.commonMistakeAr.isNotEmpty ? ' | Common mistake: ${g.commonMistakeAr}' : '';
      return '- ${g.titleAr} (${g.titleDe}): ${g.explanationAr}$f$err';
    }).join('\n');
  }

  String _tabDisplayName(int idx) {
    switch (idx) {
      case 0:
        return trUi('المفردات');
      case 1:
        return trUi('القواعد');
      case 2:
        return trUi('المحادثات');
      default:
        return trUi('التمارين');
    }
  }

  void _openUnitGemini({
    GrammarTopic? specificGrammar,
    NamedDialogue? specificDialogue,
    ExerciseItem? specificExercise,
    String? userAnswer,
    bool? isCorrect,
    bool autoSend = false,
  }) {
    final unit = widget.unit;
    final vocabBrief = unit.vocabulary
        .map((v) => '${v.fullGerman} = ${v.arabic}')
        .join(' | ');

    late GeminiContextRequest req;

    if (specificGrammar != null) {
      final exList = specificGrammar.examples
          .map((e) => '  • ${e.de} => ${e.ar}')
          .join('\n');
      final ctx = [
        'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})',
        'Active section: Grammar Rule — ${specificGrammar.titleAr} (${specificGrammar.titleDe})',
        'Explanation: ${specificGrammar.explanationAr}',
        if (specificGrammar.formula.isNotEmpty) 'Formula: ${specificGrammar.formula}',
        if (exList.isNotEmpty) 'Examples:\n$exList',
        if (specificGrammar.commonMistakeAr.isNotEmpty) 'Common mistake: ${specificGrammar.commonMistakeAr}',
      ].join('\n');
      req = GeminiContextRequest(
        sourceBadge: trUiFmt('{0} • الوحدة {1} — القاعدة: {2}', [unit.level, unit.number, specificGrammar.titleAr]),
        fullContext: ctx,
        levelOverride: unit.level,
        initialMode: GeminiTutorMode.explain,
        autoSend: false,
        suggestedPrompts: [
          trUiFmt('بسّط لي قاعدة "{0}" بمقارنة واضحة مع 3 أمثلة من يومنا.', [specificGrammar.titleAr]),
          trUiFmt('إيه أكتر غلطة بيقع فيها الطلبة في "{0}" وإزاي أتجنبها؟', [specificGrammar.titleAr]),
          trUiFmt('اعملي 3 أسئلة تدريبية إضافية على قاعدة "{0}".', [specificGrammar.titleAr]),
        ],
      );
    } else if (specificDialogue != null) {
      final lines = specificDialogue.lines.map((l) => '${l.speaker}: ${l.de} (${l.ar})').join('\n');
      final ctx = [
        'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})',
        'Active section: Dialogue Roleplay — ${specificDialogue.titleAr}',
        if (specificDialogue.contextAr.isNotEmpty) 'Scenario: ${specificDialogue.contextAr}',
        'Dialogue lines:\n$lines',
        'Unit grammar focus:\n${_unitGrammarSummary()}',
      ].join('\n');
      req = GeminiContextRequest(
        sourceBadge: trUiFmt('{0} • الوحدة {1} — محادثة: {2}', [unit.level, unit.number, specificDialogue.titleAr]),
        fullContext: ctx,
        levelOverride: unit.level,
        initialMode: GeminiTutorMode.roleplay,
        initialPrompt: trUiFmt('ابدأ معي محادثة Roleplay في نفس الموقف ("{0}") بمستوى {1} واستخدم قواعد ومفردات الوحدة.', [specificDialogue.titleAr, unit.level]),
        autoSend: autoSend,
        suggestedPrompts: [
          trUiFmt('اشرح لي التعبيرات المهمة في محادثة "{0}".', [specificDialogue.titleAr]),
          trUi('إيه القواعد اللي اتطبقت فعلاً جوه المحادثة دي؟'),
        ],
      );
    } else if (specificExercise != null) {
      final statusNote = userAnswer == null
          ? ''
          : (isCorrect == true ? 'Learner answered CORRECTLY: "$userAnswer".' : 'Learner answered WRONGLY: "$userAnswer" (correct: "${specificExercise.answer}").');
      final ctx = [
        'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})',
        'Active section: Exercise (${specificExercise.category.isNotEmpty ? specificExercise.category : specificExercise.type})${specificExercise.grammarRef.isNotEmpty ? " — ${specificExercise.grammarRef}" : ""}',
        'Question: ${specificExercise.questionAr}',
        if (specificExercise.word != null && specificExercise.word!.isNotEmpty) 'Target word: ${specificExercise.word}',
        if (specificExercise.options.isNotEmpty) 'Options: ${specificExercise.options.join(" | ")}',
        'Correct answer: ${specificExercise.answer}',
        'Provided explanation: ${specificExercise.explanationAr}',
        if (statusNote.isNotEmpty) statusNote,
        'Unit grammar:\n${_unitGrammarSummary()}',
      ].join('\n');
      req = GeminiContextRequest(
        sourceBadge: trUiFmt('{0} • الوحدة {1} — شرح سؤال', [unit.level, unit.number]),
        fullContext: ctx,
        levelOverride: unit.level,
        initialMode: GeminiTutorMode.explain,
        initialPrompt: (isCorrect == false && userAnswer != null)
            ? trUiFmt('ليه إجابتي "{0}" غلط والإجابة الصح "{1}" في السؤال ده؟ اشرحلي القاعدة ببساطة.', [userAnswer, specificExercise.answer])
            : trUiFmt('اشرح لي السؤال ده وإزاي أطبّق القاعدة بتاعته بسهولة، وهاتلي سؤال شبهه.', []),
        autoSend: autoSend,
        suggestedPrompts: [
          trUi('هاتلي سؤالين كمان بنفس الفكرة عشان أثبّتها.'),
          trUi('اشرح القاعدة المرتبطة بالسؤال ده بأمثلة أسهل.'),
        ],
      );
    } else {
      // Tab-aware FAB press
      switch (_currentTabIdx) {
        case 0:
          final passageSnippet = unit.vocabPassageDe.isNotEmpty
              ? '\nVocab passage: ${unit.vocabPassageDe}'
              : '';
          req = GeminiContextRequest(
            sourceBadge: trUiFmt('{0} • الوحدة {1} — {2}: {3}', [unit.level, unit.number, _tabDisplayName(0), unit.titleAr]),
            fullContext: 'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})\nActive tab: Vocabulary\nWords:\n$vocabBrief$passageSnippet\nGrammar focus:\n${_unitGrammarSummary()}',
            levelOverride: unit.level,
            initialMode: GeminiTutorMode.explain,
            suggestedPrompts: [
              trUiFmt('ادّيني جمل يومية سهلة تربط أهم كلمات وحدة "{0}" ببعض.', [unit.titleAr]),
              trUi('إيه أصعب أدوات der/die/das في الوحدة دي وإزاي أحفظها؟'),
              trUi('اختبرني في 5 كلمات من مفردات الوحدة دي.'),
            ],
          );
          break;
        case 1:
          req = GeminiContextRequest(
            sourceBadge: trUiFmt('{0} • الوحدة {1} — {2}: {3}', [unit.level, unit.number, _tabDisplayName(1), unit.titleAr]),
            fullContext: 'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})\nActive tab: Grammar\nGrammar rules:\n${_unitGrammarSummary()}',
            levelOverride: unit.level,
            initialMode: GeminiTutorMode.explain,
            suggestedPrompts: [
              trUiFmt('لخّص لي قواعد وحدة "{0}" ببساطة مع أمثلة إضافية.', [unit.titleAr]),
              trUi('إيه الفرق بين القاعدة الأولى والتانية في الوحدة دي؟'),
              trUi('اعملي 4 تمارين قواعد إضافية على الوحدة دي.'),
            ],
          );
          break;
        case 2:
          final dlgsText = unit.dialogues.map((d) {
            final lns = d.lines.map((l) => '  ${l.speaker}: ${l.de}').join('\n');
            return '- ${d.titleAr}${d.contextAr.isNotEmpty ? " (${d.contextAr})" : ""}:\n$lns';
          }).join('\n');
          req = GeminiContextRequest(
            sourceBadge: trUiFmt('{0} • الوحدة {1} — {2}: {3}', [unit.level, unit.number, _tabDisplayName(2), unit.titleAr]),
            fullContext: 'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})\nActive tab: Dialogues\n$dlgsText\nGrammar focus:\n${_unitGrammarSummary()}',
            levelOverride: unit.level,
            initialMode: GeminiTutorMode.roleplay,
            suggestedPrompts: [
              trUiFmt('ابدأ معي Roleplay واقعي على موضوع "{0}".', [unit.titleAr]),
              trUi('وضح لي إزاي القواعد اتستخدمت جوه المحادثتين في الوحدة دي.'),
              trUi('هاتلي بدائل أكتر طبيعية لجمل المحادثة دي.'),
            ],
          );
          break;
        default:
          final curEx = _currentUnitExercise;
          final exText = curEx == null
              ? ''
              : '\nCurrent exercise: ${curEx.questionAr} | Answer: ${curEx.answer} | Explanation: ${curEx.explanationAr}';
          req = GeminiContextRequest(
            sourceBadge: trUiFmt('{0} • الوحدة {1} — {2}: {3}', [unit.level, unit.number, _tabDisplayName(3), unit.titleAr]),
            fullContext: 'Level: ${unit.level} | Unit ${unit.number}: ${unit.titleAr} (${unit.titleDe})\nActive tab: Exercises$exText\nGrammar focus:\n${_unitGrammarSummary()}',
            levelOverride: unit.level,
            initialMode: GeminiTutorMode.explain,
            suggestedPrompts: [
              if (curEx != null) trUi('اشرح لي السؤال الحالي اللي ظاهر قدامي والقاعدة بتاعته.'),
              trUiFmt('اعملي اختبار قصير إضافي على قواعد وحدة "{0}".', [unit.titleAr]),
              trUi('إزاي أراجع الوحدة دي صح قبل ما أعديها؟'),
            ],
          );
      }
    }

    GeminiTutorScreen.openContextual(
      context,
      appState: widget.appState,
      request: req,
    );
  }

  List<ExerciseItem> _pickBalancedPreTest() {
    final all = widget.unit.exercises;
    final picked = <ExerciseItem>[];
    for (final cat in ['vocab', 'grammar', 'dialogue']) {
      final found = all.where((e) => e.category == cat && !picked.contains(e));
      if (found.isNotEmpty) picked.add(found.first);
    }
    for (final e in all) {
      if (picked.length >= 3) break;
      if (!picked.contains(e)) picked.add(e);
    }
    return picked;
  }

  void _openPreTest(BuildContext context) {
    final preQs = _pickBalancedPreTest();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(trUi('الاختبار الاستكشافي قبل الشرح (Pre-Test)'))),
          body: QuizRunnerWidget(
            exercises: preQs,
            xpReward: 25,
            titleAr: trUi('الاختبار الاستكشافي'),
            onCompleted: () => widget.appState.addXp(25),
            onAskGeminiQuestion: (ex, ans, ok) => _openUnitGemini(
              specificExercise: ex,
              userAnswer: ans,
              isCorrect: ok,
              autoSend: true,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final lvlColor = ArticleColors.levelColor(unit.level);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trUiFmt('{0} • الوحدة {1}', [unit.level, unit.number]), style: const TextStyle(fontSize: 12.5)),
            Text(unit.titleAr, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          LiveTeacherCallAction(controller: _callCtrl),
          TextButton.icon(
            onPressed: () => _openPreTest(context),
            icon: const Icon(Icons.psychology_alt, size: 18),
            label: Text(trUi('اختبار قبلي')),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelColor: lvlColor,
          labelStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.2),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          indicator: BoxDecoration(
            color: lvlColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          indicatorPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          tabs: [
            Tab(icon: const Icon(Icons.translate_rounded, size: 20), text: trUi('المفردات')),
            Tab(icon: const Icon(Icons.menu_book_rounded, size: 20), text: trUi('القواعد')),
            Tab(icon: const Icon(Icons.forum_rounded, size: 20), text: trUi('المحادثات')),
            Tab(icon: const Icon(Icons.quiz_rounded, size: 20), text: trUi('التمارين')),
          ],
        ),
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _callCtrl,
        builder: (_, __) => _callCtrl.isActive
            ? const SizedBox.shrink()
            : FloatingActionButton.extended(
                onPressed: () => _openUnitGemini(),
                icon: const Icon(Icons.auto_awesome),
                label: Text(trUi('اسأل Gemini')),
              ),
      ),
      body: LiveTeacherCallHost(
        appState: widget.appState,
        controller: _callCtrl,
        levelOverride: unit.level,
        contextProvider: () {
          final dlgPreview = unit.dialogues.isNotEmpty
              ? unit.dialogues.first.lines.take(2).map((l) => '${l.speaker}: ${l.de}').join(' | ')
              : '';
          final gTitles = unit.grammar.map((g) => '${g.titleDe} (${g.formula})').join(' ; ');
          return trUiFmt(
            'شاشة الوحدة في المسار: {0} الوحدة {1} — {2} ({3}). القسم الحالي: {4}. قواعد الوحدة: {5}. كلمات: {6}. مقتطف حوار: {7}',
            [
              unit.level,
              unit.number,
              unit.titleAr,
              unit.titleDe,
              _tabDisplayName(_currentTabIdx),
              gTitles,
              unit.vocabulary.take(8).map((v) => v.fullGerman).join(', '),
              dlgPreview,
            ],
          );
        },
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildVocabTab(context),
            _buildGrammarTab(context),
            _buildDialoguesTab(context),
            QuizRunnerWidget(
              exercises: unit.exercises,
              xpReward: unit.xpReward,
              titleAr: trUiFmt('تمارين الوحدة {0}', [unit.number]),
              onMistake: (id) => widget.appState.recordMistake(id),
              onCorrect: (id) => widget.appState.clearMistake(id),
              onCurrentExerciseChanged: (ex, _) {
                _currentUnitExercise = ex;
              },
              onAskGeminiQuestion: (ex, ans, ok) => _openUnitGemini(
                specificExercise: ex,
                userAnswer: ans,
                isCorrect: ok,
                autoSend: true,
              ),
              onCompleted: () {
                widget.appState.completeUnit(unit);
                AdService().maybeShowInterstitial(widget.appState);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLearningFlowCard(BuildContext context) {
    final unit = widget.unit;
    final lvlColor = ArticleColors.levelColor(unit.level);
    final totalGrammarDrills = unit.grammar.fold<int>(0, (sum, g) => sum + g.exercises.length);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: lvlColor.withOpacity(0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: lvlColor.withOpacity(0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.route_rounded, color: lvlColor, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trUi('خريطة تعلّم الوحدة المترابطة'),
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: lvlColor),
                  ),
                ),
              ],
            ),
            if (unit.subtitleAr.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(unit.subtitleAr, style: const TextStyle(fontSize: 13.5, height: 1.45)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: unit.grammar.map((g) => Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.menu_book_rounded, size: 15),
                    label: Text(g.titleAr, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  )).toList(),
            ),
            const SizedBox(height: 6),
            Text(
              trUiFmt('📚 {0} كلمة • 📐 {1} قاعدة ({2} تدريب مباشر) • 🗣️ {3} محادثة • ✏️ {4} تمرين شامل', [
                unit.vocabulary.length,
                unit.grammar.length,
                totalGrammarDrills,
                unit.dialogues.length,
                unit.exercises.length,
              ]),
              style: TextStyle(fontSize: 11.5, color: DmTheme.mutedText(context), fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVocabTab(BuildContext context) {
    final unit = widget.unit;
    final isGermanImmersion = unit.level.startsWith('B') || unit.level.startsWith('C');
    final hasPassage = unit.vocabPassageDe.isNotEmpty;
    final headerCount = hasPassage ? 3 : 2;

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
      itemCount: unit.vocabulary.length + headerCount + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _buildLearningFlowCard(context);

        if (index == 1) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Wrap(spacing: 10, runSpacing: 6,
                   alignment: WrapAlignment.spaceEvenly,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [const ArticleBadge(article: 'der'), const SizedBox(width: 4), Text(trUi('مذكر'))]),
                    Row(mainAxisSize: MainAxisSize.min, children: [const ArticleBadge(article: 'die'), const SizedBox(width: 4), Text(trUi('مؤنث'))]),
                    Row(mainAxisSize: MainAxisSize.min, children: [const ArticleBadge(article: 'das'), const SizedBox(width: 4), Text(trUi('محايد'))]),
                  ],
                ),
                if (isGermanImmersion) ...[
                  const SizedBox(height: 6),
                  Text(
                    trUiFmt('🇩🇪 وضع الانغماس ({0}): التعريف بالألماني — اضغط مطوّلاً على أي كلمة لإظهار الترجمة العربية', [unit.level]),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          );
        }

        if (hasPassage && index == 2) {
          return Card(
            margin: const EdgeInsets.only(bottom: 14),
            color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.32),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_stories_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(trUi('قطعة شاملة لمفردات الوحدة في السياق'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                      IconButton(
                        tooltip: trUi('استماع للقطعة'),
                        icon: const Icon(Icons.volume_up_rounded),
                        onPressed: () => TtsService().speak(unit.vocabPassageDe),
                      ),
                      IconButton(
                        tooltip: trUi('استماع بطيء'),
                        icon: const Icon(Icons.slow_motion_video_rounded, size: 20),
                        onPressed: () => TtsService().speak(unit.vocabPassageDe, slow: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  GermanText(unit.vocabPassageDe, style: const TextStyle(fontSize: 14.5, height: 1.65)),
                  if (unit.vocabPassageAr.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => setState(() => _showPassageAr = !_showPassageAr),
                      icon: Icon(_showPassageAr ? Icons.visibility_off_rounded : Icons.translate_rounded, size: 17),
                      label: Text(_showPassageAr ? trUi('إخفاء الترجمة العربية') : trUi('عرض ترجمة القطعة بالعربي')),
                    ),
                    if (_showPassageAr)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface.withOpacity(0.8),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(unit.vocabPassageAr, style: const TextStyle(fontSize: 13.5, height: 1.55)),
                      ),
                  ],
                ],
              ),
            ),
          );
        }

        if (index == unit.vocabulary.length + headerCount) {
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: FilledButton.tonalIcon(
              onPressed: () => _tabController.animateTo(1),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(trUi('الخطوة التالية: القواعد والتمارين')),
            ),
          );
        }

        final v = unit.vocabulary[index - headerCount];
        final isArVisible = !isGermanImmersion || _revealedArabicIds.contains(v.id);

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onLongPress: isGermanImmersion
                ? () {
                    setState(() {
                      if (_revealedArabicIds.contains(v.id)) {
                        _revealedArabicIds.remove(v.id);
                      } else {
                        _revealedArabicIds.add(v.id);
                      }
                    });
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (v.article.isNotEmpty) ...[ArticleBadge(article: v.article), const SizedBox(width: 8)],
                      Expanded(child: GermanText(v.word, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                      IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(v.fullGerman)),
                      IconButton(icon: const Icon(Icons.slow_motion_video_rounded, size: 20), onPressed: () => TtsService().speak(v.fullGerman, slow: true)),
                    ],
                  ),
                  if (isGermanImmersion && v.defDe.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(top: 4, bottom: 6),
                      decoration: BoxDecoration(
                        color: Colors.indigo.withOpacity(0.07),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: GermanText(v.defDe, style: const TextStyle(fontSize: 13.5, height: 1.45)),
                    ),
                    if (!isArVisible)
                      Row(
                        children: [
                          Icon(Icons.touch_app_rounded, size: 15, color: Colors.grey.shade600),
                          const SizedBox(width: 4),
                          Text(
                            trUi('اضغط مطوّلاً على الكارت لإظهار الترجمة العربية'),
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                  ],
                  if (isArVisible)
                    Text(v.arabic, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: isGermanImmersion ? Colors.teal : null)),
                  if (v.plural.isNotEmpty || v.pronunciationHint.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      children: [
                        if (v.plural.isNotEmpty) Text(trUiFmt('الجمع: {0}', [v.plural]), style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
                        if (v.pronunciationHint.isNotEmpty) Text(trUiFmt('النطق: {0}', [v.pronunciationHint]), style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
                      ],
                    ),
                  ],
                  const Divider(height: 16),
                  InkWell(
                    onTap: () => TtsService().speak(v.exampleDe),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.play_circle_outline, size: 17),
                            const SizedBox(width: 6),
                            Expanded(child: GermanText(v.exampleDe, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
                          ],
                        ),
                        if (isArVisible) ...[
                          const SizedBox(height: 3),
                          Text(v.exampleAr, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGrammarTab(BuildContext context) {
    final unit = widget.unit;
    final lvlColor = ArticleColors.levelColor(unit.level);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
      itemCount: unit.grammar.length + 1,
      itemBuilder: (context, index) {
        if (index == unit.grammar.length) {
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FilledButton.tonalIcon(
              onPressed: () => _tabController.animateTo(2),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(trUi('الخطوة التالية: طبّق القواعد في المحادثات')),
            ),
          );
        }

        final g = unit.grammar[index];
        final passed = _passedGrammarDrillIndices.contains(index);

        return Card(
          margin: const EdgeInsets.only(bottom: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: lvlColor.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: lvlColor.withOpacity(0.4)),
                      ),
                      child: Text(
                        trUiFmt('القاعدة {0}', [index + 1]),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: lvlColor),
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => _openUnitGemini(specificGrammar: g),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: Text(trUi('اسأل Gemini'), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(g.titleAr, style: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                GermanText(g.titleDe, style: TextStyle(fontSize: 14, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Text(g.explanationAr, style: const TextStyle(fontSize: 14.8, height: 1.68)),
                if (g.formula.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Theme.of(context).colorScheme.primary.withOpacity(0.25)),
                    ),
                    child: GermanText(g.formula, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14), textAlign: TextAlign.center),
                  ),
                ],
                if (g.table.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.withOpacity(0.3)),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 40,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 54,
                        columnSpacing: 18,
                        headingRowColor: WidgetStateProperty.all(
                          Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.65),
                        ),
                        columns: g.table.first
                            .map((h) => DataColumn(label: Text(h, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))))
                            .toList(),
                        rows: g.table.skip(1)
                            .map((r) => DataRow(cells: r.map((c) => DataCell(Text(c, style: const TextStyle(fontSize: 13)))).toList()))
                            .toList(),
                      ),
                    ),
                  ),
                ],
                if (g.examples.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    trUi('أمثلة تطبيقية من الوحدة (اضغط للاستماع):'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  ...g.examples.map((ex) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: GermanText(ex.de, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold))),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                  icon: const Icon(Icons.volume_up_rounded, size: 19),
                                  onPressed: () => TtsService().speak(ex.de),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                  icon: const Icon(Icons.slow_motion_video_rounded, size: 18),
                                  onPressed: () => TtsService().speak(ex.de, slow: true),
                                ),
                              ],
                            ),
                            Text(ex.ar, style: TextStyle(fontSize: 13.5, color: DmTheme.mutedText(context))),
                            if (ex.noteAr.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.info_outline_rounded, size: 14, color: Theme.of(context).colorScheme.primary),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      ex.noteAr,
                                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      )),
                ],
                if (g.commonMistakeAr.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.withOpacity(0.32)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 19),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                trUi('انتبه من هذا الخطأ الشائع:'),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.redAccent),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(g.commonMistakeAr, style: const TextStyle(fontSize: 13.5, height: 1.5)),
                      ],
                    ),
                  ),
                ],
                if (g.proTipAr.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.lightbulb_outline, color: Colors.amber, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(g.proTipAr, style: const TextStyle(fontSize: 13.5, height: 1.45))),
                      ],
                    ),
                  ),
                ],
                if (g.exercises.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _InlineGrammarDrill(
                    exercises: g.exercises,
                    alreadyPassed: passed,
                    onMistake: (id) => widget.appState.recordMistake(id),
                    onCorrect: (id) => widget.appState.clearMistake(id),
                    onPassed: () {
                      if (!passed) {
                        setState(() => _passedGrammarDrillIndices.add(index));
                        widget.appState.addXp(15);
                      }
                    },
                    onAskGemini: (ex, ans, ok) => _openUnitGemini(
                      specificExercise: ex,
                      userAnswer: ans,
                      isCorrect: ok,
                      autoSend: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDialoguesTab(BuildContext context) {
    final dialogues = widget.unit.dialogues;
    final isRtl = AppStrings.isRtl(AppStrings.currentLang);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
      itemCount: dialogues.length + 2,
      itemBuilder: (context, rawIdx) {
        if (rawIdx == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    trUi('محادثات واقعية تطبق كلمات وقواعد الوحدة'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: DmTheme.mutedText(context)),
                  ),
                ),
                if (dialogues.expand((d) => d.lines).any((line) => line.ar.isNotEmpty)) FilterChip(
                  avatar: Icon(_hideDialogueTranslation ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 16),
                  label: Text(_hideDialogueTranslation ? trUi('إظهار الترجمة') : trUi('إخفاء الترجمة'), style: const TextStyle(fontSize: 12)),
                  selected: _hideDialogueTranslation,
                  onSelected: (v) => setState(() => _hideDialogueTranslation = v),
                ),
              ],
            ),
          );
        }

        if (rawIdx == dialogues.length + 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FilledButton.tonalIcon(
              onPressed: () => _tabController.animateTo(3),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(trUi('الخطوة التالية: اختبار الوحدة الشامل')),
            ),
          );
        }

        final dIdx = rawIdx - 1;
        final dlg = dialogues[dIdx];
        final isPlayingThis = _playingDialogue && _activeDialogueIdx == dIdx;
        final firstSpeaker = dlg.lines.isNotEmpty ? dlg.lines.first.speaker : '';

        return Card(
          margin: const EdgeInsets.only(bottom: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(dlg.titleAr, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5))),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        if (isPlayingThis) {
                          await TtsService().stop();
                          if (!mounted) return;
                          setState(() {
                            _playingDialogue = false;
                            _activeDialogueIdx = -1;
                            _activeLineIdx = -1;
                          });
                        } else {
                          setState(() {
                            _playingDialogue = true;
                            _activeDialogueIdx = dIdx;
                          });
                          await TtsService().playDialogueSequence(
                            dlg.lines,
                            onLineChanged: (lIdx) {
                              if (mounted) setState(() => _activeLineIdx = lIdx);
                            },
                            onDone: () {
                              if (mounted) {
                                setState(() {
                                  _playingDialogue = false;
                                  _activeDialogueIdx = -1;
                                  _activeLineIdx = -1;
                                });
                              }
                            },
                          );
                        }
                      },
                      icon: Icon(isPlayingThis ? Icons.stop : Icons.play_arrow, size: 18),
                      label: Text(isPlayingThis ? trUi('إيقاف') : trUi('تشغيل')),
                    ),
                  ],
                ),
                if (dlg.contextAr.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.teal.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.teal.withOpacity(0.28)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.place_outlined, size: 16, color: Colors.teal),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(dlg.contextAr, style: TextStyle(fontSize: 12.5, height: 1.4, color: Colors.teal.shade800)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                ...List.generate(dlg.lines.length, (lIdx) {
                  final line = dlg.lines[lIdx];
                  final active = isPlayingThis && _activeLineIdx == lIdx;
                  final isFirst = line.speaker == firstSpeaker;
                  final bubbleAlign = isFirst
                      ? (isRtl ? Alignment.centerRight : Alignment.centerLeft)
                      : (isRtl ? Alignment.centerLeft : Alignment.centerRight);
                  final baseColor = isFirst
                      ? Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.65)
                      : Theme.of(context).colorScheme.primaryContainer.withOpacity(0.32);

                  return Align(
                    alignment: bubbleAlign,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: active ? Theme.of(context).colorScheme.primaryContainer : baseColor,
                        borderRadius: BorderRadius.circular(14),
                        border: active ? Border.all(color: Theme.of(context).colorScheme.primary, width: 1.5) : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  line.speaker,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: isFirst
                                        ? DmTheme.contrastText(context, Colors.teal.shade700)
                                        : Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                icon: const Icon(Icons.volume_up_rounded, size: 17),
                                onPressed: () => TtsService().speak(line.de),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                icon: const Icon(Icons.slow_motion_video_rounded, size: 16),
                                onPressed: () => TtsService().speak(line.de, slow: true),
                              ),
                            ],
                          ),
                          GermanText(line.de, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.45)),
                          if (!_hideDialogueTranslation && line.ar.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(line.ar, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context), height: 1.4)),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openUnitGemini(specificDialogue: dlg, autoSend: true),
                    icon: const Icon(Icons.auto_awesome, size: 17),
                    label: Text(trUi('تدرّب Roleplay على هذا الموقف مع Gemini')),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InlineGrammarDrill extends StatefulWidget {
  final List<ExerciseItem> exercises;
  final bool alreadyPassed;
  final void Function(String exerciseId) onMistake;
  final void Function(String exerciseId) onCorrect;
  final VoidCallback onPassed;
  final void Function(ExerciseItem exercise, String? userAnswer, bool isCorrect) onAskGemini;

  const _InlineGrammarDrill({
    required this.exercises,
    required this.alreadyPassed,
    required this.onMistake,
    required this.onCorrect,
    required this.onPassed,
    required this.onAskGemini,
  });

  @override
  State<_InlineGrammarDrill> createState() => _InlineGrammarDrillState();
}

class _InlineGrammarDrillState extends State<_InlineGrammarDrill> {
  final Map<int, String> _selected = {};
  final Map<int, bool> _correctMap = {};
  final Map<int, TextEditingController> _fillCtrls = {};
  final Map<int, List<int>> _orderIndices = {};
  bool _reportedPass = false;

  @override
  void dispose() {
    for (final c in _fillCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(int idx) => _fillCtrls.putIfAbsent(idx, () => TextEditingController());
  List<int> _chosenFor(int idx) => _orderIndices.putIfAbsent(idx, () => <int>[]);

  static String _norm(String s) => s
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[.!?،,]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  void _submit(int idx, ExerciseItem ex, String userAnswer) {
    if (_correctMap.containsKey(idx)) return;
    final cleanUser = (ex.type == 'fill_blank' || ex.type == 'sentence_order')
        ? _norm(userAnswer)
        : userAnswer.trim().toLowerCase();
    final cleanTarget = (ex.type == 'fill_blank' || ex.type == 'sentence_order')
        ? _norm(ex.answer)
        : ex.answer.trim().toLowerCase();
    final ok = cleanUser == cleanTarget;

    setState(() {
      _selected[idx] = userAnswer.trim();
      _correctMap[idx] = ok;
    });
    if (ok) {
      SoundService().playCorrect();
      widget.onCorrect(ex.id);
    } else {
      SoundService().playWrong();
      widget.onMistake(ex.id);
    }

    if (!_reportedPass && _correctMap.length == widget.exercises.length) {
      final score = _correctMap.values.where((v) => v).length;
      if (score >= (widget.exercises.length * 0.6).ceil()) {
        _reportedPass = true;
        widget.onPassed();
      }
    }
  }

  void _resetAll() {
    setState(() {
      _selected.clear();
      _correctMap.clear();
      _orderIndices.clear();
      for (final c in _fillCtrls.values) {
        c.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final correctCount = _correctMap.values.where((v) => v).length;
    final allDone = _correctMap.length == widget.exercises.length;
    final passedNow = widget.alreadyPassed || (allDone && correctCount >= (widget.exercises.length * 0.6).ceil());

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.indigo.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.indigo.withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.edit_note_rounded, color: Colors.indigo, size: 22),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  trUiFmt('✏️ تدرّب فوراً على هذه القاعدة ({0} أسئلة)', [widget.exercises.length]),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.8, color: Colors.indigo),
                ),
              ),
              if (passedNow)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.green.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check_circle_rounded, color: Colors.green, size: 14),
                      SizedBox(width: 3),
                      Text('+15 XP', style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ...List.generate(widget.exercises.length, (i) {
            final ex = widget.exercises[i];
            final answered = _correctMap.containsKey(i);
            final ok = _correctMap[i] == true;
            final chosen = _chosenFor(i);

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: answered ? (ok ? Colors.green : Colors.red) : Colors.grey.withOpacity(0.28),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}. ${ex.questionAr}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, height: 1.45)),
                  const SizedBox(height: 8),
                  if (ex.type == 'mcq' || ex.type == 'article')
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ex.options.map((opt) {
                        final isSel = _selected[i] == opt;
                        final isRightOpt = opt.trim().toLowerCase() == ex.answer.trim().toLowerCase();
                        Color? bg;
                        if (answered) {
                          if (isRightOpt) bg = Colors.green.withOpacity(0.18);
                          else if (isSel && !ok) bg = Colors.red.withOpacity(0.18);
                        }
                        return ChoiceChip(
                          label: Text(opt, style: const TextStyle(fontSize: 13)),
                          selected: isSel,
                          selectedColor: bg,
                          backgroundColor: bg,
                          onSelected: answered ? null : (_) => _submit(i, ex, opt),
                        );
                      }).toList(),
                    )
                  else if (ex.type == 'fill_blank') ...[
                    Row(
                      children: [
                        Expanded(
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: TextField(
                              controller: _ctrlFor(i),
                              enabled: !answered,
                              decoration: InputDecoration(
                                hintText: trUi('اكتب الكلمة الألمانية هنا...'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                              onSubmitted: (v) => _submit(i, ex, v),
                            ),
                          ),
                        ),
                        if (!answered) ...[
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: () => _submit(i, ex, _ctrlFor(i).text),
                            child: Text(trUi('تحقق')),
                          ),
                        ],
                      ],
                    ),
                  ] else if (ex.type == 'sentence_order') ...[
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: chosen.isEmpty
                            ? [Text(trUi('اضغط على الكلمات بالأسفل لترتيب الجملة...'), style: TextStyle(fontSize: 12, color: Colors.grey.shade600))]
                            : chosen
                                .map((wi) => InputChip(
                                      label: Text(ex.words[wi], style: const TextStyle(fontSize: 12.5)),
                                      onPressed: answered ? null : () => setState(() => chosen.remove(wi)),
                                    ))
                                .toList(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (int wi = 0; wi < ex.words.length; wi++)
                            if (!chosen.contains(wi))
                              ActionChip(
                                label: Text(ex.words[wi], style: const TextStyle(fontSize: 12.5)),
                                onPressed: answered ? null : () => setState(() => chosen.add(wi)),
                              ),
                        ],
                      ),
                    ),
                    if (!answered) ...[
                      const SizedBox(height: 6),
                      FilledButton.tonal(
                        onPressed: chosen.isEmpty ? null : () => _submit(i, ex, chosen.map((wi) => ex.words[wi]).join(' ')),
                        child: Text(trUi('تحقق من الإجابة')),
                      ),
                    ],
                  ],
                  if (answered) ...[
                    const SizedBox(height: 8),
                    Text(
                      ok ? '✅ ${ex.explanationAr}' : '❌ ${trUiFmt('الإجابة الصحيحة: {0}', [ex.answer])} — ${ex.explanationAr}',
                      style: TextStyle(fontSize: 12.5, height: 1.4, color: ok ? Colors.green.shade800 : Colors.red.shade800),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
                        onPressed: () => widget.onAskGemini(ex, _selected[i], ok),
                        icon: const Icon(Icons.auto_awesome, size: 15),
                        label: Text(trUi('اسأل Gemini عن هذا السؤال'), style: const TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          if (allDone)
            Row(
              children: [
                Expanded(
                  child: Text(
                    trUiFmt('نتيجتك في هذه القاعدة: {0} من {1}', [correctCount, widget.exercises.length]),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                TextButton.icon(
                  onPressed: _resetAll,
                  icon: const Icon(Icons.replay, size: 16),
                  label: Text(trUi('إعادة المحاولة')),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
