import 'dart:async';
import '../widgets/pronunciation_drill.dart';
import '../widgets/writing_review.dart';
import '../services/exam_session.dart';
import 'exam_progress.dart';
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

Future<Map<String, dynamic>> loadPaperBank() async {
  final result = <String, dynamic>{};
  for (final path in [
    'assets/exams/papers4.json',
    'assets/course/papers.json'
  ]) {
    final s = await rootBundle.load(path);
    final next = jsonDecode(
            utf8.decode(s.buffer.asUint8List(s.offsetInBytes, s.lengthInBytes)))
        as Map<String, dynamic>;
    if (next.keys.any(result.containsKey)) {
      throw const FormatException('Duplicate paper');
    }
    result.addAll(next);
  }
  return result;
}

class PaperPicker extends StatefulWidget {
  final AppState state;
  final String level;
  const PaperPicker(this.state, this.level, {super.key});
  @override
  State<PaperPicker> createState() => _Picker();
}

class _Picker extends State<PaperPicker> {
  late final bank = loadPaperBank();
  late String level = widget.level;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(trUi('نماذج كاملة')),
          actions: [ExamProgressButton(widget.state, level)]),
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
                    for (final l in ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'])
                      ChoiceChip(
                          label: Text(l),
                          selected: level == l,
                          onSelected: (_) => setState(() => level = l))
                  ]),
                  Text(trUi(
                      'الكتابة والتحدث بتقييم يدوي. أكمل كل المهام قبل تسجيل النتيجة.')),
                  for (final r
                      in ExamRules.available.where((r) => r.level == level))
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
  bool opening = false;
  Future<void> start(ExamPaper p) async {
    if (opening) return;
    opening = true;
    try {
      final raw = await ExamJournal.read();
      ExamSession? old;
      if (raw != null) {
        try {
          old = ExamSession.restore(p, raw);
          if (!old.timed) old = null;
        } catch (_) {
          old = null;
        }
        if (!mounted) return;
        final action = await showDialog<int>(
            context: context,
            builder: (ctx) => AlertDialog(
                    content: Text(old == null
                        ? trUi(
                            'توجد محاولة أخرى أو تالفة. بدء محاولة جديدة يمسحها.')
                        : trUi('استكمال المحاولة المحفوظة؟')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(trUi('إلغاء'))),
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, 0),
                          child: Text(trUi('مسح وبدء جديد'))),
                      if (old != null)
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, 1),
                            child: Text(trUi('استكمال')))
                    ]));
        if (action == null) return;
        if (action == 0) old = null;
      }
      if (!mounted) return;
      final run =
          old ?? ExamSession(p, true, DateTime.now().millisecondsSinceEpoch);
      await ExamJournal.save(run.encode());
      if (mounted) {
        await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => PaperScreen(p, widget.state, session: run)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(trUi('تعذر الحفظ، حاول مجددًا'))));
      }
    } finally {
      opening = false;
      if (mounted) setState(() {});
    }
  }

  Widget _entry(ExamPaper p) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('${p.number} · ${p.topic}', textDirection: TextDirection.ltr),
      leading: IconButton(
          tooltip: trUi('امتحان بوقت وحفظ تلقائي'),
          icon: const Icon(Icons.timer_outlined),
          onPressed: () => start(p)),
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
  final String? drill;
  final ExamSession? session;
  const PaperScreen(this.paper, this.state,
      {super.key, this.session, this.drill});
  @override
  State<PaperScreen> createState() => _PaperScreenState();
}

