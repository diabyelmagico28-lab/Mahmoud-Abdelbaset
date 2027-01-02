import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/curriculum_models.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class MemoryStudioScreen extends StatefulWidget {
  final AppState appState;

  const MemoryStudioScreen({super.key, required this.appState});

  @override
  State<MemoryStudioScreen> createState() => _MemoryStudioScreenState();
}

class _MemoryStudioScreenState extends State<MemoryStudioScreen> {
  final Random _rng = Random();
  List<VocabItem> _deck = [];
  int _idx = 0;
  bool _showHint = false;
  bool _revealed = false;

  // Reverse production state
  final TextEditingController _revCtrl = TextEditingController();
  bool _revChecked = false;
  bool _revOk = false;

  // Personal Word form
  String _newArticle = 'der';
  final TextEditingController _newWordCtrl = TextEditingController();
  final TextEditingController _newArCtrl = TextEditingController();
  final TextEditingController _newExCtrl = TextEditingController();

  // Night Wind-Down
  bool _nightPlaying = false;
  int _runToken = 0;

  @override
  void initState() {
    super.initState();
    final lvl = widget.appState.allVocab.where((v) => v.level == widget.appState.activeLevel).toList();
    _deck = List<VocabItem>.from(lvl.isNotEmpty ? lvl : widget.appState.allVocab)..shuffle(_rng);
  }

