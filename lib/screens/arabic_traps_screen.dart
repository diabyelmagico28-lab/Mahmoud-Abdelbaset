import 'package:flutter/material.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

class ArabicTrapsScreen extends StatelessWidget {
  final AppState appState;

  const ArabicTrapsScreen({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    final traps = appState.extraData?.arabicTraps ?? [];
    return Scaffold(
      appBar: AppBar(title: Text(trUi('مختبر الأخطاء الشائعة للعرب'))),
      body: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: traps.length,
        itemBuilder: (context, i) {
          final t = traps[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.titleAr, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.close, color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: GermanText(t.wrongDe, style: const TextStyle(color: Colors.red))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () => TtsService().speak(t.rightDe),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check, color: Colors.green, size: 18),
                          const SizedBox(width: 8),
                          Expanded(child: GermanText(t.rightDe, style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold))),
                          const Icon(Icons.volume_up_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(t.whyAr, style: const TextStyle(fontSize: 14, height: 1.5)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
