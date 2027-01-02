import 'package:flutter/material.dart';
import '../models/exam_paper.dart';
import '../services/app_strings.dart';

class ReadingMaterial extends StatelessWidget {
  final Map<String, dynamic> group;
  const ReadingMaterial(this.group, {super.key});
  @override
  Widget build(BuildContext context) {
    final String text = group['text'];
    final theme = Theme.of(context);
    final lines = text.split('\n');
    return Directionality(
        textDirection: TextDirection.ltr,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(group['genre'],
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: theme.colorScheme.primary)),
          const SizedBox(height: 8),
          if (group['layout'] == 'schedule') ...[
            SelectableText(lines.first),
            for (final row in lines.skip(1))
              Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                      border: Border(
                          bottom: BorderSide(color: theme.dividerColor))),
                  child: Wrap(spacing: 12, runSpacing: 4, children: [
                    Text(row.split(' · ').first,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(row.split(' · ').skip(1).join(' · ')),
                  ]))
          ] else
            SelectableText(lines.join('\n\n'),
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.45)),
          const SizedBox(height: 8)
        ]));
  }
}

void openReadingTexts(BuildContext context, ExamPaper paper) {
  Navigator.push(
      context,
      MaterialPageRoute(
          builder: (ctx) => Scaffold(
              key: const ValueKey('readingSources'),
              appBar: AppBar(title: Text(trUi('نصوص القراءة'))),
              body: SafeArea(
                  child: ListView(padding: const EdgeInsets.all(12), children: [
                for (final g in paper.groups('Lesen'))
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(g['title'],
                                    style: Theme.of(ctx).textTheme.titleMedium,
                                    textDirection: TextDirection.ltr),
                                ReadingMaterial(g)
                              ])))
              ])))));
}

class ReadingReview extends StatefulWidget {
  final ExamPaper paper;
  final Map<String, String> answers;
  const ReadingReview(this.paper, this.answers, {super.key});
  @override
  State<ReadingReview> createState() => _Review();
}

class _Review extends State<ReadingReview> {
  bool errorsOnly = false;
  @override
  Widget build(BuildContext context) {
    final items = widget.paper.items('Lesen').toList();
    bool right(Map<String, dynamic> q) => widget.answers[q['q']] == q['ans'];
    final count = items.where(right).length;
    final skills = items.map((q) => q['skill']).toSet();
    return Scaffold(
        appBar: AppBar(title: Text(trUi('مراجعة القراءة'))),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(12), children: [
          Text('Lesen · $count / ${items.length}',
              textDirection: TextDirection.ltr,
              style: Theme.of(context).textTheme.headlineSmall),
          Text(trUiFmt('الدرجة الموزونة: {0} / {1}', [
            widget.paper.mark('Lesen', widget.answers),
            widget.paper.rules.maxima['Lesen']
          ])),
          Wrap(spacing: 8, children: [
            for (final k in skills)
              Chip(
                  label: Text(
                      '$k · ${items.where((q) => q["skill"] == k && right(q)).length}/${items.where((q) => q["skill"] == k).length}',
                      textDirection: TextDirection.ltr))
          ]),
          if (count < items.length)
            SwitchListTile(
                title: Text(trUi('الأخطاء فقط')),
                value: errorsOnly,
                onChanged: (v) => setState(() => errorsOnly = v)),
          for (final item in items)
            if (!errorsOnly || !right(item))
              Card(
                  child: ExpansionTile(
                      key: ValueKey(item['q']),
                      leading: Icon(
                          right(item)
                              ? Icons.check_circle_outline
                              : Icons.cancel_outlined,
                          color: right(item)
                              ? Colors.green
                              : Theme.of(context).colorScheme.error),
                      title: Text(item['q'], textDirection: TextDirection.ltr),
                      childrenPadding: const EdgeInsets.all(14),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    Text(trUiFmt('إجابتك: {0}', [widget.answers[item['q']]])),
                    Text(trUiFmt('الإجابة الصحيحة: {0}', [item['ans']]),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Divider(),
                    Text(trUi('الدليل من النص'),
                        style: Theme.of(context).textTheme.labelLarge),
                    SelectableText(item['evidence'],
                        textDirection: TextDirection.ltr),
                  ]))
        ])));
  }
}
