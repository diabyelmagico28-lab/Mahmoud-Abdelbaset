import 'package:flutter/material.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';

class SleepCarRadioScreen extends StatefulWidget {
  final AppState appState;

  const SleepCarRadioScreen({super.key, required this.appState});

  @override
  State<SleepCarRadioScreen> createState() => _SleepCarRadioScreenState();
}

class _SleepCarRadioScreenState extends State<SleepCarRadioScreen> {
  List<Map<String, String>> _tracks = [];
  int _idx = 0;
  bool _playing = false;
  int _runToken = 0;
  String _phase = trUi('جاهز للتشغيل الصوتي التلقائي (بدون لمس الشاشة)');

  @override
  void initState() {
    super.initState();
    _buildTracks();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.of(context)) {
      _runToken++;
      _playing = false;
    }
  }

  @override
  void dispose() {
    _runToken++;
    _playing = false;
    TtsService().stop();
    super.dispose();
  }

  void _buildTracks() {
    final list = <Map<String, String>>[];
    for (final v in widget.appState.shadowingVault) {
      if ((v['de'] ?? '').isNotEmpty) {
        list.add({'de': v['de']!, 'ar': v['ar'] ?? ''});
      }
    }
    for (final c in widget.appState.customSrsVocab) {
      list.add({'de': c.exampleDe.isNotEmpty ? c.exampleDe : c.word, 'ar': c.arabic});
    }
    if (list.length < 15) {
      final lvlVocab = widget.appState.allVocab.where((v) => v.level == widget.appState.activeLevel).take(35);
      for (final v in lvlVocab) {
        list.add({'de': v.exampleDe.isNotEmpty ? v.exampleDe : '${v.article} ${v.word}'.trim(), 'ar': '${v.arabic} — ${v.exampleAr}'});
      }
    }
    setState(() => _tracks = list);
  }

  Future<void> _startLoop() async {
    if (_tracks.isEmpty) return;
    final token = ++_runToken;
    setState(() => _playing = true);
    while (_playing && token == _runToken && mounted) {
      final item = _tracks[_idx % _tracks.length];
      if (!mounted || token != _runToken) break;
      setState(() => _phase = trUi('🔊 استمع للألماني (طبيعي)...'));
      await TtsService().speak(item['de']!, slow: false);
      if (!mounted || token != _runToken || !_playing) break;

      setState(() => _phase = trUi('🗣️ ردّد الجملة بصوتك الآن (3 ثواني)...'));
      await Future.delayed(const Duration(seconds: 3));
      if (!mounted || token != _runToken || !_playing) break;

      setState(() => _phase = trUi('🐢 استمع ببطء للتثبيت...'));
      await TtsService().speak(item['de']!, slow: true);
      if (!mounted || token != _runToken || !_playing) break;

      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted || token != _runToken || !_playing) break;
      setState(() => _idx = (_idx + 1) % _tracks.length);
    }
  }

  void _stopLoop() {
    _runToken++;
    TtsService().stop();
    setState(() {
      _playing = false;
      _phase = trUi('متوقف مؤقتاً');
    });
  }

  @override
  Widget build(BuildContext context) {
    final cur = _tracks.isNotEmpty ? _tracks[_idx % _tracks.length] : null;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(trUi('راديو القيادة والنوم 🌙🚗')),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: cur == null
            ? Center(child: Text(trUi('لا توجد جمل متاحة بعد.'), style: TextStyle(color: Colors.white70)))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${(_idx % _tracks.length) + 1} / ${_tracks.length}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
                  const SizedBox(height: 8),
                  Text(_phase, textAlign: TextAlign.center, style: const TextStyle(color: Colors.tealAccent, fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111622),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.tealAccent.withOpacity(0.35)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          cur['de']!,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold, height: 1.5),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          cur['ar']!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 16, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        iconSize: 44,
                        color: Colors.white70,
                        icon: const Icon(Icons.skip_previous_rounded),
                        onPressed: () {
                          final wasPlaying = _playing;
                          _stopLoop();
                          setState(() => _idx = (_idx - 1 + _tracks.length) % _tracks.length);
                          if (wasPlaying) _startLoop();
                        },
                      ),
                      GestureDetector(
                        onTap: () => _playing ? _stopLoop() : _startLoop(),
                        child: Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _playing ? Colors.redAccent : Colors.tealAccent,
                          ),
                          child: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 48, color: Colors.black),
                        ),
                      ),
                      IconButton(
                        iconSize: 44,
                        color: Colors.white70,
                        icon: const Icon(Icons.skip_next_rounded),
                        onPressed: () {
                          final wasPlaying = _playing;
                          _stopLoop();
                          setState(() => _idx = (_idx + 1) % _tracks.length);
                          if (wasPlaying) _startLoop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
      ),
    );
  }
}
