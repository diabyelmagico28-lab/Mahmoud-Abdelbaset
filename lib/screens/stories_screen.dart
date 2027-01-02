import '../widgets/live_teacher_call_bar.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/story_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../services/ad_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../services/gemini_service.dart';
import 'gemini_tutor_screen.dart';

class StoriesListScreen extends StatefulWidget {
  final AppState appState;
  final VoidCallback onJumpToGemini;

  const StoriesListScreen({super.key, required this.appState, required this.onJumpToGemini});

  @override
  State<StoriesListScreen> createState() => _StoriesListScreenState();
}

class _StoriesListScreenState extends State<StoriesListScreen> {
  String _filter = 'ALL';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.appState.stories.where((s) => _filter == 'ALL' || s.level == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: Text(trUiFmt('القصص التفاعلية ({0} قصة)', [widget.appState.stories.length]))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['ALL', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((lvl) => Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(lvl == 'ALL' ? trUi('كل المستويات') : lvl),
                      selected: _filter == lvl,
                      onSelected: (_) => setState(() => _filter = lvl),
                    ),
                  )).toList(),
            ),
          ),
          const SizedBox(height: 14),
          ...filtered.map((story) {
            final done = widget.appState.completedStories.contains(story.id);
            final color = ArticleColors.levelColor(story.level);
            return Card(
              clipBehavior: Clip.antiAlias,
              margin: const EdgeInsets.only(bottom: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => StoryReaderScreen(
                      story: story,
                      appState: widget.appState,
                      onJumpToGemini: widget.onJumpToGemini,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        Image.asset(
                          story.imageAsset,
                          height: 140,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            height: 140,
                            color: color.withValues(alpha: 0.16),
                            alignment: Alignment.center,
                            child: Icon(Icons.menu_book_rounded, size: 42, color: DmTheme.contrastText(context, color)),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                            child: Text(story.level, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        if (done)
                          const Positioned(
                            top: 10,
                            left: 10,
                            child: CircleAvatar(radius: 16, backgroundColor: Colors.green, child: Icon(Icons.check, color: Colors.white, size: 18)),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(story.titleAr, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          GermanText(story.titleDe, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Text(story.summaryAr, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                          const SizedBox(height: 6),
                          Text(trUiFmt('📖 {0} سطور • ❓ {1} سؤال عشوائي • 📐 قواعد القصة', [story.lines.length, story.questions.length]), style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class StoryReaderScreen extends StatefulWidget {
  final InteractiveStory story;
  final AppState appState;
  final VoidCallback onJumpToGemini;

  const StoryReaderScreen({super.key, required this.story, required this.appState, required this.onJumpToGemini});

  @override
  State<StoryReaderScreen> createState() => _StoryReaderScreenState();
}

class _StoryReaderScreenState extends State<StoryReaderScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  bool _showArabic = false;
  bool _isPlayingAll = false;
  int _activeLine = -1;

  // Randomized non-repeating 6-question round from the story's 30 questions!
  List<StoryQuestionItem> _roundQs = [];
  int _qIdx = 0;
  int _qScore = 0;
  bool _qAnswered = false;
  String? _qSelected;
  bool _qFinished = false;

  @override
  void initState() {
    super.initState();
    _loadNextQuestionRound();
  }

  @override
  void dispose() {
    TtsService().stop();
    _callCtrl.dispose();
    super.dispose();
  }

  void _loadNextQuestionRound() {
    final all = widget.story.questions;
    if (all.isEmpty) {
      setState(() {
        _roundQs = [];
        _qIdx = 0;
        _qScore = 0;
        _qAnswered = false;
        _qSelected = null;
        _qFinished = false;
      });
      return;
    }
    var unseen = all.where((q) => !widget.appState.seenStoryQuestionIds.contains(q.id)).toList();
    if (unseen.length < (all.length<6?all.length:6)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.appState.resetStorySeenQuestions(widget.story.id);
      });
      unseen = List<StoryQuestionItem>.from(all);
    }
    unseen.shuffle(Random());
    setState(() {
      _roundQs = unseen.take(6).toList();
      _qIdx = 0;
      _qScore = 0;
      _qAnswered = false;
      _qSelected = null;
      _qFinished = false;
    });
  }

  Future<void> _togglePlayAll() async {
    if (_isPlayingAll) {
      await TtsService().stop();
      if (!mounted) return;
      setState(() {
        _isPlayingAll = false;
        _activeLine = -1;
      });
      return;
    }
    setState(() => _isPlayingAll = true);
    await TtsService().playDialogueSequence(
      widget.story.lines,
      onLineChanged: (idx) {
        if (mounted) setState(() => _activeLine = idx);
      },
      onDone: () {
        if (mounted) {
          setState(() {
            _isPlayingAll = false;
            _activeLine = -1;
          });
        }
      },
    );
  }

  void _onWordTapped(String token, String sentenceDe) {
    final clean = token.replaceAll(RegExp(r'[^a-zA-ZäöüÄÖÜß-]'), '');
    if (clean.isEmpty) return;
    TtsService().speak(clean);
    final found = widget.appState.lookupWord(clean);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (found != null && found.article.isNotEmpty) ...[ArticleBadge(article: found.article, fontSize: 16), const SizedBox(width: 8)],
                Expanded(child: GermanText(found?.word ?? clean, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold))),
                IconButton(icon: const Icon(Icons.volume_up), onPressed: () => TtsService().speak(found?.fullGerman ?? clean)),
              ],
            ),
            const SizedBox(height: 8),
            if (found != null) ...[
              Text(trUiFmt('المعنى: {0}', [found.arabic]), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if (found.plural.isNotEmpty) Text(trUiFmt('الجمع: {0}', [found.plural]), style: TextStyle(color: Colors.grey.shade600)),
            ] else
              Text(trUi('اضغط بالأسفل ليقوم Gemini بشرح هذه الكلمة في سياق الجملة فوراً!')),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  final foundInfo = found != null
                      ? ' | ${found.fullGerman} = ${found.arabic}'
                      : '';
                  GeminiTutorScreen.openContextual(
                    context,
                    appState: widget.appState,
                    request: GeminiContextRequest(
                      sourceBadge: trUiFmt('قصة {0} ({1}) — كلمة: {2}', [widget.story.titleAr, widget.story.level, clean]),
                      fullContext: 'القصة: ${widget.story.titleAr} (${widget.story.titleDe}) | المستوى: ${widget.story.level}\nالكلمة: $clean$foundInfo\nالجملة في القصة: "$sentenceDe"',
                      levelOverride: widget.story.level,
                      initialMode: GeminiTutorMode.explain,
                      initialPrompt: trUiFmt('اشرح لي معنى كلمة "{0}" وأداتها واستخدامها في الجملة: "{1}"', [clean, sentenceDe]),
                      autoSend: true,
                    ),
                  );
                },
                icon: const Icon(Icons.auto_awesome),
                label: Text(trUi('اسأل Gemini عن هذه الكلمة')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.story;
    final isDe = s.level.startsWith('B') || s.level.startsWith('C');

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.titleAr),
          actions: [LiveTeacherCallAction(controller: _callCtrl)],
          bottom: TabBar(
            tabs: [
              Tab(icon: Icon(Icons.auto_stories), text: trUi('القصة')),
              Tab(icon: Icon(Icons.menu_book), text: trUi('قواعد القصة')),
              Tab(icon: Icon(Icons.quiz), text: trUi('الأسئلة (30)')),
            ],
          ),
        ),
        body: LiveTeacherCallHost(
          appState: widget.appState,
          controller: _callCtrl,
          levelOverride: s.level,
          contextProvider: () => trUiFmt('قارئ القصص التفاعلية: {0} ({1} - {2}). مقتطف: {3}', [s.titleAr, s.titleDe, s.level, s.lines.take(2).map((p) => p.de).join(" ")]),
          child: TabBarView(
          children: [
            // Tab 1: Story Reader with Tap-to-Translate
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    s.imageAsset,
                    height: 155,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 155,
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const Icon(Icons.menu_book_rounded, size: 48),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _togglePlayAll,
                        icon: Icon(_isPlayingAll ? Icons.stop_rounded : Icons.play_arrow_rounded),
                        label: Text(_isPlayingAll ? trUi('إيقاف') : trUi('تشغيل القصة صوتياً')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _showArabic = !_showArabic),
                      icon: const Icon(Icons.translate, size: 18),
                      label: Text(_showArabic ? trUi('إخفاء العربي') : trUi('إظهار العربي')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...List.generate(s.lines.length, (i) {
                  final line = s.lines[i];
                  final active = i == _activeLine;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: active ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.55),
                      borderRadius: BorderRadius.circular(14),
                      border: active ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2) : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(line.speaker, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints(), icon: const Icon(Icons.volume_up_rounded, size: 18), onPressed: () => TtsService().speak(line.de)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: line.de.split(' ').map((tok) => InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => _onWordTapped(tok, line.de),
                                  child: Text(tok, style: TextStyle(fontSize: 15.5 * widget.appState.readingFontScale, fontWeight: FontWeight.w600)),
                                )).toList(),
                          ),
                        ),
                        if (_showArabic) ...[
                          const SizedBox(height: 8),
                          Text(line.ar, style: TextStyle(fontSize: 13.5 * widget.appState.readingFontScale, color: DmTheme.mutedText(context))),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ),

            // Tab 2: Story Grammar Breakdown & Direct Gemini Practice
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('القواعد المطبّقة داخل هذه القصة:'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                ...s.storyGrammar.map((gr) => Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(gr.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            Text(gr.rule, style: const TextStyle(fontSize: 14.5, height: 1.5)),
                            const SizedBox(height: 10),
                            InkWell(
                              onTap: () => TtsService().speak(gr.example),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.45), borderRadius: BorderRadius.circular(10)),
                                child: Row(
                                  children: [
                                    const Icon(Icons.volume_up, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(child: GermanText(gr.example, style: const TextStyle(fontWeight: FontWeight.bold))),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () {
                    final grammarSummary = s.storyGrammar
                        .map((gr) => '- ${gr.title}: ${gr.rule} (مثال: ${gr.example})')
                        .join('\n');
                    GeminiTutorScreen.openContextual(
                      context,
                      appState: widget.appState,
                      request: GeminiContextRequest(
                        sourceBadge: trUiFmt('قواعد قصة {0} ({1})', [s.titleAr, s.level]),
                        fullContext: 'القصة: ${s.titleAr} (${s.titleDe}) | المستوى: ${s.level}\nالقواعد المطبقة في القصة:\n$grammarSummary',
                        levelOverride: s.level,
                        initialMode: GeminiTutorMode.quiz,
                        initialPrompt: trUiFmt('درّبني بـ 5 أسئلة تفاعلية على القواعد الموجودة في قصة "{0}" بمستوى {1}.', [s.titleDe, s.level]),
                        autoSend: true,
                      ),
                    );
                  },
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(trUi('تدرّب على قواعد القصة مع Gemini')),
                ),
              ],
            ),

            // Tab 3: Randomized Non-Repeating 30-Question Story Quiz!
            _roundQs.isEmpty
                ? Center(child: Text(trUi('لا توجد أسئلة.')))
                : _qFinished
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.emoji_events, size: 68, color: Colors.amber),
                          const SizedBox(height: 12),
                          Text(trUiFmt('نتيجتك في هذه الجولة: {0} من {1}', [_qScore, _roundQs.length]), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text(trUi('الأسئلة التي حللتها رُكنت تلقائياً — اضغط بالأسفل لجولة جديدة بأسئلة مختلفة من الـ 30 سؤال!')),
                          const SizedBox(height: 20),
                          FilledButton.icon(onPressed: _loadNextQuestionRound, icon: const Icon(Icons.shuffle), label: Text(trUi('جولة جديدة (6 أسئلة عشوائية)'))),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      LinearProgressIndicator(value: (_qIdx + 1) / _roundQs.length, minHeight: 7),
                      const SizedBox(height: 14),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: isDe
                              ? GermanText(_roundQs[_qIdx].question, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold))
                              : Text(_roundQs[_qIdx].question, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ..._roundQs[_qIdx].options.map((opt) {
                        final sel = _qSelected == opt;
                        final ok = opt == _roundQs[_qIdx].answer;
                        return Card(
                          color: _qAnswered ? (ok ? Colors.green.withOpacity(0.18) : (sel ? Colors.red.withOpacity(0.18) : null)) : null,
                          child: ListTile(
                            title: isDe ? GermanText(opt) : Text(opt),
                            onTap: _qAnswered
                                ? null
                                : () {
                                    setState(() {
                                      _qSelected = opt;
                                      _qAnswered = true;
                                      if (ok) _qScore++;
                                    });
                                    if (ok) SoundService().playCorrect();
                                    else SoundService().playWrong();
                                  },
                          ),
                        );
                      }),
                      if (_qAnswered) ...[
                        const SizedBox(height: 10),
                        Text(_roundQs[_qIdx].explanation, style: const TextStyle(fontSize: 14)),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () {
                            if (_qIdx + 1 < _roundQs.length) {
                              setState(() {
                                _qIdx++;
                                _qAnswered = false;
                                _qSelected = null;
                              });
                            } else {
                              widget.appState.markStoryQuestionsSeen(_roundQs.map((e) => e.id));
                              final passed = _roundQs.isNotEmpty && (_qScore / _roundQs.length) >= 0.6;
                              if (passed) {
                                widget.appState.completeStory(s);
                              }
                              AdService().maybeShowInterstitial(widget.appState);
                              SoundService().playLevelUp();
                              setState(() => _qFinished = true);
                            }
                          },
                          child: Text(_qIdx + 1 < _roundQs.length ? trUi('السؤال التالي') : trUi('إنهاء الجولة')),
                        ),
                      ],
                    ],
                  ),
          ],
        ),
        ),
      ),
    );
  }
}
