import '../services/course_extension.dart';
import '../services/study_tools.dart';
import 'mistake_bank_screen.dart';
import '../services/ad_service.dart';
import 'package:flutter/material.dart';
import '../models/curriculum_models.dart';
import '../services/tts_service.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/app_snack.dart';
import '../widgets/article_badge.dart';
import '../widgets/shareable_cards.dart';
import 'analytics_screen.dart';
import 'community_screen.dart';
import 'welcome_refresh_screen.dart';
import 'global_search_screen.dart';
import 'mock_exam_screen.dart';
import 'blitz_60_screen.dart';
import 'personal_teacher_screen.dart';
import 'placement_test_screen.dart';
import 'quick_routines_screen.dart';
import 'weakness_drill_screen.dart';
import 'smart_session_screen.dart';
import 'unit_detail_screen.dart';
import '../services/app_strings.dart';

class HomeScreen extends StatelessWidget {
  final AppState appState;
  final VoidCallback onJumpToSrs;
  final VoidCallback onJumpToPractice;
  final VoidCallback onJumpToGemini;

  const HomeScreen({
    super.key,
    required this.appState,
    required this.onJumpToSrs,
    required this.onJumpToPractice,
    required this.onJumpToGemini,
  });

  @override
  Widget build(BuildContext context) {
    if (appState.curriculumLoadFailed) {
      final message = switch (appState.nativeLanguage) {
        'en' => 'Course unavailable. Retry',
        'fr' => 'Cours indisponible. Réessayer',
        'tr' => 'Ders yüklenemedi. Tekrar dene',
        _ => 'تعذّر تحميل المنهج. أعد المحاولة',
      };
      return Scaffold(body: Center(child: FilledButton.icon(
        onPressed: appState.retryCurriculum,
        icon: const Icon(Icons.refresh),
        label: Text(message),
      )));
    }
    final isDark = DmTheme.isDark(context);
    final effectiveLevel = appState.isTeacherLevelUnlocked(appState.activeLevel) ? appState.activeLevel : 'A1';
    final currentLevelObj = appState.levels
        .cast<CefrLevel?>()
        .firstWhere((l) => l?.level == effectiveLevel, orElse: () => null);
    final lvlExamsCount = effectiveLevel.startsWith('C')?2:appState.mockExams.where((e) => e.level == effectiveLevel).length;
    final goalPct = (appState.todayMinutes / appState.dailyGoalMinutes).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/images/app_logo.png',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const Icon(Icons.school_rounded, color: DmTheme.emerald, size: 24),
              ),
            ),
            const SizedBox(width: 9),
            const Flexible(
              child: Text(
                'DeutschMeister',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ),
          ],
        ),
        actions: [
          if (!appState.zenMode)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: DmTheme.subtleSurface(context),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: DmTheme.border(context)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: '${appState.streak} streak',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.local_fire_department_rounded, color: Color(0xFFF97316), size: 17),
                        const SizedBox(width: 2),
                        Text('${appState.streak}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Semantics(
                    label: '${appState.streakFreezes} freeze',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.ac_unit_rounded, color: Color(0xFF0EA5E9), size: 15),
                        const SizedBox(width: 2),
                        Text('${appState.streakFreezes}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Semantics(
                    label: '${appState.xp} XP',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.bolt_rounded, color: Color(0xFFEAB308), size: 17),
                        Text('${appState.xp}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          IconButton(
            tooltip: 'Community',
            icon: const Icon(Icons.groups_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => CommunityScreen(appState: appState),
              ),
            ),
          ),
          IconButton(
            tooltip: appState.tr('home_search_tip'),
            icon: const Icon(Icons.search_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GlobalSearchScreen(appState: appState))),
          ),
          IconButton(
            tooltip: appState.tr('home_stats_tip'),
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AnalyticsScreen(appState: appState))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: [
          // Flagship Editorial Hero Banner
          Container(
            constraints: const BoxConstraints(minHeight: 126),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.12),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.asset('assets/images/hero_banner.jpg', fit: BoxFit.cover, excludeFromSemantics: true),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          const Color(0xFF040D11).withValues(alpha: 0.90),
                          const Color(0xFF062922).withValues(alpha: 0.62),
                          Colors.black.withValues(alpha: 0.18),
                        ],
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (!appState.zenMode)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: DmTheme.gold.withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: DmTheme.gold.withValues(alpha: 0.55)),
                                  ),
                                  child: Text(
                                    appState.rankTitleAr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFFFDE68A), fontWeight: FontWeight.w700, fontSize: 11.5),
                                  ),
                                ),
                              ),
                            if (!appState.zenMode) const SizedBox(width: 8),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: DmTheme.emeraldDeep.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: const Color(0xFF6EE7B7).withValues(alpha: 0.55)),
                                ),
                                child: Text(
                                  '${appState.tr('home_readiness')} ${appState.activeLevel}: ${appState.computeExamReadinessPct()}%',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              appState.learningGoalAr.isNotEmpty
                                  ? '${appState.tr('home_goal_prefix')} ${appState.learningGoalAr}'
                                  : appState.tr('home_curriculum_sub'),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5, letterSpacing: -0.2),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: goalPct,
                                      minHeight: 7,
                                      backgroundColor: Colors.white.withValues(alpha: 0.24),
                                      color: const Color(0xFFFBBF24),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${appState.todayMinutes}/${appState.dailyGoalMinutes} ${appState.tr('home_min_short')}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          // 3-Minute Welcome Back Refresh (only after 3+ days away)
          if (appState.needsWelcomeBackRefresh) ...[
            Card(
              color: DmTheme.emerald.withValues(alpha: isDark ? 0.16 : 0.08),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: DmTheme.emerald.withValues(alpha: 0.4)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.waving_hand_rounded, color: DmTheme.emerald, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            appState.tr('home_welcome_back'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                          ),
                        ),
                        IconButton(
                          tooltip: trUi('إغلاق'),
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: () => appState.dismissWelcomeBackRefresh(),
                        ),
                      ],
                    ),
                    Text(
                      appState.tr('home_welcome_sub'),
                      style: TextStyle(fontSize: 13, color: DmTheme.mutedText(context)),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: isDark ? DmTheme.emerald : DmTheme.emeraldDeep),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => WelcomeRefreshScreen(appState: appState)),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded, size: 20),
                        label: Text(appState.tr('home_welcome_btn')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Today's Clear 3-Step Plan Card
          Builder(builder: (ctx) {
            final nextUnit = currentLevelObj != null && currentLevelObj.units.isNotEmpty
                ? currentLevelObj.units.firstWhere(
                    (u) => !appState.completedUnits.contains(u.id),
                    orElse: () => currentLevelObj.units.first,
                  )
                : null;
            final dueCnt = appState.dueUnlockedFlashcardsCount;
            final plan = studyPlan(appState.dailyGoalMinutes, dueCnt, appState.dueMistakes);
            final step1Done = appState.todayMinutes >= plan.lesson;
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: DmTheme.cardBg(context),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: DmTheme.emerald.withValues(alpha: isDark ? 0.36 : 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: DmTheme.emerald.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(Icons.flag_rounded, color: DmTheme.emerald, size: 19),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          trUiFmt('خطتك اليومية ({0} دقائق) 🎯', [appState.dailyGoalMinutes]),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                        ),
                      ),
                    ],
                  ),
                  if (plan.cards > 0 || plan.mistakes > 0) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (plan.cards > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: DmTheme.subtleSurface(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              trUiFmt('مراجعة البطاقات • {0} دقيقة', [plan.cards]),
                              style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w600, color: DmTheme.mutedText(context)),
                            ),
                          ),
                        if (plan.mistakes > 0)
                          ActionChip(
                            avatar: const Icon(Icons.history_edu_rounded, size: 15, color: Colors.redAccent),
                            label: Text(trUiFmt('أخطاء اليوم • {0} دقيقة', [plan.mistakes]), style: const TextStyle(fontSize: 11.8)),
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MistakeBankScreen(appState: appState))),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Step 1: Primary Signature Gradient CTA
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PersonalTeacherScreen(appState: appState))),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF047857), Color(0xFF065F46)],
                          begin: AlignmentDirectional.centerStart,
                          end: AlignmentDirectional.centerEnd,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: DmTheme.emerald.withValues(alpha: isDark ? 0.25 : 0.30),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Icon(
                            step1Done ? Icons.check_circle_rounded : Icons.play_circle_fill_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${trUi('1) درس اليوم مع المدرس الشخصي')} · ${plan.lesson} min',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.8),
                                ),
                                if (nextUnit != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    trUiFmt('{0} • الوحدة {1}: {2}', [nextUnit.level, nextUnit.number, nextUnit.titleAr]),
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 15),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                            backgroundColor: DmTheme.subtleSurface(context),
                          ),
                          onPressed: onJumpToSrs,
                          icon: const Icon(Icons.style_rounded, size: 18),
                          label: Text(
                            trUiFmt('2) مراجعة ({0})', [dueCnt > 99 ? '99+' : '$dueCnt']),
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
                            backgroundColor: DmTheme.subtleSurface(context),
                          ),
                          onPressed: onJumpToPractice,
                          icon: const Icon(Icons.record_voice_over_rounded, size: 18),
                          label: Text(
                            '${trUi('3) تطبيق عملي')} · ${plan.practice} min',
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 12),

          // Editorial Sentence of the Day Card (100% Offline)
          Builder(builder: (ctx) {
            final daily = appState.sentenceOfTheDay();
            if (daily == null) return const SizedBox.shrink();
            return Container(
              decoration: BoxDecoration(
                color: DmTheme.cardBg(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: DmTheme.border(context)),
              ),
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 4.5, color: DmTheme.emerald),
                    Expanded(
                      child: InkWell(
                        onTap: () => showSentenceOfDayShareDialog(ctx, daily),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 12, 14, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.auto_awesome_rounded, size: 15, color: DmTheme.emeraldText(context)),
                                  const SizedBox(width: 5),
                                  Text(
                                    trUiFmt('جملة اليوم ({0})', [daily.level]),
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: DmTheme.emeraldText(context)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  daily.exampleDe,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, height: 1.35),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                daily.exampleAr,
                                style: TextStyle(fontSize: 12.5, color: DmTheme.mutedText(context)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: trUi('استماع'),
                            icon: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: DmTheme.emerald.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.volume_up_rounded, color: DmTheme.emerald, size: 19),
                            ),
                            onPressed: () => TtsService().speak(daily.exampleDe),
                          ),
                          IconButton(
                            tooltip: trUi('مشاركة كصورة'),
                            icon: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: DmTheme.subtleSurface(context),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.share_rounded, color: DmTheme.mutedText(context), size: 18),
                            ),
                            onPressed: () => showSentenceOfDayShareDialog(ctx, daily),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),

          // Compact Horizontal Quick Actions Strip
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.timer_rounded, size: 16, color: DmTheme.emerald),
                  label: Text(trUi('جلسة 15 د'), style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SmartSessionScreen(
                        appState: appState,
                        onOpenSrs: onJumpToSrs,
                        onOpenPractice: onJumpToPractice,
                        onOpenGemini: onJumpToGemini,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.bolt_rounded, size: 16, color: Color(0xFFEAB308)),
                  label: Text(trUi('3 د سريع'), style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Blitz60Screen(appState: appState))),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.healing_rounded, size: 16, color: Colors.redAccent),
                  label: Text(trUi('علاج الأخطاء'), style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WeaknessDrillScreen(appState: appState))),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.compass_calibration_rounded, size: 16, color: Color(0xFF0EA5E9)),
                  label: Text(trUi('تحديد مستواك'), style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlacementTestScreen(appState: appState))),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.wb_sunny_rounded, size: 16, color: Colors.orange),
                  label: Text(trUi('☀️ مراجعة 5 د'), style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w600)),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => QuickRoutineScreen(appState: appState, isStreakRescue: false)),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Architectural CEFR Level Selector
          Wrap(runSpacing:8,
            children: appState.levels.map((lvl) {
              final unlocked = appState.isTeacherLevelUnlocked(lvl.level);
              final selected = lvl.level == appState.activeLevel;
              final baseColor = unlocked ? ArticleColors.levelColor(lvl.level) : DmTheme.mutedText(context);
              final color = unlocked ? DmTheme.contrastText(context, baseColor) : baseColor;
              final fillColor = unlocked
                  ? (isDark ? baseColor : (Color.lerp(baseColor, Colors.black, 0.28) ?? baseColor))
                  : baseColor;
              final pct = (appState.levelProgress(lvl.level) * 100).round();
              return SizedBox(width: (MediaQuery.sizeOf(context).width-52)/3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Semantics(
                    button: true,
                    selected: selected,
                    label: '${lvl.level}, $pct%, ${unlocked ? 'unlocked' : 'locked'}',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        if (unlocked) {
                          appState.setActiveLevel(lvl.level);
                        } else {
                          const prevMap = CourseExtension.previous;
                          final prev = prevMap[lvl.level] ?? 'A1';
                          showAutoSnack(
                            context,
                            trUiFmt('🔒 مستوى {0} مقفول — اجتز امتحان {1} (أو أكمل وحداته) لفتحه.', [lvl.level, prev]),
                            actionLabel: trUiFmt('امتحان {0}', [prev]),
                            onAction: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MockExamScreen(level: prev, appState: appState))),
                            seconds: 3,
                          );
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                        decoration: BoxDecoration(
                          color: selected ? fillColor : DmTheme.cardBg(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected ? fillColor : (unlocked ? color.withValues(alpha: 0.45) : DmTheme.border(context)),
                            width: selected ? 1.8 : 1,
                          ),
                          boxShadow: selected
                              ? [
                                  BoxShadow(
                                    color: fillColor.withValues(alpha: isDark ? 0.28 : 0.25),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                                  size: 13,
                                  color: selected ? (isDark ? const Color(0xFF090D12) : Colors.white) : color,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  lvl.level,
                                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: selected ? (isDark ? const Color(0xFF090D12) : Colors.white) : color),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            Text(
                              '$pct%',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: selected ? (isDark ? const Color(0xFF090D12) : Colors.white) : DmTheme.mutedText(context)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          if (currentLevelObj != null) ...[
            const SizedBox(height: 16),
            Container(
              constraints: const BoxConstraints(minHeight: 136),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.asset(appState.levelImageAsset(currentLevelObj.level), fit: BoxFit.cover, excludeFromSemantics: true),
                  ),
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.black.withValues(alpha: 0.86), Colors.black.withValues(alpha: 0.16)],
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 136),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 48, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            trUiFmt('{0} (12 وحدة)', [currentLevelObj.titleAr]),
                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            currentLevelObj.descriptionAr,
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, height: 1.35),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ...currentLevelObj.units.asMap().entries.map((e) => _buildUnitCard(context, e.value, e.key)),
            if (lvlExamsCount > 0) ...[
              const SizedBox(height: 4),
              Container(
                decoration: BoxDecoration(
                  color: ArticleColors.levelColor(effectiveLevel).withValues(alpha: isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ArticleColors.levelColor(effectiveLevel).withValues(alpha: 0.35)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: ArticleColors.levelColor(effectiveLevel).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(Icons.workspace_premium_rounded, color: ArticleColors.levelColor(effectiveLevel), size: 26),
                  ),
                  title: Text(
                    trUiFmt('نماذج امتحان DeutschMeister ({0}) — {1} نموذج', [effectiveLevel, lvlExamsCount]),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  subtitle: Text(trUi('تبديل عشوائي بدون تكرار + زر توليد نموذج جديد عبر Gemini'), style: TextStyle(fontSize: 12, color: DmTheme.mutedText(context))),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MockExamScreen(level: effectiveLevel, appState: appState))),
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: AdBannerSlot(appState: appState, useBottomSafeArea: false),
          ),
        ],
      ),
    );
  }

  Widget _buildUnitCard(BuildContext context, LessonUnit unit, int unitIdx) {
    final isUnlocked = appState.isUnitUnlockedInLevel(unit.level, unitIdx);
    final isDone = appState.completedUnits.contains(unit.id);
    final mem = appState.unitMemoryStrength(unit.id);
    final isDark = DmTheme.isDark(context);
    final rawColor = isUnlocked ? ArticleColors.levelColor(unit.level) : DmTheme.mutedText(context);
    final color = isUnlocked ? DmTheme.contrastText(context, rawColor) : rawColor;
    final memColor = mem >= 0.7 ? const Color(0xFF10B981) : (mem >= 0.45 ? Colors.orange : Colors.redAccent);
    final memTextColor = isDark
        ? memColor
        : (mem >= 0.7 ? const Color(0xFF047857) : (mem >= 0.45 ? const Color(0xFFB45309) : const Color(0xFFB91C1C)));
    final statusDesc = !isUnlocked ? 'locked' : (isDone ? 'completed' : 'available');

    return Opacity(
      opacity: isUnlocked ? 1.0 : 0.70,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: DmTheme.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDone
                ? const Color(0xFF10B981).withValues(alpha: 0.35)
                : DmTheme.border(context),
          ),
        ),
        child: Semantics(
          button: true,
          label: '${unit.number}. ${unit.titleAr}, ${unit.titleDe}, $statusDesc',
          excludeSemantics: true,
          child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            if (!isUnlocked) {
              showAutoSnack(
                context,
                trUiFmt('🔒 أكمل الوحدة {0} أولاً لفتح الوحدة {1}.', [unit.number - 1, unit.number]),
                seconds: 3,
              );
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => UnitDetailScreen(unit: unit, appState: appState, onJumpToGemini: onJumpToGemini)),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: !isUnlocked
                        ? Colors.grey.withValues(alpha: 0.16)
                        : (isDone ? const Color(0xFF10B981).withValues(alpha: 0.16) : color.withValues(alpha: 0.14)),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: !isUnlocked
                      ? const Icon(Icons.lock_rounded, color: Colors.grey, size: 22)
                      : (isDone
                          ? const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 26)
                          : Text('${unit.number}', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 18))),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(unit.titleAr, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 1),
                      GermanText(unit.titleDe, style: TextStyle(fontSize: 12.8, color: color, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 5),
                      Text(
                        trUiFmt('📚 {0} كلمة • 📐 {1} قاعدة • 🗣️ {2} محادثة • ✏️ {3} تمرين', [unit.vocabulary.length, unit.grammar.length, unit.dialogues.length, unit.exercises.length]),
                        style: TextStyle(fontSize: 11.8, color: DmTheme.mutedText(context)),
                      ),
                      if (isDone) ...[
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            Icon(Icons.battery_charging_full_rounded, size: 15, color: memColor),
                            const SizedBox(width: 5),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: mem,
                                  minHeight: 5.5,
                                  backgroundColor: memColor.withValues(alpha: 0.16),
                                  color: memColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              trUiFmt('قوة التذكّر {0}%', [(mem * 100).round()]),
                              style: TextStyle(fontSize: 11.2, color: memTextColor, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(
                  isUnlocked ? Icons.chevron_right_rounded : Icons.lock_outline_rounded,
                  color: DmTheme.mutedText(context),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}