class _PaperScreenState extends State<PaperScreen> with WidgetsBindingObserver {
  ExamPaper get p => widget.paper;
  int get now => DateTime.now().millisecondsSinceEpoch;
  late final session = widget.session ?? ExamSession(p, false, now);
  int get step => session.step;
  bool get timed => session.timed;
  Map<String, String> get answers => session.answers;
  Set<String> get heard => session.heard;
  Set<int> get spoken => session.spoken;
  Map<String, num> get manual => session.manual;
  Timer? clock, pause;
  bool active = true, busy = false, expired = false;
  int op = 0, remaining = 0;
  String? storage;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    remaining = session.seconds(now);
    if (timed) {
      clock = Timer.periodic(const Duration(seconds: 1), (_) => tick());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          tick();
          auto();
        }
      });
    }
  }

  void interrupt() {
    op++;
    busy = false;
    pause?.cancel();
    TtsService().stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!active) {
      interrupt();
      persist();
    } else if (timed) {
      tick();
      auto();
    }
  }

  bool get live =>
      mounted && active && !expired && !done && step < p.blocks.length;
  Future<bool> persist() async {
    if (!timed || done || saving || expired) return true;
    try {
      await ExamJournal.save(session.encode());
      if (mounted && storage != null) setState(() => storage = null);
      return true;
    } catch (_) {
      if (mounted) setState(() => storage = trUi('تعذر الحفظ، حاول مجددًا'));
      return false;
    }
  }

  void change(VoidCallback fn) {
    if (!active || expired || saving || done) return;
    if (timed && step < p.blocks.length && session.seconds(now) == 0) {
      tick();
      return;
    }
    setState(fn);
    persist();
  }

  void tick() {
    if (!live) return;
    final left = session.seconds(now);
    if (left != remaining) setState(() => remaining = left);
    if (left > 0) return;
    if (p.blocks[step].split(' + ').every(ready)) {
      next();
      return;
    }
    interrupt();
    clock?.cancel();
    session.elapsed[p.blocks[step]] = session.duration ~/ 1000;
    setState(() => expired = true);
    finishExpired();
  }

  Future<void> finishExpired() async {
    if (saving || done) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await ExamJournal.append(session.report({...marks, 'Sprechen': null}));
      await ExamJournal.save(null);
      if (mounted) setState(() => done = true);
    } catch (_) {
      if (mounted) setState(() => error = trUi('تعذر الحفظ، حاول مجددًا'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void next() {
    if (!live) return;
    interrupt();
    setState(() {
      session.advance(now);
      remaining = session.seconds(now);
    });
    persist();
    auto();
  }

  void auto() {
    if (!timed || !live || busy || p.blocks[step] != 'Hören') return;
    for (final g in p.groups('Hören')) {
      if (session.canPlay(g)) {
        play(g);
        return;
      }
    }
  }

  Future<void> play(Map g, {bool slow = false}) async {
    if (!live || busy || !session.canPlay(g) || timed && slow) return;
    if (timed && session.seconds(now) == 0) {
      tick();
      return;
    }
    final token = ++op;
    setState(() => busy = true);
    final svc = TtsService();
    try {
      for (final (i, line) in (g['turns'] as List).indexed) {
        final epoch = svc.currentEpoch + 1;
        await svc
            .speak(line,
                speaker: i % 2,
                slow: slow,
                forceDeviceVoice: true,
                requirePlayback: true,
                awaitCompletion: true)
            .timeout(const Duration(minutes: 3));
        if (!live || token != op) return;
        if (epoch != svc.currentEpoch) throw StateError('interrupted');
      }
      final String title = g['title'];
      change(() {
        heard.add(title);
        session.plays.update(title, (v) => v + 1, ifAbsent: () => 1);
      });
      if (!live || token != op) return;
      if (timed) {
        pause = Timer(Duration(seconds: g['pause']), () {
          if (live && token == op) {
            setState(() => busy = false);
            auto();
          }
        });
      } else {
        setState(() => busy = false);
      }
    } catch (_) {
      if (!mounted || op != token) return;
      interrupt();
      setState(() {});
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(trUi('تعذر تشغيل الصوت'))));
    }
  }

  bool saving = false, done = false;
  String? error;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clock?.cancel();
    interrupt();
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
      await ExamJournal.append(session.report(marks));
      if (result == Verdict.passed &&
          !await widget.state.recordSimulation(p.rules, p.number, marks)) {
        throw StateError('save');
      }
      if (timed) await ExamJournal.save(null);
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
                onTap: () => change(() => answers[q] = o))
        ]));
  }

  Widget oral(String t) => OutlinedButton.icon(
      onPressed: () async {
        interrupt();
        await showDialog<void>(
            context: context,
            builder: (_) => PronunciationDrill(
                state: widget.state,
                level: p.rules.level,
                phrase: t,
                exam: true));
      },
      icon: const Icon(Icons.mic),
      label: Text(t));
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
        yield Text('${wordCount(answers[task] ?? "")} Wörter');
        yield Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: TextFormField(
                key: ValueKey(task),
                initialValue: answers[task],
                maxLength: 12000,
                minLines: 4,
                maxLines: 12,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                onChanged: (s) => change(() => answers[task] = s)));
      }
    } else if (skill == 'Sprechen' || skill == 'Vorbereitung') {
      final tasks = p.tasks('Sprechen');
      for (int i = 0; i < tasks.length; i++) {
        if (skill == 'Vorbereitung') {
          yield ListTile(title: Text(tasks[i]));
          continue;
        }
        if (!timed) yield oral(tasks[i]);
        yield CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tasks[i]),
            subtitle: Text(trUi('أديت المهمة شفهيًا')),
            value: spoken.contains(i),
            onChanged: (v) => change(() {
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
                      if (skill == 'Hören') ...[
                        Text(
                            "${g['genre']} · ${session.plays[title] ?? 0} / ${timed ? g['plays'] : '∞'}"),
                        OutlinedButton.icon(
                            icon: Icon(heard.contains(title)
                                ? Icons.replay
                                : Icons.headphones),
                            label: Text(title),
                            onPressed: busy || !session.canPlay(g)
                                ? null
                                : () => timed ? auto() : play(g)),
                        if (!timed) ...[
                          TextButton(
                              onPressed:
                                  busy ? null : () => play(g, slow: true),
                              child: const Text('Langsam')),
                          ExpansionTile(
                              title: const Text('Transkript'),
                              children: [Text(g['text'])])
                        ]
                      ] else if (skill == 'Lesen')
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
    final drill = widget.drill;
    if (drill != null) {
      return Scaffold(
          appBar: AppBar(title: Text(p.rules.name)),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            ...content(drill),
            if (drill == 'Schreiben')
              for (final t in p.tasks(drill))
                if ((answers[t] ?? '').trim().isNotEmpty)
                  WritingReview(widget.state, p.rules.level, t, answers[t]!,
                      key: ValueKey(answers[t])),
            if (p.objective.contains(drill) && ready(drill))
              for (final q in p.items(drill))
                ListTile(
                    title: Text(q['q']),
                    subtitle: Text("${answers[q['q']]} → ${q['ans']}"))
          ]));
    }
    final currentStep = step;
    final review = step == p.blocks.length;
    final block = review ? '' : p.blocks[step];
    final skills = block.split(' + ');
    final result = p.rules.evaluate(marks);
    if (expired) {
      return PopScope(
          canPop: done || (!saving && error != null),
          child: Scaffold(
              appBar: AppBar(),
              body: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(trUi('انتهى الوقت. المحاولة غير مكتملة.')),
                if (error != null)
                  TextButton(onPressed: finishExpired, child: Text(error!))
              ]))));
    }
    return PopScope(
        canPop: done,
        onPopInvokedWithResult: (popped, _) async {
          if (popped || saving || done) return;
          final leave = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                      content: Text(timed
                          ? trUi('المؤقت مستمر بعد الخروج.')
                          : trUi('الخروج يمسح إجابات المحاولة الحالية.')),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(trUi('إلغاء'))),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(trUi('خروج')))
                      ]));
          if (leave == true && await persist() && context.mounted && !saving) {
            Navigator.pop(context);
          }
        },
        child: Scaffold(
            appBar: AppBar(actions: [
              if (timed && !review)
                Text(
                    "${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}  ")
            ], title: Text('${p.rules.name} · ${p.number}')),
            body: SafeArea(
                child: ListView(
                    key: ValueKey(step),
                    padding: const EdgeInsets.all(14),
                    children: [
                  if (storage != null)
                    TextButton(onPressed: persist, child: Text(storage!)),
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
                                next();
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
                                : (v) => change(() => manual[k] = v),
                            onChanged: saving
                                ? null
                                : (v) => change(() => manual[k] = v))
                    ],
                    for (final t in p.tasks('Schreiben'))
                      WritingReview(
                          widget.state, p.rules.level, t, answers[t]!),
                    for (final t in p.tasks('Sprechen')) oral(t),
                    if (done)
                      for (final k in p.objective.where((k) => k != 'Lesen'))
                        for (final g in p.groups(k))
                          ExpansionTile(title: Text(g['title']), children: [
                            SelectableText(g['text']),
                            for (final q in g['items'])
                              ListTile(
                                  title: Text(q['q']),
                                  subtitle:
                                      Text("${answers[q['q']]} → ${q['ans']}"))
                          ]),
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
