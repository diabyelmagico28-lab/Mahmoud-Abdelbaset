import 'dart:math';
import 'package:flutter/material.dart';
import '../models/academic_models.dart';
import '../services/gemini_service.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../widgets/ai_report.dart';

class PictureDescriptionScreen extends StatefulWidget {
  final AppState appState;

  const PictureDescriptionScreen({super.key, required this.appState});

  @override
  State<PictureDescriptionScreen> createState() => _PictureDescriptionScreenState();
}

class _PictureDescriptionScreenState extends State<PictureDescriptionScreen> {
  PictureScene? _scene;
  String _selectedLevel = 'ALL';
  final TextEditingController _ctrl = TextEditingController();
  bool _listening = false;
  bool _checking = false;
  bool _showModel = false;
  String? _geminiFeedback;

  @override
  void initState() {
    super.initState();
    _pickNextScene();
  }

  @override
  void dispose() {
    SpeechService().stopListening();
    TtsService().stop();
    _ctrl.dispose();
    super.dispose();
  }

  void _pickNextScene() {
    final all = widget.appState.pictureScenes;
    if (all.isEmpty) return;
    final pool = _selectedLevel == 'ALL'
        ? all
        : all.where((s) => s.level == _selectedLevel).toList();
    final source = pool.isEmpty ? all : pool;
    var unseen = source.where((s) => !widget.appState.seenSceneIds.contains(s.id) && s.id != _scene?.id).toList();
    if (unseen.isEmpty) {
      if (_selectedLevel == 'ALL') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.appState.resetSeenScenes();
        });
      }
      unseen = source.where((s) => s.id != _scene?.id).toList();
      if (unseen.isEmpty) unseen = List<PictureScene>.from(source);
    }
    unseen.shuffle(Random());
    setState(() {
      _scene = unseen.first;
      _ctrl.clear();
      _geminiFeedback = null;
      _showModel = false;
    });
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listening = false);
      return;
    }
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('تأكد من صلاحية الميكروفون على جهازك.'))),
      );
      return;
    }
    setState(() => _listening = true);
    await SpeechService().startListening(
      onResult: (text, isFinal) {
        if (!mounted) return;
        setState(() {
          _ctrl.text = text;
          if (isFinal) _listening = false;
        });
      },
    );
  }

  Future<void> _evaluateWithGemini() async {
    final scene = _scene;
    final userDesc = _ctrl.text.trim();
    if (scene == null || userDesc.isEmpty) return;
    if (!widget.appState.hasAnyAiKey) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trUi('أضف مفتاح Gemini أو Groq أو OpenRouter في الإعدادات لتقييم وصفك للصورة.'))),
      );
      return;
    }
    setState(() => _checking = true);
    try {
      final lvl = _selectedLevel == 'ALL' ? scene.level : _selectedLevel;
      final prompt = trUiFmt('أنت ممتحن لغة ألمانية لتدريب وصف الصور (Bildbeschreibung) لمستوى {0}.\nالمشهد الحقيقي في الصورة: {1} — {2}\nوصف الطالب للصورة بالألمانية:\n"{3}"\n\nالمطلوب منك:\n1. تقييم من 100 ورسالة تشجيعية قصيرة.\n2. تصحيح الأخطاء اللغوية (القواعد، الأدوات، ترتيب الكلمات) وشرحها باختصار.\n3. تقديم "الصيغة الأفضل والأكثر طبيعية (Musterlösung)" لوصف هذه الصورة بمستوى {0} في 3 إلى 4 جمل ألمانية ممتازة.', [lvl, scene.titleDe, scene.sceneContextDe, userDesc]);

      final reply = await widget.appState.askAi(
        mode: GeminiTutorMode.writing,
        levelOverride: lvl,
        userText: prompt,
      );
      if (!mounted) return;
      setState(() => _geminiFeedback = reply);
      SoundService().playLevelUp();
      await widget.appState.markSceneSeen(scene.id);
      await widget.appState.addXp(45, addMinutes: 3);
    } catch (e) {
      if (mounted) {
        setState(() => _geminiFeedback = '⚠️ ${e.toString().replaceFirst('Exception: ', '')}');
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    final total = widget.appState.pictureScenes.length;
    final done = widget.appState.seenSceneIds.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('وصف الصور بالصوت (Bildbeschreibung)')),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Center(child: Chip(label: Text('$done / $total'))),
          ),
        ],
      ),
      body: scene == null
          ? Center(child: Text(trUi('لا توجد أسئلة.')))
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final opt in [
                        {'k': 'ALL', 'label': trUiFmt('عشوائي 🎲 ({0})', [total])},
                        {'k': 'A1', 'label': 'A1'},
                        {'k': 'A2', 'label': 'A2'},
                        {'k': 'B1', 'label': 'B1'},
                        {'k': 'B2', 'label': 'B2'},
                      ])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(opt['label']!),
                            selected: _selectedLevel == opt['k'],
                            onSelected: (_) {
                              if (_selectedLevel != opt['k']) {
                                _selectedLevel = opt['k']!;
                                _pickNextScene();
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    scene.imageAsset,
                    height: 215,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 215,
                      color: DmTheme.subtleSurface(context),
                      alignment: Alignment.center,
                      child: Icon(Icons.image_not_supported_outlined, size: 48, color: DmTheme.mutedText(context)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Chip(label: Text(scene.level, style: TextStyle(color: ArticleColors.levelColor(scene.level), fontWeight: FontWeight.bold))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GermanText(scene.titleDe, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          Text(scene.titleAr, style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context))),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _pickNextScene,
                      icon: const Icon(Icons.shuffle, size: 18),
                      label: Text(trUi('صورة أخرى')),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(trUi('كلمات مساعدة يمكنك استخدامها:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 6),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: scene.keyVocab
                        .map((k) => ActionChip(
                              label: Text(k, style: const TextStyle(fontSize: 12.5)),
                              onPressed: () => TtsService().speak(k),
                            ))
                        .toList(),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _toggleMic,
                        icon: Icon(_listening ? Icons.stop : Icons.mic_rounded, color: _listening ? Colors.red : null),
                        label: Text(_listening ? trUi('إيقاف الميكروفون...') : trUi('اوصف الصورة بصوتك بالألماني')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: TextField(
                    controller: _ctrl,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: trUi('Auf dem Bild sieht man ... (تحدث بالميكروفون أو اكتب هنا)'),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _checking ? null : _evaluateWithGemini,
                        icon: _checking
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.auto_awesome),
                        label: Text(trUi('تصحيح وتقييم Gemini')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () => setState(() => _showModel = !_showModel),
                      child: Text(_showModel ? trUi('إخفاء النموذج') : trUi('نموذج جاهز')),
                    ),
                  ],
                ),
                if (_showModel) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Colors.green.withOpacity(0.1),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(trUi('وصف نموذجي (Musterlösung):'), style: TextStyle(fontWeight: FontWeight.bold)),
                              IconButton(
                                icon: const Icon(Icons.volume_up_rounded),
                                onPressed: () => TtsService().speak(scene.sampleAnswerDe),
                              ),
                            ],
                          ),
                          GermanText(scene.sampleAnswerDe, style: const TextStyle(fontSize: 15, height: 1.45)),
                        ],
                      ),
                    ),
                  ),
                ],
                if (_geminiFeedback != null) ...[
                  const SizedBox(height: 14),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(trUi('تقييم ونصيحة Gemini:'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                              IconButton(
                                tooltip: trUi('استمع للنطق'),
                                icon: const Icon(Icons.volume_up_rounded),
                                onPressed: () => TtsService().speakBilingual(_geminiFeedback!, forceDeviceVoice: true),
                              ),
                            ],
                          ),
                          SelectableText(_geminiFeedback!, style: const TextStyle(fontSize: 14.5, height: 1.55)),
                          AiReportButton(text: _geminiFeedback!),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
