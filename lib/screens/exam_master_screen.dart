import '../widgets/exam_calculator.dart';
import 'dart:math';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/exam_disclaimer.dart';
import '../widgets/ai_report.dart';
import '../services/curriculum_repository.dart';

class ExamMasterScreen extends StatefulWidget {
  final AppState appState;

  const ExamMasterScreen({super.key, required this.appState});

  @override
  State<ExamMasterScreen> createState() => _ExamMasterScreenState();
}

class _ExamMasterScreenState extends State<ExamMasterScreen> {
  Map<String, dynamic>? _data;

  // Sprachbausteine state
  String _sbLevel = 'ALL';
  int _sbIdx = 0;
  final Map<String, String> _sbAnswers = {};
  bool _sbChecked = false;

  // Zuordnung state
  String _zuoLevel = 'ALL';
  int _zuoIdx = 0;
  final Map<int, String> _zuoAnswers = {};
  bool _zuoChecked = false;

  // Vortrag Timer (3 min B1 / 4 min B2) + Gemeinsam planen AI
  Timer? _vortragTimer;
  int _vortragSecs = 180;
  bool _vortragRunning = false;
  final TextEditingController _planenCtrl = TextEditingController();
  bool _planenLoading = false;
  String? _planenReply;



  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _vortragTimer?.cancel();
    _planenCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch3_pro.json', lang: AppStrings.currentLang);
    if (!mounted) return;
    setState(() => _data = jsonDecode(raw) as Map<String, dynamic>);
  }

  void _startVortragTimer(int secs) {
    _vortragTimer?.cancel();
    setState(() {
      _vortragSecs = secs;
      _vortragRunning = true;
    });
    _vortragTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !TickerMode.getNotifier(context).value || ModalRoute.of(context)?.isCurrent == false) return;
      if (!mounted) { t.cancel(); return; }
      if (_vortragSecs <= 1) {
        t.cancel();
        setState(() { _vortragSecs = 0; _vortragRunning = false; });
        SoundService().playLevelUp();
      } else {
        setState(() => _vortragSecs--);
      }
    });
  }

  Future<void> _sendPlanenTurn() async {
    if (_planenCtrl.text.trim().isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات.'))));
      return;
    }
    setState(() { _planenLoading = true; });
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.roleplay,
        lessonContext: trUi('محاكي امتحان DeutschMeister الجزء التاني: Gemeinsam etwas planen (التخطيط المشترك لحفلة أو رحلة)'),
        userText: trUiFmt('أنا شريكك في امتحان Sprechen (Gemeinsam etwas planen). ردّ عليّ بالألمانية باقتراح مضاد لطيف وصححلي جملتي باختصار:\n{0}', [_planenCtrl.text.trim()]),
      );
      if (!mounted) return;
      setState(() { _planenReply = res; _planenCtrl.clear(); });
    } catch (e) {
      if (!mounted) return;
      setState(() => _planenReply = trUiFmt('تعذر الاتصال: {0}', [e]));
    } finally {
      if (mounted) setState(() => _planenLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return Scaffold(appBar: AppBar(title: Text(trUi('مركز امتحانات DeutschMeister'))), body: Center(child: CircularProgressIndicator()));
    }
    final allSb = _data!['sprachbausteine'] as List<dynamic>;
    final sbList = _sbLevel == 'ALL' ? allSb : allSb.where((e) => e['level'] == _sbLevel).toList();
    final safeSbList = sbList.isEmpty ? allSb : sbList;
    final allZuo = _data!['zuordnung'] as List<dynamic>;
    final zuoList = _zuoLevel == 'ALL' ? allZuo : allZuo.where((e) => e['level'] == _zuoLevel).toList();
    final safeZuoList = zuoList.isEmpty ? allZuo : zuoList;
    final zuo = safeZuoList[_zuoIdx % safeZuoList.length] as Map<String, dynamic>;
    final traps = _data!['examTraps'] as List<dynamic>;
    final sb = safeSbList[_sbIdx % safeSbList.length] as Map<String, dynamic>;
    final sbGaps = sb['gaps'] as List<dynamic>;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('مركز امتحانات DeutschMeister المتقدم')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Sprachbausteine'),
              Tab(text: trUi('مطابقة الإعلانات')),
              Tab(text: 'Sprechen & Planen'),
              Tab(text: trUi('حاسبة 60% والفخاخ')),
            ],
          ),
        ),
        body: Column(children: [
          const ExamDisclaimer(),
          Expanded(child: TabBarView(
          children: [
            // 1. DeutschMeister SPRACHBAUSTEINE
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final lvl in ['ALL', 'A1', 'A2', 'B1', 'B2'])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(lvl == 'ALL' ? trUiFmt('الكل ({0})', [allSb.length]) : lvl),
                            selected: _sbLevel == lvl,
                            onSelected: (_) => setState(() {
                              _sbLevel = lvl;
                              _sbIdx = 0;
                              _sbAnswers.clear();
                              _sbChecked = false;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(trUiFmt('نموذج {0} من {1}', [(_sbIdx % safeSbList.length) + 1, safeSbList.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _sbIdx = Random().nextInt(safeSbList.length);
                        _sbAnswers.clear();
                        _sbChecked = false;
                      }),
                      icon: const Icon(Icons.shuffle, size: 16),
                      label: Text(trUi('عشوائي')),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() {
                        _sbIdx = (_sbIdx + 1) % safeSbList.length;
                        _sbAnswers.clear();
                        _sbChecked = false;
                      }),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text(trUi('التالي')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sb['title'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 8),
                        GermanText(sb['text'].toString(), style: const TextStyle(fontSize: 14.5, height: 1.6)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                ...sbGaps.map((g) {
                  final num = g['num'].toString();
                  final opts = (g['opts'] as List<dynamic>).map((e) => e.toString()).toList();
                  final ans = g['ans'].toString();
                  final sel = _sbAnswers[num];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(trUiFmt('الفراغ [{0}]:', [num]), style: const TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: opts.map((o) {
                              final isSel = sel == o;
                              Color? bg;
                              if (_sbChecked) {
                                if (o == ans) bg = Colors.green.withOpacity(0.25);
                                if (isSel && o != ans) bg = Colors.red.withOpacity(0.25);
                              }
                              return ChoiceChip(
                                label: Text(o),
                                selected: isSel,
                                selectedColor: bg,
                                onSelected: _sbChecked ? null : (_) => setState(() => _sbAnswers[num] = o),
                              );
                            }).toList(),
                          ),
                          if (_sbChecked) Padding(padding: const EdgeInsets.only(top: 6), child: Text('💡 ${g['exp']}', style: const TextStyle(fontSize: 12.5))),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _sbChecked
                      ? null
                      : () {
                          int score = 0;
                          for (final g in sbGaps) {
                            if (_sbAnswers[g['num'].toString()] == g['ans'].toString()) score++;
                          }
                          setState(() => _sbChecked = true);
                          if (score >= 4) {
                            SoundService().playCorrect();
                            widget.appState.addXp(40, addMinutes: 3);
                          } else {
                            SoundService().playWrong();
                          }
                        },
                  child: Text(trUi('تصحيح Sprachbausteine')),
                ),
              ],
            ),

            // 2. LESEN ZUORDNUNG (Matching Ads to People)
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final lvl in ['ALL', 'A1', 'A2', 'B1', 'B2'])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(lvl == 'ALL' ? trUiFmt('الكل ({0})', [allZuo.length]) : lvl),
                            selected: _zuoLevel == lvl,
                            onSelected: (_) => setState(() {
                              _zuoLevel = lvl;
                              _zuoIdx = 0;
                              _zuoAnswers.clear();
                              _zuoChecked = false;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(trUiFmt('تدريب {0} من {1}', [(_zuoIdx % safeZuoList.length) + 1, safeZuoList.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _zuoIdx = Random().nextInt(safeZuoList.length);
                        _zuoAnswers.clear();
                        _zuoChecked = false;
                      }),
                      icon: const Icon(Icons.shuffle, size: 16),
                      label: Text(trUi('عشوائي')),
                    ),
                    const SizedBox(width: 6),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() {
                        _zuoIdx = (_zuoIdx + 1) % safeZuoList.length;
                        _zuoAnswers.clear();
                        _zuoChecked = false;
                      }),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text(trUi('التالي')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(zuo['title'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...(zuo['ads'] as List<dynamic>).map((ad) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(child: Text(ad['code'].toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
                        title: GermanText(ad['title'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: GermanText(ad['desc'].toString(), style: const TextStyle(fontSize: 13)),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(ad['desc'].toString())),
                      ),
                    )),
                const Divider(height: 22),
                Text(trUi('اختر لكل شخص الإعلان المناسب:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...(zuo['people'] as List<dynamic>).asMap().entries.map((e) {
                  final i = e.key;
                  final p = e.value as Map<String, dynamic>;
                  final ans = p['ans'].toString();
                  final sel = _zuoAnswers[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GermanText(p['person'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: ['A', 'B', 'C', 'D'].map((code) => ChoiceChip(
                                  label: Text(trUiFmt('إعلان {0}', [code])),
                                  selected: sel == code,
                                  onSelected: _zuoChecked ? null : (_) => setState(() => _zuoAnswers[i] = code),
                                )).toList(),
                          ),
                          if (_zuoChecked)
                            Text(sel == ans ? trUiFmt('✅ صحيح ({0})', [ans]) : trUiFmt('❌ الصحيح هو إعلان {0}', [ans]),
                                style: TextStyle(fontWeight: FontWeight.bold, color: sel == ans ? Colors.green : Colors.red)),
                        ],
                      ),
                    ),
                  );
                }),
                FilledButton(
                  onPressed: _zuoChecked
                      ? null
                      : () {
                          final people = zuo['people'] as List<dynamic>;
                          int score = 0;
                          for (int i = 0; i < people.length; i++) {
                            if (_zuoAnswers[i] == (people[i] as Map<String, dynamic>)['ans'].toString()) {
                              score++;
                            }
                          }
                          setState(() => _zuoChecked = true);
                          if (people.isNotEmpty && score >= (people.length * 0.6).ceil()) {
                            SoundService().playCorrect();
                            widget.appState.addXp(30, addMinutes: 2);
                          } else {
                            SoundService().playWrong();
                          }
                        },
                  child: Text(trUi('تصحيح المطابقة')),
                ),
              ],
            ),

            // 3. SPRECHEN VORTRAG TIMER + GEMEINSAM PLANEN AI
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(trUi('🎤 مؤقّت العرض الشفهي (Sprechen Vortrag)'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 8),
                        Text(
                          '${(_vortragSecs ~/ 60).toString().padLeft(2, '0')}:${(_vortragSecs % 60).toString().padLeft(2, '0')}',
                          style: TextStyle(fontSize: 38, fontWeight: FontWeight.w900, color: Theme.of(context).colorScheme.primary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton(onPressed: () => _startVortragTimer(180), child: Text(trUi('B1 (3 دقائق)'))),
                            FilledButton.tonal(onPressed: () => _startVortragTimer(240), child: Text(trUi('B2 (4 دقائق)'))),
                            if (_vortragRunning) OutlinedButton(onPressed: () { _vortragTimer?.cancel(); setState(() => _vortragRunning = false); }, child: Text(trUi('إيقاف'))),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(trUi('هيكل العرض المثالي: 1. المقدمة (Einleitung) • 2. تجربتك (Eigene Erfahrung) • 3. الوضع في بلدك + المزايا والعيوب • 4. الخاتمة والشكر (Fazit).'),
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(trUi('🤝 محاكي التخطيط المشترك (Gemeinsam etwas planen)'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        const SizedBox(height: 6),
                        Text(trUi('تخيل إننا بنخطط لحفلة وداع زميلنا — اكتب اقتراحك بالألماني والـ AI هيرد عليك كشريكك في اللجنة:'), style: TextStyle(fontSize: 13)),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _planenCtrl,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(hintText: 'Wie wäre es, wenn wir am Samstag...?', border: OutlineInputBorder()),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _planenLoading ? null : _sendPlanenTurn,
                            icon: _planenLoading ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
                            label: Text(trUi('أرسل اقتراحك لشريك الامتحان')),
                          ),
                        ),
                        if (_planenReply != null) ...[
                          const SizedBox(height: 10),
                          SelectableText(_planenReply!, style: const TextStyle(height: 1.5)),
                          AiReportButton(
                            text: _planenReply!,
                            onHide: () => setState(() => _planenReply = null),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // 4. 60% PASSING CALCULATOR + EXAM TRAPS
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                const ExamCalculator(),
                const SizedBox(height: 14),
                Text(trUi('⚠️ أشهر فخاخ ممتحني DeutschMeister'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...traps.map((t) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
                        title: GermanText(t['trap'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(t['whyAr'].toString(), style: const TextStyle(height: 1.45)),
                      ),
                    )),
              ],
            ),
          ],
        )),
        ]),
      ),
    );
  }

}
