import 'package:flutter/material.dart';
import '../services/app_strings.dart';

/// Trademark / non-affiliation notice shown on all exam-preparation screens
/// (required to avoid implying an official link to DeutschMeister).
class ExamDisclaimer extends StatelessWidget {
  const ExamDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
      child: Text(
        trUi('تدريب مستقل. النتائج تقديرية وليست شهادة.'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.35),
      ),
    );
  }
}
