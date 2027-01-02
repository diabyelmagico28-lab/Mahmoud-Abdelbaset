import '../services/ad_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../widgets/exam_disclaimer.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class ExamPanicTimedScreen extends StatefulWidget {
  final AppState appState;

  const ExamPanicTimedScreen({super.key, required this.appState});

  @override
  State<ExamPanicTimedScreen> createState() => _ExamPanicTimedScreenState();
}

class _ExamPanicTimedScreenState extends State<ExamPanicTimedScreen> {
  Map<String, dynamic>? _panicMap;
  String _selectedCat = '';

  // Full Timed Exam state (#15)
  String _examLevel = 'B1';
  List<QuestionBankItem> _examQs = [];
  final Map<int, String> _examAns = {};
  bool _examStarted = false;
  bool _examFinished = false;
  int _examSecsLeft = 45 * 60;
  Timer? _examTimer;

  @override
  void initState() {
    super.initState();
    _examLevel = widget.appState.activeLevel;
    _load();
  }

  @override
  void dispose() {
    _examTimer?.cancel();
    TtsService().stop();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch3_v53.json', lang: AppStrings.currentLang);
    final d = jsonDecode(raw) as Map<String, dynamic>;
    final pm = d['redemittelPanic'] as Map<String, dynamic>;
    if (!mounted) return;
    setState(() {
      _panicMap = pm;
      _selectedCat = pm.keys.first;
    });
  }

