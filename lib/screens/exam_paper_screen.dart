import '../widgets/reading_material.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/exam_rules.dart';
import '../models/exam_paper.dart';
import '../services/app_strings.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/exam_disclaimer.dart';

class PaperPicker extends StatefulWidget {
  final AppState state;
  final String level;
  const PaperPicker(this.state, this.level, {super.key});
  @override
  State<PaperPicker> createState() => _Picker();
}

class _Picker extends State<PaperPicker> {
  late final bank = rootBundle.load('assets/exams/papers4.json').then((s) =>
      jsonDecode(utf8
              .decode(s.buffer.asUint8List(s.offsetInBytes, s.lengthInBytes)))
          as Map<String, dynamic>);
  late String level = widget.level;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(trUi('نماذج كاملة'))),
      body: SafeArea(
          child: FutureBuilder<Map<String, dynamic>>(
              future: bank,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text(trUi('تعذر تحميل النماذج')));
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return ListView(padding: const EdgeInsets.all(14), children: [
                  const ExamDisclaimer(),
                  Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                    for (final l in ['A1', 'A2', 'B1', 'B2'])
                      ChoiceChip(
                          label: Text(l),
                          selected: level == l,
                          onSelected: (_) => setState(() => level = l))
                  ]),
                  Text(trUi(
                      'الكتابة والتحدث بتقييم يدوي. أكمل كل المهام قبل تسجيل النتيجة.')),
                  for (final r in ExamRules.all.where((r) => r.level == level))
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(r.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                      textDirection: TextDirection.ltr),
                                  for (final e in r.minutes.entries)
                                    Text('${e.key} · ${e.value} min',
                                        textDirection: TextDirection.ltr),
                                  Text(r.thresholds,
                                      textDirection: TextDirection.ltr,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  for (final n in [1, 2])
                                    _entry(ExamPaper(r, n, snap.data!))
                                ])))
                ]);
              })));
  Widget _entry(ExamPaper p) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${p.number} · ${p.topic}', textDirection: TextDirection.ltr),
      trailing: Icon(widget.state.completedMockExamIds.contains(p.id)
          ? Icons.check_circle
          : Icons.play_circle_outline),
      onTap: () async {
        await Navigator.push(context,
            MaterialPageRoute(builder: (_) => PaperScreen(p, widget.state)));
        if (mounted) setState(() {});
      });
}

class PaperScreen extends StatefulWidget {
  final ExamPaper paper;
  final AppState state;
  const PaperScreen(this.paper, this.state, {super.key});
  @override
  State<PaperScreen> createState() => _PaperScreenState();
}

class _PaperScreenState extends State<PaperScreen> {
  ExamPaper get p => widget.paper;
  int step = 0;
  final answers = <String, String>{};
  final heard = <String>{}, spoken = <int>{};
  final manual = <String, num>{};
  bool saving = false, done = false;
  String? error;
  @override
  void dispose() {
    TtsService().stop();
    super.dispose();
  }

  bool ready(String skill) {
    if (skill == 'Vorbereitung') return true;
    if (skill == 'Schreiben') {
      return p.tasks(skill).every((t) => (answers[t] ?? '').trim().isNotEmpty);
    }
    if (skill == 'Sprechen') return spoken.length == p.tasks(skill).length;
    if (skill == 'Hören' &&
        !p.groups(skill).every((g) => heard.contains(g['title']))) {
      return false;
    }
    return p.mark(skill, answers) != null;
  }

