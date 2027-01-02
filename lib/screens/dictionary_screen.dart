import 'package:flutter/material.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class DictionaryScreen extends StatefulWidget {
  final AppState appState;

  const DictionaryScreen({super.key, required this.appState});

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _filter = 'ALL';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final items = widget.appState.allVocab.followedBy(widget.appState.contextCards).where((v) {
      if (_filter == 'der' || _filter == 'die' || _filter == 'das') {
        if (v.article != _filter) return false;
      } else if (_filter != 'ALL') {
        if (v.level != _filter) return false;
      }
      if (q.isEmpty) return true;
      return v.word.toLowerCase().contains(q) ||
          v.arabic.toLowerCase().contains(q) ||
          v.exampleDe.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text(trUi('القاموس الذكي الأوفلاين'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: trUi('ابحث بالعربية أو الألمانية...'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        tooltip: trUi('مسح البحث'),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: ['ALL', 'A1', 'A2', 'B1', 'B2', 'C1', 'C2', 'der', 'die', 'das'].map((f) {
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(f == 'ALL' ? trUi('الكل') : f),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                );
              }).toList(),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search_off_rounded, size: 48, color: DmTheme.mutedText(context)),
                          const SizedBox(height: 10),
                          Text(trUi('لا توجد أدوات مطابقة لبحثك.'), style: TextStyle(color: DmTheme.mutedText(context))),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(14),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final v = items[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: v.article.isNotEmpty
                              ? ArticleBadge(article: v.article)
                              : Chip(label: Text(v.level, style: const TextStyle(fontSize: 11))),
                          title: GermanText(v.word, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(v.unitId=='context'?'${v.exampleDe}\n${v.exampleAr}  (${v.level})':'${v.arabic}  (${v.level})'),
                          trailing: IconButton(
                            tooltip: trUi('استماع'),
                            icon: const Icon(Icons.volume_up_rounded),
                            onPressed: () => TtsService().speak(v.fullGerman),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
