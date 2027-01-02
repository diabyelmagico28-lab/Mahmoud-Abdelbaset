import '../widgets/live_teacher_call_bar.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/academic_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class VerbsPrepositionsScreen extends StatefulWidget {
  final AppState appState;

  const VerbsPrepositionsScreen({super.key, required this.appState});

  @override
  State<VerbsPrepositionsScreen> createState() => _VerbsPrepositionsScreenState();
}

class _VerbsPrepositionsScreenState extends State<VerbsPrepositionsScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();

  @override
  void dispose() {
    _callCtrl.dispose();
    super.dispose();
  }
  final Random _rng = Random();
  String _filterLevel = 'ALL';
  String _search = '';

  VerbPrepositionItem? _quizItem;
  List<String> _quizOpts = [];
  String? _selectedOpt;
  bool _answered = false;
  int _streak = 0;

  @override
  void initState() {
    super.initState();
    _nextQuiz();
  }

  List<VerbPrepositionItem> get _all => widget.appState.extraData?.verbsWithPrepositions ?? [];

  void _nextQuiz() {
    if (_all.isEmpty) return;
    final item = _all[_rng.nextInt(_all.length)];
    final correct = '${item.prep} + ${item.caseType}';
    final distractors = <String>{
      'auf + Akk', 'auf + Dat', 'über + Akk', 'an + Akk', 'an + Dat',
      'für + Akk', 'mit + Dat', 'von + Dat', 'zu + Dat', 'vor + Dat', 'um + Akk', 'bei + Dat',
    }..remove(correct);
    final dList = distractors.toList()..shuffle(_rng);
    final opts = [correct, ...dList.take(3)]..shuffle(_rng);
    setState(() {
      _quizItem = item;
      _quizOpts = opts;
      _selectedOpt = null;
      _answered = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _all.where((v) {
      if (_filterLevel != 'ALL' && v.level != _filterLevel) return false;
      if (_search.trim().isNotEmpty) {
        final q = _search.trim().toLowerCase();
        return v.verb.toLowerCase().contains(q) || v.prep.toLowerCase().contains(q) || v.ar.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('أفعال مع حروف الجر (Verben mit Präpositionen)')),
          actions: [LiveTeacherCallAction(controller: _callCtrl)],
          bottom: TabBar(
            tabs: [
              Tab(text: trUi('المرجع الكامل (60 فعل)')),
              Tab(text: trUi('تدريب سريع ⚡')),
            ],
          ),
        ),
        body: LiveTeacherCallHost(
          appState: widget.appState,
          controller: _callCtrl,
          contextProvider: () => trUi('شاشة الأفعال مع حروف الجر (Verben mit Präpositionen) وحالات Akkusativ و Dativ.'),
          child: TabBarView(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Column(
                    children: [
                      TextField(
                        decoration: InputDecoration(
                          hintText: trUi('ابحث بالفعل أو حرف الجر أو المعنى...'),
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onChanged: (v) => setState(() => _search = v),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: ['ALL', 'A2', 'B1', 'B2'].map((l) => Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: ChoiceChip(
                                label: Text(l == 'ALL' ? trUi('الكل') : l),
                                selected: _filterLevel == l,
                                onSelected: (_) => setState(() => _filterLevel = l),
                              ),
                            )).toList(),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final v = filtered[i];
                      final isAkk = v.caseType == 'Akk';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: GermanText('${v.verb} + ${v.prep}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (isAkk ? Colors.blue : Colors.orange).withOpacity(0.16),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      v.caseType,
                                      style: TextStyle(fontWeight: FontWeight.bold, color: isAkk ? Colors.blue.shade800 : Colors.orange.shade900),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Chip(label: Text(v.level), visualDensity: VisualDensity.compact),
                                  IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(v.exDe)),
                                ],
                              ),
                              Text(trUiFmt('{0}  •  أداة السؤال: {1}', [v.ar, v.questionWord]), style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 6),
                              GermanText(v.exDe, style: const TextStyle(fontSize: 14)),
                              Text(v.exAr, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            if (_quizItem == null)
              Center(child: Text(trUi('لا توجد بيانات للتدريب.')))
            else
              ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Center(child: Chip(label: Text(trUiFmt('سلسلة الإجابات الصحيحة: {0} 🔥', [_streak]), style: const TextStyle(fontWeight: FontWeight.bold)))),
                  const SizedBox(height: 16),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Text(trUi('اختر حرف الجر والحالة الإعرابية الصحيحة للفعل:'), style: TextStyle(color: DmTheme.mutedText(context))),
                          const SizedBox(height: 10),
                          GermanText(_quizItem!.verb, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text(_quizItem!.ar, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ..._quizOpts.map((opt) {
                    final correct = '${_quizItem!.prep} + ${_quizItem!.caseType}';
                    final isSel = _selectedOpt == opt;
                    final isRight = opt == correct;
                    Color? bg;
                    if (_answered) {
                      if (isRight) bg = Colors.green.withOpacity(0.18);
                      if (isSel && !isRight) bg = Colors.red.withOpacity(0.18);
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: _answered
                            ? null
                            : () {
                                setState(() {
                                  _selectedOpt = opt;
                                  _answered = true;
                                  if (isRight) {
                                    _streak++;
                                    SoundService().playCorrect();
                                    widget.appState.addXp(15);
                                  } else {
                                    _streak = 0;
                                    SoundService().playWrong();
                                  }
                                });
                              },
                        child: Container(
                          padding: const EdgeInsets.all(15),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade400),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: GermanText(opt, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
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
                    Card(
                      child: ListTile(
                        title: GermanText(_quizItem!.exDe),
                        subtitle: Text(_quizItem!.exAr),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(_quizItem!.exDe)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _nextQuiz,
                      icon: const Icon(Icons.arrow_forward_rounded),
                      label: Text(trUi('الفعل التالي')),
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
