import 'package:flutter/material.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class GlobalSearchScreen extends StatefulWidget {
  final AppState appState;

  const GlobalSearchScreen({super.key, required this.appState});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final vocabHits = q.length < 2
        ? []
        : widget.appState.allVocab
            .where((v) => v.word.toLowerCase().contains(q) || v.arabic.toLowerCase().contains(q) || v.exampleDe.toLowerCase().contains(q))
            .take(15)
            .toList();

    final verbHits = q.length < 2
        ? []
        : (widget.appState.extraData?.verbs ?? [])
            .where((v) => v.inf.toLowerCase().contains(q) || v.ar.toLowerCase().contains(q) || v.pf.toLowerCase().contains(q))
            .take(8)
            .toList();

    final vpHits = q.length < 2
        ? []
        : (widget.appState.extraData?.verbsWithPrepositions ?? [])
            .where((v) => v.verb.toLowerCase().contains(q) || v.prep.toLowerCase().contains(q) || v.ar.toLowerCase().contains(q))
            .take(8)
            .toList();

    final faqHits = q.length < 2
        ? widget.appState.offlineFaqs.take(8).toList()
        : widget.appState.offlineFaqs
            .where((f) => (f['q'] ?? '').toLowerCase().contains(q) || (f['a'] ?? '').toLowerCase().contains(q))
            .take(10)
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _searchCtrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: trUi('ابحث في الكلمات، الأفعال، حروف الجر، والأسئلة الشائعة...'),
            border: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _searchCtrl.clear();
                _query = '';
              }),
            ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(14),
        children: [
          if (vocabHits.isNotEmpty) ...[
            Text(trUi('📚 المفردات'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 6),
            ...vocabHits.map((v) => Card(
                  child: ListTile(
                    leading: v.article.isNotEmpty ? ArticleBadge(article: v.article) : null,
                    title: GermanText('${v.word} (${v.level})', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${v.arabic} — ${v.exampleDe}'),
                    trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(v.fullGerman)),
                  ),
                )),
            const SizedBox(height: 12),
          ],
          if (verbHits.isNotEmpty) ...[
            Text(trUi('⚡ الأفعال الشاذة'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 6),
            ...verbHits.map((v) => Card(
                  child: ListTile(
                    title: GermanText('${v.inf} → ${v.pr} → ${v.pt} → ${v.pf}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    subtitle: Text(v.ar),
                    trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak('${v.inf}, ${v.pf}')),
                  ),
                )),
            const SizedBox(height: 12),
          ],
          if (vpHits.isNotEmpty) ...[
            Text(trUi('🔗 أفعال مع حروف الجر'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 6),
            ...vpHits.map((v) => Card(
                  child: ListTile(
                    title: GermanText('${v.verb} + ${v.prep} (${v.caseType})', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${v.ar} — ${v.exDe}'),
                    trailing: IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(v.exDe)),
                  ),
                )),
            const SizedBox(height: 12),
          ],
          if (faqHits.isNotEmpty) ...[
            Text(q.length < 2 ? trUi('💡 أشهر 50 سؤال في الألماني (أوفلاين)') : trUi('💡 إجابات سريعة أوفلاين'),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 6),
            ...faqHits.map((f) => Card(
                  child: ExpansionTile(
                    title: Text(f['q'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(f['cat'] ?? '', style: const TextStyle(fontSize: 11.5)),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: Text(f['a'] ?? '', style: const TextStyle(height: 1.55)),
                      ),
                    ],
                  ),
                )),
          ],
          if (q.length >= 2 && vocabHits.isEmpty && verbHits.isEmpty && vpHits.isEmpty && faqHits.isEmpty)
            Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text(trUi('لا توجد نتائج مطابقة. جرّب كلمة أخرى.'))),
            ),
        ],
      ),
    );
  }
}
