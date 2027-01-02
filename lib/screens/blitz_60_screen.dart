import '../services/course_extension.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/sound_service.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';

class Blitz60Screen extends StatefulWidget {
  final AppState appState;

  const Blitz60Screen({super.key, required this.appState});

  @override
  State<Blitz60Screen> createState() => _Blitz60ScreenState();
}

class _Blitz60ScreenState extends State<Blitz60Screen> {
  List<Map<String, dynamic>> _pool = [];
  int _idx = 0;
  int _secsLeft = 60;
  int _score = 0;
  int _combo = 0;
  bool _running = false;
  bool _done = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadPool();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _failed = false;

  Future<void> _loadPool() async {
    if (_failed) setState(() => _failed = false);
    try {
      final raw = await CurriculumRepository.loadLocalizedDataAsset('verb_blitz_400.json', lang: AppStrings.currentLang);
      final list = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>().toList()..addAll(await CourseExtension.verbs());
      list.shuffle(Random());
      if (mounted) setState(() => _pool = list);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _start() {
    _timer?.cancel();
    _pool.shuffle(Random());
    setState(() {
      _idx = 0;
      _secsLeft = 60;
      _score = 0;
      _combo = 0;
      _running = true;
      _done = false;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !TickerMode.getNotifier(context).value || ModalRoute.of(context)?.isCurrent == false) return;
      if (!mounted) { t.cancel(); return; }
      if (_secsLeft <= 1) {
        t.cancel();
        SoundService().playLevelUp();
        widget.appState.updateBlitz60HighScore(_score);
        widget.appState.addXp((_score * 2).clamp(10, 120), addMinutes: 1);
        setState(() { _secsLeft = 0; _running = false; _done = true; });
      } else {
        setState(() => _secsLeft--);
      }
    });
  }

  void _tap(String opt) {
    if (!_running || _pool.isEmpty) return;
    final item = _pool[_idx % _pool.length];
    final ok = opt == item['ans'].toString();
    if (ok) {
      SoundService().playCorrect();
      HapticFeedback.lightImpact();
      _combo++;
      final mult = _combo >= 6 ? 3 : (_combo >= 3 ? 2 : 1);
      _score += mult;
    } else {
      SoundService().playWrong();
      HapticFeedback.heavyImpact();
      _combo = 0;
    }
    setState(() => _idx++);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Verben nicht verfügbar. Erneut versuchen'),
          onPressed: _loadPool,
        )),
      );
    }
    final cs = Theme.of(context).colorScheme;
    final item = _pool.isNotEmpty ? _pool[_idx % _pool.length] : null;
    final mult = _combo >= 6 ? 3 : (_combo >= 3 ? 2 : 1);

    return Scaffold(
      appBar: AppBar(title: Text(trUi('مبارزة الـ 60 ثانية ⚡'))),
      body: Padding(
        padding: const EdgeInsets.all(18),
        child: !_running && !_done
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.bolt_rounded, size: 78, color: Colors.amber),
                    const SizedBox(height: 12),
                    Text(trUi('مبارزة الألماني السريعة (60 ثانية)'), style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    Text(trUiFmt('أعلى رقم قياسي لك: {0} نقطة 🏆', [widget.appState.blitz60HighScore]), style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 8),
                    Text(trUi('جاوب بسرعة عشان تفعّل مضاعف النقاط (Combo x2 / x3)!'), textAlign: TextAlign.center),
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: _pool.isEmpty ? null : _start,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(trUi('ابدأ المبارزة الآن')),
                    ),
                  ],
                ),
              )
            : _done
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.emoji_events_rounded, size: 78, color: Colors.amber),
                        const SizedBox(height: 10),
                        Text(trUiFmt('انتهى الوقت! نتيجتك: {0} نقطة', [_score]), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text(trUiFmt('أعلى رقم قياسي: {0}', [widget.appState.blitz60HighScore]), style: const TextStyle(fontSize: 16)),
                        const SizedBox(height: 22),
                        FilledButton.icon(onPressed: _start, icon: const Icon(Icons.replay_rounded), label: Text(trUi('العب تاني'))),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(value: _secsLeft / 60.0, minHeight: 8, borderRadius: BorderRadius.circular(8)),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Chip(avatar: const Icon(Icons.timer, size: 16), label: Text(trUiFmt('{0} ث', [_secsLeft]))),
                          Chip(label: Text(trUiFmt('النقاط: {0}', [_score]), style: const TextStyle(fontWeight: FontWeight.bold))),
                          Chip(
                            backgroundColor: mult > 1 ? Colors.amber.withOpacity(0.25) : null,
                            label: Text('Combo x$mult 🔥'),
                          ),
                        ],
                      ),
                      const Spacer(),
                      if (item != null) ...[
                        Card(
                          elevation: 3,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                          child: Padding(
                            padding: const EdgeInsets.all(22),
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                item['sent'].toString(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, height: 1.5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 2.2,
                          children: (item['opts'] as List<dynamic>).map((o) => FilledButton.tonal(
                                style: FilledButton.styleFrom(
                                  backgroundColor: cs.primaryContainer.withOpacity(0.65),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: () => _tap(o.toString()),
                                child: Text(o.toString(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                              )).toList(),
                        ),
                      ],
                      const Spacer(),
                    ],
                  ),
      ),
    );
  }
}
