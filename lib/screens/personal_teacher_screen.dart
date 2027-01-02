import '../services/course_extension.dart';
import 'exam_progress.dart';
import 'package:flutter/material.dart';
import '../widgets/teacher_coach.dart';
import '../models/curriculum_models.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../widgets/dm_chat_ui.dart';
import '../widgets/live_teacher_call_bar.dart';
import 'mock_exam_screen.dart';
import 'picture_description_screen.dart';
import 'verb_blitz_screen.dart';
import 'video_shadowing_screen.dart';
import '../services/app_strings.dart';

class PersonalTeacherScreen extends StatefulWidget {
  final AppState appState;

  const PersonalTeacherScreen({super.key, required this.appState});

  @override
  State<PersonalTeacherScreen> createState() => _PersonalTeacherScreenState();
}

class _PersonalTeacherScreenState extends State<PersonalTeacherScreen> {
  String _selectedLevel = 'A1';
  int _selectedUnitIdx = 0;
  int _step = 0; // 0: review, 1: lesson, 2: quiz, 3: pronunciation
  final Set<int> _doneSteps = {};

  // Step 0: Warmup
  final Set<String> _revealedWarmup = {};
  final Set<String> _checkedWarmup = {};

  // Step 2: Active Recall Quiz (requires >= 60% to unlock next lesson)
  List<String> _quizIds = [];
  final Map<int, String> _quizAnswers = {};

  // Step 3: Speaking Output
  int _speakIdx = 0;
  bool _listeningSpeak = false;
  String _spoken = '';
  int? _speakScore;

