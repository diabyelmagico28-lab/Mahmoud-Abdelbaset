import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_strings.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import 'personal_teacher_screen.dart';

class IncomingTeacherCallScreen extends StatefulWidget {
  final AppState appState;
  final int hoursAbsent;

  const IncomingTeacherCallScreen({
    super.key,
    required this.appState,
    this.hoursAbsent = 24,
  });

  @override
  State<IncomingTeacherCallScreen> createState() => _IncomingTeacherCallScreenState();
}

class _IncomingTeacherCallScreenState extends State<IncomingTeacherCallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _ringCtrl;
  Timer? _hapticTimer;
  bool _answered = false;

  @override
  void initState() {
    super.initState();
    _ringCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
    HapticFeedback.heavyImpact();
    _hapticTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) {
      if (!_answered && mounted) HapticFeedback.mediumImpact();
    });
  }

  @override
  void dispose() {
    _hapticTimer?.cancel();
    _ringCtrl.dispose();
    if (!_answered) {
      TtsService().stop();
    }
    super.dispose();
  }

  Future<void> _answerCall() async {
    if (_answered) return;
    setState(() => _answered = true);
    _hapticTimer?.cancel();
    HapticFeedback.mediumImpact();

    final hrs = widget.hoursAbsent >= 24 ? widget.hoursAbsent : 24;
    final greeting = AppStrings.incomingCallGreeting(widget.appState.nativeLanguage, hrs);
    TtsService().speakBilingual(greeting, forceDeviceVoice: true);

    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => PersonalTeacherScreen(appState: widget.appState)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1D),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            children: [
              const SizedBox(height: 24),
              Text(trUi('مكالمة صوتية واردة...'), style: TextStyle(color: Colors.white60, fontSize: 15)),
              const SizedBox(height: 12),
              Text(trUi('المدرس الشخصي 🇩🇪'), style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                widget.hoursAbsent >= 24
                    ? trUiFmt('وحشتنا يا بطل! غبت {0} ساعة — المدرس بيتصل يطمن عليك', [widget.hoursAbsent])
                    : trUi('المدرس الشخصي بيتصل بيك عشان نراجع 3 دقايق ألماني!'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF34D399), fontSize: 14.5, height: 1.45),
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: _ringCtrl,
                builder: (_, __) {
                  final scale = 1.0 + _ringCtrl.value * 0.14;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 155,
                          height: 155,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0E9F6E).withOpacity(0.18),
                          ),
                        ),
                      ),
                      Container(
                        width: 118,
                        height: 118,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [Color(0xFF0E9F6E), Color(0xFF047857)]),
                        ),
                        child: const Icon(Icons.school_rounded, color: Colors.white, size: 58),
                      ),
                    ],
                  );
                },
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Column(
                    children: [
                      FloatingActionButton.large(
                        heroTag: 'declineTeacherCall',
                        backgroundColor: Colors.redAccent,
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          Navigator.pop(context);
                        },
                        child: const Icon(Icons.call_end_rounded, color: Colors.white, size: 34),
                      ),
                      const SizedBox(height: 10),
                      Text(trUi('بعدين'), style: TextStyle(color: Colors.white70, fontSize: 14)),
                    ],
                  ),
                  Column(
                    children: [
                      FloatingActionButton.large(
                        heroTag: 'answerTeacherCall',
                        backgroundColor: const Color(0xFF10B981),
                        onPressed: _answerCall,
                        child: const Icon(Icons.call_rounded, color: Colors.white, size: 34),
                      ),
                      const SizedBox(height: 10),
                      Text(trUi('رد على المدرس'), style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
