import 'dart:convert';
import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import 'package:flutter/services.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';
import '../services/curriculum_repository.dart';

class GermanyLifeScreen extends StatefulWidget {
  final AppState appState;

  const GermanyLifeScreen({super.key, required this.appState});

  @override
  State<GermanyLifeScreen> createState() => _GermanyLifeScreenState();
}

class _GermanyLifeScreenState extends State<GermanyLifeScreen> {
  Map<String, dynamic>? _gl;
  int _intIdx = 0;
  final TextEditingController _intCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _intLoading = false;
  String? _intFeedback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _intCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch3_pro.json', lang: AppStrings.currentLang);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    if (!mounted) return;
    setState(() => _gl = decoded['germanyLife'] as Map<String, dynamic>);
  }

  Future<void> _gradeInterview(Map<String, dynamic> item) async {
    if (_intCtrl.text.trim().isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات.'))));
      return;
    }
    setState(() { _intLoading = true; _intFeedback = null; });
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.writing,
        lessonContext: trUi('محاكي مقابلة عمل في ألمانيا (Vorstellungsgespräch)'),
        userText: trUiFmt('سؤال المقابلة: "{0}"\nإجابتي: "{1}"\nقيّم إجابتي كمدير توظيف ألماني، صحح الأخطاء، واقترح نسخة احترافية قوية.', [item['qDe'], _intCtrl.text.trim()]),
      );
      widget.appState.addXp(35, addMinutes: 3);
      if (!mounted) return;
      setState(() => _intFeedback = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _intFeedback = trUiFmt('تعذر التقييم: {0}', [e]));
    } finally {
      if (mounted) setState(() => _intLoading = false);
    }
  }

  List<dynamic> _filterItems(List<dynamic> items) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((e) => e.toString().toLowerCase().contains(q)).toList();
  }

  Widget _simplePhraseList(List<dynamic> items) {
    final filtered = _filterItems(items);
    if (filtered.isEmpty) {
      return Center(child: Text(trUi('لا توجد نتائج مطابقة للبحث في هذا القسم.')));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: filtered.length,
      itemBuilder: (_, i) {
        final it = filtered[i] as Map<String, dynamic>;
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
                    Expanded(child: GermanText(it['de'].toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                    IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(it['ex']?.toString() ?? it['de'].toString())),
                  ],
                ),
                Text(it['ar'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                if (it['ex'] != null) ...[
                  const SizedBox(height: 6),
                  GermanText(it['ex'].toString(), style: TextStyle(fontSize: 13.5, color: DmTheme.mutedText(context))),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_gl == null) {
      return Scaffold(appBar: AppBar(title: Text(trUi('الحياة والعمل في ألمانيا'))), body: Center(child: CircularProgressIndicator()));
    }
    final interviews = _gl!['interview'] as List<dynamic>;
    final curInt = interviews[_intIdx % interviews.length] as Map<String, dynamic>;

    return DefaultTabController(
      length: 7,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('دليل الحياة والعمل في ألمانيا')),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('المصالح الحكومية')),
              Tab(text: trUi('الطبيب والطوارئ')),
              Tab(text: trUi('السكن والإيجار')),
              Tab(text: trUi('مقابلة العمل')),
              Tab(text: trUi('متلازمات + فخاخ')),
              Tab(text: trUi('Du ↔ Sie + جذور')),
              Tab(text: trUi('أمثال ألمانية')),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _searchQuery = v),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () => setState(() {
                            _searchCtrl.clear();
                            _searchQuery = '';
                          }),
                        )
                      : null,
                  hintText: trUi('ابحث بالألماني أو العربي داخل الدليل (259+ موقف وجملة)...'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
          children: [
            _simplePhraseList(_gl!['behoerden'] as List<dynamic>),
            _simplePhraseList(_gl!['arzt'] as List<dynamic>),
            _simplePhraseList(_gl!['wohnung'] as List<dynamic>),

            // 4. VORSTELLUNGSGESPRAECH SIMULATOR
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Wrap(
                  spacing: 6,
                  children: interviews.asMap().entries.map((e) => ChoiceChip(
                        label: Text(trUiFmt('سؤال {0}', [e.key + 1])),
                        selected: _intIdx == e.key,
                        onSelected: (_) => setState(() { _intIdx = e.key; _intCtrl.clear(); _intFeedback = null; }),
                      )).toList(),
                ),
                const SizedBox(height: 10),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: GermanText(curInt['qDe'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                            IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(curInt['qDe'].toString())),
                          ],
                        ),
                        Text(curInt['qAr'].toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Text(trUiFmt('💡 نصيحة: {0}', [curInt['tipAr']]), style: TextStyle(fontSize: 13, color: Colors.indigo.shade700)),
                        const Divider(height: 18),
                        Text(trUi('إجابة نموذجية مقترحة:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(child: GermanText(curInt['sampleDe'].toString(), style: const TextStyle(fontSize: 13.5))),
                            IconButton(icon: const Icon(Icons.volume_up_rounded, size: 19), onPressed: () => TtsService().speak(curInt['sampleDe'].toString())),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _intCtrl,
                  maxLines: 4,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(hintText: trUi('اكتب إجابتك بالألمانية ليقيّمها مدير التوظيف الذكي...'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _intLoading ? null : () => _gradeInterview(curInt),
                  icon: _intLoading ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.auto_awesome_rounded),
                  label: Text(trUi('تقييم إجابتي للمقابلة بـ AI')),
                ),
                if (_intFeedback != null) ...[
                  const SizedBox(height: 10),
                  Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(_intFeedback!, style: const TextStyle(height: 1.5)), AiReportButton(text: _intFeedback!)]))),
                ],
              ],
            ),

            // 5. KOLLOKATIONEN + FALSE FRIENDS
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Text(trUi('🔗 أهم المتلازمات اللفظية (Kollokationen)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ..._filterItems(_gl!['kollokationen'] as List<dynamic>).map((k) => Card(
                      child: ListTile(
                        title: GermanText(k['de'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(k['ar'].toString()),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(k['de'].toString())),
                      ),
                    )),
                const SizedBox(height: 14),
                Text(trUi('⚠️ الأصدقاء المزيفون (False Friends)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ..._filterItems(_gl!['falseFriends'] as List<dynamic>).map((f) => Card(
                      child: ListTile(
                        leading: const Icon(Icons.warning_rounded, color: Colors.redAccent),
                        title: GermanText(f['de'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${f['wrongAr']} ${AppStrings.isRtl(AppStrings.currentLang) ? '←' : '→'} ${f['rightAr']}'),
                        trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(f['de'].toString())),
                      ),
                    )),
              ],
            ),

            // 6. DU <-> SIE + WORTFAMILIEN
            ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Text(trUi('👔 محوّل الأسلوب (Du ↔ Sie)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ..._filterItems(_gl!['duSie'] as List<dynamic>).map((d) => Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GermanText('Du: ${d['du']}', style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.w600)),
                            GermanText('Sie: ${d['sie']}', style: const TextStyle(color: Colors.indigo, fontWeight: FontWeight.bold)),
                            Text(d['ar'].toString(), style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context))),
                          ],
                        ),
                      ),
                    )),
                const SizedBox(height: 14),
                Text(trUi('🌳 عائلات الكلمات (Wortfamilien)'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ..._filterItems(_gl!['wortfamilien'] as List<dynamic>).map((w) => Card(
                      child: ListTile(
                        title: Text(w['root'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(w['family'].toString(), style: const TextStyle(height: 1.5))),
                      ),
                    )),
              ],
            ),

            // 7. REDEWENDUNGEN
            _simplePhraseList(_gl!['redewendungen'] as List<dynamic>),
          ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
