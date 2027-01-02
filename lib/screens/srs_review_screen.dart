import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/srs_engine.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../services/gemini_service.dart';
import 'gemini_tutor_screen.dart';

class SrsReviewScreen extends StatefulWidget {
  final AppState appState;
  final VoidCallback onJumpToGemini;

  const SrsReviewScreen({super.key, required this.appState, required this.onJumpToGemini});

  @override
  State<SrsReviewScreen> createState() => _SrsReviewScreenState();
}

class _SrsReviewScreenState extends State<SrsReviewScreen> {
  String _filterLevel = 'ALL';
  bool _showBack = false;
  int _reviewedToday = 0;

  List<VocabItem> _getDueCards() {
    if (_filterLevel == 'SAVED') {
      return widget.appState.customSrsVocab.where((v) {
        final st = widget.appState.srsStates[v.id];
        return st == null || st.isDue;
      }).toList();
    }
    final unlocked = <VocabItem>[];
    for (final lvl in widget.appState.levels) {
      if (_filterLevel != 'ALL' && lvl.level != _filterLevel) continue;
      final unlockedCount = widget.appState.unlockedUnitCountForLevel(lvl.level);
      for (int i = 0; i < unlockedCount && i < lvl.units.length; i++) {
        unlocked.addAll(lvl.units[i].vocabulary);
      }
    }
    if(_filterLevel=='Kontext'){
      unlocked.addAll(widget.appState.contextCards.where((v)=>widget.appState.isTeacherLevelUnlocked(v.level)));
    }
    if (_filterLevel == 'ALL') {
      unlocked.addAll(widget.appState.customSrsVocab);
    }
    return unlocked.where((v) {
      final st = widget.appState.srsStates[v.id];
      return st == null || st.isDue;
    }).toList();
  }

