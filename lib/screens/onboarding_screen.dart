import 'package:flutter/material.dart';
import '../services/app_strings.dart';
import '../state/app_state.dart';

class OnboardingScreen extends StatefulWidget {
  final AppState appState;
  final void Function(bool openPlacement)? onFinished;

  const OnboardingScreen({super.key, required this.appState, this.onFinished});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _dailyMin = 10;
  int _goalIndex = 0;

  Future<void> _finish({bool openPlacement = false}) async {
    final goals = AppStrings.onboardingGoals(widget.appState.nativeLanguage);
    final goal = goals[_goalIndex.clamp(0, goals.length - 1)];
    widget.onFinished?.call(openPlacement);
    await widget.appState.completeOnboarding(minutes: _dailyMin, goal: goal);
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.appState.nativeLanguage;
    final goals = AppStrings.onboardingGoals(lang);
    final tr = widget.appState.tr;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              const CircleAvatar(
                radius: 34,
                backgroundColor: Color(0xFF0E9F6E),
                child: Icon(Icons.school_rounded, color: Colors.white, size: 36),
              ),
              const SizedBox(height: 12),
              Text(
                tr('ob_welcome'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                tr('ob_subtitle'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 18),
              Text(tr('ob_lang_q'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AppStrings.supportedCodes.map((code) {
                  final selected = lang == code;
                  return ChoiceChip(
                    label: Text(AppStrings.languageLabel(code), style: TextStyle(fontWeight: selected ? FontWeight.bold : FontWeight.w500)),
                    selected: selected,
                    onSelected: (_) => widget.appState.setNativeLanguage(code),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(tr('ob_goal_q'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 8),
              ...List.generate(goals.length, (idx) {
                final g = goals[idx];
                final sel = _goalIndex == idx;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  color: sel ? const Color(0xFF0E9F6E).withValues(alpha: 0.14) : null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: sel ? const Color(0xFF0E9F6E) : Colors.grey.withValues(alpha: 0.25), width: sel ? 1.6 : 1),
                  ),
                  child: ListTile(
                    dense: true,
                    title: Text(g, style: TextStyle(fontWeight: sel ? FontWeight.bold : FontWeight.w500)),
                    trailing: sel ? const Icon(Icons.check_circle_rounded, color: Color(0xFF0E9F6E)) : null,
                    onTap: () => setState(() => _goalIndex = idx),
                  ),
                );
              }),
              const SizedBox(height: 12),
              Text(tr('ob_min_q'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 8),
              Row(
                children: [5, 10, 15].map((m) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Center(child: Text('$m ${tr('ob_min_unit')}')),
                          selected: _dailyMin == m,
                          onSelected: (_) => setState(() => _dailyMin = m),
                        ),
                      ),
                    )).toList(),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0E9F6E),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => _finish(openPlacement: false),
                icon: const Icon(Icons.rocket_launch_rounded),
                label: Text(tr('ob_start_a1'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _finish(openPlacement: true),
                child: Text(tr('ob_placement')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
