import '../services/plus_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_strings.dart';
import '../services/tts_service.dart';
import '../services/exam_session.dart';

class PlusCourse extends StatefulWidget {
  const PlusCourse({super.key});
  @override
  State<PlusCourse> createState() => _PlusCourseState();
}

class _PlusCourseState extends State<PlusCourse> {
  String level = 'A1';
  late final bank = load();
  late final SharedPreferences prefs;
  Future<Map> load() async {
    prefs = await SharedPreferences.getInstance();
    final v = await rootBundle.load('assets/exams/plus.json');
    return jsonDecode(
            utf8.decode(v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes)))
        as Map;
  }

  Widget? progress(String kind, int start) {
    try {
      final scores = [
        for (int mode = 0; mode < (kind == 'words' ? 3 : 1); mode++)
          PlusProgress.best(prefs, PlusProgress.id(level, kind, start, mode))
      ];
      if (scores.every((s) => s == null)) return null;
      return Text(
          'Beste Ergebnisse · ${scores.map((s) => s == null ? "–" : "$s %").join(" / ")}');
    } catch (_) {
      return Text(trUi('تعذر تحميل النماذج'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(trUi('قصص وتدريبات إضافية'))),
      body: FutureBuilder<Map>(
          future: bank,
          builder: (context, s) {
            if (s.hasError) {
              return Center(child: Text(trUi('تعذر تحميل النماذج')));
            }
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final m = s.data![level];
            return Directionality(
                textDirection: TextDirection.ltr,
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Wrap(children: [
                    for (final l in s.data!.keys)
                      ChoiceChip(
                          label: Text(l),
                          selected: l == level,
                          onSelected: (_) => setState(() => level = l))
                  ]),
                  Text(switch (level) {
                    'A1' => 'Verb an Position zwei · Heute kaufe ich Brot.',
                    'A2' =>
                      'Im Nebensatz steht das konjugierte Verb am Ende. Ich bleibe, weil es regnet.',
                    'B1' => 'Irreale Bedingung · Hätte ich Zeit, käme ich mit.',
                    'B2' =>
                      'Passiv mit Modalverb · Der Antrag muss geprüft werden.',
                    'C1' =>
                      'Indirekte Rede · Die Leitung erklärt, die Lage sei stabil. Mit dem Konjunktiv I gibt man eine Aussage wieder, ohne sie sich zu eigen zu machen.',
                    _ =>
                      'Konzession · Mag der Befund auch plausibel wirken, er bleibt vorläufig. Die vorangestellte Einräumung bereitet eine Einschränkung vor.'
                  }),
                  for (final (k, title) in [
                    ('stories', 'Kurzgeschichten'),
                    ('tests', 'Kurztests'),
                    ('words', 'Wortformen im Kontext'),
                    ('verbs', 'Verbformen')
                  ])
                    ExpansionTile(
                        key: ValueKey('$level$k'),
                        title: Text('$title · ${m[k].length}'),
                        children: [
                          for (int i = 0;
                              i < m[k].length;
                              i += k == 'stories' || k == 'tests' ? 1 : 10)
                            ListTile(
                                title: Text(k == 'stories'
                                    ? m[k][i][0]
                                    : k == 'tests'
                                        ? '$level · ${i + 1}'
                                        : '${i + 1} – ${min<int>(m[k].length, i + 10)} · ${m[k][i][0]}'),
                                subtitle: progress(k, i),
                                onTap: () async {
                                  await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) => _SetPage(
                                              level,
                                              i,
                                              title,
                                              k,
                                              (m[k] as List)
                                                  .skip(i)
                                                  .take(k == 'stories' ||
                                                          k == 'tests'
                                                      ? 1
                                                      : 10)
                                                  .toList())));
                                  if (mounted) setState(() {});
                                })
                        ])
                ]));
          }));
}

