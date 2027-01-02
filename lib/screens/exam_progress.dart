import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/exam_session.dart';
import '../state/app_state.dart';
import '../models/exam_paper.dart';
import '../models/exam_rules.dart';
import '../services/app_strings.dart';
import 'exam_paper_screen.dart';

class ExamProgressButton extends StatelessWidget {
  final AppState state;
  final String level;
  const ExamProgressButton(this.state, this.level, {super.key});
  @override
  Widget build(BuildContext context) => IconButton(
      icon: const Icon(Icons.insights),
      tooltip: trUi('سجل الامتحانات وخطة المراجعة'),
      onPressed: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => _Progress(state, level))));
}

class _Progress extends StatefulWidget {
  final AppState state;
  final String level;
  const _Progress(this.state, this.level);
  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  String model = 'A';
  String get level => widget.level;
  String get key => '${ExamJournal.plan}_${level}_$model';
  late Future<SharedPreferences> data = SharedPreferences.getInstance();
  Future<void> practice(String skill, int n) async {
    try {
      final v = await rootBundle.load('assets/exams/papers4.json');
      final bank = jsonDecode(
          utf8.decode(v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes)));
      final p = ExamPaper(ExamRules.get(model, level), n, bank);
      final s = ExamSession(p, false, DateTime.now().millisecondsSinceEpoch);
      if (mounted) {
        await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) =>
                    PaperScreen(p, widget.state, session: s, drill: skill)));
      }
    } catch (_) {
      failure();
    }
  }

  void failure() {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trUi('تعذر تحميل النماذج'))));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text('$level · ${trUi("سجل الامتحانات وخطة المراجعة")}')),
      body: FutureBuilder<SharedPreferences>(
          future: data,
          builder: (context, snap) {
            if (snap.hasError) return Text(trUi('تعذر تحميل النماذج'));
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final prefs = snap.data!;
            try {
              final rows = ExamJournal.history(prefs)
                  .where((r) => r['level'] == level && r['model'] == model)
                  .toList();
              final skills = ExamJournal.priorities(rows, level);
              if (skills.isEmpty) {
                skills.addAll(ExamRules.get(model, level).maxima.keys);
              }
              final selectedDays = prefs.getInt(key);
              final days =
                  const [7, 14, 30].contains(selectedDays) ? selectedDays! : 7;
              final target =
                  DateTime.tryParse(widget.state.examTargetDateIso ?? '');
              final left = target == null
                  ? null
                  : DateUtils.dateOnly(target)
                      .difference(DateUtils.dateOnly(DateTime.now()))
                      .inDays;
              return ListView(padding: const EdgeInsets.all(16), children: [
                Wrap(children: [
                  for (final m in ['A', 'B'])
                    ChoiceChip(
                        label: Text('Modell $m'),
                        selected: model == m,
                        onSelected: (_) => setState(() => model = m))
                ]),
                OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(left == null
                        ? 'Prüfungstermin'
                        : left < 0
                            ? 'Termin vorbei'
                            : '$left Tage'),
                    onPressed: () async {
                      final d = await showDatePicker(
                          context: context,
                          firstDate: DateTime.now(),
                          lastDate:
                              DateTime.now().add(const Duration(days: 730)));
                      if (d != null) {
                        try {
                          await widget.state.setExamTargetDate(d);
                          if (mounted) setState(() {});
                        } catch (_) {
                          failure();
                        }
                      }
                    }),
                Text(
                    'Simulation · ${rows.take(5).where((r) => r["verdict"] == "passed").length} / ${rows.take(5).length} bestanden · Selbsteinschätzung'),
                Wrap(children: [
                  for (final d in [7, 14, 30])
                    ChoiceChip(
                        label: Text('$d Tage'),
                        selected: days == d,
                        onSelected: (_) async {
                          try {
                            if (!await prefs.setInt(key, d)) {
                              throw StateError('plan');
                            }
                            if (mounted) setState(() {});
                          } catch (_) {
                            failure();
                          }
                        })
                ]),
                ExpansionTile(
                    title: Text('Trainingsplan · ${skills.first}'),
                    children: [
                      for (int i = 0; i < days; i++)
                        ListTile(
                            title: Text(
                                'Tag ${i + 1} · ${skills[i % skills.length]}'),
                            trailing: const Icon(Icons.play_arrow),
                            onTap: () => practice(skills[i % skills.length],
                                1 + (i ~/ skills.length) % 2))
                    ]),
                for (final (i, r) in rows.indexed)
                  ExpansionTile(
                      title: Text(
                          '${DateTime.fromMillisecondsSinceEpoch(r["at"]).toLocal().toString().substring(0, 16)} · Nr. ${r["number"]} · ${r["timed"] ? "⏱" : "Übung"}'),
                      subtitle: Text(switch (r['verdict']) {
                        'passed' => 'Bestanden',
                        'retry' => 'Wiederholen',
                        _ => 'Unvollständig'
                      }),
                      children: [
                        for (final e in (r['elapsed'] as Map).entries)
                          Text('${e.key} · ${e.value} s'),
                        for (final e in (r['pct'] as Map).entries)
                          ListTile(
                              title: Text(
                                  '${e.key} · ${e.value ?? "–"} % ${delta(e, i + 1 < rows.length ? rows[i + 1] : null)}'),
                              subtitle: Text(
                                  '${r["skipped"]?[e.key] == null ? "" : "Offen · ${r["skipped"][e.key]}  "}Fehler · ${((r["mistakes"][e.key] ?? []) as List).map((n) => n + 1).join(", ")}'),
                              onTap: () => practice(e.key, r['number']))
                      ])
              ]);
            } catch (_) {
              return Center(child: Text(trUi('تعذر تحميل النماذج')));
            }
          }));
  String delta(MapEntry e, Map? old) {
    final prev = old?['pct'][e.key];
    if (prev is! int || e.value is! int) return '';
    final n = e.value - prev;
    return '(${n > 0 ? "+" : ""}$n)';
  }
}
