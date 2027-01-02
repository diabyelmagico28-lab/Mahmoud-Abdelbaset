import 'package:flutter/material.dart';
import '../models/exam_rules.dart';
import '../services/app_strings.dart';

class ExamCalculator extends StatefulWidget {
  const ExamCalculator({super.key});
  @override
  State<ExamCalculator> createState() => _Calculator();
}

class _Calculator extends State<ExamCalculator> {
  ExamRules rules = ExamRules.all.first;
  final scores = <String, num?>{};
  @override
  Widget build(BuildContext context) {
    final verdict = rules.evaluate(scores);
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(trUi('حاسبة تقديرية فقط'),
                      style: Theme.of(context).textTheme.titleMedium),
                  DropdownButton<ExamRules>(
                      isExpanded: true,
                      value: rules,
                      items: [
                        for (final r in ExamRules.available)
                          DropdownMenuItem(value: r, child: Text(r.name))
                      ],
                      onChanged: (r) {
                        if (r != null && rules != r) {
                          setState(() {
                            rules = r;
                            scores.clear();
                          });
                        }
                      }),
                  Text(
                      rules.minutes.entries
                          .map((e) => '${e.key} ${e.value} min')
                          .join(' · '),
                      textDirection: TextDirection.ltr),
                  for (final e in rules.maxima.entries) ...[
                    Text('${e.key}   ${scores[e.key] ?? "–"} / ${e.value}',
                        textDirection: TextDirection.ltr),
                    Slider(
                        max: e.value.toDouble(),
                        divisions: e.value * 2,
                        value: scores[e.key]?.toDouble() ?? 0,
                        onChangeEnd: (v) => setState(() => scores[e.key] = v),
                        onChanged: (v) => setState(() => scores[e.key] = v)),
                  ],
                  Text(rules.thresholds, textDirection: TextDirection.ltr),
                  Text(trUi(switch (verdict) {
                    Verdict.incomplete => 'التقييم غير مكتمل',
                    Verdict.passed => 'اجتزت المحاكاة',
                    Verdict.retry => 'تحتاج إلى مراجعة'
                  }))
                ])));
  }
}