class _SetPage extends StatefulWidget {
  final String title, kind, level;
  final int start;
  final List rows;
  const _SetPage(this.level, this.start, this.title, this.kind, this.rows);
  @override
  State<_SetPage> createState() => _SetState();
}

class _SetState extends State<_SetPage> with WidgetsBindingObserver {
  final responses = <int, String>{};
  final checked = <int>{};
  final seed = Random().nextInt(1000000);
  int mode = 0;
  String writing = '';
  bool heard = false,
      playing = false,
      saving = false,
      saved = false,
      spoken = false;
  int operation = 0;
  String? error;
  final essay = TextEditingController();
  bool get testMode => widget.kind == 'tests';
  Future<void> finish() async {
    if (saving || saved) return;
    final row = widget.rows.first;
    final story = widget.kind == 'stories';
    final answers = <String>[
      if (testMode) ...[
        row[2],
        row[6]
      ] else if (story) ...[
        row[3],
        if (row.length == 12) row[8]
      ] else
        for (final item in widget.rows) item[widget.kind == 'words' ? 0 : 1]
    ];
    if (testMode && (!heard || !spoken) ||
        ((testMode || story && row.length == 12) && writing.trim().isEmpty) ||
        answers.indexed.any((e) =>
            !responses.containsKey(e.$1) ||
            !story && !testMode && !checked.contains(e.$1))) {
      setState(() => error = 'Bitte alle Aufgaben bearbeiten und prüfen.');
      return;
    }
    final correct =
        answers.indexed.where((e) => responses[e.$1] == e.$2).length;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await PlusProgress.record(
          PlusProgress.id(widget.level, widget.kind, widget.start, mode),
          correct,
          answers.length);
      if (mounted) setState(() => saved = true);
    } catch (_) {
      if (mounted) setState(() => error = trUi('تعذر الحفظ، حاول مجددًا'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      operation++;
      TtsService().stop();
      if (playing) setState(() => playing = false);
    }
  }

  @override
  void dispose() {
    essay.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    TtsService().stop();
    super.dispose();
  }

  Widget listen(String text) => OutlinedButton.icon(
      icon: const Icon(Icons.headphones),
      label: const Text('Hören'),
      onPressed: playing
          ? null
          : () async {
              final token = ++operation;
              final service = TtsService();
              final epoch = service.currentEpoch + 1;
              setState(() => playing = true);
              try {
                await service
                    .speak(text,
                        forceDeviceVoice: true,
                        requirePlayback: true,
                        awaitCompletion: true)
                    .timeout(const Duration(minutes: 3));
                if (!mounted || token != operation) return;
                if (epoch != service.currentEpoch)
                  throw StateError('Interrupted');
                if (testMode) setState(() => heard = true);
              } catch (_) {
                if (mounted && token == operation) {
                  if (epoch == service.currentEpoch) service.stop();
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(trUi('تعذر تشغيل الصوت'))));
                }
              } finally {
                if (mounted && token == operation)
                  setState(() => playing = false);
              }
            });
  Widget choice(int i, String question, String answer, String other) =>
      Column(children: [
        Text(question),
        for (final option in ([answer, other]..shuffle(Random(seed + i))))
          ListTile(
              title: Text(option),
              leading: Icon(responses[i] == option
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              onTap: responses.containsKey(i)
                  ? null
                  : () => setState(() => responses[i] = option)),
        if (responses[i] != null)
          Text(responses[i] == answer ? '✓' : '✗ · $answer')
      ]);
  Widget input(int i, List row) {
    final word = widget.kind == 'words';
    final String answer = word ? row[0] : row[1];
    final String sentence = row[1];
    final chars = answer.split('')..shuffle(Random(seed + i));
    if (chars.join() == answer) chars.add(chars.removeAt(0));
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              if (!word)
                Text(row[0])
              else ...[
                Text(sentence.replaceFirst(answer, '____')),
                if (mode == 0)
                  Text(chars.join(' · '))
                else
                  listen(mode == 1 ? answer : sentence)
              ],
              TextField(
                  key: ValueKey('$mode-$i'),
                  controller:
                      fields.putIfAbsent(i, () => TextEditingController()),
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (v) {
                    responses[i] = v.trim();
                    if (checked.remove(i)) setState(() => saved = false);
                  }),
              TextButton(
                  onPressed: () => setState(() => checked.add(i)),
                  child: const Text('Prüfen')),
              if (checked.contains(i))
                Text(responses[i] == answer ? '✓ $answer' : '✗ · $answer'),
            ])));
  }

  final fields = <int, TextEditingController>{};
  @override
  Widget build(BuildContext context) {
    final r = widget.rows.first;
    return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Directionality(
            textDirection: TextDirection.ltr,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (widget.kind == 'stories') ...[
                Text(r[0], style: Theme.of(context).textTheme.titleLarge),
                Text(r[1]),
                listen(r[1]),
                choice(0, r[2], r[3], r[4]),
                if (r.length == 12 && responses.containsKey(0)) ...[
                  const Divider(),
                  Text(r[5], style: Theme.of(context).textTheme.titleLarge),
                  Text(r[6]),
                  choice(1, r[7], r[8], r[9]),
                  if (responses.containsKey(1)) ...[
                    Text(r[10]),
                    TextField(
                        controller: essay,
                        minLines: 3,
                        maxLines: 10,
                        onChanged: (v) => setState(() => writing = v)),
                    Text('${wordCount(writing)} Wörter'),
                    if (writing.trim().isNotEmpty)
                      ExpansionTile(
                          title: const Text('Beispielantwort'),
                          children: [SelectableText(r[11]), listen(r[11])])
                  ]
                ]
              ] else if (widget.kind == 'tests') ...[
                Text(r[0]),
                choice(0, r[1], r[2], r[3]),
                listen(r[4]),
                if (heard) choice(1, r[5], r[6], r[7]),
                if (responses.containsKey(1)) Text(r[4]),
                if (responses.length == 2)
                  Text(
                      'Lesen + Hören · ${(responses[0] == r[2] ? 1 : 0) + (responses[1] == r[6] ? 1 : 0)} / 2'),
                Text('Schreiben · ${r[8]}'),
                TextField(
                    controller: essay,
                    minLines: 3,
                    maxLines: 10,
                    onChanged: (s) => setState(() => writing = s)),
                Text('${wordCount(writing)} Wörter'),
                Text('Sprechen · ${r[9]}'),
                CheckboxListTile(
                    title: Text(trUi('أديت المهمة شفهيًا')),
                    value: spoken,
                    onChanged: saved || saving
                        ? null
                        : (v) => setState(() => spoken = v == true)),
                const Text(
                    'Selbstkontrolle · Aufgabe erfüllt? Verständlich? Passender Wortschatz?')
              ] else ...[
                if (widget.kind == 'words')
                  Wrap(children: [
                    for (final (i, m) in [
                      'Buchstabensalat',
                      'Wortdiktat',
                      'Satz hören'
                    ].indexed)
                      ChoiceChip(
                          label: Text(m),
                          selected: mode == i,
                          onSelected: saving
                              ? null
                              : (_) {
                                  if (i == mode) return;
                                  operation++;
                                  playing = false;
                                  saved = false;
                                  error = null;
                                  TtsService().stop();
                                  setState(() {
                                    mode = i;
                                    responses.clear();
                                    checked.clear();
                                    for (final c in fields.values) {
                                      c.clear();
                                    }
                                  });
                                })
                  ]),
                for (final (i, row) in widget.rows.indexed) input(i, row)
              ],
              if (error != null) Text(error!),
              FilledButton(
                  onPressed: saving || saved ? null : finish,
                  child: Text(saved ? 'Gespeichert ✓' : 'Ergebnis speichern')),
              const Text(
                  'Nur die beste Punktzahl der automatisch geprüften Aufgaben wird gespeichert.')
            ])));
  }
}