  void _startTimedExam() {
    _examTimer?.cancel();
    final pool = widget.appState.questionBank.where((q) => q.level == _examLevel).toList();
    pool.shuffle(Random());
    final selected = pool.take(20).toList();
    setState(() {
      _examQs = selected;
      _examAns.clear();
      _examStarted = true;
      _examFinished = false;
      _examSecsLeft = 45 * 60;
    });
    _examTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !TickerMode.getNotifier(context).value || ModalRoute.of(context)?.isCurrent == false) return;
      if (!mounted) { t.cancel(); return; }
      if (_examSecsLeft <= 1) {
        t.cancel();
        _finishExam();
      } else {
        setState(() => _examSecsLeft--);
      }
    });
  }

  void _finishExam() {
    _examTimer?.cancel();
    int score = 0;
    for (int i = 0; i < _examQs.length; i++) {
      if (_examAns[i] == _examQs[i].answer) score++;
    }
    final pct = _examQs.isEmpty ? 0 : ((score / _examQs.length) * 100).round();
    if (pct >= 60) {
      SoundService().playLevelUp();
      widget.appState.addXp(100, addMinutes: 15);
    } else {
      SoundService().playWrong();
      if (_examAns.isNotEmpty) {
        widget.appState.addXp(30, addMinutes: 10);
      }
    }
    setState(() {
      _examFinished = true;
      _examStarted = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AdPassGateWidget(
      appState: widget.appState,
      sectionKey: AdService.passExams,
      sectionTitleAr: trUi('الامتحان الموقّت (45 دقيقة)'),
      benefitDescriptionAr: trUi('افتح الامتحان الموقّت وبنك عبارات الإنقاذ لمدة 3 ساعات كاملة بدون أي إعلانات أو تشتيت أثناء الحل.'),
      icon: Icons.timer_rounded,
      child: _buildUnlockedContent(context),
    );
  }

  Widget _buildUnlockedContent(BuildContext context) {
    final cats = _panicMap?.keys.toList() ?? <String>[];
    final phrases = (_panicMap != null && _selectedCat.isNotEmpty)
        ? (_panicMap![_selectedCat] as List<dynamic>)
        : <dynamic>[];

    int score = 0;
    for (int i = 0; i < _examQs.length; i++) {
      if (_examAns[i] == _examQs[i].answer) score++;
    }
    final pct = _examQs.isEmpty ? 0 : ((score / _examQs.length) * 100).round();
    final mins = (_examSecsLeft ~/ 60).toString().padLeft(2, '0');
    final secs = (_examSecsLeft % 60).toString().padLeft(2, '0');

    return PopScope(
      canPop: !_examStarted,
      onPopInvoked: (didPop) async {
        if (didPop || !_examStarted) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(trUi('تأكيد الخروج من الامتحان')),
            content: Text(trUi('الامتحان الشامل لا يزال قيد التشغيل! هل تريد الخروج وإلغاء المحاولة الحالية؟')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(trUi('استمرار في الامتحان'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(trUi('خروج'))),
            ],
          ),
        );
        if (leave == true && mounted) {
          _examTimer?.cancel();
          setState(() => _examStarted = false);
          Navigator.pop(context);
        }
      },
      child: DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('إنقاذ التحدث والامتحان الشامل')),
          bottom: TabBar(
            tabs: [
              Tab(text: trUi('بطاقات إنقاذ التحدث (80)')),
              Tab(text: trUi('امتحان شامل بوقت (45 د)')),
            ],
          ),
        ),
        body: Column(
          children: [
            const ExamDisclaimer(),
            Expanded(
              child: TabBarView(
          children: [
            // TAB 1: 80 Redemittel Panic Deck (#13)
            _panicMap == null
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                        child: Row(
                          children: cats.map((c) => Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: ChoiceChip(
                                  label: Text(c),
                                  selected: _selectedCat == c,
                                  onSelected: (_) => setState(() => _selectedCat = c),
                                ),
                              )).toList(),
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.all(14),
                          itemCount: phrases.length,
                          itemBuilder: (_, i) {
                            final p = phrases[i] as Map<String, dynamic>;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              child: ListTile(
                                title: GermanText(p['de'].toString(), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(p['ar'].toString(), style: const TextStyle(fontSize: 13)),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: trUi('حفظ في SRS'),
                                      icon: const Icon(Icons.star_border_rounded, color: Colors.amber),
                                      onPressed: () {
                                        widget.appState.addSentenceToSrs(p['de'].toString(), p['ar'].toString());
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('⭐ أُضيفت لبطاقات المراجعة (SRS)!'))));
                                      },
                                    ),
                                    IconButton(
                                      tooltip: trUi('استمع'),
                                      icon: const Icon(Icons.volume_up_rounded),
                                      onPressed: () => TtsService().speak(p['de'].toString()),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),

            // TAB 2: Full Timed Exam + Pass Certificate (#15)
            !_examStarted && !_examFinished
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.workspace_premium_rounded, size: 72, color: Colors.amber),
                          const SizedBox(height: 12),
                          Text(trUi('محاكي الامتحان الشامل بوقت حقيقي'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                          const SizedBox(height: 8),
                          Text(trUi('20 سؤالاً متنوعاً خلال 45 دقيقة بنسبة نجاح 60% (محاكاة تدريبية مستقلة).'), textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            children: ['A1', 'A2', 'B1', 'B2'].map((l) => ChoiceChip(
                                  label: Text(l),
                                  selected: _examLevel == l,
                                  onSelected: (_) => setState(() => _examLevel = l),
                                )).toList(),
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _startTimedExam,
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(trUiFmt('ابدأ امتحان {0} الآن', [_examLevel])),
                          ),
                        ],
                      ),
                    ),
                  )
                : _examFinished
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Card(
                            elevation: 4,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(color: pct >= 60 ? Colors.green : Colors.orange, width: 2),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(pct >= 60 ? Icons.verified_rounded : Icons.refresh_rounded, size: 68, color: pct >= 60 ? Colors.green : Colors.orange),
                                  const SizedBox(height: 10),
                                  Text(
                                    pct >= 60 ? trUi('أتممت التدريب بنجاح') : trUi('قريب جداً — تحتاج 60% للنجاح'),
                                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(trUiFmt('المستوى: {0}  •  النتيجة: {1} / {2} ({3}%)', [_examLevel, score, _examQs.length, pct]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 18),
                                  FilledButton.icon(onPressed: _startTimedExam, icon: const Icon(Icons.replay_rounded), label: Text(trUi('امتحان جديد'))),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            color: Colors.indigo.withOpacity(0.1),
                            child: Row(
                              children: [
                                Text(trUiFmt('امتحان {0} • تم حل {1}/{2}', [_examLevel, _examAns.length, _examQs.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                                const Spacer(),
                                Chip(avatar: const Icon(Icons.timer, size: 16), label: Text('$mins:$secs')),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              padding: const EdgeInsets.all(14),
                              itemCount: _examQs.length + 1,
                              itemBuilder: (_, i) {
                                if (i == _examQs.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 14),
                                    child: FilledButton.icon(
                                      onPressed: _finishExam,
                                      icon: const Icon(Icons.check_circle_rounded),
                                      label: Text(trUi('تسليم الامتحان وحساب الشهادة')),
                                    ),
                                  );
                                }
                                final q = _examQs[i];
                                final sel = _examAns[i];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${i + 1}) ${q.question}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: q.options.map((o) => ChoiceChip(
                                                label: Text(o),
                                                selected: sel == o,
                                                onSelected: (_) => setState(() => _examAns[i] = o),
                                              )).toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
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
