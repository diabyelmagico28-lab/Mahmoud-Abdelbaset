import '../widgets/pronunciation_drill.dart';
import '../services/call_practice.dart';
import '../widgets/live_teacher_call_bar.dart';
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

class PronunciationLabScreen extends StatefulWidget {
  final AppState appState;

  const PronunciationLabScreen({super.key, required this.appState});

  @override
  State<PronunciationLabScreen> createState() => _PronunciationLabScreenState();
}

class _PronunciationLabScreenState extends State<PronunciationLabScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  Map<String, dynamic>? _data;
  final Random _rng = Random();

  // Numbers / Prices / Years Listening Drill
  String _numMode = 'numbers'; // numbers | prices | years
  String _targetNum = '47';
  String _targetSpoken = '47';
  final TextEditingController _numCtrl = TextEditingController();
  String? _numFeedback;
  bool _numRewarded = false;

  // Minimal Pairs Quiz
  int _mpIdx = 0;
  bool _mpTargetIsA = true;
  bool _mpAnswered = false;
  bool _mpRight = false;

  // Buchstabier Listening Quiz
  String _spellTarget = 'BERLIN';
  final TextEditingController _spellCtrl = TextEditingController();
  String? _spellFeedback;
  bool _spellRewarded = false;

  @override
  void initState() {
    super.initState();
    _load();
    _genNumber();
  }

  @override
  void dispose() {
    _callCtrl.dispose();
    _numCtrl.dispose();
    _spellCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_labs.json', lang: AppStrings.currentLang);
    if (!mounted) return;
    setState(() => _data = jsonDecode(raw) as Map<String, dynamic>);
    _nextMinimalPair();
  }

  void _genNumber() {
    if (_numMode == 'numbers') {
      final n = 13 + _rng.nextInt(986);
      _targetNum = '$n';
      _targetSpoken = '$n';
    } else if (_numMode == 'prices') {
      final eur = 1 + _rng.nextInt(95);
      final ct = [10, 25, 50, 75, 90, 99][_rng.nextInt(6)];
      _targetNum = '$eur,$ct';
      _targetSpoken = '$eur Euro $ct';
    } else {
      final yr = 1955 + _rng.nextInt(72);
      _targetNum = '$yr';
      _targetSpoken = 'im Jahr $yr';
    }
    _numCtrl.clear();
    setState(() {
      _numFeedback = null;
      _numRewarded = false;
    });
  }

  void _nextMinimalPair() {
    final list = (_data?['minimalPairs'] as List<dynamic>?) ?? [];
    if (list.isEmpty) return;
    setState(() {
      _mpIdx = _rng.nextInt(list.length);
      _mpTargetIsA = _rng.nextBool();
      _mpAnswered = false;
      _mpRight = false;
    });
  }

  void _speakSpelledWord() {
    final map = <String, String>{};
    for (final e in ((_data?['buchstabier'] as List<dynamic>?) ?? [])) {
      map[e['ch'].toString().toUpperCase()] = e['word'].toString();
    }
    final spoken = _spellTarget.split('').map((c) => map[c] ?? c).join(', ');
    TtsService().speak(spoken, slow: true);
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return Scaffold(appBar: AppBar(title: Text(trUi('مختبر النطق واللكنة'))), body: Center(child: CircularProgressIndicator()));
    }
    final mpList = _data!['minimalPairs'] as List<dynamic>;
    final kompList = _data!['komposita'] as List<dynamic>;
    final umgList = _data!['umgangssprache'] as List<dynamic>;
    final artList = _data!['articulation'] as List<dynamic>;
    final zungList = _data!['zungenbrecher'] as List<dynamic>;
    final buchList = _data!['buchstabier'] as List<dynamic>;

    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('مختبر احتراف النطق واللكنة')),
          actions: [
            ListenableBuilder(listenable:_callCtrl,builder:(ctx,_)=>IconButton(
              tooltip:trUi('سجّل صوتك'),icon:const Icon(Icons.mic_outlined),
              onPressed:_callCtrl.isActive?null:(){
                final state=widget.appState;
                final level=state.activeLevel;
                final retry=state.memory.pronunciationReview(level);
                PronunciationDrill.open(ctx,state,level,retry.isEmpty?levelExercise(level,0):retry.first);
              })),
            LiveTeacherCallAction(controller: _callCtrl)],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('الأرقام والأسعار')),
              Tab(text: trUi('الثنائيات الصوتية')),
              Tab(text: trUi('الهجاء الألماني')),
              Tab(text: trUi('الكلمات المركبة')),
              Tab(text: trUi('كلام الشارع')),
              Tab(text: trUi('مخارج + تكسير لسان')),
            ],
          ),
        ),
        body: LiveTeacherCallHost(
          appState: widget.appState,
          controller: _callCtrl,
          contextProvider: () => trUi('مختبر احتراف النطق واللكنة الألمانية: الأرقام المعكوسة، الثنائيات الصوتية، الهجاء الألماني، الكلمات المركبة، ومخارج الحروف.'),
          child: TabBarView(
          children: [
            // 1. NUMBERS / PRICES / YEARS LISTENING
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    ChoiceChip(label: Text(trUi('أرقام معكوسة')), selected: _numMode == 'numbers', onSelected: (_) { _numMode = 'numbers'; _genNumber(); }),
                    ChoiceChip(label: Text(trUi('أسعار باليورو')), selected: _numMode == 'prices', onSelected: (_) { _numMode = 'prices'; _genNumber(); }),
                    ChoiceChip(label: Text(trUi('سنوات وتواريخ')), selected: _numMode == 'years', onSelected: (_) { _numMode = 'years'; _genNumber(); }),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(trUi('استمع واكتب الرقم بالأرقام (مثال للسعر: 14,50)'), textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(onPressed: () => TtsService().speak(_targetSpoken), icon: const Icon(Icons.volume_up_rounded), label: Text(trUi('استمع'))),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(onPressed: () => TtsService().speak(_targetSpoken, slow: true), icon: const Icon(Icons.slow_motion_video_rounded), label: Text(trUi('بطيء'))),
                          ],
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _numCtrl,
                          keyboardType: TextInputType.text,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                          decoration: InputDecoration(hintText: trUi('اكتب الرقم هنا...'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: () {
                                  final got = _numCtrl.text.trim().replaceAll('.', ',');
                                  final ok = got == _targetNum;
                                  setState(() => _numFeedback = ok ? trUiFmt('✅ ممتاز! الإجابة الصحيحة: {0} (+15 XP)', [_targetNum]) : trUiFmt('❌ الإجابة الصحيحة كانت: {0}', [_targetNum]));
                                  if (ok) {
                                    SoundService().playCorrect();
                                    if (!_numRewarded) {
                                      _numRewarded = true;
                                      widget.appState.addXp(15);
                                    }
                                  } else {
                                    SoundService().playWrong();
                                  }
                                },
                                child: Text(trUi('تحقق')),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(onPressed: _genNumber, child: Text(trUi('رقم جديد'))),
                          ],
                        ),
                        if (_numFeedback != null) ...[
                          const SizedBox(height: 12),
                          Text(_numFeedback!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // 2. MINIMAL PAIRS LISTENING CONTRAST
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Builder(builder: (_) {
                  final mp = mpList[_mpIdx % mpList.length] as Map<String, dynamic>;
                  final targetWord = _mpTargetIsA ? mp['a'].toString() : mp['b'].toString();
                  return Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          Chip(label: Text(trUiFmt('الفرق الصوتي: {0}', [mp['focus']]))),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () => TtsService().speak(targetWord),
                            icon: const Icon(Icons.hearing_rounded),
                            label: Text(trUi('استمع للكلمة وميّز أيهما نُطقت')),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                                  onPressed: _mpAnswered
                                      ? null
                                      : () {
                                          final ok = _mpTargetIsA;
                                          setState(() { _mpAnswered = true; _mpRight = ok; });
                                          if (ok) { SoundService().playCorrect(); widget.appState.addXp(15); } else { SoundService().playWrong(); }
                                        },
                                  child: Column(children: [
                                    GermanText(mp['a'].toString(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                                    Text(mp['aAr'].toString(), style: const TextStyle(fontSize: 12)),
                                  ]),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                                  onPressed: _mpAnswered
                                      ? null
                                      : () {
                                          final ok = !_mpTargetIsA;
                                          setState(() { _mpAnswered = true; _mpRight = ok; });
                                          if (ok) { SoundService().playCorrect(); widget.appState.addXp(15); } else { SoundService().playWrong(); }
                                        },
                                  child: Column(children: [
                                    GermanText(mp['b'].toString(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                                    Text(mp['bAr'].toString(), style: const TextStyle(fontSize: 12)),
                                  ]),
                                ),
                              ),
                            ],
                          ),
                          if (_mpAnswered) ...[
                            const SizedBox(height: 12),
                            Text(_mpRight ? trUiFmt('✅ أذن ممتازة! ({0})', [targetWord]) : trUiFmt('❌ الكلمة كانت: {0}', [targetWord]),
                                style: TextStyle(fontWeight: FontWeight.bold, color: _mpRight ? Colors.green : Colors.red)),
                            const SizedBox(height: 8),
                            FilledButton(onPressed: _nextMinimalPair, child: Text(trUi('التالي'))),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),

            // 3. BUCHSTABIERALPHABET
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.35),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Text(trUi('تدريب سماع التهجئة (زي امتحان DeutschMeister)'), style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(onPressed: _speakSpelledWord, icon: const Icon(Icons.volume_up_rounded), label: Text(trUi('اسمع التهجئة'))),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () {
                                const words = ['BERLIN', 'HAMBURG', 'KAIRO', 'MÜNCHEN', 'WEBER', 'SCHMIDT', 'MEYER', 'BONN'];
                                setState(() {
                                  _spellTarget = words[_rng.nextInt(words.length)];
                                  _spellCtrl.clear();
                                  _spellFeedback = null;
                                  _spellRewarded = false;
                                });
                              },
                              child: Text(trUi('كلمة جديدة')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _spellCtrl,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(hintText: trUi('اكتب الكلمة التي سمعت حروفها...'), border: OutlineInputBorder()),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: () {
                            final ok = _spellCtrl.text.trim().toUpperCase() == _spellTarget;
                            setState(() => _spellFeedback = ok ? trUiFmt('✅ صح! {0}', [_spellTarget]) : trUiFmt('❌ الكلمة كانت: {0}', [_spellTarget]));
                            if (ok) {
                              SoundService().playCorrect();
                              if (!_spellRewarded) {
                                _spellRewarded = true;
                                widget.appState.addXp(20);
                              }
                            } else {
                              SoundService().playWrong();
                            }
                          },
                          child: Text(trUi('تحقق')),
                        ),
                        if (_spellFeedback != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_spellFeedback!, style: const TextStyle(fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: buchList.map((b) => ActionChip(
                        label: Text('${b['ch']} = ${b['word']}'),
                        onPressed: () => TtsService().speak('${b['ch']} wie ${b['word']}'),
                      )).toList(),
                ),
              ],
            ),

            // 4. KOMPOSITA SPLITTER + WORD STRESS
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: kompList.length,
              itemBuilder: (_, i) {
                final k = kompList[i] as Map<String, dynamic>;
                final parts = (k['parts'] as List<dynamic>).map((e) => e.toString()).toList();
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
                            Expanded(child: GermanText('${k['article']} ${k['word']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak('${k['article']} ${k['word']}')),
                            IconButton(icon: const Icon(Icons.slow_motion_video_rounded, size: 20), onPressed: () => TtsService().speak('${k['word']}', slow: true)),
                          ],
                        ),
                        Text(trUiFmt('المعنى: {0}', [k['ar']]), style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: parts.map((p) => Chip(label: Text(p, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact)).toList(),
                        ),
                        Text(trUiFmt('النبر الصوتي: {0}', [k['stress']]), style: TextStyle(fontSize: 12, color: Colors.indigo.shade700)),
                      ],
                    ),
                  ),
                );
              },
            ),

            // 5. UMGANGSSPRACHE (Street German)
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: umgList.length,
              itemBuilder: (_, i) {
                final u = umgList[i] as Map<String, dynamic>;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: GermanText(trUiFmt('الشارع: {0}', [u['street']]), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GermanText(trUiFmt('الفصحى: {0}', [u['formal']]), style: const TextStyle(fontSize: 13)),
                        Text(u['ar'].toString(), style: const TextStyle(fontSize: 13)),
                      ],
                    ),
                    trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(u['formal'].toString())),
                  ),
                );
              },
            ),

            // 6. ARTICULATION CARDS + ZUNGENBRECHER
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Text(trUi('🗣️ بطاقات مخارج الحروف الصعبة'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...artList.map((a) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: GermanText(a['sound'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a['howAr'].toString(), style: const TextStyle(height: 1.4)),
                            GermanText(trUiFmt('أمثلة: {0}', [a['ex']]), style: const TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(a['ex'].toString(), slow: true)),
                      ),
                    )),
                const SizedBox(height: 14),
                Text(trUi('😜 تحدي تكسير اللسان (Zungenbrecher)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...zungList.map((z) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(child: Text(z['lvl'].toString(), style: const TextStyle(fontSize: 12))),
                        title: GermanText(z['de'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(z['ar'].toString()),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(icon: const Icon(Icons.slow_motion_video_rounded, size: 20), onPressed: () => TtsService().speak(z['de'].toString(), slow: true)),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(z['de'].toString())),
                          ],
                        ),
                      ),
                    )),
              ],
            ),
          ],
        ),
        ),
      ),
    );
  }
}
