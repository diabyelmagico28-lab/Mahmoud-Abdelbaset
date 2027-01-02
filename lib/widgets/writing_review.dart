import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../services/app_strings.dart';
import '../services/exam_coach.dart';
import '../services/gemini_service.dart';
import '../state/app_state.dart';
import 'ai_report.dart';

class WritingReview extends StatefulWidget {
  final AppState state;
  final String level, task, answer;
  const WritingReview(this.state, this.level, this.task, this.answer,
      {super.key});
  @override
  State<WritingReview> createState() => _WritingReviewState();
}

class _WritingReviewState extends State<WritingReview>
    with WidgetsBindingObserver {
  http.Client? pending;
  String? result;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void cancel() {
    final c = pending;
    pending = null;
    c?.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && pending != null) {
      cancel();
      setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cancel();
    super.dispose();
  }

  Future<void> send() async {
    if (pending != null) return;
    final c = http.Client();
    setState(() {
      pending = c;
      failed = false;
    });
    final state = widget.state;
    try {
      final advice = await ExamAdvice.request(c,
          key: state.geminiApiKey,
          model: state.geminiModel,
          task: widget.task,
          answer: widget.answer,
          level: widget.level,
          language: state.nativeLanguage);
      if (mounted && pending == c) result = advice.display(false);
    } catch (_) {
      if (mounted && pending == c) failed = true;
    } finally {
      c.close();
      if (mounted && pending == c) setState(() => pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!GeminiService.canUseAudio(
        widget.state.aiProviderMode, widget.state.geminiApiKey)) {
      return Text(trUi('التقييم الاختياري يحتاج مفتاح Gemini'));
    }
    return Column(children: [
      const Text('Aufgabe · Aufbau · Wortschatz · Grammatik (0–5)'),
      if (result != null) ...[
        SelectableText(result!),
        AiReportButton(
            text: result!, onHide: () => setState(() => result = null))
      ] else if (pending != null)
        const LinearProgressIndicator()
      else
        OutlinedButton(
            onPressed: send,
            child: Text(trUi('أرسل المهمة وإجابتي إلى Gemini لتقدير الكتابة'))),
      if (failed) Text(trUi('تعذر التقييم. إجابتك محفوظة في المحاولة.'))
    ]);
  }
}
