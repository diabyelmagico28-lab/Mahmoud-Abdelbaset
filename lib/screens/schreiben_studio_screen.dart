import 'package:flutter/material.dart';
import '../theme/dm_theme.dart';
import '../models/academic_models.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';
import '../widgets/exam_disclaimer.dart';

class SchreibenStudioScreen extends StatefulWidget {
  final AppState appState;

  const SchreibenStudioScreen({super.key, required this.appState});

  @override
  State<SchreibenStudioScreen> createState() => _SchreibenStudioScreenState();
}

class _SchreibenStudioScreenState extends State<SchreibenStudioScreen> {
  late String _level;
  int _taskIdx = 0;
  final TextEditingController _ctrl = TextEditingController();
  bool _showSample = false;
  bool _grading = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _level = widget.appState.activeLevel;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  List<SchreibenTask> get _tasks {
    final all = widget.appState.extraData?.schreibenTasks ?? [];
    final filt = all.where((t) => t.level == _level).toList();
    return filt.isNotEmpty ? filt : all;
  }

  int get _wordCount => _ctrl.text.trim().isEmpty ? 0 : _ctrl.text.trim().split(RegExp(r'\s+')).length;

  void _insertRedemittel(String phrase) {
    final cur = _ctrl.text;
    final spacer = cur.isNotEmpty && !cur.endsWith(' ') && !cur.endsWith('\n') ? ' ' : '';
    _ctrl.text = '$cur$spacer$phrase ';
    _ctrl.selection = TextSelection.collapsed(offset: _ctrl.text.length);
    setState(() {});
  }

  Future<void> _gradeWithAi(SchreibenTask task) async {
    if (_ctrl.text.trim().isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف Gemini أو Groq أو OpenRouter API Key في الإعدادات لتصحيح الكتابة.'))),
      );
      return;
    }
    setState(() {
      _grading = true;
      _feedback = null;
    });
    final prompt = trUiFmt('قيّم هذه الرسالة الألمانية لامتحان DeutschMeister مستوى {0}.\nالمطلوب: {1}\nالنقاط المطلوبة: {2}\n\nنص الطالب:\n{3}\n\nأعطني تقييماً منظماً يشمل:\n1. الدرجة من 25 مقسّمة على معايير DeutschMeister الأربعة:\n   - إتمام النقاط (Aufgabenerfüllung / 7)\n   - الترابط والتنظيم (Kohärenz / 6)\n   - المفردات (Wortschatz / 6)\n   - القواعد والإملاء (Strukturen / 6)\n2. قائمة واضحة بالأخطاء وتصحيحها.\n3. نسخة محسّنة وطبيعية جداً مناسبة لمستوى {0}.', [task.level, task.promptDe, task.pointsDe.join(' / '), _ctrl.text.trim()]);
    try {
      final res = await widget.appState.askAi(
        mode: GeminiTutorMode.writing,
        levelOverride: task.level,
        lessonContext: trUiFmt('تصحيح Schreiben ({0} - {1})', [task.level, task.typeDe]),
        userText: prompt,
      );
      widget.appState.addXp(40, addMinutes: 4);
      if (!mounted) return;
      setState(() => _feedback = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _feedback = trUiFmt('تعذر التصحيح: {0}', [e]));
    } finally {
      if (mounted) setState(() => _grading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    final task = tasks.isNotEmpty ? tasks[_taskIdx % tasks.length] : null;

    return Scaffold(
      appBar: AppBar(title: Text(trUi('استوديو الكتابة وجمل الامتحان (Schreiben)'))),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(14),
        children: [
          const ExamDisclaimer(),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            children: ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((l) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ChoiceChip(
                    label: Text(l),
                    selected: _level == l,
                    onSelected: (_) => setState(() {
                      _level = l;
                      _taskIdx = 0;
                      _ctrl.clear();
                      _showSample = false;
                      _feedback = null;
                    }),
                  ),
                )).toList(),
          ),
          if (tasks.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: tasks.asMap().entries.map((e) => FilterChip(
                    label: Text('${e.key + 1}. ${e.value.typeDe}'),
                    selected: _taskIdx % tasks.length == e.key,
                    onSelected: (_) => setState(() {
                      _taskIdx = e.key;
                      _ctrl.clear();
                      _showSample = false;
                      _feedback = null;
                    }),
                  )).toList(),
            ),
          ],
          const SizedBox(height: 10),
          if (task != null) ...[
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${task.level} • ${task.titleAr}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    GermanText(task.promptDe, style: const TextStyle(fontSize: 14, height: 1.5)),
                    const SizedBox(height: 6),
                    Text(task.promptAr, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                    const SizedBox(height: 10),
                    Text(trUi('النقاط الإلزامية في الامتحان:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    ...task.pointsDe.map((p) => Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(children: [const Icon(Icons.check_circle_outline, size: 16, color: Colors.teal), const SizedBox(width: 6), Expanded(child: GermanText(p, style: const TextStyle(fontSize: 13.5)))]),
                        )),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(trUi('✨ جمل جاهزة عالية الدرجة (Redemittel) — اضغط لإدراجها:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            const SizedBox(height: 6),
            ...task.redemittel.map((r) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: GermanText(r.de, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: Text(r.ar, style: const TextStyle(fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(icon: const Icon(Icons.volume_up_rounded, size: 19), onPressed: () => TtsService().speak(r.de)),
                        IconButton(icon: const Icon(Icons.add_circle_outline, color: Colors.teal), onPressed: () => _insertRedemittel(r.de)),
                      ],
                    ),
                  ),
                )),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(trUi('إجابتك بالألمانية:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                Chip(
                  label: Text(trUiFmt('{0} / {1} كلمة', [_wordCount, task.minWords])),
                  backgroundColor: _wordCount >= task.minWords ? Colors.green.withOpacity(0.18) : null,
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _ctrl,
              maxLines: 8,
              textDirection: TextDirection.ltr,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Schreiben Sie hier Ihren Text...',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              alignment: WrapAlignment.center,
              children: ['ä', 'ö', 'ü', 'ß', 'Ä', 'Ö', 'Ü'].map((ch) => ActionChip(
                    label: Text(ch, style: const TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      final t = _ctrl.text;
                      final sel = _ctrl.selection;
                      final p = sel.isValid ? sel.start : t.length;
                      _ctrl.value = TextEditingValue(text: t.substring(0, p) + ch + t.substring(p), selection: TextSelection.collapsed(offset: p + 1));
                      setState(() {});
                    },
                  )).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _grading ? null : () => _gradeWithAi(task),
                    icon: _grading
                        ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.auto_awesome_rounded),
                    label: Text(trUi('تقييم DeutschMeister بالدرجات (/25)')),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () => setState(() => _showSample = !_showSample),
                  child: Text(_showSample ? trUi('إخفاء النموذج') : trUi('إجابة نموذجية')),
                ),
              ],
            ),
            if (_showSample && task.sampleDe.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.teal.withOpacity(0.08),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(trUi('📝 إجابة نموذجية (Musterlösung)'), style: TextStyle(fontWeight: FontWeight.bold)),
                          const Spacer(),
                          IconButton(icon: const Icon(Icons.volume_up_rounded), onPressed: () => TtsService().speak(task.sampleDe)),
                        ],
                      ),
                      GermanText(task.sampleDe, style: const TextStyle(fontSize: 14, height: 1.55)),
                    ],
                  ),
                ),
              ),
            ],
            if (_feedback != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.indigo.withOpacity(0.08),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SelectableText(_feedback!, style: const TextStyle(fontSize: 14, height: 1.55)), AiReportButton(text: _feedback!)]),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
