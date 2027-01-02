import 'dart:async';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';

class SmartSessionScreen extends StatefulWidget {
  final AppState appState;
  final VoidCallback onOpenSrs;
  final VoidCallback onOpenPractice;
  final VoidCallback onOpenGemini;

  const SmartSessionScreen({
    super.key,
    required this.appState,
    required this.onOpenSrs,
    required this.onOpenPractice,
    required this.onOpenGemini,
  });

  @override
  State<SmartSessionScreen> createState() => _SmartSessionScreenState();
}

class _SmartSessionScreenState extends State<SmartSessionScreen> {
  int _remainingSeconds = 15 * 60;
  Timer? _timer;
  bool _running = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleTimer() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_remainingSeconds <= 1) {
        t.cancel();
        setState(() {
          _remainingSeconds = 0;
          _running = false;
        });
        widget.appState.addXp(100, addMinutes: 15);
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  String get _timeText {
    final m = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(trUi('جلسة الـ 15 دقيقة الذكية'))),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(_timeText, style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _toggleTimer,
                    icon: Icon(_running ? Icons.pause : Icons.play_arrow),
                    label: Text(_running ? trUi('إيقاف مؤقت') : trUi('ابدأ مؤقت التركيز')),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(trUi('خطة الجلسة العلمية (15 دقيقة):'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _stepCard(trUi('1. إحماء الذاكرة (4 دقائق)'), trUi('راجع البطاقات المستحقة بخوارزمية SM-2'), Icons.style, () {
            Navigator.pop(context);
            widget.onOpenSrs();
          }),
          _stepCard(trUi('2. تدريب نشط وتصفية أخطاء (6 دقائق)'), trUi('افتح ساحة التفاعل (أخطائي / التظليل / القصص)'), Icons.psychology_alt, () {
            Navigator.pop(context);
            widget.onOpenPractice();
          }),
          _stepCard(trUi('3. محادثة تطبيقية (5 دقائق)'), trUi('تدرّب Roleplay بالصوت مع مساعد Gemini'), Icons.auto_awesome, () {
            Navigator.pop(context);
            widget.onOpenGemini();
          }),
        ],
      ),
    );
  }

  Widget _stepCard(String title, String sub, IconData icon, VoidCallback onTap) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: CircleAvatar(child: Icon(icon)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(sub),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
