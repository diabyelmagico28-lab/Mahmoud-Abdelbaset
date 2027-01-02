import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import 'package:flutter/services.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class GrammarLabsScreen extends StatefulWidget {
  final AppState appState;

  const GrammarLabsScreen({super.key, required this.appState});

  @override
  State<GrammarLabsScreen> createState() => _GrammarLabsScreenState();
}

class _GrammarLabsScreenState extends State<GrammarLabsScreen> {
  Map<String, dynamic>? _data;
  final Random _rng = Random();

  // TeKaMoLo interactive state
  int _tekaIdx = 0;
  List<String> _tekaPool = [];
  List<String> _tekaChosen = [];
  bool _tekaChecked = false;
  bool _tekaCorrect = false;

  // Adjektivdeklination 3-step decision tree state
  String _adjArticle = 'der'; // der | ein | zero
  String _adjGender = 'm'; // m | f | n | pl
  String _adjCase = 'Nom'; // Nom | Akk | Dat | Gen

  // Relativsaetze drill state
  int _relIdx = 0;
  String? _relSel;
  bool _relAns = false;

  // Passiv reveal set
  final Set<int> _revealedPassiv = {};
  final Set<int> _revealedKonj = {};
  String _nvSearch = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_labs.json', lang: AppStrings.currentLang);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (!mounted) return;
    setState(() {
      _data = decoded;
    });
    _setupTekamolo(0);
  }

  void _setupTekamolo(int idx) {
    final list = (_data?['tekamolo'] as List<dynamic>?) ?? [];
    if (list.isEmpty) return;
    final item = list[idx % list.length] as Map<String, dynamic>;
    final chunks = [
      item['t'].toString(),
      item['k'].toString(),
      item['m'].toString(),
      item['l'].toString(),
    ]..shuffle(_rng);
    setState(() {
      _tekaIdx = idx % list.length;
      _tekaPool = chunks;
      _tekaChosen = [];
      _tekaChecked = false;
      _tekaCorrect = false;
    });
  }

  Map<String, String> _computeAdjEnding() {
    // Authentic German Adjective Declension Matrix
    const Map<String, Map<String, Map<String, List<String>>>> table = {
      'der': {
        'Nom': {'m': ['-e', 'der gute Mann'], 'f': ['-e', 'die gute Frau'], 'n': ['-e', 'das gute Kind'], 'pl': ['-en', 'die guten Leute']},
        'Akk': {'m': ['-en', 'den guten Mann'], 'f': ['-e', 'die gute Frau'], 'n': ['-e', 'das gute Kind'], 'pl': ['-en', 'die guten Leute']},
        'Dat': {'m': ['-en', 'dem guten Mann'], 'f': ['-en', 'der guten Frau'], 'n': ['-en', 'dem guten Kind'], 'pl': ['-en', 'den guten Leuten']},
        'Gen': {'m': ['-en', 'des guten Mannes'], 'f': ['-en', 'der guten Frau'], 'n': ['-en', 'des guten Kindes'], 'pl': ['-en', 'der guten Leute']},
      },
      'ein': {
        'Nom': {'m': ['-er', 'ein guter Mann'], 'f': ['-e', 'eine gute Frau'], 'n': ['-es', 'ein gutes Kind'], 'pl': ['-en', 'meine guten Leute']},
        'Akk': {'m': ['-en', 'einen guten Mann'], 'f': ['-e', 'eine gute Frau'], 'n': ['-es', 'ein gutes Kind'], 'pl': ['-en', 'meine guten Leute']},
        'Dat': {'m': ['-en', 'einem guten Mann'], 'f': ['-en', 'einer guten Frau'], 'n': ['-en', 'einem guten Kind'], 'pl': ['-en', 'meinen guten Leuten']},
        'Gen': {'m': ['-en', 'eines guten Mannes'], 'f': ['-en', 'einer guten Frau'], 'n': ['-en', 'eines guten Kindes'], 'pl': ['-en', 'meiner guten Leute']},
      },
      'zero': {
        'Nom': {'m': ['-er', 'guter Kaffee'], 'f': ['-e', 'gute Milch'], 'n': ['-es', 'gutes Brot'], 'pl': ['-e', 'gute Freunde']},
        'Akk': {'m': ['-en', 'guten Kaffee'], 'f': ['-e', 'gute Milch'], 'n': ['-es', 'gutes Brot'], 'pl': ['-e', 'gute Freunde']},
        'Dat': {'m': ['-em', 'gutem Kaffee'], 'f': ['-er', 'guter Milch'], 'n': ['-em', 'gutem Brot'], 'pl': ['-en', 'guten Freunden']},
        'Gen': {'m': ['-en', 'guten Kaffees'], 'f': ['-er', 'guter Milch'], 'n': ['-en', 'guten Brotes'], 'pl': ['-er', 'guter Freunde']},
      },
    };
    final pair = table[_adjArticle]![_adjCase]![_adjGender]!;
    return {'end': pair[0], 'ex': pair[1]};
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return Scaffold(appBar: AppBar(title: Text(trUi('مختبر القواعد البصرية'))), body: Center(child: CircularProgressIndicator()));
    }
    final satzList = _data!['satzklammer'] as List<dynamic>;
    final tekaList = _data!['tekamolo'] as List<dynamic>;
    final wechselList = _data!['wechselpraepositionen'] as List<dynamic>;
    final nebenList = _data!['nebensaetze'] as List<dynamic>;
    final passivList = _data!['passivDrills'] as List<dynamic>;
    final konjList = _data!['konjunktivPolite'] as List<dynamic>;
    final relList = _data!['relativsaetze'] as List<dynamic>;
    final nvList = (_data!['nomenVerb'] as List<dynamic>).where((e) {
      if (_nvSearch.trim().isEmpty) return true;
      final q = _nvSearch.trim().toLowerCase();
      return e['de'].toString().toLowerCase().contains(q) || e['ar'].toString().toLowerCase().contains(q);
    }).toList();

    final adjRes = _computeAdjEnding();

    return DefaultTabController(
      length: 9,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('مختبر القواعد البصرية (9 مختبرات)')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('قوس الجملة')),
              Tab(text: 'TeKaMoLo'),
              Tab(text: trUi('تصريف الصفات')),
              Tab(text: 'Wo / Wohin'),
              Tab(text: trUi('الروابط')),
              Tab(text: 'Passiv'),
              Tab(text: 'Konjunktiv II'),
              Tab(text: 'Relativsätze'),
              Tab(text: 'Nomen-Verb (40)'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // 1. SATZKLAMMER VISUALIZER
            ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(14),
              itemCount: satzList.length,
              itemBuilder: (_, i) {
                final s = satzList[i] as Map<String, dynamic>;
                final fullDe = '${s['p1']} ${s['v2']} ${s['mid']} ${s['vend']}';
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Wrap(
                                  spacing: 5,
                                  runSpacing: 5,
                                  children: [
                                    Text(s['p1'].toString(), style: const TextStyle(fontSize: 16)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(color: Colors.indigo.withOpacity(0.18), borderRadius: BorderRadius.circular(8)),
                                      child: Text(s['v2'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.indigo)),
                                    ),
                                    Text(s['mid'].toString(), style: const TextStyle(fontSize: 16)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(color: Colors.teal.withOpacity(0.18), borderRadius: BorderRadius.circular(8)),
                                      child: Text(s['vend'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.teal)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(fullDe)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(s['ar'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text('💡 ${s['rule']}', style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context))),
                      ],
                    ),
                  ),
                );
              },
            ),

            // 2. TEKAMOLO ORDERING GAME
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(trUi('رتّب الجملة بقاعدة Te-Ka-Mo-Lo: الزمان (T) ← السبب (K) ← الطريقة (M) ← المكان (L)'),
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 12),
                if (tekaList.isNotEmpty) ...[
                  Builder(builder: (_) {
                    final item = tekaList[_tekaIdx] as Map<String, dynamic>;
                    final expected = [item['t'].toString(), item['k'].toString(), item['m'].toString(), item['l'].toString()];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(trUiFmt('المعنى: {0}', [item['ar']]), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(14),
                          constraints: const BoxConstraints(minHeight: 75),
                          decoration: BoxDecoration(
                            color: Colors.indigo.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.indigo.withOpacity(0.35)),
                          ),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                Chip(label: Text(item['subjectVerb'].toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
                                ..._tekaChosen.map((c) => InputChip(
                                      label: Text(c),
                                      onDeleted: _tekaChecked ? null : () => setState(() {
                                        _tekaChosen.remove(c);
                                        _tekaPool.add(c);
                                      }),
                                    )),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _tekaPool.map((c) => ActionChip(
                                  label: Text(c),
                                  onPressed: _tekaChecked ? null : () => setState(() {
                                    _tekaPool.remove(c);
                                    _tekaChosen.add(c);
                                  }),
                                )).toList(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (!_tekaChecked)
                          FilledButton(
                            onPressed: _tekaChosen.length == 4
                                ? () {
                                    final ok = _tekaChosen.join(' ') == expected.join(' ');
                                    setState(() {
                                      _tekaChecked = true;
                                      _tekaCorrect = ok;
                                    });
                                    if (ok) {
                                      SoundService().playCorrect();
                                      widget.appState.addXp(25);
                                    } else {
                                      SoundService().playWrong();
                                    }
                                  }
                                : null,
                            child: Text(trUi('تحقق من الترتيب')),
                          )
                        else ...[
                          Card(
                            color: (_tekaCorrect ? Colors.green : Colors.red).withOpacity(0.14),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_tekaCorrect ? trUi('✅ ترتيب TeKaMoLo مثالي! (+25 XP)') : trUi('❌ الترتيب الصحيح هو:')),
                                  const SizedBox(height: 4),
                                  GermanText('${item['subjectVerb']} ${expected.join(' ')}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () => _setupTekamolo(_tekaIdx + 1),
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: Text(trUi('الجملة التالية')),
                          ),
                        ],
                      ],
                    );
                  }),
                ],
              ],
            ),

            // 3. ADJEKTIVDEKLINATION 3-STEP DECISION TREE
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('1. اختر نوع الأداة قبل الصفة:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(label: Text(trUi('أداة معرفة (der/die/das)')), selected: _adjArticle == 'der', onSelected: (_) => setState(() => _adjArticle = 'der')),
                    ChoiceChip(label: Text(trUi('أداة نكرة (ein/mein/kein)')), selected: _adjArticle == 'ein', onSelected: (_) => setState(() => _adjArticle = 'ein')),
                    ChoiceChip(label: Text(trUi('بدون أداة (Ø)')), selected: _adjArticle == 'zero', onSelected: (_) => setState(() => _adjArticle = 'zero')),
                  ],
                ),
                const SizedBox(height: 14),
                Text(trUi('2. اختر جنس الاسم:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(label: Text(trUi('مذكر (der)')), selected: _adjGender == 'm', onSelected: (_) => setState(() => _adjGender = 'm')),
                    ChoiceChip(label: Text(trUi('مؤنث (die)')), selected: _adjGender == 'f', onSelected: (_) => setState(() => _adjGender = 'f')),
                    ChoiceChip(label: Text(trUi('محايد (das)')), selected: _adjGender == 'n', onSelected: (_) => setState(() => _adjGender = 'n')),
                    ChoiceChip(label: Text(trUi('جمع (Plural)')), selected: _adjGender == 'pl', onSelected: (_) => setState(() => _adjGender = 'pl')),
                  ],
                ),
                const SizedBox(height: 14),
                Text(trUi('3. اختر الحالة الإعرابية:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: ['Nom', 'Akk', 'Dat', 'Gen'].map((c) => ChoiceChip(
                        label: Text(c),
                        selected: _adjCase == c,
                        onSelected: (_) => setState(() => _adjCase = c),
                      )).toList(),
                ),
                const SizedBox(height: 18),
                Card(
                  color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.45),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(trUi('النهاية الصحيحة للصفة:'), style: TextStyle(fontSize: 14)),
                        const SizedBox(height: 6),
                        Text(adjRes['end']!, style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: Theme.of(context).colorScheme.primary)),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            GermanText(adjRes['ex']!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(adjRes['ex']!)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // 4. WECHSELPRAEPOSITIONEN (Wo? Dativ vs Wohin? Akkusativ)
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: wechselList.length,
              itemBuilder: (_, i) {
                final w = wechselList[i] as Map<String, dynamic>;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Chip(label: Text(trUiFmt('حرف الجر: {0}', [w['prep']]), style: const TextStyle(fontWeight: FontWeight.bold))),
                        const SizedBox(height: 6),
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.location_on_rounded, color: Colors.orange),
                          title: GermanText(w['woDe'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(trUi('Wo? (سكون = Dativ)')),
                          trailing: IconButton(icon: const Icon(Icons.volume_up_rounded, size: 19), onPressed: () => TtsService().speak(w['woDe'].toString().split('(').first)),
                        ),
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.directions_run_rounded, color: Colors.blue),
                          title: GermanText(w['wohinDe'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(trUi('Wohin? (حركة = Akkusativ)')),
                          trailing: IconButton(icon: const Icon(Icons.volume_up_rounded, size: 19), onPressed: () => TtsService().speak(w['wohinDe'].toString().split('(').first)),
                        ),
                        Text(w['ar'].toString(), style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                      ],
                    ),
                  ),
                );
              },
            ),

            // 5. NEBENSAETZE LAB
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: nebenList.length,
              itemBuilder: (_, i) {
                final n = nebenList[i] as Map<String, dynamic>;
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n['pair'].toString(), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: Colors.indigo)),
                        const SizedBox(height: 6),
                        Text(n['ar'].toString(), style: const TextStyle(fontSize: 13.5)),
                        const Divider(height: 16),
                        ...[n['ex1'], n['ex2'], n['ex3']].map((ex) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(child: GermanText(ex.toString(), style: const TextStyle(fontSize: 14))),
                                  IconButton(icon: const Icon(Icons.volume_up_rounded, size: 19), onPressed: () => TtsService().speak(ex.toString().split('(').first)),
                                ],
                              ),
                            )),
                      ],
                    ),
                  ),
                );
              },
            ),

            // 6. AKTIV <-> PASSIV
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: passivList.length,
              itemBuilder: (_, i) {
                final p = passivList[i] as Map<String, dynamic>;
                final open = _revealedPassiv.contains(i);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Chip(label: Text(p['tense'].toString())),
                        GermanText('Aktiv: ${p['aktiv']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (!open)
                          OutlinedButton.icon(
                            onPressed: () => setState(() => _revealedPassiv.add(i)),
                            icon: const Icon(Icons.visibility_rounded, size: 17),
                            label: Text(trUi('اكشف صيغة الـ Passiv')),
                          )
                        else ...[
                          Row(
                            children: [
                              Expanded(child: GermanText('Passiv: ${p['passiv']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.teal))),
                              IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(p['passiv'].toString())),
                            ],
                          ),
                          Text(p['ar'].toString(), style: TextStyle(color: DmTheme.mutedText(context))),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),

            // 7. KONJUNKTIV II POLITE BUILDER
            ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: konjList.length,
              itemBuilder: (_, i) {
                final k = konjList[i] as Map<String, dynamic>;
                final open = _revealedKonj.contains(i);
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GermanText(trUiFmt('مباشر: {0}', [k['direct']]), style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        if (!open)
                          OutlinedButton(onPressed: () => setState(() => _revealedKonj.add(i)), child: Text(trUi('حوّل لصيغة مهذبة (Konjunktiv II)')))
                        else ...[
                          Row(
                            children: [
                              Expanded(child: GermanText(k['polite'].toString(), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Colors.green))),
                              IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(k['polite'].toString())),
                            ],
                          ),
                          Text(k['ar'].toString(), style: TextStyle(color: DmTheme.mutedText(context))),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),

            // 8. RELATIVSAETZE DRILL
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (relList.isNotEmpty) ...[
                  Builder(builder: (_) {
                    final r = relList[_relIdx % relList.length] as Map<String, dynamic>;
                    final opts = (r['opts'] as List<dynamic>).map((e) => e.toString()).toList();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(trUiFmt('السؤال {0} / {1}', [(_relIdx % relList.length) + 1, relList.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 10),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: GermanText(r['q'].toString(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...opts.map((o) {
                          final isRight = o == r['ans'];
                          final isSel = _relSel == o;
                          Color? bg;
                          if (_relAns) {
                            if (isRight) bg = Colors.green.withOpacity(0.18);
                            if (isSel && !isRight) bg = Colors.red.withOpacity(0.18);
                          }
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              onTap: _relAns
                                  ? null
                                  : () {
                                      setState(() {
                                        _relSel = o;
                                        _relAns = true;
                                      });
                                      if (isRight) {
                                        SoundService().playCorrect();
                                        widget.appState.addXp(15);
                                      } else {
                                        SoundService().playWrong();
                                      }
                                    },
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade400)),
                                child: GermanText(o, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              ),
                            ),
                          );
                        }),
                        if (_relAns) ...[
                          Card(
                            color: Colors.indigo.withOpacity(0.08),
                            child: Padding(padding: const EdgeInsets.all(12), child: Text('💡 ${r['exp']}')),
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: () => setState(() {
                              _relIdx++;
                              _relSel = null;
                              _relAns = false;
                            }),
                            child: Text(trUi('السؤال التالي')),
                          ),
                        ],
                      ],
                    );
                  }),
                ],
              ],
            ),

            // 9. 40 NOMEN-VERB-VERBINDUNGEN (B2) + PREFIXES
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: trUi('ابحث في 40 تعبير Nomen-Verb لـ B2...'),
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onChanged: (v) => setState(() => _nvSearch = v),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.orange.withOpacity(0.1), borderRadius: BorderRadius.circular(10)),
                  child: Text(trUi('📌 بادئات لا تنفصل أبداً: be-, ge-, er-, ver-, zer-, emp-, ent-, miss- (ولا تأخذ ge- في الماضي!)'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: nvList.length,
                    itemBuilder: (_, i) {
                      final nv = nvList[i] as Map<String, dynamic>;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: GermanText(nv['de'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(nv['ar'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                              GermanText(nv['ex'].toString(), style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context))),
                            ],
                          ),
                          trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(nv['ex'].toString())),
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
    );
  }
}