  Map<String, num?> get marks =>
      {for (final k in p.objective) k: p.mark(k, answers), ...manual};
  Future<void> submit() async {
    if (saving || done || !p.rules.maxima.keys.every(ready)) return;
    final result = p.rules.evaluate(marks);
    if (result == Verdict.incomplete) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (result == Verdict.passed &&
          !await widget.state.recordSimulation(p.rules, p.number, marks)) {
        throw StateError('save');
      }
      if (mounted) setState(() => done = true);
    } catch (_) {
      if (mounted) setState(() => error = trUi('تعذر الحفظ، حاول مجددًا'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget question(Map<String, dynamic> item) {
    final String q = item['q'];
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("Teil ${item['part']} · $q",
              style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final String o in item['opts'])
            ListTile(
                key: ValueKey("$q|$o"),
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(answers[q] == o
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                selected: answers[q] == o,
                title: Text(o),
                onTap: () => setState(() => answers[q] = o))
        ]));
  }

  Iterable<Widget> content(String skill) sync* {
    yield Text(skill, style: Theme.of(context).textTheme.titleLarge);
    if (skill == 'Lesen') {
      final all = p.items(skill);
      final answered = all.where((q) => answers.containsKey(q['q'])).length;
      yield Text('$answered / ${all.length}', textDirection: TextDirection.ltr);
      yield OutlinedButton.icon(
          onPressed: () => openReadingTexts(context, p),
          icon: const Icon(Icons.menu_book_outlined),
          label: Text(trUi('عرض النصوص')));
    }
    if (skill == 'Schreiben') {
      for (final task in p.tasks(skill)) {
        yield Text(task);
        yield Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: TextFormField(
                key: ValueKey(task),
                initialValue: answers[task],
                minLines: 4,
                maxLines: 12,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                onChanged: (s) => setState(() => answers[task] = s)));
      }
    } else if (skill == 'Sprechen' || skill == 'Vorbereitung') {
      final tasks = p.tasks('Sprechen');
      for (int i = 0; i < tasks.length; i++) {
        if (skill == 'Vorbereitung') {
          yield ListTile(title: Text(tasks[i]));
          continue;
        }
        yield CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tasks[i]),
            subtitle: Text(trUi('أديت المهمة شفهيًا')),
            value: spoken.contains(i),
            onChanged: (v) => setState(() {
                  if (v == true) {
                    spoken.add(i);
                  } else {
                    spoken.remove(i);
                  }
                }));
      }
    } else {
      final matching = <Map<String, dynamic>>[];
      for (final g in p.groups(skill)) {
        final String title = g['title'];
        final qs = List<Map<String, dynamic>>.from(g['items']);
        yield Card(
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title,
                          style: Theme.of(context).textTheme.titleMedium),
                      if (skill == 'Hören')
                        OutlinedButton.icon(
                            icon: Icon(heard.contains(title)
                                ? Icons.replay
                                : Icons.headphones),
                            label: Text(title),
                            onPressed: () async {
                              try {
                                final service = TtsService();
                                final epoch = service.currentEpoch + 1;
                                await service.speak(g['text'],
                                    awaitCompletion: true,
                                    requirePlayback: true);
                                if (mounted && epoch == service.currentEpoch) {
                                  setState(() => heard.add(title));
                                }
                              } catch (_) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                          content:
                                              Text(trUi('تعذر تشغيل الصوت'))));
                                }
                              }
                            })
                      else if (skill == 'Lesen')
                        ReadingMaterial(g)
                      else if (g['text'] != '')
                        SelectableText(g['text']),
                      for (final q in qs)
                        if (q['type'] != 'match') question(q),
                    ])));
        matching.addAll(qs.where((q) => q['type'] == 'match'));
      }
      matching.sort((a, b) => a['q'].compareTo(b['q']));
      for (final (index, q) in matching.indexed) {
        if (skill == 'Lesen' && index % 3 == 0) {
          yield TextButton.icon(
              onPressed: () => openReadingTexts(context, p),
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(trUi('نصوص القراءة')));
        }
        yield question(q);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentStep = step;
    final review = step == p.blocks.length;
    final block = review ? '' : p.blocks[step];
    final skills = block.split(' + ');
    final result = p.rules.evaluate(marks);
    return PopScope(
        canPop: done,
        onPopInvokedWithResult: (popped, _) async {
          if (popped || saving || done) return;
          final leave = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                      content:
                          Text(trUi('الخروج يمسح إجابات المحاولة الحالية.')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(trUi('إلغاء'))),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(trUi('خروج')))
                      ]));
          if (leave == true && context.mounted) Navigator.pop(context);
        },
        child: Scaffold(
            appBar: AppBar(title: Text('${p.rules.name} · ${p.number}')),
            body: SafeArea(
                child: ListView(
                    key: ValueKey(step),
                    padding: const EdgeInsets.all(14),
                    children: [
                  LinearProgressIndicator(value: step / p.blocks.length),
                  const SizedBox(height: 12),
                  if (!review) ...[
                    Text('$block · ${p.rules.minutes[block]} min',
                        textDirection: TextDirection.ltr),
                    Directionality(
                        textDirection: TextDirection.ltr,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [for (final k in skills) ...content(k)])),
                    FilledButton(
                        onPressed: skills.every(ready)
                            ? () {
                                if (currentStep != step ||
                                    !skills.every(ready)) {
                                  return;
                                }
                                TtsService().stop();
                                setState(() => step++);
                              }
                            : null,
                        child: Text(trUi('القسم التالي'))),
                  ] else ...[
                    const ExamDisclaimer(),
                    if (!done)
                      Text(trUi(
                          'أدخل درجات التقييم اليدوي بعد مراجعة أداء المهام واللغة والتنظيم والتفاعل.')),
                    for (final k in p.objective)
                      Text('$k · ${marks[k]} / ${p.rules.maxima[k]}',
                          textDirection: TextDirection.ltr),
                    for (final k in ['Schreiben', 'Sprechen']) ...[
                      if (!done)
                        for (final t in p.tasks(k))
                          ListTile(
                              title: Text(t, textDirection: TextDirection.ltr),
                              subtitle: k == 'Schreiben'
                                  ? Text(answers[t]!,
                                      textDirection: TextDirection.ltr)
                                  : null),
                      Text('$k · ${manual[k] ?? "–"} / ${p.rules.maxima[k]}',
                          textDirection: TextDirection.ltr),
                      if (!done)
                        Slider(
                            max: p.rules.maxima[k]!.toDouble(),
                            divisions: 2 * p.rules.maxima[k]!,
                            value: manual[k]?.toDouble() ?? 0,
                            onChangeEnd: saving
                                ? null
                                : (v) => setState(() => manual[k] = v),
                            onChanged: saving
                                ? null
                                : (v) => setState(() => manual[k] = v))
                    ],
                    Text(p.rules.thresholds, textDirection: TextDirection.ltr),
                    if (error != null) Text(error!),
                    if (!done)
                      FilledButton(
                          onPressed: saving || result == Verdict.incomplete
                              ? null
                              : submit,
                          child: Text(trUi(result == Verdict.incomplete
                              ? 'التقييم غير مكتمل'
                              : 'تسجيل النتيجة')))
                    else ...[
                      Text(
                          trUi(result == Verdict.passed
                              ? 'اجتزت المحاكاة'
                              : 'تحتاج إلى مراجعة'),
                          style: Theme.of(context).textTheme.titleLarge),
                      OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => ReadingReview(
                                      p, Map.unmodifiable(answers)))),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: Text(trUi('مراجعة القراءة'))),
                      FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(trUi('خروج')))
                    ]
                  ]
                ]))));
  }
}
