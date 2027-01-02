import '../widgets/live_teacher_call_bar.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/sound_service.dart';
import '../services/speech_service.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class ArabicAccentCoachScreen extends StatefulWidget {
  final AppState appState;

  const ArabicAccentCoachScreen({super.key, required this.appState});

  @override
  State<ArabicAccentCoachScreen> createState() => _ArabicAccentCoachScreenState();
}

class _ArabicAccentCoachScreenState extends State<ArabicAccentCoachScreen> {
  final LiveTeacherCallController _callCtrl = LiveTeacherCallController();
  List<Map<String, dynamic>> _drills = [];
  int _idx = 0;
  bool _listening = false;
  String _spoken = '';
  int? _score;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context)) {
      _listening = false;
    }
  }

  @override
  void dispose() {
    SpeechService().stopListening();
    TtsService().stop();
    _callCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final raw = await CurriculumRepository.loadLocalizedDataAsset('batch2_v52.json', lang: AppStrings.currentLang);
    final d = jsonDecode(raw) as Map<String, dynamic>;
    if (!mounted) return;
    setState(() => _drills = (d['accentDrills'] as List<dynamic>).cast<Map<String, dynamic>>());
  }

  Future<void> _toggleMic(String target) async {
    if (_listening) {
      await SpeechService().stopListening();
      if (!mounted) return;
      setState(() => _listening = false);
      if (_spoken.trim().isNotEmpty) _grade(target, _spoken);
      return;
    }
    final ok = await SpeechService().init();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trUi('تأكد من صلاحية الميكروفون.'))));
      return;
    }
    setState(() { _listening = true; _spoken = ''; _score = null; });
    await SpeechService().startListening(
      localeId: 'de_DE',
      listenFor: const Duration(seconds: 40),
      pauseFor: const Duration(seconds: 6),
      onResult: (txt, isFinal) {
        if (!mounted) return;
        setState(() => _spoken = txt);
        if (isFinal) {
          setState(() => _listening = false);
          if (txt.trim().isNotEmpty) _grade(target, txt);
        }
      },
    );
  }

  void _grade(String target, String spoken) {
    final pct = SpeechService.calculateAccuracy(target, spoken);
    setState(() => _score = pct);
    if (pct >= 75) {
      SoundService().playCorrect();
      widget.appState.addXp(20, addMinutes: 1);
    } else {
      SoundService().playWrong();
    }
  }

  @override
  Widget build(BuildContext context) {
    final drill = _drills.isNotEmpty ? _drills[_idx % _drills.length] : null;
    return Scaffold(
      appBar: AppBar(title: Text(trUi('مدرب لكنة العرب (مخارج الحروف)')), actions: [LiveTeacherCallAction(controller: _callCtrl)]),
      body: LiveTeacherCallHost(
        appState: widget.appState,
        controller: _callCtrl,
        contextProvider: () => trUiFmt('مدرب لكنة العرب ومخارج الحروف الألمانية (ü / ö / ch / r / p / b). التمرين الحالي: {0}', [drill?["title"] ?? ""]),
        child: drill == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _drills.asMap().entries.map((e) => Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: ChoiceChip(
                            label: Text('${e.key + 1}. ${e.value['title'].toString().split(' ').take(3).join(' ')}'),
                            selected: _idx == e.key,
                            onSelected: (_) => setState(() { _idx = e.key; _spoken = ''; _score = null; }),
                          ),
                        )).toList(),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(drill['title'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text('💡 ${drill['tipAr']}', style: const TextStyle(fontSize: 14, height: 1.5)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(trUi('استمع وقارن الفرق بين الصوتين:'), style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ...(drill['pairs'] as List<dynamic>).map((p) {
                  final map = p as Map<String, dynamic>;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => TtsService().speak(map['a'].toString(), slow: true),
                                  icon: const Icon(Icons.volume_up_rounded, size: 18),
                                  label: Text(map['a'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ),
                              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('↔', style: TextStyle(fontWeight: FontWeight.bold))),
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () => TtsService().speak(map['b'].toString(), slow: true),
                                  icon: const Icon(Icons.volume_up_rounded, size: 18),
                                  label: Text(map['b'].toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(map['ar'].toString(), style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(trUi('🎯 جملة التحدي الصوتي:'), style: TextStyle(fontWeight: FontWeight.bold)),
                            const Spacer(),
                            IconButton(
                              tooltip: trUi('استمع ببطء'),
                              icon: const Icon(Icons.slow_motion_video_rounded),
                              onPressed: () => TtsService().speak(drill['practiceSentence'].toString(), slow: true),
                            ),
                            IconButton(
                              tooltip: trUi('استمع طبيعي'),
                              icon: const Icon(Icons.volume_up_rounded),
                              onPressed: () => TtsService().speak(drill['practiceSentence'].toString()),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        GermanText(drill['practiceSentence'].toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: () => _toggleMic(drill['practiceSentence'].toString()),
                          icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
                          label: Text(_listening ? trUi('جاري الاستماع... اضغط للتقييم') : trUi('جرّب نطق الجملة الآن')),
                        ),
                        if (_spoken.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(trUiFmt('سمعتك تقول: {0}', [_spoken]), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13.5)),
                        ],
                        if (_score != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            trUiFmt('مطابقة الجملة {0}%', [_score]),
                            style: TextStyle(fontWeight: FontWeight.bold, color: _score! >= 75 ? Colors.green : Colors.orange),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
      ),
    );
  }
}
