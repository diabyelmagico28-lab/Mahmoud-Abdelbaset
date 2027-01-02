import '../widgets/live_teacher_call_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/gemini_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';

class AiWritingProScreen extends StatefulWidget {
  final AppState appState;

  const AiWritingProScreen({super.key, required this.appState});

  @override
  State<AiWritingProScreen> createState() => _AiWritingProScreenState();
}

class _AiWritingProScreenState extends State<AiWritingProScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  final TextEditingController _letterCtrl = TextEditingController();
  final TextEditingController _toneCtrl = TextEditingController();
  final TextEditingController _nativeCtrl = TextEditingController();

  bool _busy = false;
  String? _letterRes;
  String? _toneRes;
  String? _nativeRes;
  String? _storyRes;

  static const String _sampleLetter =
      'Sehr geehrter Herr Abdelbaset, wir bitten Sie, bis zum 28. des Monats eine aktuelle Meldebescheinigung sowie Ihren Arbeitsvertrag einzureichen. Sollten die Unterlagen nicht fristgerecht eingehen, kann Ihr Antrag leider nicht weiter bearbeitet werden. Mit freundlichen Grüßen, Ihre Krankenkasse.';

  @override
  void dispose() {
    _callCtrl.dispose();
    _letterCtrl.dispose();
    _toneCtrl.dispose();
    _nativeCtrl.dispose();
    TtsService().stop();
    super.dispose();
  }

  Future<void> _runAi(String prompt, void Function(String) onDone) async {
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter المجاني في الإعدادات.'))));
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await widget.appState.askAi(mode: GeminiTutorMode.writing, userText: prompt);
      widget.appState.addXp(25, addMinutes: 2);
      if (mounted) setState(() => onDone(res));
    } catch (e) {
      if (mounted) setState(() => onDone('⚠️ $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _resultCard(String? text) {
    if (text == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(trUi('✨ النتيجة:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const Spacer(),
                IconButton(
                  tooltip: trUi('استمع للألماني'),
                  icon: const Icon(Icons.volume_up_rounded, size: 20),
                  onPressed: () => TtsService().speak(GeminiService.extractGermanOnly(text)),
                ),
                IconButton(
                  tooltip: trUi('نسخ'),
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تم النسخ!'))));
                  },
                ),
              ],
            ),
            SelectableText(text, style: const TextStyle(height: 1.55)),
            AiReportButton(text: text),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recentWords = widget.appState.customSrsVocab.isNotEmpty
        ? widget.appState.customSrsVocab.take(8).map((v) => v.word).toList()
        : widget.appState.allVocab.where((v) => v.level == widget.appState.activeLevel).take(8).map((v) => '${v.article} ${v.word}'.trim()).toList();

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trUi('استوديو الكتابة والخطابات الذكي')),
          actions: [LiveTeacherCallAction(controller: _callCtrl)],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: trUi('قارئ الخطابات الرسمية')),
              Tab(text: trUi('محوّل Du ↔ Sie ↔ B2')),
              Tab(text: trUi('مقارنة الألماني الأصلي')),
              Tab(text: trUi('قصة كلماتك اليومية')),
            ],
          ),
        ),
        body: LiveTeacherCallHost(
          appState: widget.appState,
          controller: _callCtrl,
          contextProvider: () => trUi('استوديو الكتابة والخطابات الذكي: تحليل الخطابات الرسمية الألمانية، التحويل بين صيغ Du و Sie و B2، وتطوير الجمل لتصبح طبيعية.'),
          child: TabBarView(
          children: [
            // TAB 1: Bureaucracy Letter Helper (#11)
            ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('الصق نص أي جواب رسمي ألماني (تأمين، سكن، Jobcenter، ضرائب) لنلخصه ونستخرج الموعد النهائي ونكتب الرد:'), style: TextStyle(fontSize: 13.5, height: 1.4)),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _letterCtrl.text = _sampleLetter),
                    icon: const Icon(Icons.description_outlined, size: 18),
                    label: Text(trUi('جرّب بخطاب تأمين ألماني جاهز')),
                  ),
                ),
                TextField(
                  controller: _letterCtrl,
                  maxLines: 5,
                  textDirection: TextDirection.ltr,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(hintText: trUi('الصق نص الخطاب الألماني هنا...'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy || _letterCtrl.text.trim().isEmpty
                      ? null
                      : () => _runAi(
                            trUiFmt('حلّل الخطاب الرسمي الألماني التالي:\n"{0}"\n\nالمطلوب في 3 نقاط واضحة:\n1) ملخص بسيط بالعربية المصرية: ماذا يريدون بالضبط؟\n2) الموعد النهائي (Frist / Deadline) والمستندات المطلوبة.\n3) مسودة رد رسمي ألماني مهذب وجاهز للإرسال.', [_letterCtrl.text.trim()]),
                            (r) => _letterRes = r,
                          ),
                  icon: const Icon(Icons.mark_email_read_rounded),
                  label: Text(trUi('تحليل الخطاب + كتابة الرد الرسمي')),
                ),
                _resultCard(_letterRes),
              ],
            ),

            // TAB 2: Tone Switcher Du <-> Sie <-> B2 (#12)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('اكتب أي جملة أو رسالة بالألماني (حتى لو بسيطة أو مكسّرة) وسنحوّلها لـ 3 مستويات:'), style: TextStyle(fontSize: 13.5)),
                const SizedBox(height: 10),
                TextField(
                  controller: _toneCtrl,
                  maxLines: 4,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(hintText: trUi('مثال: Ich kann morgen nicht kommen, ich bin krank.'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final t = _toneCtrl.text.trim();
                          if (t.isEmpty) return;
                          _runAi(
                            trUiFmt('حوّل الرسالة الألمانية التالية إلى 3 أساليب مختلفة:\n"{0}"\n1) أسلوب ودي لصديق (Du / Umgangssprache)\n2) أسلوب رسمي للعمل (Sie / Höflich)\n3) أسلوب احترافي متقدم لمستوى B2/C1\nمع سطر عربي يشرح أهم الفرق بين النسخ.', [t]),
                            (r) => _toneRes = r,
                          );
                        },
                  icon: const Icon(Icons.tune_rounded),
                  label: Text(trUi('حوّل إلى Du ↔ Sie ↔ B2 Pro')),
                ),
                _resultCard(_toneRes),
              ],
            ),

            // TAB 3: Native vs Learner Upgrade (#14)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('اكتب جملتك بالألماني وشوف الفرق بين "ألماني الكتب" و"الألماني الطبيعي اللي بيتقال في الشارع":'), style: TextStyle(fontSize: 13.5)),
                const SizedBox(height: 10),
                TextField(
                  controller: _nativeCtrl,
                  maxLines: 4,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(hintText: trUi('اكتب جملتك أو فقرتك هنا...'), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          final t = _nativeCtrl.text.trim();
                          if (t.isEmpty) return;
                          _runAi(
                            trUiFmt('قارن النص الألماني التالي للطالب:\n"{0}"\n\nاعرض النتيجة بوضوح في قسمين:\n✅ النسخة المصححة نحوياً (مع تصحيح الأخطاء)\n🇩🇪 كيف يقولها ألماني أصلي بشكل طبيعي 100% (Native Upgrade)\n💡 نصيحة سريعة بالعربية لماذا صيغة الألماني الأصلي أفضل.', [t]),
                            (r) => _nativeRes = r,
                          );
                        },
                  icon: const Icon(Icons.compare_arrows_rounded),
                  label: Text(trUi('قارن كلامي بكلام الألماني الأصلي')),
                ),
                _resultCard(_nativeRes),
              ],
            ),

            // TAB 4: Daily AI Micro-Story from Your Words (#9)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(trUi('قصة قصيرة ومضحكة تدمج أحدث كلماتك اليومية عشان مستحيل تنساها:'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: recentWords.map((w) => Chip(label: Text(w, textDirection: TextDirection.ltr))).toList(),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _runAi(
                            trUiFmt('ألّف قصة ألمانية قصيرة جداً ومضحكة لمستوى {0} (في 6 جمل فقط) تدمج فيها هذه الكلمات بوضوح: {1}.\nاعرض القصة بالألمانية ثم ترجمتها بالعربية المصرية.', [widget.appState.activeLevel, recentWords.join(', ')]),
                            (r) => _storyRes = r,
                          ),
                  icon: const Icon(Icons.auto_stories_rounded),
                  label: Text(trUi('✨ ألّف قصة اليوم من كلماتي')),
                ),
                _resultCard(_storyRes),
              ],
            ),
          ],
        ),
        ),
      ),
    );
  }
}
