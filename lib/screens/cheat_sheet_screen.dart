import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';

class CheatSheetScreen extends StatelessWidget {
  final AppState appState;

  const CheatSheetScreen({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    final sections = appState.extraData?.cheatSheet ?? [];
    return Scaffold(
      appBar: AppBar(title: Text(trUi('بطاقة القواعد السريعة (Cheat Sheet)'))),
      body: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: sections.length,
        itemBuilder: (context, i) {
          final sec = sections[i];
          return Card(
            margin: const EdgeInsets.only(bottom: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sec.titleAr, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: sec.rows.first
                          .map((h) => DataColumn(label: Text(h, style: const TextStyle(fontWeight: FontWeight.bold))))
                          .toList(),
                      rows: sec.rows
                          .skip(1)
                          .map((r) => DataRow(cells: r.map((c) => DataCell(Text(c))).toList()))
                          .toList(),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
