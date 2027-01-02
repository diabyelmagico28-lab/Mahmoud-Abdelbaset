import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/curriculum_models.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import 'app_snack.dart';
import 'article_badge.dart';
import '../services/app_strings.dart';

/// Captures a RepaintBoundary widget to a high-res PNG and opens the native share sheet.
Future<void> shareRepaintBoundaryImage(
  GlobalKey boundaryKey,
  BuildContext context, {
  required String fileName,
  required String shareText,
}) async {
  try {
    final renderObj = boundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) {
      if (context.mounted) {
        showAutoSnack(context, trUi('تعذّر تجهيز الصورة، حاول مرة أخرى.'), backgroundColor: Colors.redAccent);
      }
      return;
    }
    final ui.Image image = await renderObj.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      if (context.mounted) {
        showAutoSnack(context, trUi('تعذّر تحويل البطاقة إلى صورة.'), backgroundColor: Colors.redAccent);
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

    Rect origin = const Rect.fromLTWH(0, 0, 100, 100);
    if (context.mounted) {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }
    }

    await Share.shareXFiles(
      [XFile(file.path)],
      text: shareText,
      sharePositionOrigin: origin,
    );
  } catch (_) {
    if (context.mounted) {
      showAutoSnack(context, trUi('تعذّرت مشاركة الصورة حالياً.'), backgroundColor: Colors.redAccent);
    }
  }
}

/// Shows the CEFR Level Completion Certificate modal with name editor & image sharing.
Future<void> showCertificateDialog(
  BuildContext context,
  AppState appState,
  String levelCode,
) async {
  final pct = appState.levelProgress(levelCode);
  final unlocked = pct >= 1.0 || appState.devUnlockAll;
  final boundaryKey = GlobalKey();
  final nameCtrl = TextEditingController(text: appState.studentName);
  bool sharing = false;

  final levelTitles = {
    'A1': trUi('المستوى التأسيسي الأول (Anfänger)'),
    'A2': trUi('المستوى التأسيسي الثاني (Grundlagen)'),
    'B1': trUi('المستوى المتوسط الأول (Mittelstufe)'),
    'B2': trUi('المستوى المتوسط المتقدم (Fortgeschritten)'),
  };

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final displayName = nameCtrl.text.trim().isNotEmpty ? nameCtrl.text.trim() : trUi('طالب DeutschMeister');
          final now = DateTime.now();
          final dateStr = '${now.year}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}';

          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.workspace_premium_rounded, color: Colors.amber, size: 24),
                      const SizedBox(width: 8),
                      Text(trUiFmt('شهادة إتمام مستوى {0}', [levelCode]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                      const Spacer(),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                    ],
                  ),
                  if (!unlocked) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        trUiFmt('معاينة الشهادة — أتمّ {0}% من مستوى {1}. عند وصولك إلى 100% تُفتح مشاركة بطاقة الإنجاز!', [(pct * 100).round(), levelCode]),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: trUi('اسمك على الشهادة (عربي أو إنجليزي)'),
                      hintText: trUi('مثال: محمود حبيب'),
                      prefixIcon: const Icon(Icons.person_outline_rounded),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 14),
                  RepaintBoundary(
                    key: boundaryKey,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF0F172A)],
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFF59E0B), width: 2.5),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: ArticleColors.levelColor(levelCode),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  'CEFR $levelCode',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ),
                              const Text(
                                'DeutschMeister Ultimate',
                                style: TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Icon(Icons.verified_rounded, color: Color(0xFFF59E0B), size: 42),
                          const SizedBox(height: 8),
                          Text(
                            trUi('شهادة إتمام مستوى في اللغة الألمانية'),
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            displayName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            levelTitles[levelCode] ?? trUiFmt('مستوى {0}', [levelCode]),
                            style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 13.5, fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _certMiniStat(trUi('التاريخ'), dateStr),
                                _certMiniStat('XP', '${appState.xp}'),
                                _certMiniStat(trUi('كلمات متقنة'), '${appState.masteredVocabCount}'),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            trUi('بطاقة إنجاز داخل التطبيق — غير معتمدة رسمياً'),
                            style: const TextStyle(color: Colors.white54, fontSize: 10.5),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: (!unlocked || sharing)
                          ? null
                          : () async {
                              setModalState(() => sharing = true);
                              if (nameCtrl.text.trim().isNotEmpty) {
                                await appState.setStudentName(nameCtrl.text.trim());
                              }
                              if (ctx.mounted) {
                                await shareRepaintBoundaryImage(
                                  boundaryKey,
                                  ctx,
                                  fileName: 'DeutschMeister_Certificate_$levelCode.png',
                                  shareText: trUiFmt('أتممت مستوى {0} في اللغة الألمانية عبر تطبيق DeutschMeister Ultimate! 🇩🇪🎓', [levelCode]),
                                );
                              }
                              if (ctx.mounted) setModalState(() => sharing = false);
                            },
                      icon: sharing
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.share_rounded),
                      label: Text(unlocked ? trUi('مشاركة الشهادة كصورة 🎓') : trUiFmt('أكمل مستوى {0} لفتح المشاركة', [levelCode])),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  nameCtrl.dispose();
}

