import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../widgets/app_snack.dart';
import '../widgets/article_badge.dart';
import '../services/app_strings.dart';

/// Light, encouraging 3-minute warm-up session for students returning after 3+ days away.
class WelcomeRefreshScreen extends StatefulWidget {
  final AppState appState;

  const WelcomeRefreshScreen({super.key, required this.appState});

  @override
  State<WelcomeRefreshScreen> createState() => _WelcomeRefreshScreenState();
}

class _WelcomeRefreshScreenState extends State<WelcomeRefreshScreen> {
  late final List<VocabItem> _cards;
  int _index = 0;
  bool _revealed = false;
  int _remembered = 0;

  @override
  void initState() {
    super.initState();
    final all = widget.appState.allVocab;
    final unlocked = all.where((v) => widget.appState.isTeacherLevelUnlocked(v.level)).toList();
    final pool = unlocked.isNotEmpty ? unlocked : all;
    final copy = List<VocabItem>.from(pool)..shuffle();
    _cards = copy.take(6).toList();
  }

  @override
  void dispose() {
    TtsService().stop();
    super.dispose();
  }

  Future<void> _next(bool knewIt) async {
    if (knewIt) _remembered++;
    if (_index + 1 < _cards.length) {
      setState(() {
        _index++;
        _revealed = false;
      });
    } else {
      await widget.appState.addXp(30, addMinutes: 3);
      await widget.appState.dismissWelcomeBackRefresh();
      if (!mounted) return;
      showAutoSnack(context, trUi('عاش! استعدّيت نشاطك وكسبت +30 XP 🌟'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(trUi('جلسة أهلاً بعودتك'))),
        body: Center(child: Text(trUi('لا توجد كلمات متاحة حالياً.'))),
      );
    }

    final item = _cards[_index];
    final progress = (_index + 1) / _cards.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(trUi('أهلاً بعودتك • تنشيط 3 دقائق')),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(trUiFmt('بطاقة {0} من {1}', [_index + 1, _cards.length]), style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(trUiFmt('تذكّرت: {0} ✅', [_remembered]), style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: progress, minHeight: 8, color: const Color(0xFF0E9F6E)),
            ),
            const SizedBox(height: 24),
            Expanded(
              child: Card(
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => setState(() => _revealed = true),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (item.article.isNotEmpty) ...[
                              ArticleBadge(article: item.article),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  item.word,
                                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: () => TtsService().speak(item.fullGerman),
                          icon: const Icon(Icons.volume_up_rounded),
                          label: Text(trUi('اسمع النطق')),
                        ),
                        const SizedBox(height: 22),
                        if (_revealed) ...[
                          Text(
                            item.arabic,
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF0E9F6E)),
                            textAlign: TextAlign.center,
                          ),
                          if (item.exampleDe.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                item.exampleDe,
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.exampleAr,
                              style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ] else ...[
                          Text(
                            trUi('اضغط على البطاقة لإظهار المعنى'),
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (_revealed)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: () => _next(false),
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(trUi('راجعتها الآن 🔄')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0E9F6E),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () => _next(true),
                      icon: const Icon(Icons.check_circle_rounded),
                      label: Text(trUi('فاكرها ✅')),
                    ),
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => setState(() => _revealed = true),
                  child: Text(trUi('إظهار المعنى')),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