  Future<void> _rateCard(VocabItem item, int quality) async {
    if (quality >= 4) SoundService().playCorrect();
    else if (quality == 3) SoundService().playFlip();
    else SoundService().playWrong();
    await widget.appState.recordSrsReview(item.id, quality);
    if (!mounted) return;
    setState(() {
      _showBack = false;
      _reviewedToday++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dueCards = _getDueCards();

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('المراجعة الذكية (SRS)')),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Center(child: Chip(label: Text(trUiFmt('متبقي: {0}', [dueCards.length])))),
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: ['ALL', 'SAVED', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2', 'Kontext'].map((lvl) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text(lvl == 'ALL' ? trUi('كل المستويات') : (lvl == 'SAVED' ? trUiFmt('جُمَلي المحفوظة ⭐ ({0})', [widget.appState.customSrsVocab.length]) : lvl)),
                    selected: _filterLevel == lvl,
                    onSelected: (_) => setState(() {
                      _filterLevel = lvl;
                      _showBack = false;
                    }),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: dueCards.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: (_filterLevel != 'ALL' && _filterLevel != 'SAVED' && !widget.appState.isTeacherLevelUnlocked(_filterLevel))
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.lock_rounded, size: 72, color: Colors.amber),
                                const SizedBox(height: 16),
                                Text(
                                  trUiFmt('🔒 مستوى {0} مقفول حالياً — افتحه من المسار أو تحديد المستوى أولاً.', [_filterLevel]),
                                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.verified_rounded, size: 72, color: Colors.green),
                                const SizedBox(height: 16),
                                Text(trUi('راجعت كل البطاقات المستحقة الآن!'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                Text(trUiFmt('راجعت {0} بطاقة اليوم.', [_reviewedToday]), style: TextStyle(color: DmTheme.mutedText(context))),
                              ],
                            ),
                    ),
                  )
                : _buildCardTrainer(context, dueCards.first),
          ),
        ],
      ),
    );
  }

  Widget _buildCardTrainer(BuildContext context, VocabItem card) {
    final srsState = widget.appState.srsStates[card.id];
    final lvlColor = ArticleColors.levelColor(card.level);
    final isDark = DmTheme.isDark(context);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              hint: trUi('اقلب البطاقة'),
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () {
                  SoundService().playFlip();
                  setState(() => _showBack = !_showBack);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: DmTheme.cardBg(context),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: _showBack ? lvlColor.withValues(alpha: 0.7) : DmTheme.border(context),
                      width: _showBack ? 1.8 : 1.2,
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: (constraints.maxHeight - 44).clamp(0, double.infinity)),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: lvlColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(card.level, style: TextStyle(color: DmTheme.contrastText(context, lvlColor), fontWeight: FontWeight.w800, fontSize: 13)),
                                ),
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: trUi('استماع'),
                                      icon: const Icon(Icons.volume_up_rounded),
                                      onPressed: () => TtsService().speak(card.fullGerman),
                                    ),
                                    IconButton(
                                      tooltip: trUi('ببطء 🐢'),
                                      icon: const Icon(Icons.slow_motion_video_rounded),
                                      onPressed: () => TtsService().speak(card.fullGerman, slow: true),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (card.article.isNotEmpty) ...[ArticleBadge(article: card.article, fontSize: 18), const SizedBox(height: 10)],
                                  GermanText(card.unitId=='context'&&!_showBack?card.exampleDe.replaceFirst(card.word,'___'):card.word, style: TextStyle(fontSize: card.unitId=='context'?19:30, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
                                  if (card.pronunciationHint.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(card.pronunciationHint, style: TextStyle(color: DmTheme.mutedText(context))),
                                  ],
                                  if (_showBack) ...[
                                    const Divider(height: 28),
                                    if(card.unitId!='context')Text(card.arabic, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
                                    if (card.plural.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(trUiFmt('الجمع: {0}', [card.plural]), style: TextStyle(color: DmTheme.mutedText(context), fontSize: 13.5)),
                                    ],
                                    const SizedBox(height: 12),
                                    GermanText(card.exampleDe, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                    const SizedBox(height: 4),
                                    Text(card.exampleAr, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: DmTheme.mutedText(context))),
                                    const SizedBox(height: 14),
                                    if(card.unitId!='context')FilledButton.tonalIcon(
                                      onPressed: () {
                                        GeminiTutorScreen.openContextual(
                                          context,
                                          appState: widget.appState,
                                          request: GeminiContextRequest(
                                            sourceBadge: trUiFmt('بطاقة SRS: {0} ({1})', [card.fullGerman, card.arabic]),
                                            fullContext: 'بطاقة مراجعة ذكية (SRS) | المستوى: ${card.level}\nالكلمة: ${card.fullGerman}\nالمعنى: ${card.arabic}${card.plural.isNotEmpty ? '\nالجمع: ${card.plural}' : ''}\nمثال: ${card.exampleDe}\nترجمة المثال: ${card.exampleAr}',
                                            levelOverride: card.level,
                                            initialMode: GeminiTutorMode.explain,
                                            initialPrompt: trUiFmt('ألف لي جملة ربط ذهنية طريفة بالعربي (Mnemonic) تثبّت في دماغي كلمة "{0}" ومعناها "{1}" وأداتها من أول مرة!', [card.fullGerman, card.arabic]),
                                            autoSend: true,
                                          ),
                                        );
                                      },
                                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                                      label: Text(trUi('اربطها لي بقصة طريفة (Mnemonic)')),
                                    ),
                                  ] else ...[
                                    const SizedBox(height: 26),
                                    Text(trUi('اضغط على البطاقة لإظهار المعنى'), style: TextStyle(color: DmTheme.mutedText(context), fontSize: 14)),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!_showBack)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  SoundService().playFlip();
                  setState(() => _showBack = true);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(trUi('إظهار الإجابة'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
            )
          else
            Row(
              children: [
                _rateBtn(context, trUi('نسيتها'), SrsEngine.previewIntervalLabel(srsState, 1), Colors.redAccent, const Color(0xFFB91C1C), () => _rateCard(card, 1)),
                const SizedBox(width: 8),
                _rateBtn(context, trUi('صعبة'), SrsEngine.previewIntervalLabel(srsState, 3), Colors.orange, const Color(0xFFB45309), () => _rateCard(card, 3)),
                const SizedBox(width: 8),
                _rateBtn(context, trUi('جيدة'), SrsEngine.previewIntervalLabel(srsState, 4), Colors.blue, const Color(0xFF1D4ED8), () => _rateCard(card, 4)),
                const SizedBox(width: 8),
                _rateBtn(context, trUi('سهلة'), SrsEngine.previewIntervalLabel(srsState, 5), const Color(0xFF10B981), const Color(0xFF047857), () => _rateCard(card, 5)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _rateBtn(BuildContext context, String label, String interval, Color color, Color lightFg, VoidCallback onTap) {
    final fg = DmTheme.isDark(context) ? color : lightFg;
    return Expanded(
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: color.withValues(alpha: 0.14),
          foregroundColor: fg,
          elevation: 0,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: color.withValues(alpha: 0.45)),
          ),
        ),
        onPressed: onTap,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
              const SizedBox(height: 1),
              Text(interval, style: const TextStyle(fontSize: 11.2, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