  @override
  void dispose() {
    _runToken++;
    _nightPlaying = false;
    _revCtrl.dispose();
    _newWordCtrl.dispose();
    _newArCtrl.dispose();
    _newExCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  String _makeCloze(VocabItem v) {
    final re = RegExp(RegExp.escape(v.word), caseSensitive: false);
    if (re.hasMatch(v.exampleDe)) {
      return v.exampleDe.replaceAll(re, '______');
    }
    return '${v.exampleDe}  (______)';
  }

  String _firstLetterHint(VocabItem v) {
    final w = v.word.trim();
    final prefix = w.length >= 2 ? w.substring(0, 2) : w;
    return '${v.article.isNotEmpty ? '${v.article} ' : ''}$prefix...';
  }

  Future<void> _startNightMode() async {
    final token = ++_runToken;
    setState(() => _nightPlaying = true);
    final items = _deck.take(8).toList();
    for (int i = 0; i < items.length; i++) {
      if (!_nightPlaying || token != _runToken || !mounted) break;
      setState(() => _idx = i);
      await TtsService().speak('${items[i].fullGerman}. ${items[i].exampleDe}', slow: true);
      if (!_nightPlaying || token != _runToken || !mounted) break;
      await Future.delayed(const Duration(seconds: 3));
    }
    if (mounted && token == _runToken) setState(() => _nightPlaying = false);
  }

  @override
  Widget build(BuildContext context) {
    final cur = _deck.isNotEmpty ? _deck[_idx % _deck.length] : null;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('استوديو الذاكرة العميقة')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('بطاقات الفجوة (Cloze)')),
              Tab(text: trUi('عربي ← ألماني')),
              Tab(text: trUi('دفتر كلماتي')),
              Tab(text: trUi('مراجعة قبل النوم 🌙')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            // 1. CLOZE DELETION + FIRST-LETTER HINT + UNDO
            if (cur == null)
              Center(child: Text(trUi('لا توجد بطاقات.')))
            else
              ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Text(trUiFmt('بطاقة {0} / {1}', [(_idx % _deck.length) + 1, _deck.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _idx > 0 ? () => setState(() { _idx--; _showHint = false; _revealed = false; }) : null,
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: Text(trUi('تراجع')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Text(trUiFmt('أكمل الكلمة الناقصة في السياق ({0}):', [cur.arabic]), style: TextStyle(color: DmTheme.mutedText(context))),
                          const SizedBox(height: 12),
                          GermanText(_revealed ? cur.exampleDe : _makeCloze(cur),
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, height: 1.5)),
                          if (_showHint && !_revealed) ...[
                            const SizedBox(height: 10),
                            Chip(label: GermanText(trUiFmt('تلميح: {0}', [_firstLetterHint(cur)]))),
                          ],
                          if (_revealed) ...[
                            const Divider(height: 22),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (cur.article.isNotEmpty) ...[ArticleBadge(article: cur.article), const SizedBox(width: 8)],
                                GermanText(cur.word, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                                IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(cur.exampleDe)),
                              ],
                            ),
                            Text(cur.exampleAr, textAlign: TextAlign.center),
                          ],
                          const SizedBox(height: 16),
                          if (!_revealed)
                            Row(
                              children: [
                                Expanded(child: OutlinedButton(onPressed: () => setState(() => _showHint = true), child: Text(trUi('تلميح أول حرف')))),
                                const SizedBox(width: 8),
                                Expanded(child: FilledButton(onPressed: () { setState(() => _revealed = true); TtsService().speak(cur.exampleDe); }, child: Text(trUi('اكشف الإجابة')))),
                              ],
                            )
                          else
                            FilledButton.icon(
                              onPressed: () {
                                widget.appState.addXp(10);
                                setState(() { _idx++; _showHint = false; _revealed = false; });
                              },
                              icon: const Icon(Icons.arrow_forward_rounded),
                              label: Text(trUi('البطاقة التالية (+10 XP)')),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

            // 2. REVERSE PRODUCTION (Arabic -> German with Article)
            if (cur == null)
              Center(child: Text(trUi('لا توجد بطاقات.')))
            else
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Text(trUi('اكتب الكلمة الألمانية بأداتها (إن وجدت):')),
                          const SizedBox(height: 12),
                          Text(cur.arabic, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text(cur.exampleAr, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600)),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _revCtrl,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.center,
                            decoration: InputDecoration(hintText: trUi('مثال: der Tisch'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                          ),
                          const SizedBox(height: 12),
                          if (!_revChecked)
                            FilledButton(
                              onPressed: () {
                                final got = _revCtrl.text.trim().toLowerCase();
                                final ok = got == cur.fullGerman.toLowerCase() || got == cur.word.toLowerCase();
                                setState(() { _revChecked = true; _revOk = ok; });
                                if (ok) { SoundService().playCorrect(); widget.appState.addXp(20); } else { SoundService().playWrong(); }
                              },
                              child: Text(trUi('تحقق')),
                            )
                          else ...[
                            Text(_revOk ? trUiFmt('✅ رائع! {0}', [cur.fullGerman]) : trUiFmt('❌ الصحيح: {0}', [cur.fullGerman]),
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _revOk ? Colors.green : Colors.red)),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: () => setState(() { _idx++; _revCtrl.clear(); _revChecked = false; }),
                              child: Text(trUi('التالي')),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),

            // 3. PERSONAL WORDS NOTEBOOK (Synced directly into SRS!)
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(trUi('➕ أضف كلمة جديدة من حياتك اليومية (تدخل تلقائياً في SRS)'), style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          children: ['der', 'die', 'das', ''].map((a) => ChoiceChip(
                                label: Text(a.isEmpty ? trUi('بدون أداة') : a),
                                selected: _newArticle == a,
                                onSelected: (_) => setState(() => _newArticle = a),
                              )).toList(),
                        ),
                        const SizedBox(height: 8),
                        TextField(controller: _newWordCtrl, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: trUi('الكلمة بالألماني'), border: OutlineInputBorder(), isDense: true)),
                        const SizedBox(height: 8),
                        TextField(controller: _newArCtrl, decoration: InputDecoration(labelText: trUi('المعنى بالعربي'), border: OutlineInputBorder(), isDense: true)),
                        const SizedBox(height: 8),
                        TextField(controller: _newExCtrl, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: trUi('مثال اختياري بالألماني'), border: OutlineInputBorder(), isDense: true)),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () async {
                              if (_newWordCtrl.text.trim().isEmpty || _newArCtrl.text.trim().isEmpty) return;
                              await widget.appState.addPersonalWord(
                                article: _newArticle,
                                word: _newWordCtrl.text,
                                arabic: _newArCtrl.text,
                                exampleDe: _newExCtrl.text,
                              );
                              _newWordCtrl.clear();
                              _newArCtrl.clear();
                              _newExCtrl.clear();
                              if (mounted) {
                                setState(() {});
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('✅ تمت إضافة الكلمة لدفترك وللمراجعة الذكية SRS!'))));
                              }
                            },
                            icon: const Icon(Icons.save_rounded),
                            label: Text(trUi('حفظ في دفتري + SRS')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(trUiFmt('كلماتي المحفوظة ({0})', [widget.appState.customSrsVocab.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ...widget.appState.customSrsVocab.map((v) => Card(
                      child: ListTile(
                        leading: v.article.isNotEmpty ? ArticleBadge(article: v.article) : null,
                        title: GermanText(v.word, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(v.arabic),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(v.fullGerman)),
                      ),
                    )),
              ],
            ),

            // 4. NIGHT WIND-DOWN (Calm 3-Min Audio Review before sleep)
            Container(
              color: const Color(0xFF0A0F1C),
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.bedtime_rounded, size: 64, color: Color(0xFF94A3B8)),
                  const SizedBox(height: 12),
                  Text(trUi('مراجعة هادئة قبل النوم 🌙'), style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text(trUi('استمع بهدوء وبطء لـ 8 كلمات من مستواك لتثبيتها في الذاكرة طويلة المدى أثناء النوم.'),
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, height: 1.5)),
                  const SizedBox(height: 24),
                  if (cur != null) ...[
                    GermanText(cur.fullGerman, style: const TextStyle(color: Color(0xFF2DD4BF), fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(cur.arabic, style: const TextStyle(color: Colors.white70, fontSize: 17)),
                    const SizedBox(height: 8),
                    GermanText(cur.exampleDe, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 14)),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _nightPlaying
                        ? () {
                            _runToken++;
                            setState(() => _nightPlaying = false);
                            TtsService().stop();
                          }
                        : _startNightMode,
                    icon: Icon(_nightPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded),
                    label: Text(_nightPlaying ? trUi('إيقاف') : trUi('ابدأ الجلسة الهادئة')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
