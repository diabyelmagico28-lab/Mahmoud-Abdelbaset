import '../services/study_tools.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../state/app_state.dart';
import 'quiz_runner_widget.dart';
import '../services/app_strings.dart';

class MistakeBankScreen extends StatefulWidget {
  final AppState appState;

  const MistakeBankScreen({super.key, required this.appState});

  @override
  State<MistakeBankScreen> createState() => _MistakeBankScreenState();
}

class _MistakeBankScreenState extends State<MistakeBankScreen> {
  late List<ExerciseItem> _sessionExercises;
  String filter='*';
  String group(ExerciseItem q) {
    if (q.category=='artikel' || q.type=='article') return 'artikel';
    if (['verben','trennbar','konjunktiv','passiv'].contains(q.category)) return 'verben';
    if (['wortschatz','plural'].contains(q.category)) return 'wortschatz';
    return 'grammar';
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if(TickerMode.of(context)) _load();
  }


  @override
  void initState() {
    super.initState();
    _load();
  }
  void _load() {
    // Freeze the mistake list once so answering never shifts/jumps to the next question mid-grade!
    _sessionExercises = widget.appState.allExercises
        .where((e) => widget.appState.mistakeIds.contains(e.id) && widget.appState.dueMistake(e.id))
        .toList();
    for (final q in widget.appState.questionBank) {
      if (!widget.appState.mistakeIds.contains(q.id) || !widget.appState.dueMistake(q.id)) continue;
      _sessionExercises.add(ExerciseItem(
        id: q.id, type: 'mcq', questionAr: q.question,
        options: q.options, words: const [], answer: q.answer,
        explanationAr: q.explanation, category: q.category,
      ));
    }
    final counts = widget.appState.mistakeCounts;
    _sessionExercises.sort((a, b) =>
        (counts[b.id] ?? 1).compareTo(counts[a.id] ?? 1));
  }

  @override
  Widget build(BuildContext context) {
    final state=widget.appState;
    final due=_sessionExercises.where((q)=>filter=='*'||group(q)==filter).toList();
    final categories=<String,int>{};
    for(final q in _sessionExercises) {
      final key=group(q);
      categories[key]=(categories[key]??0)+(state.mistakeCounts[q.id]??1);
    }
    final sorted=categories.keys.toList()..sort((a,b)=>categories[b]!.compareTo(categories[a]!));
    final upcoming=state.reviewAt.values.where((t)=>t>DateTime.now().millisecondsSinceEpoch).toList()..sort();
    return Scaffold(
      appBar:AppBar(title:Text(trUi('دفتر الأخطاء الذكي'))),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(trUiFmt('مستحق {0} • قيد المراجعة {1} • متقن {2}', [state.dueMistakes,upcoming.length,state.masteredMistakes.length]),style:Theme.of(context).textTheme.titleMedium),
          if(upcoming.isNotEmpty) Text(trUiFmt('المراجعة القادمة {0}',[DateTime.fromMillisecondsSinceEpoch(upcoming.first).toString().substring(0,16)])),
          if(sorted.isNotEmpty) Text(trUiFmt('أكثر الأخطاء تكرارًا {0}',[StudySkills.label(sorted.first)])),
        ]))),
        Wrap(spacing:6,children:[for(final k in ['*','grammar','wortschatz','artikel','verben'])
          ChoiceChip(label:Text(k=='*'?trUi('الكل'):StudySkills.label(k)),selected:filter==k,onSelected:(_)=>setState(()=>filter=k))]),
        if(due.isEmpty) Center(child:Text(trUi('لا توجد مراجعات مستحقة هنا')))
        else ...[
          FilledButton.icon(icon:const Icon(Icons.play_arrow),label:Text(trUiFmt('مراجعة ({0})',[due.length])),onPressed:() async {
            await Navigator.push(context,MaterialPageRoute(builder:(_)=>Scaffold(
              appBar:AppBar(title:Text(trUi('دفتر الأخطاء الذكي'))),
              body:QuizRunnerWidget(exercises:due,xpReward:50,titleAr:trUi('مراجعة الأخطاء الأكثر تكرارًا أولًا'),
                onMistake:state.recordMistake,onCorrect:state.clearMistake,
                onCompleted:()=>state.addXp(50,addMinutes:3)))));
            if(mounted) setState(_load);
          }),
          for(final q in due.take(12)) ListTile(title:Text(q.questionAr,maxLines:2,overflow:TextOverflow.ellipsis),
            subtitle:Text(StudySkills.label(group(q))),trailing:Text('×${state.mistakeCounts[q.id]??1}')),
        ]
      ]),
    );
  }
}

class InterleavingMixScreen extends StatefulWidget {
  final AppState appState;

  const InterleavingMixScreen({super.key, required this.appState});

  @override
  State<InterleavingMixScreen> createState() => _InterleavingMixScreenState();
}

class _InterleavingMixScreenState extends State<InterleavingMixScreen> {
  final Random _rng = Random();
  late String _selectedLevel;
  List<ExerciseItem> _sessionExercises = [];
  int _sessionSeed = 0;

  @override
  void initState() {
    super.initState();
    _selectedLevel = widget.appState.activeLevel;
    _buildSession();
  }

  void _buildSession() {
    final List<ExerciseItem> pool = [];
    for (final lvl in widget.appState.levels) {
      if (_selectedLevel == 'ALL' || lvl.level == _selectedLevel) {
        for (final u in lvl.units) {
          pool.addAll(u.exercises.where((q)=>widget.appState.dueMistake(q.id)));
        }
      }
    }
    pool.shuffle(_rng);
    setState(() {
      _sessionExercises = pool.take(10).toList();
      _sessionSeed++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('جلسة الخلط الذكي (Interleaving)')),
        actions: [
          IconButton(
            tooltip: trUi('جلسة جديدة'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _buildSession,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2', 'ALL'].map((lvl) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(lvl == 'ALL' ? trUi('الكل') : lvl),
                    selected: _selectedLevel == lvl,
                    onSelected: (_) {
                      _selectedLevel = lvl;
                      _buildSession();
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: _sessionExercises.isEmpty
                ? Center(child: Text(trUi('لا توجد تمارين متاحة لهذا المستوى.')))
                : QuizRunnerWidget(
                    key: ValueKey('interleave_${_selectedLevel}_$_sessionSeed'),
                    exercises: _sessionExercises,
                    xpReward: 70,
                    titleAr: trUiFmt('جلسة الخلط الذكي ({0})', [_selectedLevel == 'ALL' ? trUi('الكل') : _selectedLevel]),
                    onMistake: (id) => widget.appState.recordMistake(id),
                    onCorrect: (id) => widget.appState.clearMistake(id),
                    onCompleted: () => widget.appState.addXp(70, addMinutes: 4),
                  ),
          ),
        ],
      ),
    );
  }
}
