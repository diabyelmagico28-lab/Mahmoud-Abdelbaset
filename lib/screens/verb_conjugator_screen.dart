import 'package:flutter/material.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class VerbConjugatorScreen extends StatefulWidget {
  final AppState appState;

  const VerbConjugatorScreen({super.key, required this.appState});

  @override
  State<VerbConjugatorScreen> createState() => _VerbConjugatorScreenState();
}

class _VerbConjugatorScreenState extends State<VerbConjugatorScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final verbs = widget.appState.extraData?.verbs ?? [];
    final q = _query.trim().toLowerCase();
    final filtered = verbs.where((v) {
      if (q.isEmpty) return true;
      return v.inf.toLowerCase().contains(q) ||
          v.ar.toLowerCase().contains(q) ||
          v.pf.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text(trUiFmt('مُصرّف الأفعال الشاذة ({0})', [verbs.length]))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              decoration: InputDecoration(
                hintText: trUi('ابحث عن فعل بالألمانية أو العربية...'),
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: filtered.length,
              itemBuilder: (context, i) {
                final v = filtered[i];
                final usesSein = v.pf.startsWith('ist');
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
                            Expanded(
                              child: GermanText(
                                v.inf,
                                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: (usesSein ? Colors.green : Colors.blue).withOpacity(0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                usesSein ? trUi('مع sein') : trUi('مع haben'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: usesSein ? Colors.green.shade800 : Colors.blue.shade800,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.volume_up_rounded),
                              onPressed: () => TtsService().speak('${v.inf}, ${v.pr}, ${v.pt}, ${v.pf}'),
                            ),
                          ],
                        ),
                        Text(v.ar, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Chip(label: GermanText('er: ${v.pr}')),
                            Chip(label: GermanText('Prät: ${v.pt}')),
                            Chip(label: GermanText('Perf: ${v.pf}')),
                            Chip(label: GermanText('Konj II: ${v.k2}')),
                            if (v.imp != '-') Chip(label: GermanText('Imp: ${v.imp}')),
                          ],
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => TtsService().speak(v.ex),
                          child: Row(
                            children: [
                              const Icon(Icons.play_circle_outline, size: 16),
                              const SizedBox(width: 6),
                              Expanded(child: GermanText(v.ex, style: const TextStyle(fontSize: 13.5))),
                            ],
                          ),
                        ),
                      ],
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
