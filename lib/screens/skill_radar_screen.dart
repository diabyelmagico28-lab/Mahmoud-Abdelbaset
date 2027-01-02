import 'dart:math';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../services/app_strings.dart';

class _RadarPainter extends CustomPainter {
  final List<double> values; // 6 values 0.0..1.0
  final List<String> labels;
  final Color color;
  final Color textColor;

  _RadarPainter({required this.values, required this.labels, required this.color, required this.textColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) * 0.35;
    final gridPaint = Paint()
      ..color = textColor.withOpacity(0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Draw 4 concentric hexagons
    for (int step = 1; step <= 4; step++) {
      final r = radius * (step / 4);
      final path = Path();
      for (int i = 0; i < 6; i++) {
        final angle = -pi / 2 + (2 * pi * i / 6);
        final pt = Offset(center.dx + r * cos(angle), center.dy + r * sin(angle));
        if (i == 0) path.moveTo(pt.dx, pt.dy); else path.lineTo(pt.dx, pt.dy);
      }
      path.close();
      canvas.drawPath(path, gridPaint);
    }

    // Draw axes + labels
    final dataPath = Path();
    for (int i = 0; i < 6; i++) {
      final angle = -pi / 2 + (2 * pi * i / 6);
      final axisEnd = Offset(center.dx + radius * cos(angle), center.dy + radius * sin(angle));
      canvas.drawLine(center, axisEnd, gridPaint);

      final v = values[i].clamp(0.12, 1.0);
      final pt = Offset(center.dx + radius * v * cos(angle), center.dy + radius * v * sin(angle));
      if (i == 0) dataPath.moveTo(pt.dx, pt.dy); else dataPath.lineTo(pt.dx, pt.dy);

      final lblPos = Offset(center.dx + (radius + 26) * cos(angle), center.dy + (radius + 20) * sin(angle));
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: TextStyle(color: textColor, fontSize: 11.5, fontWeight: FontWeight.bold)),
        textDirection: AppStrings.textDirection(AppStrings.currentLang),
      )..layout();
      tp.paint(canvas, Offset(lblPos.dx - tp.width / 2, lblPos.dy - tp.height / 2));
    }
    dataPath.close();

    canvas.drawPath(dataPath, Paint()..color = color.withOpacity(0.28)..style = PaintingStyle.fill);
    canvas.drawPath(dataPath, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.5);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => true;
}

class SkillRadarScreen extends StatefulWidget {
  final AppState appState;

  const SkillRadarScreen({super.key, required this.appState});

  @override
  State<SkillRadarScreen> createState() => _SkillRadarScreenState();
}