  // Floating Pro Voice Tutor conversation history
  final List<ChatMessage> _tutorHistory = [];
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  bool _showPassageAr = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.appState.teacherSavedProgress;
    final savedLvl = saved['level']?.toString();
    if (savedLvl != null && CourseExtension.levels.contains(savedLvl) && widget.appState.isTeacherLevelUnlocked(savedLvl)) {
      _selectedLevel = savedLvl;
      final savedIndex=saved['unitIdx'];
      _selectedUnitIdx = (savedIndex is int ? savedIndex:0).clamp(0, (widget.appState.unlockedUnitCountForLevel(savedLvl)-1).clamp(0,999));
      _step = (saved['step'] is int ? saved['step'] as int : 0).clamp(0, 3);
      if (saved['quiz'] is Map && (saved['language'] == null || saved['language']==widget.appState.nativeLanguage)) {
        if (saved['ids'] is List) _quizIds=(saved['ids'] as List).whereType<String>().toList();
        (saved['quiz'] as Map).forEach((k, v) {
          final ki = int.tryParse(k.toString());
          if (ki != null) _quizAnswers[ki] = v.toString();
        });
      }
    } else {
      _selectedLevel = widget.appState.isTeacherLevelUnlocked(widget.appState.activeLevel) ? widget.appState.activeLevel : 'A1';
      _jumpToCurrentUnlockedUnit();
    }
  }

  void _persistProgress() {
    widget.appState.saveTeacherProgress(_selectedLevel, _selectedUnitIdx, _step, _quizAnswers, ids:_quizIds);
  }

  @override
  void dispose() {
    SpeechService().stopListening();
    _callCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  List<LessonUnit> _unitsFor(String lvlCode) {
    final lvl = widget.appState.levels
        .cast<CefrLevel?>()
        .firstWhere((l) => l?.level == lvlCode, orElse: () => null);
    return lvl?.units ?? [];
  }

  void _jumpToCurrentUnlockedUnit() {
    final units = _unitsFor(_selectedLevel);
    if (units.isEmpty) {
      _selectedUnitIdx = 0;
      return;
    }
    final unlockedCount = widget.appState.unlockedUnitCountForLevel(_selectedLevel);
    final firstUnfinished = units.indexWhere((u) => !widget.appState.completedUnits.contains(u.id));
    if (firstUnfinished != -1 && firstUnfinished < unlockedCount) {
      _selectedUnitIdx = firstUnfinished;
    } else {
      _selectedUnitIdx = (unlockedCount - 1).clamp(0, units.length - 1);
    }
  }

  void _selectUnitIndex(int idx) {
    setState(() {
      _selectedUnitIdx = idx;
      _step = 0;
      _doneSteps.clear();
      _quizAnswers.clear(); _quizIds=[];
      _speakIdx = 0;
      _spoken = '';
      _speakScore = null;
    });
    _persistProgress();
  }

  void _onTapLevelChip(String lvl) {
    if (widget.appState.isTeacherLevelUnlocked(lvl)) {
      setState(() {
        _selectedLevel = lvl;
        _jumpToCurrentUnlockedUnit();
        _step = 0;
        _doneSteps.clear();
        _quizAnswers.clear(); _quizIds=[];
        _speakIdx = 0;
        _spoken = '';
        _speakScore = null;
      });
      _persistProgress();
      widget.appState.setActiveLevel(lvl);
      return;
    }
    const prevMap = CourseExtension.previous;
    final prev = prevMap[lvl] ?? 'A1';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.lock_rounded, color: Colors.amber),
            const SizedBox(width: 8),
            Text(trUiFmt('مستوى {0} مقفول حالياً', [lvl])),
          ],
        ),
        content: Text(
          trUiFmt('لفتح {0} اجتز محاكاة كاملة لمستوى {1} أو أكمل وحدات {2}.', [lvl, prev, prev]),
          style: const TextStyle(height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('إلغاء'))),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => MockExamScreen(level: prev, appState: widget.appState)),
              );
              if (mounted) {
                setState(() {
                  if (widget.appState.isTeacherLevelUnlocked(lvl)) {
                    _selectedLevel = lvl;
                    _selectedUnitIdx = 0; // Opens ONLY Lesson 1 of the newly unlocked level!
                    _step = 0;
                    _doneSteps.clear();
                    _quizAnswers.clear(); _quizIds=[];
                  }
                });
              }
            },
            icon: const Icon(Icons.workspace_premium_rounded, size: 18),
            label: Text(trUiFmt('ابدأ امتحان {0} الآن', [prev])),
          ),
        ],
      ),
    );
  }

  LessonUnit? _warmupUnit;
  List<VocabItem> _warmup = [];
  List<VocabItem> _warmupVocab(LessonUnit unit) {
    if (!identical(_warmupUnit,unit)) {
      _warmupUnit=unit;
      _revealedWarmup.clear();
      _checkedWarmup.clear();
      _warmup=widget.appState.teacherWords(unit);
    }
    return _warmup;
  }

  List<Map<String, dynamic>> _todayQuiz(LessonUnit unit) {
    final state=widget.appState;
    final candidates=<Map<String,dynamic>>[
      for(final e in unit.exercises)
        if(e.options.length>=2 && e.options.contains(e.answer))
          {'id':e.id,'q':e.questionAr,'opts':e.options,'ans':e.answer,'exp':e.explanationAr,'topic':e.category},
    ];
    final bank=state.questionBank.where((q)=>q.level==unit.level);
    final missing=_quizIds.toSet();
    final weak=state.mistakeIds;
    final extras=bank.where((q)=>missing.contains(q.id)).toList();
    if(missing.isEmpty && _quizAnswers.isEmpty) {
      final due=bank.where((q)=>weak.contains(q.id)&&state.dueMistake(q.id)).toList()
        ..sort((a,b)=>(state.mistakeCounts[b.id]??0).compareTo(state.mistakeCounts[a.id]??0));
      extras.addAll(due.take(2));
    }
    if(candidates.length<5){
      final all=bank.toList();
      for(int i=0;i<all.length && i<5;i++){
        extras.add(all[(_selectedUnitIdx*7+i)%all.length]);
      }
    }
    final unique=candidates.map((q)=>q['id']).toSet();
    for(final q in extras){
      if(unique.add(q.id)&&q.options.contains(q.answer)){
        candidates.add({'id':q.id,'q':q.question,'opts':q.options,'ans':q.answer,'exp':q.explanation,'topic':q.category});
      }
    }
    final byId={for(final row in candidates) row['id'] as String:row};
    if (_quizIds.isNotEmpty && (_quizIds.any((id)=>!byId.containsKey(id)) ||
        _quizIds.length!=candidates.length.clamp(0,5) || _quizIds.toSet().length!=_quizIds.length)){
      _quizIds=[];
      _quizAnswers.clear();
    }
    if(_quizIds.isEmpty){
      // Preserve positional answers from pre-7.6 sessions until the next attempt.
      _quizIds=_quizAnswers.isNotEmpty ? byId.keys.take(5).toList() :
        state.memory.order(unit.level,candidates, state.mistakeIds.where(state.dueMistake).toSet());
    }
    final out=_quizIds.map((id)=>byId[id]!).toList();
    _quizAnswers.removeWhere((i,v)=>i<0||i>=out.length||!(out[i]['opts'] as List).contains(v));
    return out;
  }

  List<DialogueLine> _todaySpeakLines(LessonUnit unit) {
    if (unit.dialogue.isNotEmpty) return unit.dialogue.take(3).toList();
    return unit.vocabulary
        .where((v) => v.exampleDe.isNotEmpty)
        .take(3)
        .map((v) => DialogueLine(speaker: trUi('مثال'), de: v.exampleDe, ar: v.exampleAr))
        .toList();
  }

  int _quizScorePct(List<Map<String, dynamic>> quiz) {
    if (quiz.isEmpty) return 100;
    int correct = 0;
    for (int i = 0; i < quiz.length; i++) {
      if (_quizAnswers[i] == quiz[i]['ans'].toString()) correct++;
    }
    return ((correct / quiz.length) * 100).round();
  }

  String _buildLiveScreenContext(LessonUnit unit, List<Map<String, dynamic>> quiz) {
    final stepNames = [trUi('مراجعة الكلمات'), trUi('شرح الدرس والمفردات والقاعدة والحوار'), trUi('الاختبار الفوري على الدرس'), trUi('تدريب النطق')];
    final vocabStr = unit.vocabulary.take(5).map((v) => '${v.article} ${v.word} (${v.arabic})'.trim()).join(trUi('، '));
    final gramStr = unit.grammar.isNotEmpty ? '${unit.grammar.first.titleAr}: ${unit.grammar.first.explanationAr}' : '';
    final dialStr = unit.dialogue.take(3).map((d) => '${d.speaker}: ${d.de}').join(' | ');
    final quizStr = _step == 2
        ? quiz.asMap().entries.map((e) => trUiFmt('{0}) {1} (الإجابة: {2})', [e.key + 1, e.value['q'], e.value['ans']])).join(' | ')
        : '';
    return trUiFmt('المستوى: {0} | الوحدة: {1} - {2} ({3}) | المرحلة الظاهرة الآن للطالب: {4} | المفردات: {5} | القاعدة: {6} | الحوار: {7} {8}', [_selectedLevel, unit.number, unit.titleAr, unit.titleDe, stepNames[_step], vocabStr, gramStr, dialStr, quizStr.isNotEmpty ? trUiFmt('| أسئلة الاختبار الظاهرة: {0}', [quizStr]) : '']);
  }

  void _openRoadmapSheet(List<LessonUnit> units) {
    final unlockedCount = widget.appState.unlockedUnitCountForLevel(_selectedLevel);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, sc) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.map_rounded, color: Color(0xFF0E9F6E)),
                  const SizedBox(width: 8),
                  Text(trUiFmt('خريطة دروس مستوى {0} ({1}/{2} مفتوح)', [_selectedLevel, unlockedCount, units.length]), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 4),
              Text(trUi('أنهِ كل درس بنسبة 60%+ في الاختبار لفتح الدرس التالي تلقائياً (متزامن مع المسار).'), style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              const Divider(height: 18),
              Expanded(
                child: ListView.builder(
                  controller: sc,
                  itemCount: units.length,
                  itemBuilder: (_, i) {
                    final u = units[i];
                    final isDone = widget.appState.completedUnits.contains(u.id);
                    final isUnlocked = i < unlockedCount;
                    final isCurrent = i == _selectedUnitIdx;
                    return Card(
                      color: isCurrent ? const Color(0xFF0E9F6E).withOpacity(0.12) : null,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isDone
                              ? Colors.green
                              : (isUnlocked ? const Color(0xFF0E9F6E) : Colors.grey.shade400),
                          child: Icon(
                            isDone ? Icons.check_rounded : (isUnlocked ? Icons.lock_open_rounded : Icons.lock_rounded),
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        title: Text(trUiFmt('الدرس {0}: {1}', [u.number, u.titleAr]), style: TextStyle(fontWeight: FontWeight.bold, color: isUnlocked ? null : Colors.grey)),
                        subtitle: Text(u.titleDe, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12.5, color: isUnlocked ? Colors.grey.shade700 : Colors.grey)),
                        trailing: isCurrent
                            ? Chip(label: Text(trUi('الحالي'), style: TextStyle(fontSize: 11)))
                            : (isDone ? Text(trUi('مكتمل ✅'), style: TextStyle(fontSize: 11.5, color: Colors.green, fontWeight: FontWeight.bold)) : null),
                        onTap: !isUnlocked
                            ? () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(trUi('🔒 أنهِ الدرس المفتوح حالياً أولاً لفتح هذا الدرس!'))),
                                );
                              }
                            : () {
                                Navigator.pop(ctx);
                                _selectUnitIndex(i);
                              },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// ULTRA-PRO CONTEXT-AWARE VOICE TUTOR BOTTOM SHEET
  void _openAskTeacherSheet(LessonUnit unit, List<Map<String, dynamic>> quiz) {
    final screenCtx = _buildLiveScreenContext(unit, quiz);
    final inputCtrl = TextEditingController();
    final sheetScrollCtrl = ScrollController();
    final sheetMsgKeys = <int, GlobalKey>{};
    bool sheetListening = false;
    bool sheetBusy = false;
    final nativeLoc = AppStrings.speechLocaleForNative(widget.appState.nativeLanguage);
    String voiceLang = nativeLoc; // User's native language by default, toggleable to de_DE!

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> askNow(String qText) async {
            final clean = qText.trim();
            if (clean.isEmpty || sheetBusy) return;
            if (!widget.appState.hasAnyAiKey) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات.'))),
              );
              return;
            }
            setModalState(() {
              _tutorHistory.add(ChatMessage(role: 'user', text: clean, timestamp: DateTime.now()));
              inputCtrl.clear();
              sheetBusy = true;
            });
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final k = sheetMsgKeys[_tutorHistory.length - 1];
              if (k?.currentContext != null) {
                Scrollable.ensureVisible(k!.currentContext!, alignment: 0.05, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
              } else if (sheetScrollCtrl.hasClients) {
                sheetScrollCtrl.animateTo(sheetScrollCtrl.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
              }
            });
            try {
              final reply = await widget.appState.askAi(
                mode: GeminiTutorMode.explain,
                levelOverride: _selectedLevel,
                lessonContext: screenCtx,
                history: _tutorHistory.length > 1 ? _tutorHistory.sublist(0, _tutorHistory.length - 1) : const [],
                userText: clean,
              );
              if (ctx.mounted) {
                setModalState(() {
                  _tutorHistory.add(ChatMessage(role: 'model', text: reply, timestamp: DateTime.now()));
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final k = sheetMsgKeys[_tutorHistory.length - 1];
                  if (k?.currentContext != null) {
                    Scrollable.ensureVisible(k!.currentContext!, alignment: 0.05, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
                  } else if (sheetScrollCtrl.hasClients) {
                    sheetScrollCtrl.animateTo(sheetScrollCtrl.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
                  }
                });
              }
            } catch (e) {
              if (ctx.mounted) {
                setModalState(() {
                  _tutorHistory.add(ChatMessage(role: 'model', text: trUiFmt('⚠️ تعذر الاتصال: {0}', [e]), timestamp: DateTime.now()));
                });
              }
            } finally {
              if (ctx.mounted) setModalState(() => sheetBusy = false);
            }
          }

          Future<void> toggleSheetMic() async {
            if (sheetListening) {
              await SpeechService().stopListening();
              if (ctx.mounted) setModalState(() => sheetListening = false);
              if (inputCtrl.text.trim().isNotEmpty) askNow(inputCtrl.text);
              return;
            }
            TtsService().stop();
            final ok = await SpeechService().init();
            if (!ok || !ctx.mounted) return;
            setModalState(() {
              sheetListening = true;
              inputCtrl.clear();
            });
            await SpeechService().startListening(
              localeId: voiceLang,
              listenFor: const Duration(seconds: 45),
              pauseFor: const Duration(seconds: 5),
              onResult: (txt, isFinal) {
                if (!ctx.mounted) return;
                setModalState(() => inputCtrl.text = txt);
                if (isFinal) {
                  setModalState(() => sheetListening = false);
                  if (txt.trim().isNotEmpty) askNow(txt);
                }
              },
            );
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.76,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(4))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: Color(0xFF0E9F6E),
                          child: Icon(Icons.school_rounded, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(trUi('اسأل مدرسك الشخصي (بصوتك أو بالكتابة)'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              Text(trUiFmt('شايف معاك الآن: {0} ({1})', [unit.titleAr, unit.level]), style: const TextStyle(fontSize: 11.5, color: Color(0xFF0E9F6E))),
                            ],
                          ),
                        ),
                        ChoiceChip(
                          label: Text(voiceLang == 'de_DE' ? '🇩🇪 DE' : AppStrings.nativeFlagLabel(widget.appState.nativeLanguage), style: const TextStyle(fontSize: 11.5)),
                          selected: true,
                          onSelected: (_) => setModalState(() => voiceLang = voiceLang == nativeLoc ? 'de_DE' : nativeLoc),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        for (final q in [
                          if (widget.appState.todayMinutes<widget.appState.dailyGoalMinutes)
                            trUiFmt('خطّط لي {0} دقيقة من درس اليوم حسب أخطائي، ثم اسألني سؤالًا واحدًا',[widget.appState.dailyGoalMinutes-widget.appState.todayMinutes]),
                          trUi('اشرحلي القاعدة اللي قدامي بأبسط طريقة'),
                          trUi('اديني مثالين تانيين على كلمات الدرس ده'),
                          trUi('إيه أكتر غلطة بتتكرر في الدرس ده؟'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ActionChip(
                              label: Text(q, style: const TextStyle(fontSize: 11.5)),
                              onPressed: sheetBusy ? null : () => askNow(q),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 14),
                  Expanded(
                    child: _tutorHistory.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                trUiFmt('دوس على الميكروفون واسألني بالعربي المصري عن أي كلمة أو قاعدة أو سؤال ظاهر قدامك دلوقتي في درس «{0}»!', [unit.titleAr]),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey.shade600, height: 1.5),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: sheetScrollCtrl,
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            itemCount: _tutorHistory.length,
                            itemBuilder: (_, i) {
                              final m = _tutorHistory[i];
                              sheetMsgKeys[i] ??= GlobalKey();
                              return KeyedSubtree(
                                key: sheetMsgKeys[i],
                                child: DmChatMessageView(
                                  text: m.text,
                                  isUser: m.role == 'user',
                                  nativeLanguage: widget.appState.nativeLanguage,
                                ),
                              );
                            },
                          ),
                  ),
                  if (sheetBusy) const LinearProgressIndicator(minHeight: 2),
                  DmChatComposer(
                    controller: inputCtrl,
                    hintText: sheetListening ? trUi('🎙️ بتكلم الآن...') : trUi('اسأل المدرس عن الدرس الظاهر...'),
                    isSending: sheetBusy,
                    isListening: sheetListening,
                    onToggleVoice: sheetBusy ? null : toggleSheetMic,
                    onSend: () => askNow(inputCtrl.text),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      SpeechService().stopListening();
      inputCtrl.dispose();
      sheetScrollCtrl.dispose();
    });
  }

  Future<void> _toggleSpeakMic(String target) async {
    if (_listeningSpeak) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listeningSpeak = false);
      if (_spoken.trim().isNotEmpty) _gradeSpeak(target, _spoken);
      return;
    }
    TtsService().stop();
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تأكد من صلاحية الميكروفون.'))));
      return;
    }
    setState(() { _listeningSpeak = true; _spoken = ''; _speakScore = null; });
    await SpeechService().startListening(
      localeId: 'de_DE',
      listenFor: const Duration(seconds: 45),
      pauseFor: const Duration(seconds: 6),
      onResult: (txt, isFinal) {
        if (!mounted) return;
        setState(() => _spoken = txt);
        if (isFinal) {
          setState(() => _listeningSpeak = false);
          if (txt.trim().isNotEmpty) _gradeSpeak(target, txt);
        }
      },
    );
  }

  void _gradeSpeak(String target, String spoken) {
    final pct = SpeechService.calculateAccuracy(target, spoken);
    setState(() {
      _speakScore = pct;
      if (pct >= 70) _doneSteps.add(3);
    });
    if (pct >= 70) {
      SoundService().playCorrect();
      widget.appState.addXp(20, addMinutes: 2);
    } else {
      SoundService().playWrong();
    }
  }

  Map<String, dynamic> _todayBonusActivity() {
    final wd = DateTime.now().weekday;
    if (wd == DateTime.saturday || wd == DateTime.monday || wd == DateTime.wednesday) {
      return {
        'title': trUi('استوديو الشادوينج • 10 دقايق'),
        'sub': trUi('استماع ونطق ألماني حقيقي من Easy German / DW'),
        'icon': Icons.play_arrow_rounded,
        'open': (BuildContext ctx) => Navigator.push(ctx, MaterialPageRoute(builder: (_) => VideoShadowingScreen(appState: widget.appState))),
      };
    } else if (wd == DateTime.sunday || wd == DateTime.tuesday) {
      return {
        'title': trUi('وصف الصور بالصوت • 10 دقايق'),
        'sub': trUi('تدرّب على وصف مشهد واقعي بالألماني وتصحيح فوري'),
        'icon': Icons.photo_camera_rounded,
        'open': (BuildContext ctx) => Navigator.push(ctx, MaterialPageRoute(builder: (_) => PictureDescriptionScreen(appState: widget.appState))),
      };
    } else {
      return {
        'title': trUi('تحدي الـ 1000 فعل • 10 دقايق'),
        'sub': trUi('ثبّت أهم الأفعال الألمانية بدون ترجمة'),
        'icon': Icons.bolt_rounded,
        'open': (BuildContext ctx) => Navigator.push(ctx, MaterialPageRoute(builder: (_) => VerbBlitzScreen(appState: widget.appState))),
      };
    }
  }

  @override
  Widget build(BuildContext context) {
    const emerald = Color(0xFF0E9F6E);
    const darkIndigo = Color(0xFF1A1D3B);

    final units = _unitsFor(_selectedLevel);
    if (units.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(trUi('المدرس الشخصي'))),
        body: Center(child: Text(trUi('لا توجد أسئلة.'))),
      );
    }
    final unlockedCount = widget.appState.unlockedUnitCountForLevel(_selectedLevel).clamp(1, units.length);
    final safeIdx = _selectedUnitIdx.clamp(0, unlockedCount - 1);
    final unit = units[safeIdx];
    final isAlreadyDone = widget.appState.completedUnits.contains(unit.id);

    final warmup = _warmupVocab(unit);
    final quiz = _todayQuiz(unit);
    final speakLines = _todaySpeakLines(unit);
    final bonus = _todayBonusActivity();
    final stepTitles = [trUi('مراجعة'), trUi('الدرس'), trUi('اختبار'), trUi('نطق')];

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('المدرس الشخصي'), style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          ExamProgressButton(widget.appState,_selectedLevel),
          IconButton(
            tooltip: trUi('شات كتابي مع المدرس'),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            onPressed: () => _openAskTeacherSheet(unit, quiz),
          ),
          IconButton(
            tooltip: trUi('خريطة دروس المستوى'),
            icon: const Icon(Icons.map_rounded),
            onPressed: () => _openRoadmapSheet(units),
          ),
        ],
      ),
      floatingActionButton: AnimatedBuilder(
        animation: _callCtrl,
        builder: (_, __) => _callCtrl.isActive
            ? const SizedBox.shrink()
            : FloatingActionButton.extended(
                heroTag: 'askTeacherFab',
                backgroundColor: emerald,
                foregroundColor: Colors.white,
                onPressed: _callCtrl.startCall,
                icon: const Icon(Icons.call_rounded),
                label: Text(trUi('اتصال بالمدرس'), style: TextStyle(fontWeight: FontWeight.bold)),
              ),
      ),
      body: LiveTeacherCallHost(
        appState: widget.appState,
        controller: _callCtrl,
        levelOverride: unit.level,
        contextProvider: () => _buildLiveScreenContext(unit, quiz),
        onOpenTextChat: () => _openAskTeacherSheet(unit, quiz),
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
        children: [
          // Level Strip (A1 open, A2/B1/B2 locked until passing previous DeutschMeister exam!)
          Row(
            children: CourseExtension.levels.map((lvl) {
              final unlocked = widget.appState.isTeacherLevelUnlocked(lvl);
              final selected = _selectedLevel == lvl;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _onTapLevelChip(lvl),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? emerald : (unlocked ? emerald.withOpacity(0.1) : Colors.grey.withOpacity(0.12)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: selected ? emerald : (unlocked ? emerald.withOpacity(0.4) : Colors.grey.shade400)),
                      ),
                      child: FittedBox(fit:BoxFit.scaleDown,child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            lvl,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: selected ? Colors.white : (unlocked ? emerald : Colors.grey),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                            size: 13,
                            color: selected ? Colors.white70 : (unlocked ? emerald : Colors.grey),
                          ),
                        ],
                      )),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),

          TeacherCoach(state:widget.appState,level:unit.level,onStep:(step) {
            setState(()=>_step=step);
            _persistProgress();
          }),
          // Current Unit Progress Pill
          Wrap(alignment:WrapAlignment.spaceBetween, crossAxisAlignment:WrapCrossAlignment.center, spacing:6,
            children: [
              Text(trUiFmt('الدرس {0} من {1} ({2})', [unit.number, units.length, _selectedLevel]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              if (isAlreadyDone) Text(trUi('• مكتمل ✅'), style: TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold)),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: () => _openRoadmapSheet(units),
                icon: const Icon(Icons.list_alt_rounded, size: 16),
                label: Text(trUiFmt('{0}/{1} مفتوح', [unlockedCount, units.length]), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 4-Step Horizontal Progress Stepper
          Row(
            children: List.generate(4, (i) {
              final active = _step == i;
              final done = _doneSteps.contains(i);
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () { setState(() => _step = i); _persistProgress(); },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                      decoration: BoxDecoration(
                        color: active ? emerald : (done ? emerald.withOpacity(0.16) : Colors.grey.withOpacity(0.12)),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (done && !active)
                            const Icon(Icons.check_circle_rounded, size: 15, color: emerald)
                          else
                            CircleAvatar(
                              radius: 9,
                              backgroundColor: active ? Colors.white24 : Colors.grey.withOpacity(0.25),
                              child: Text('${i + 1}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: active ? Colors.white : Colors.grey.shade700)),
                            ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              stepTitles[i],
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: active ? Colors.white : (done ? emerald : Colors.grey.shade700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),

          // Main Unified Focal Card
          Card(
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _step == 0
                  ? _buildStep0Warmup(warmup, emerald)
                  : (_step == 1
                      ? _buildStep1Lesson(unit, emerald)
                      : (_step == 2
                          ? _buildStep2Quiz(quiz, emerald)
                          : _buildStep3Speak(unit, speakLines, emerald))),
            ),
          ),
          const SizedBox(height: 14),

          // Primary Emerald Next / Complete & Unlock Next Lesson Button
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: emerald,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () async {
                if (_step < 3) {
                  setState(() {
                    _doneSteps.add(_step);
                    _step++;
                  });
                  _persistProgress();
                  return;
                }
                final pct = _quizScorePct(quiz);
                if (!isAlreadyDone && (_quizAnswers.length < quiz.length || pct < 60)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(trUiFmt('أنهِ الاختبار الفوري (المرحلة 3) بنسبة 60% على الأقل لفتح الدرس التالي! (حالك الآن: {0}%)', [pct])),
                      backgroundColor: Colors.orange.shade800,
                    ),
                  );
                  setState(() => _step = 2);
                  return;
                }
                // Complete unit & sync with Main Path!
                await widget.appState.completeUnit(unit);
                if (!mounted) return;
                SoundService().playLevelUp();
                setState(() => _doneSteps.add(3));
                final hasNext = safeIdx + 1 < units.length;
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    title: Text(trUi('🎉 أحسنت! أتممت الدرس بنجاح')),
                    content: Text(
                      hasNext
                          ? trUiFmt('تم تسجيل «{0}» كمكتمل في المسار، وتم فتح الدرس التالي: «{1}»!', [unit.titleAr, units[safeIdx + 1].titleAr])
                          : trUiFmt('مبروك! أتممت كل دروس مستوى {0}! يمكنك الآن خوض امتحان DeutschMeister لفتح المستوى التالي.', [_selectedLevel]),
                      style: const TextStyle(height: 1.5),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: Text(trUi('إغلاق'))),
                      if (hasNext)
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: emerald),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _selectUnitIndex(safeIdx + 1);
                          },
                          child: Text(trUi('افتح الدرس التالي 🔓')),
                        ),
                    ],
                  ),
                );
              },
              child: Text(
                _step == 0
                    ? trUi('التالي: الدرس الموحّد ←')
                    : (_step == 1
                        ? trUi('التالي: الاختبار الفوري ←')
                        : (_step == 2
                            ? trUi('التالي: تدريب النطق ←')
                            : (isAlreadyDone ? trUi('✅ الدرس مكتمل — تحديث وإغلاق') : trUi('إنهاء الدرس وفتح الدرس التالي 🔓')))),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Dark-Indigo Daily Bonus Immersion Card
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => (bonus['open'] as void Function(BuildContext))(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: darkIndigo, borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(trUi('نشاطك العملي بعد الدرس:'), style: TextStyle(color: Colors.white70, fontSize: 12)),
                        const SizedBox(height: 2),
                        Text(bonus['title'].toString(), style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                        Text(bonus['sub'].toString(), style: const TextStyle(color: Colors.tealAccent, fontSize: 11.5)),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.tealAccent.withOpacity(0.18), borderRadius: BorderRadius.circular(12)),
                    child: Icon(bonus['icon'] as IconData, color: Colors.tealAccent, size: 24),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildStep0Warmup(List<VocabItem> warmup, Color emerald) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(trUi('مراجعة الكلمات'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(trUi('اضغط على كل بطاقة لتتأكد إنك فاكر معناها قبل درس النهارده:'), style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
        const SizedBox(height: 12),
        ...warmup.map((v) {
          final rev = _revealedWarmup.contains(v.id);
          final chk = _checkedWarmup.contains(v.id);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            color: chk ? emerald.withOpacity(0.1) : null,
            child: ListTile(
              onTap: () => setState(() => _revealedWarmup.add(v.id)),
              leading: v.article.isNotEmpty ? ArticleBadge(article: v.article) : const Icon(Icons.menu_book_rounded, size: 20),
              title: GermanText(v.word, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
              subtitle: Text(rev ? v.arabic : trUi('اضغط لكشف المعنى...'), style: TextStyle(color: rev ? null : Colors.grey)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(icon: const Icon(Icons.volume_up_rounded, size: 20), onPressed: () => TtsService().speak('${v.article} ${v.word}'.trim())),
                  IconButton(
                    icon: Icon(chk ? Icons.check_circle_rounded : Icons.check_circle_outline, color: chk ? emerald : Colors.grey),
                    onPressed: () {
                      if (_checkedWarmup.contains(v.id)) return;
                      if (widget.appState.srsStates[v.id]?.isDue ?? true) {
                        widget.appState.recordSrsReview(v.id,4);
                      }
                      setState(() {
                        _revealedWarmup.add(v.id);
                        _checkedWarmup.add(v.id);
                      });
                      SoundService().playCorrect();
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildStep1Lesson(LessonUnit unit, Color emerald) {
    final vocab5 = unit.vocabulary.take(5).toList();
    final gram = unit.grammar.isNotEmpty ? unit.grammar.first : null;
    final dial = unit.dialogue.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(trUiFmt('☕ موضوع اليوم: {0} ({1})', [unit.titleAr, unit.titleDe]), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(trUiFmt('المستوى {0} • الدرس {1} • كلمات + قاعدة + حوار في سياق واحد', [unit.level, unit.number]), style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
        const Divider(height: 22),
        Text(trUi('📚 المفردات الأساسية (اضغط للسماع):'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: vocab5.map((v) {
            final artCol = v.article == 'der'
                ? Colors.blue
                : (v.article == 'die' ? Colors.red : (v.article == 'das' ? Colors.green : Colors.teal));
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => TtsService().speak('${v.article} ${v.word}'.trim()),
              child: Container(
                width: 148,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: artCol.withOpacity(0.09),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: artCol.withOpacity(0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (v.article.isNotEmpty) ArticleBadge(article: v.article),
                        const Spacer(),
                        Icon(Icons.volume_up_rounded, size: 17, color: artCol),
                      ],
                    ),
                    const SizedBox(height: 6),
                    GermanText('${v.article} ${v.word}'.trim(), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: artCol)),
                    Text(v.arabic, style: const TextStyle(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        if (gram != null) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withOpacity(0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.amber.shade400),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trUiFmt('💡 قاعدة اليوم: {0}', [gram.titleAr]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 4),
                Text(gram.explanationAr, style: const TextStyle(fontSize: 13, height: 1.45)),
                if (gram.formula.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(gram.formula, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: DmTheme.contrastText(context, Colors.indigo))),
                ],
              ],
            ),
          ),
        ],
        if (unit.vocabPassageDe.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.indigo.withOpacity(0.06),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.indigo.withOpacity(0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(trUi('📖 قطعة القراءة المترابطة للوحدة:'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _showPassageAr = !_showPassageAr),
                      child: Text(_showPassageAr ? trUi('إخفاء الترجمة') : trUi('ترجمة'), style: const TextStyle(fontSize: 12)),
                    ),
                    IconButton(
                      icon: Icon(Icons.volume_up_rounded, color: DmTheme.contrastText(context, Colors.indigo), size: 20),
                      onPressed: () => TtsService().speak(unit.vocabPassageDe),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                GermanText(unit.vocabPassageDe, style: const TextStyle(fontSize: 14, height: 1.6)),
                if (_showPassageAr && unit.vocabPassageAr.isNotEmpty) ...[
                  const Divider(height: 18),
                  Text(unit.vocabPassageAr, style: TextStyle(fontSize: 13, height: 1.55, color: DmTheme.mutedText(context))),
                ],
              ],
            ),
          ),
        ],
        if (dial.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: emerald.withOpacity(0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: emerald.withOpacity(0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(trUi('💬 حوار سريع في نفس الموضوع:'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                    IconButton(
                      icon: Icon(Icons.volume_up_rounded, color: DmTheme.emeraldText(context), size: 20),
                      onPressed: () => TtsService().speak(dial.map((d) => d.de).join(' ')),
                    ),
                  ],
                ),
                ...dial.map((line) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GermanText('${line.speaker}: ${line.de}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                          Text(line.ar, style: TextStyle(fontSize: 12, color: DmTheme.mutedText(context))),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStep2Quiz(List<Map<String, dynamic>> quiz, Color emerald) {
    final pct = _quizScorePct(quiz);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(trUi('🎯 المرحلة 3: الاختبار الفوري (شرط الفتح 60%)'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold))),
            Chip(
              backgroundColor: pct >= 60 && _quizAnswers.length == quiz.length ? Colors.green.withOpacity(0.2) : null,
              label: Text('$pct%', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...quiz.asMap().entries.map((entry) {
          final i = entry.key;
          final q = entry.value;
          final ans = q['ans'].toString();
          final sel = _quizAnswers[i];
          final opts = (q['opts'] as List<dynamic>).map((e) => e.toString()).toList();
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}) ${q['q']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: opts.map((o) {
                      Color? bg;
                      if (sel != null) {
                        if (o == ans) bg = Colors.green.withOpacity(0.25);
                        else if (o == sel) bg = Colors.red.withOpacity(0.25);
                      }
                      return ChoiceChip(
                        label: Text(o),
                        selected: sel == o,
                        backgroundColor: bg,
                        selectedColor: bg,
                        onSelected: sel != null
                            ? null
                            : (_) {
                                if (_quizAnswers.containsKey(i)) return;
                                setState(() => _quizAnswers[i] = o);
                                final id = q['id'] as String;
                                if (o == ans) {
                                  widget.appState.clearMistake(id);
                                } else {
                                  widget.appState.recordMistake(id);
                                }
                                _persistProgress();
                                if (o == ans) {
                                  SoundService().playCorrect();
                                  widget.appState.addXp(10);
                                } else {
                                  SoundService().playWrong();
                                }
                              },
                      );
                    }).toList(),
                  ),
                  if (sel != null && q['exp'].toString().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('💡 ${q['exp']}', style: const TextStyle(fontSize: 12.5)),
                    ),
                ],
              ),
            ),
          );
        }),
        if (_quizAnswers.length == quiz.length && pct < 60)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () {
                setState(() { _quizAnswers.clear(); _quizIds=[]; });
                _persistProgress();
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(trUi('أعد المحاولة لتصل إلى 60%+')),
            ),
          ),
      ],
    );
  }

  Widget _buildStep3Speak(LessonUnit unit, List<DialogueLine> lines, Color emerald) {
    final cur = lines.isNotEmpty ? lines[_speakIdx % lines.length] : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(trUi('🎙️ المرحلة 4: الإنتاج الصوتي (انطق من نفس الدرس)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (cur != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: emerald.withOpacity(0.08), borderRadius: BorderRadius.circular(14)),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(trUiFmt('جملة {0} / {1}', [(_speakIdx % lines.length) + 1, lines.length]), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    const Spacer(),
                    IconButton(icon: const Icon(Icons.slow_motion_video_rounded), onPressed: () => TtsService().speak(cur.de, slow: true)),
                    IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(cur.de)),
                  ],
                ),
                GermanText(cur.de, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(cur.ar, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _toggleSpeakMic(cur.de),
                  icon: Icon(_listeningSpeak ? Icons.stop_rounded : Icons.mic_rounded, color: _listeningSpeak ? Colors.red : emerald),
                  label: Text(_listeningSpeak ? trUi('جاري الاستماع... اضغط للتقييم') : trUi('انطق الجملة بالمايك (6ث)')),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => setState(() {
                  _speakIdx = (_speakIdx + 1) % lines.length;
                  _spoken = '';
                  _speakScore = null;
                }),
                child: Text(trUi('جملة أخرى')),
              ),
            ],
          ),
          if (_spoken.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(trUiFmt('سمعتك تقول: {0}', [_spoken]), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13.5)),
            ),
          if (_speakScore != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _speakScore! >= 70 ? trUiFmt('🔥 ممتاز! دقة نطقك {0}%', [_speakScore]) : trUiFmt('دقتك {0}% — استمع ببطء وحاول مرة تانية!', [_speakScore]),
                style: TextStyle(fontWeight: FontWeight.bold, color: _speakScore! >= 70 ? Colors.green : Colors.orange),
              ),
            ),
        ],
      ],
    );
  }
}
