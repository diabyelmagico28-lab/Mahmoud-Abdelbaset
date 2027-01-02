import '../services/course_extension.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class VerbBlitzScreen extends StatefulWidget {
  final AppState appState;

  const VerbBlitzScreen({super.key, required this.appState});

  @override
  State<VerbBlitzScreen> createState() => _VerbBlitzScreenState();
}

class _VerbBlitzScreenState extends State<VerbBlitzScreen> {
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _queue = [];
  int _idx = 0;
  String _selectedLevel = 'ALL';
  bool _showTranslation = false;
  String? _picked;
  int _score = 0;
  int _streak = 0;
  int _bestStreak = 0;
  int _answered = 0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    TtsService().stop();
    super.dispose();
  }

  bool _failed = false;

  Future<void> _loadData() async {
    if (_failed) setState(() => _failed = false);
    try {
      final raw = await CurriculumRepository.loadLocalizedDataAsset('verb_blitz_400.json', lang: AppStrings.currentLang);
      final decoded = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>().toList()..addAll(await CourseExtension.verbs());
      if (!mounted) return;
      setState(() {
        _all = decoded;
        _rebuildQueue();
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _rebuildQueue() {
    final filtered = _selectedLevel == 'ALL'
        ? List<Map<String, dynamic>>.from(_all)
        : _all.where((e) => e['level'] == _selectedLevel).toList();
    filtered.shuffle(Random());
    _queue = filtered;
    _idx = 0;
    _picked = null;
  }

  void _choose(String opt) {
    if (_picked != null || _queue.isEmpty) return;
    final item = _queue[_idx];
    final ans = item['ans'].toString();
    final isRight = opt == ans;
    setState(() {
      _picked = opt;
      _answered++;
      if (isRight) {
        _score++;
        _streak++;
        if (_streak > _bestStreak) _bestStreak = _streak;
      } else {
        _streak = 0;
      }
    });
    if (isRight) {
      SoundService().playCorrect();
      widget.appState.addXp(10, addMinutes: 1);
    } else {
      SoundService().playWrong();
    }
    final completedSentence = item['sent'].toString().replaceFirst('___', ans);
    TtsService().speak(completedSentence);
  }

  void _nextQuestion() {
    if (_queue.isEmpty) return;
    setState(() {
      if (_idx + 1 < _queue.length) {
        _idx++;
      } else {
        _queue.shuffle(Random());
        _idx = 0;
      }
      _picked = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Verben nicht verfügbar. Erneut versuchen'),
          onPressed: _loadData,
        )),
      );
    }
    final cs = Theme.of(context).colorScheme;
    final item = _queue.isNotEmpty ? _queue[_idx] : null;
    final ans = item?['ans']?.toString() ?? '';
    final opts = item != null ? (item['opts'] as List<dynamic>).map((e) => e.toString()).toList() : <String>[];
    final rawSent = item?['sent']?.toString() ?? '';
    final displaySent = _picked == null ? rawSent : rawSent.replaceFirst('___', ans);

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('تحدي الأفعال السريع (1000 فعل)')),
        actions: [
          if (item != null && item['infAr'] != item['level']) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextButton.icon(
              onPressed: () => setState(() => _showTranslation = !_showTranslation),
              icon: Icon(_showTranslation ? Icons.translate_rounded : Icons.visibility_off_outlined, size: 18),
              label: Text(_showTranslation ? trUi('إخفاء الترجمة') : trUi('إظهار الترجمة')),
            ),
          ),
        ],
      ),
      body: _all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Level filter bar
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final lvl in ['ALL', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2'])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(lvl == 'ALL' ? trUiFmt('الكل ({0})', [_all.length]) : lvl),
                            selected: _selectedLevel == lvl,
                            onSelected: (_) {
                              if (_selectedLevel != lvl) {
                                setState(() {
                                  _selectedLevel = lvl;
                                  _rebuildQueue();
                                });
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Stats Row
                Row(
                  children: [
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          child: Column(
                            children: [
                              Text(trUi('النقاط'), style: TextStyle(fontSize: 11.5)),
                              Text('$_score / $_answered', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          child: Column(
                            children: [
                              Text(trUi('السلسلة 🔥'), style: TextStyle(fontSize: 11.5)),
                              Text(trUiFmt('{0} (أفضل: {1})', [_streak, _bestStreak]), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                          child: Column(
                            children: [
                              Text(trUi('التقدم'), style: TextStyle(fontSize: 11.5)),
                              Text('${_idx + 1} / ${_queue.length}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (item != null) ...[
                  // Question Card
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Chip(
                                label: Text(
                                  item['level'].toString(),
                                  style: TextStyle(
                                    color: ArticleColors.levelColor(item['level'].toString()),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: trUi('استمع للجملة'),
                                icon: const Icon(Icons.volume_up_rounded),
                                onPressed: () => TtsService().speak(rawSent.replaceFirst('___', _picked == null ? '...' : ans)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              displaySent,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, height: 1.5),
                            ),
                          ),
                          if (_showTranslation && item['infAr'] != item['level']) ...[
                            const Divider(height: 24),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: cs.primaryContainer.withOpacity(0.35),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    item['ar'].toString(),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                                  ),
                                  if (_picked != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      trUiFmt('المصدر: {0} — {1}', [item['inf'], item['infAr']]),
                                      style: TextStyle(fontSize: 12.5, color: cs.primary, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 4 German Verb Options (NO Arabic translation)
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 2.25,
                    children: opts.map((o) {
                      final isSel = _picked == o;
                      final isCorrect = o == ans;
                      Color? bg;
                      Color? border;
                      if (_picked != null) {
                        if (isCorrect) {
                          bg = Colors.green.withOpacity(0.2);
                          border = Colors.green;
                        } else if (isSel && !isCorrect) {
                          bg = Colors.red.withOpacity(0.2);
                          border = Colors.red;
                        }
                      }
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _picked == null ? () => _choose(o) : null,
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: bg ?? cs.surfaceContainerHighest.withOpacity(0.55),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: border ?? cs.outlineVariant, width: border != null ? 2 : 1),
                          ),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              o,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 18),

                  if (_picked != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: (_picked == ans ? Colors.green : Colors.red).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _picked == ans ? Icons.check_circle_rounded : Icons.cancel_rounded,
                            color: _picked == ans ? Colors.green : Colors.red,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _picked == ans
                                  ? trUiFmt('ممتاز! الإجابة الصحيحة: {0} ({1})', [ans, item['inf']])
                                  : trUiFmt('الإجابة الصحيحة هي: {0} ({1})', [ans, item['inf']]),
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _nextQuestion,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: Text(trUi('الجملة التالية')),
                      ),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}
