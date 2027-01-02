import '../widgets/live_teacher_call_bar.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';
import '../services/curriculum_repository.dart';

class GrammarProStudioScreen extends StatefulWidget {
  final AppState appState;

  const GrammarProStudioScreen({super.key, required this.appState});

  @override
  State<GrammarProStudioScreen> createState() => _GrammarProStudioScreenState();
}

class _GrammarProStudioScreenState extends State<GrammarProStudioScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  Map<String, dynamic>? _data;

  // Tab 1: Compound Word X-Ray
  final TextEditingController _xrayCtrl = TextEditingController();
  bool _xrayLoading = false;
  String? _xrayAiResult;

  // Tab 2: Live Case Transformer
  int _nounIdx = 0;
  int _triggerIdx = 0;
  static const List<Map<String, String>> _nouns = [
    {'nom': 'der freundliche Arzt', 'akk': 'den freundlichen Arzt', 'dat': 'dem freundlichen Arzt', 'gen': 'des freundlichen Arztes', 'ar': 'الطبيب الودود'},
    {'nom': 'die neue Wohnung', 'akk': 'die neue Wohnung', 'dat': 'der neuen Wohnung', 'gen': 'der neuen Wohnung', 'ar': 'الشقة الجديدة'},
    {'nom': 'das schnelle Auto', 'akk': 'das schnelle Auto', 'dat': 'dem schnellen Auto', 'gen': 'des schnellen Autos', 'ar': 'السيارة السريعة'},
    {'nom': 'die netten Kollegen', 'akk': 'die netten Kollegen', 'dat': 'den netten Kollegen', 'gen': 'der netten Kollegen', 'ar': 'الزملاء اللطفاء'},
    {'nom': 'ein guter Freund', 'akk': 'einen guten Freund', 'dat': 'einem guten Freund', 'gen': 'eines guten Freundes', 'ar': 'صديق جيد'},
  ];
  static const List<Map<String, String>> _triggers = [
    {'label': 'فاعل (Nominativ)', 'case': 'nom', 'prefix': 'Hier ist', 'why': 'الفاعل أو بعد sein يأتي دائماً في حالة Nominativ.'},
    {'label': 'sehen / brauchen (Akkusativ)', 'case': 'akk', 'prefix': 'Ich sehe', 'why': 'الفعل sehen يتطلب مفعولاً به مباشراً (Akkusativ) — يتغير المذكر فقط der → den!'},
    {'label': 'für / ohne (Akkusativ)', 'case': 'akk', 'prefix': 'Das Geschenk ist für', 'why': 'حروف الجر für / ohne / durch / gegen / um تأتي دائماً مع Akkusativ.'},
    {'label': 'helfen / danken (Dativ)', 'case': 'dat', 'prefix': 'Ich helfe', 'why': 'الفعل helfen من أفعال الـ Dativ الثابتة: der/das → dem، die → der، الجمع → den + n.'},
    {'label': 'mit / bei / von (Dativ)', 'case': 'dat', 'prefix': 'Ich spreche mit', 'why': 'حروف الجر mit / bei / nach / seit / von / zu تأتي دائماً مع Dativ.'},
    {'label': 'wegen / trotz (Genitiv)', 'case': 'gen', 'prefix': 'Wegen', 'why': 'حروف الجر wegen / trotz / während تأتي مع Genitiv: der/das → des (+s/es)، die → der.'},
  ];

  // Tab 3: Satzbau Builder
  int _sbIdx = 0;
  List<String> _sbShuffled = [];
  List<String> _sbChosen = [];
  bool? _sbResult;

  // Tab 4: Confusable Pairs
  final Map<int, String> _confAnswers = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _callCtrl.dispose();
    _xrayCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch3_v53.json', lang: AppStrings.currentLang);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (!mounted) return;
    setState(() {
      _data = decoded;
      _initSatzbau(0);
    });
  }

  void _initSatzbau(int idx) {
    final list = _data!['satzbau'] as List<dynamic>;
    final item = list[idx % list.length] as Map<String, dynamic>;
    final tokens = (item['tokens'] as List<dynamic>).map((e) => e.toString()).toList();
    final shuf = List<String>.from(tokens)..shuffle(Random());
    _sbIdx = idx % list.length;
    _sbShuffled = shuf;
    _sbChosen = [];
    _sbResult = null;
  }

  Future<void> _dissectWithAi() async {
    final w = _xrayCtrl.text.trim();
    if (w.isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات.'))));
      return;
    }
    setState(() { _xrayLoading = true; _xrayAiResult = null; });
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.explain,
        userText: trUiFmt('فكّك الكلمة الألمانية المركبة التالية "{0}" إلى أجزائها الأساسية مع ترجمة كل جزء بالعربية، واذكر أداة الكلمة الأخيرة (der/die/das) ومعنى الكلمة الكاملة ومثال قصير.', [w]),
      );
      if (mounted) setState(() => _xrayAiResult = res);
    } catch (e) {
      if (mounted) setState(() => _xrayAiResult = '⚠️ $e');
    } finally {
      if (mounted) setState(() => _xrayLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return Scaffold(appBar: AppBar(title: Text(trUi('مختبر القواعد الفائق'))), body: Center(child: CircularProgressIndicator()));
    }
    final compounds = _data!['compoundWords'] as List<dynamic>;
    final satzbauList = _data!['satzbau'] as List<dynamic>;
    final curSb = satzbauList[_sbIdx % satzbauList.length] as Map<String, dynamic>;
    final confList = _data!['confusablePairs'] as List<dynamic>;

    final noun = _nouns[_nounIdx];
    final trig = _triggers[_triggerIdx];
    final transformed = '${trig['prefix']} ${noun[trig['case']!]}';

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('مختبر القواعد الفائق (Pro)')),
          actions: [LiveTeacherCallAction(controller: _callCtrl)],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('أشعة X للكلمات')),
              Tab(text: trUi('محوّل الحالات الـ 4')),
              Tab(text: trUi('لعبة ترتيب الجملة')),
              Tab(text: trUi('الكلمات الخادعة')),
            ],
          ),
        ),
        body: LiveTeacherCallHost(
          appState: widget.appState,
          controller: _callCtrl,
          contextProvider: () => trUi('مختبر القواعد الفائق (Pro): تحليل الكلمات المركبة، محوّل الحالات الإعرابية الأربع (Nominativ/Akkusativ/Dativ/Genitiv)، ترتيب الجملة TeKaMoLo، والكلمات الخادعة.'),
          child: TabBarView(
          children: [
            // TAB 1: Compound Word X-Ray (#6)
            ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _xrayCtrl,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: trUi('اكتب أي كلمة ألمانية طويلة لتفكيكها بالـ AI...'),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _xrayLoading ? null : _dissectWithAi,
                      child: _xrayLoading ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(trUi('فكّك')),
                    ),
                  ],
                ),
                if (_xrayAiResult != null) ...[
                  const SizedBox(height: 10),
                  Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(_xrayAiResult!, style: const TextStyle(height: 1.5)), AiReportButton(text: _xrayAiResult!)]))),
                ],
                const SizedBox(height: 12),
                ...compounds.map((c) {
                  final map = c as Map<String, dynamic>;
                  final parts = map['parts'] as List<dynamic>;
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
                              ArticleBadge(article: map['art'].toString()),
                              const SizedBox(width: 8),
                              Expanded(child: GermanText(map['word'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                              IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak('${map['art']} ${map['word']}', slow: true)),
                            ],
                          ),
                          Text(map['ar'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: parts.asMap().entries.map((pe) {
                              final pair = pe.value as List<dynamic>;
                              final cols = [Colors.indigo, Colors.teal, Colors.deepOrange, Colors.purple];
                              final col = cols[pe.key % cols.length];
                              return Chip(
                                backgroundColor: col.withOpacity(0.14),
                                label: Text('${pair[0]} (${pair[1]})', style: TextStyle(fontSize: 12, color: col, fontWeight: FontWeight.w600)),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),

            // TAB 2: Live 4-Case Transformer (#7)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('1) اختر الاسم الألماني:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _nouns.asMap().entries.map((e) => ChoiceChip(
                        label: Text(e.value['nom']!),
                        selected: _nounIdx == e.key,
                        onSelected: (_) => setState(() => _nounIdx = e.key),
                      )).toList(),
                ),
                const SizedBox(height: 14),
                Text(trUi('2) اختر الفعل أو حرف الجر:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _triggers.asMap().entries.map((e) => ChoiceChip(
                        label: Text(trUi(e.value['label']!)),
                        selected: _triggerIdx == e.key,
                        onSelected: (_) => setState(() => _triggerIdx = e.key),
                      )).toList(),
                ),
                const SizedBox(height: 18),
                Card(
                  elevation: 3,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Chip(label: Text(trig['case']!.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold))),
                            const Spacer(),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(transformed)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(transformed, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: Colors.indigo)),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: Colors.amber.withOpacity(0.14), borderRadius: BorderRadius.circular(12)),
                          child: Text('💡 ${trUi(trig['why'] ?? '')}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
                        ),
                        const Divider(height: 22),
                        Text(trUiFmt('مقارنة سريعة للـ 4 حالات ({0}):', [trUi(noun['ar'] ?? '')]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 6),
                        Text('• Nominativ: ${noun['nom']}', textDirection: TextDirection.ltr),
                        Text('• Akkusativ: ${noun['akk']}', textDirection: TextDirection.ltr),
                        Text('• Dativ: ${noun['dat']}', textDirection: TextDirection.ltr),
                        Text('• Genitiv: ${noun['gen']}', textDirection: TextDirection.ltr),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // TAB 3: Satzbau & TeKaMoLo Builder (#8)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Chip(label: Text('${curSb['level']} • ${_sbIdx + 1}/${satzbauList.length}')),
                    const SizedBox(width: 8),
                    Expanded(child: Text(curSb['rule'].toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                  ],
                ),
                const SizedBox(height: 10),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(trUiFmt('رتّب الجملة: «{0}»', [curSb['ar']]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 14),
                        Container(
                          constraints: const BoxConstraints(minHeight: 68),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _sbResult == null ? Colors.grey.shade400 : (_sbResult! ? Colors.green : Colors.red),
                              width: 1.5,
                            ),
                          ),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: _sbChosen.asMap().entries.map((e) => ActionChip(
                                    label: Text(e.value, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    onPressed: () => setState(() {
                                      _sbShuffled.add(e.value);
                                      _sbChosen.removeAt(e.key);
                                      _sbResult = null;
                                    }),
                                  )).toList(),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _sbShuffled.asMap().entries.map((e) => FilledButton.tonal(
                                  onPressed: () => setState(() {
                                    _sbChosen.add(e.value);
                                    _sbShuffled.removeAt(e.key);
                                    _sbResult = null;
                                  }),
                                  child: Text(e.value),
                                )).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: _sbShuffled.isNotEmpty || _sbResult == true
                                    ? null
                                    : () {
                                        final expected = (curSb['tokens'] as List<dynamic>).join(' ');
                                        final actual = _sbChosen.join(' ');
                                        final ok = expected == actual;
                                        setState(() => _sbResult = ok);
                                        if (ok) {
                                          SoundService().playCorrect();
                                          widget.appState.addXp(20, addMinutes: 1);
                                          TtsService().speak(expected);
                                        } else {
                                          SoundService().playWrong();
                                        }
                                      },
                                child: Text(trUi('تحقق من الترتيب')),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => setState(() => _initSatzbau(_sbIdx + 1)),
                              child: Text(trUi('التالي')),
                            ),
                          ],
                        ),
                        if (_sbResult != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _sbResult! ? trUi('✅ ترتيب ممتاز وصحيح 100%!') : trUiFmt('❌ الترتيب الصحيح: {0}', [(curSb['tokens'] as List<dynamic>).join(' ')]),
                            style: TextStyle(fontWeight: FontWeight.bold, color: _sbResult! ? Colors.green : Colors.red),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // TAB 4: Confusable Pairs Lab (#10)
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: confList.length,
              itemBuilder: (_, i) {
                final it = confList[i] as Map<String, dynamic>;
                final ans = it['ans'].toString();
                final sel = _confAnswers[i];
                final opts = (it['opts'] as List<dynamic>).map((e) => e.toString()).toList();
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
                            Expanded(child: Text(it['pair'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.indigo))),
                            IconButton(icon: const Icon(Icons.volume_up_rounded, size: 20), onPressed: () => TtsService().speak(it['q'].toString().replaceFirst('___', ans))),
                          ],
                        ),
                        Text('💡 ${it['ruleAr']}', style: const TextStyle(fontSize: 13, height: 1.4)),
                        const SizedBox(height: 8),
                        GermanText(it['q'].toString(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: opts.map((o) {
                            Color? bg;
                            if (sel != null) {
                              if (o == ans) bg = Colors.green.withOpacity(0.25);
                              else if (o == sel) bg = Colors.red.withOpacity(0.25);
                            }
                            return ChoiceChip(
                              label: Text(o),
                              selected: sel == o,
                              selectedColor: bg,
                              onSelected: sel != null
                                  ? null
                                  : (_) {
                                      setState(() => _confAnswers[i] = o);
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
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        ),
      ),
    );
  }
}