Widget _certMiniStat(String label, String val) {
  return Column(
    children: [
      Text(val, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
      Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
    ],
  );
}

/// Shows a shareable Story-style card for Sentence of the Day.
Future<void> showSentenceOfDayShareDialog(BuildContext context, VocabItem item) async {
  final boundaryKey = GlobalKey();
  bool sharing = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome_rounded, color: Colors.teal),
                    const SizedBox(width: 8),
                    Text(trUi('بطاقة جملة اليوم'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
                    const Spacer(),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                const SizedBox(height: 10),
                RepaintBoundary(
                  key: boundaryKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF065F46), Color(0xFF0F766E), Color(0xFF1E3A8A)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                trUiFmt('🇩🇪 جملة اليوم • {0}', [item.level]),
                                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                            const Text('DeutschMeister', style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            item.exampleDe,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          item.exampleAr,
                          style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 15, height: 1.45),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.bookmark_rounded, color: Colors.amberAccent, size: 17),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${item.fullGerman}  =  ${item.arabic}',
                                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => TtsService().speak(item.exampleDe),
                        icon: const Icon(Icons.volume_up_rounded),
                        label: Text(trUi('استماع للنطق')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: sharing
                            ? null
                            : () async {
                                setModalState(() => sharing = true);
                                await shareRepaintBoundaryImage(
                                  boundaryKey,
                                  ctx,
                                  fileName: 'DeutschMeister_Sentence_Of_Day.png',
                                  shareText: trUiFmt('جملة اليوم بالألماني:\n{0}\n{1}\n— DeutschMeister Ultimate 🇩🇪', [item.exampleDe, item.exampleAr]),
                                );
                                if (ctx.mounted) setModalState(() => sharing = false);
                              },
                        icon: sharing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.share_rounded),
                        label: Text(trUi('مشاركة كصورة')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// Shows the Spotify-Wrapped-style Monthly Progress Recap card.
Future<void> showMonthlyRecapDialog(BuildContext context, AppState appState) async {
  final boundaryKey = GlobalKey();
  final stats = appState.monthlyRecapStats();
  bool sharing = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.insights_rounded, color: Colors.indigo),
                    const SizedBox(width: 8),
                    Text(trUiFmt('ملخص شهر {0}', [stats['monthLabelAr']]), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5)),
                    const Spacer(),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                const SizedBox(height: 10),
                RepaintBoundary(
                  key: boundaryKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF0F172A)],
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              trUiFmt('📊 ملخص {0}', [stats['monthLabelAr']]),
                              style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                trUiFmt('مستوى {0}', [stats['activeLevel']]),
                                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          appState.studentName.isNotEmpty ? trUiFmt('إنجاز {0} في الألمانية 🇩🇪', [appState.studentName]) : trUi('إنجازك الشهري في الألمانية 🇩🇪'),
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            _recapTile(trUi('دقائق الشهر'), trUiFmt('{0} د', [stats['monthMinutes']]), Icons.timer_rounded, Colors.cyanAccent),
                            const SizedBox(width: 10),
                            _recapTile(trUi('أيام النشاط'), trUiFmt('{0} يوم', [stats['activeDays']]), Icons.calendar_month_rounded, Colors.greenAccent),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            _recapTile(trUi('إجمالي XP'), '${stats['totalXp']}', Icons.bolt_rounded, Colors.amberAccent),
                            const SizedBox(width: 10),
                            _recapTile(trUi('كلمات متقنة'), '${stats['masteredWords']}', Icons.school_rounded, Colors.pinkAccent),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              trUiFmt('🔥 سلسلة الأيام: {0} يوم  •  الوحدات: {1}/48', [stats['streak'], stats['completedUnitsCount']]),
                              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                            ),
                            const Text('DeutschMeister', style: TextStyle(color: Colors.white54, fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: sharing
                        ? null
                        : () async {
                            setModalState(() => sharing = true);
                            await shareRepaintBoundaryImage(
                              boundaryKey,
                              ctx,
                              fileName: 'DeutschMeister_Monthly_Recap.png',
                              shareText: trUiFmt('ملخص تقدمي في تعلم الألمانية لشهر {0} على DeutschMeister Ultimate! 🇩🇪📊', [stats['monthLabelAr']]),
                            );
                            if (ctx.mounted) setModalState(() => sharing = false);
                          },
                    icon: sharing
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.share_rounded),
                    label: Text(trUi('مشاركة ملخص الشهر كصورة 📊')),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

Widget _recapTile(String label, String value, IconData icon, Color color) {
  return Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