class _SkillRadarScreenState extends State<SkillRadarScreen> {
  Future<void> _pickExamDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 60)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (picked != null) {
      await widget.appState.setExamTargetDate(picked);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.appState;
    final vocabScore = (s.masteredVocabCount / (s.allVocab.isEmpty ? 1 : s.allVocab.length) * 3.5).clamp(0.15, 1.0);
    final lesenScore = (s.completedStories.length / (s.stories.isEmpty ? 1 : s.stories.length)).clamp(0.18, 1.0);
    final examScore = (s.completedMockExamIds.length / 10.0).clamp(0.15, 1.0);
    final grammarScore = (s.completedUnits.length / 24.0).clamp(0.2, 1.0);
    final sprechenScore = (s.seenSceneIds.length / 15.0).clamp(0.15, 1.0);
    final bankScore = (s.seenBankQuestionIds.length / 300.0).clamp(0.18, 1.0);

    final dailyChallenges = [
      trUi('اوصف صورة واحدة بالصوت في قسم وصف الصور + حل 10 أسئلة من بنك الأسئلة.'),
      trUi('اقرأ قصة تفاعلية واحدة واستخدم وضع الشادوينج لـ 5 جمل في فيديو ألماني.'),
      trUi('راجع 15 بطاقة SRS + اكتب إيميلاً قصيراً في استوديو الكتابة.'),
      trUi('تدرّب على 10 أفعال مع حروف الجر + اختبر نفسك في 5 جمل إملاء Diktat.'),
    ];
    final todayChallenge = dailyChallenges[DateTime.now().day % dailyChallenges.length];

    int? daysLeft;
    if (s.examTargetDateIso != null) {
      final dt = DateTime.tryParse(s.examTargetDateIso!);
      if (dt != null) daysLeft = dt.difference(DateTime.now()).inDays;
    }

    final badges = [
      {'title': 'Wort-Sammler 📚', 'sub': trUi('إتقان 20+ مفردة'), 'ok': s.masteredVocabCount >= 20 || s.xp >= 200},
      {'title': 'Artikel-Meister 🎯', 'sub': trUi('نتيجة 10+ في Blitz'), 'ok': s.blitzHighScore >= 10},
      {'title': 'Prüfungs-Held 🎓', 'sub': trUi('إتمام نموذج امتحان DeutschMeister'), 'ok': s.completedMockExamIds.isNotEmpty},
      {'title': 'Shadowing-Pro 🎬', 'sub': trUi('حفظ جملة أو فيديو في الشادوينج'), 'ok': s.savedShadowingVideos.isNotEmpty || s.shadowingVault.isNotEmpty},
      {'title': 'Dauer-Läufer 🔥', 'sub': trUi('سلسلة 3 أيام متواصلة'), 'ok': s.streak >= 3},
      {'title': 'Deutsch-Meister 👑', 'sub': trUi('تجاوز 1000 نقطة XP'), 'ok': s.xp >= 1000},
    ];

    return Scaffold(
      appBar: AppBar(title: Text(trUi('رادار المهارات وخطة الامتحان'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(trUi('📊 مخطط رادار مهاراتك الستة'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 240,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _RadarPainter(
                        values: [lesenScore, examScore, vocabScore, sprechenScore, grammarScore, bankScore],
                        labels: [trUi('القراءة'), trUi('الامتحانات'), trUi('المفردات'), trUi('التحدث'), trUi('القواعد'), trUi('بنك الأسئلة')],
                        color: Theme.of(context).colorScheme.primary,
                        textColor: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Exam Readiness Score Card + Study Heatmap (last 112 days)
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_rounded, color: Colors.green),
                      const SizedBox(width: 8),
                      Text(trUiFmt('نسبة جاهزيتك لامتحان {0} (DeutschMeister)', [s.activeLevel]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                      const Spacer(),
                      Text('${s.computeExamReadinessPct()}%', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: s.computeExamReadinessPct() / 100.0,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const Divider(height: 22),
                  Text(trUi('🗓️ خريطة الحرارة السنوية لمذاكرتك (آخر 16 أسبوع)'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 3,
                    runSpacing: 3,
                    children: List.generate(112, (idx) {
                      final day = DateTime.now().subtract(Duration(days: 111 - idx));
                      final key = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
                      final mins = s.studyHeatmap[key] ?? 0;
                      final col = mins == 0
                          ? Colors.grey.withOpacity(0.18)
                          : (mins < 5
                              ? Colors.green.withOpacity(0.35)
                              : (mins < 15 ? Colors.green.withOpacity(0.65) : Colors.green.shade700));
                      return Tooltip(
                        message: trUiFmt('{0}: {1} دقيقة', [key, mins]),
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(3)),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Exam Countdown Card
          Card(
            color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.35),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: const Icon(Icons.event_available_rounded, size: 34),
              title: Text(
                daysLeft != null
                    ? (daysLeft > 0 ? trUiFmt('⏳ باقي {0} يوم على امتحانك ({1})', [daysLeft, s.activeLevel]) : trUi('🎯 حان وقت الامتحان! بالتوفيق!'))
                    : trUi('📅 حدّد موعد امتحانك القادم'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                daysLeft != null && daysLeft > 0
                    ? trUiFmt('الهدف المقترح يومياً: {0} وحدة أو نموذج امتحان كل يومين.', [((48 - s.completedUnits.length).clamp(1, 48) / daysLeft).ceil()])
                    : trUi('اضغط لاختيار التاريخ وحساب خطتك اليومية تلقائياً.'),
              ),
              trailing: FilledButton.tonal(onPressed: _pickExamDate, child: Text(trUi('تحديد'))),
            ),
          ),
          const SizedBox(height: 12),
          // Daily Challenge Card
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: const Icon(Icons.bolt_rounded, color: Colors.amber, size: 32),
              title: Text(trUi('تحدي اليوم الفريد (24 ساعة)'), style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(todayChallenge)),
            ),
          ),
          const SizedBox(height: 14),
          Text(trUi('🏅 أوسمة الإنجاز الألمانية'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 1.8,
            children: badges.map((b) {
              final ok = b['ok'] as bool;
              return Card(
                color: ok ? Colors.amber.withOpacity(0.16) : null,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(b['title'].toString(), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: ok ? Colors.amber.shade900 : Colors.grey)),
                      const SizedBox(height: 3),
                      Text(b['sub'].toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
