import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/article_badge.dart';
import '../widgets/shareable_cards.dart';
import '../services/app_strings.dart';

class AnalyticsScreen extends StatelessWidget {
  final AppState appState;

  const AnalyticsScreen({super.key, required this.appState});

  @override
  Widget build(BuildContext context) {
    final totalVocab = appState.allVocab.length;
    final mastered = appState.masteredVocabCount;
    final learning = appState.learningVocabCount;
    final newWords = (totalVocab - mastered - learning).clamp(0, totalVocab);

    return Scaffold(
      appBar: AppBar(title: Text(trUi('إحصائيات وتقارير التقدم'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: DmTheme.emerald.withValues(alpha: DmTheme.isDark(context) ? 0.16 : 0.10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: DmTheme.emerald.withValues(alpha: 0.35)),
            ),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: DmTheme.isDark(context) ? DmTheme.emerald : DmTheme.emeraldDeep,
                child: const Icon(Icons.insights_rounded, color: Colors.white),
              ),
              title: Text(trUi('ملخص تقدمك الشهري 📊'), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(trUi('بطاقة شيك بإنجازك هذا الشهر قابلة للمشاركة كصورة')),
              trailing: Icon(Icons.share_rounded, color: DmTheme.emeraldText(context)),
              onTap: () => showMonthlyRecapDialog(context, appState),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _statBox(context, trUi('إجمالي XP'), '${appState.xp}', Icons.bolt, Colors.amber),
              const SizedBox(width: 10),
              _statBox(context, trUi('سلسلة الأيام'), trUiFmt('{0} يوم', [appState.streak]), Icons.local_fire_department, Colors.deepOrange),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _statBox(context, trUi('الوحدات المكتملة'), '${appState.completedUnits.length} / 48', Icons.school, Colors.indigo),
              const SizedBox(width: 10),
              _statBox(context, trUi('القصص المكتملة'), '${appState.completedStories.length} / ${appState.stories.length}', Icons.auto_stories, Colors.teal),
            ],
          ),
          const SizedBox(height: 18),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trUiFmt('إتقان المفردات ({0} كلمة)', [totalVocab]), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  _barRow(trUi('متقَنة (Mastered)'), mastered, totalVocab, Colors.green),
                  _barRow(trUi('قيد التعلم (Learning)'), learning, totalVocab, Colors.blue),
                  _barRow(trUi('جديدة (New)'), newWords, totalVocab, Colors.grey),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trUi('جاهزية مستويات CEFR'), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  ...['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].map((lvl) {
                    final pct = appState.levelProgress(lvl);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(trUiFmt('مستوى {0}', [lvl]), style: const TextStyle(fontWeight: FontWeight.bold)),
                              const Spacer(),
                              Text('${(pct * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(width: 8),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                ),
                                onPressed: () => showCertificateDialog(context, appState, lvl),
                                icon: Icon(
                                  Icons.workspace_premium_rounded,
                                  size: 16,
                                  color: (pct >= 1.0 || appState.devUnlockAll) ? Colors.amber.shade700 : Colors.grey,
                                ),
                                label: Text(
                                  (pct >= 1.0 || appState.devUnlockAll) ? trUi('الشهادة 🎓') : trUi('معاينة الشهادة'),
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: pct,
                              minHeight: 8,
                              color: ArticleColors.levelColor(lvl),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(BuildContext context, String label, String val, IconData icon, Color color) {
    return Expanded(
      child: Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Icon(icon, color: color, size: 30),
              const SizedBox(height: 6),
              Text(val, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _barRow(String label, int val, int total, Color color) {
    final ratio = total == 0 ? 0.0 : val / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(label), Text('$val')],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: ratio, minHeight: 8, color: color),
          ),
        ],
      ),
    );
  }
}
