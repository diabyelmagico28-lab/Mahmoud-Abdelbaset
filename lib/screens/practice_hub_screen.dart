import 'plus_course.dart';
import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/dm_theme.dart';
import '../widgets/app_snack.dart';
import 'arabic_traps_screen.dart';
import 'article_blitz_game.dart';
import 'audio_commute_screen.dart';
import 'cheat_sheet_screen.dart';
import 'dictionary_screen.dart';
import 'match_madness_game.dart';
import 'mistake_bank_screen.dart';
import 'picture_description_screen.dart';
import 'question_bank_screen.dart';
import 'speaking_studio_screen.dart';
import 'stories_screen.dart';
import 'diktat_screen.dart';
import 'exam_master_screen.dart';
import 'germany_life_screen.dart';
import 'grammar_labs_screen.dart';
import 'skill_radar_screen.dart';
import 'memory_studio_screen.dart';
import 'pronunciation_lab_screen.dart';
import 'schreiben_studio_screen.dart';
import 'ai_writing_pro_screen.dart';
import 'arabic_accent_coach_screen.dart';
import 'exam_panic_timed_screen.dart';
import 'grammar_pro_studio_screen.dart';
import 'article_reader_screen.dart';
import 'blitz_60_screen.dart';
import 'phone_call_sim_screen.dart';
import 'sleep_car_radio_screen.dart';
import 'street_german_screen.dart';
import 'unified_tool_hub_screen.dart';
import 'verb_blitz_screen.dart';
import 'weakness_drill_screen.dart';
import 'verb_conjugator_screen.dart';
import 'verbs_prepositions_screen.dart';
import 'video_shadowing_screen.dart';
import '../services/app_strings.dart';

class _HubTool {
  final String cat; // LISTEN | GRAMMAR | READ | EXAM
  final String title;
  final String subtitle;
  final String searchKeywords;
  final IconData icon;
  final Color color;
  final int mergedCount;
  final VoidCallback onTap;

  const _HubTool({
    required this.cat,
    required this.title,
    required this.subtitle,
    this.searchKeywords = '',
    required this.icon,
    required this.color,
    this.mergedCount = 0,
    required this.onTap,
  });
}

class PracticeHubScreen extends StatefulWidget {
  final AppState appState;
  final VoidCallback onJumpToGemini;

  const PracticeHubScreen({super.key, required this.appState, required this.onJumpToGemini});

  @override
  State<PracticeHubScreen> createState() => _PracticeHubScreenState();
}

class _PracticeHubScreenState extends State<PracticeHubScreen> {
  String _cat = 'ALL'; // ALL | LISTEN | GRAMMAR | READ | EXAM
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  AppState get appState => widget.appState;
  VoidCallback get onJumpToGemini => widget.onJumpToGemini;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesFilter(String cat, String title, String subtitle, [String extra = '']) {
    if (_cat != 'ALL' && _cat != cat) return false;
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        subtitle.toLowerCase().contains(q) ||
        extra.toLowerCase().contains(q);
  }

  Widget _buildWeeklyChallengesCard(BuildContext context) {
    final challenges = [
      (id: 'units', title: trUi('إتمام 3 وحدات هذا الأسبوع'), current: appState.weeklyUnitsDone, target: 3, bonus: 60),
      (id: 'reviews', title: trUi('مراجعة 30 بطاقة ذكية'), current: appState.weeklyReviewsDone, target: 30, bonus: 50),
      (id: 'xp', title: trUi('تجميع 250 XP خلال الأسبوع'), current: appState.weeklyXpEarned, target: 250, bonus: 80),
    ];
    final doneCount = challenges.where((c) => c.current >= c.target).length;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: DmTheme.border(context)),
      ),
      child: ExpansionTile(
        shape: const Border(),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.emoji_events_rounded, color: Colors.amber, size: 22),
        ),
        title: Text(trUi('تحديات الأسبوع 🏆'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        subtitle: Text(trUiFmt('مكتمل {0} من 3 • تتجدد تلقائياً كل أسبوع', [doneCount]), style: TextStyle(fontSize: 11.8, color: DmTheme.mutedText(context))),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        children: challenges.map((c) {
          final ratio = (c.current / c.target).clamp(0.0, 1.0);
          final reached = c.current >= c.target;
          final claimed = appState.weeklyClaimedIds.contains(c.id);
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${c.title} (${c.current.clamp(0, c.target)}/${c.target})',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (claimed)
                      Chip(
                        label: Text(trUi('تم الاستلام ✅'), style: const TextStyle(fontSize: 10.5)),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                      )
                    else if (reached)
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          minimumSize: const Size(48, 44),
                        ),
                        onPressed: () async {
                          final ok = await appState.claimWeeklyChallenge(c.id, c.bonus);
                          if (ok && context.mounted) {
                            setState(() {});
                            showAutoSnack(context, trUiFmt('مبروك! استلمت +{0} XP مكافأة التحدي 🏆', [c.bonus]));
                          }
                        },
                        child: Text(trUiFmt('استلم +{0} XP', [c.bonus]), style: const TextStyle(fontSize: 11.5)),
                      )
                    else
                      Text('+${c.bonus} XP', style: TextStyle(fontSize: 11.5, color: DmTheme.isDark(context) ? Colors.amber.shade300 : const Color(0xFF92400E), fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    color: reached ? const Color(0xFF0E9F6E) : Colors.amber,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  List<_HubTool> _allTools(BuildContext context) {
    final isAr = appState.nativeLanguage == 'ar';
    return [
      // LISTEN (4 clean items merged from 8)
      _HubTool(
        cat: 'LISTEN',
        title: trUi('مختبر النطق والمخارج والإملاء'),
        subtitle: trUi('نطق + مخارج + لكنة + إملاء'),
        searchKeywords: 'pronunciation diktat accent speaking نطق إملاء مخارج لكنة',
        icon: Icons.mic_external_on_rounded,
        color: const Color(0xFF0E9F6E),
        mergedCount: 4,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('استوديو النطق'),
                  icon: Icons.mic_external_on_rounded,
                  builder: (_) => SpeakingStudioScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('مختبر النطق'),
                  icon: Icons.record_voice_over_rounded,
                  builder: (_) => PronunciationLabScreen(appState: appState),
                ),
                HubSubTab(
                  label: isAr ? trUi('لكنة العرب') : trUi('المخارج'),
                  icon: Icons.spatial_audio_off_rounded,
                  builder: (_) => ArabicAccentCoachScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('الإملاء'),
                  icon: Icons.hearing_rounded,
                  builder: (_) => DiktatScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'LISTEN',
        title: trUi('الاستماع الحر والمواصلات'),
        subtitle: trUi('المواصلات + راديو القيادة والنوم'),
        searchKeywords: 'commute sleep radio مواصلات راديو قيادة نوم',
        icon: Icons.headphones_rounded,
        color: Colors.teal,
        mergedCount: 2,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('وضع المواصلات'),
                  icon: Icons.headphones_rounded,
                  builder: (_) => AudioCommuteScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('راديو القيادة'),
                  icon: Icons.bedtime_rounded,
                  builder: (_) => SleepCarRadioScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'LISTEN',
        title: trUi('محاكي المكالمات'),
        subtitle: trUi('A1–C2 • مكالمة ألمانية حقيقية 📞'),
        icon: Icons.call_rounded,
        color: Colors.green.shade700,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PhoneCallSimScreen(appState: appState))),
      ),
      _HubTool(
        cat: 'LISTEN',
        title: trUi('ألماني الشارع'),
        subtitle: trUi('A2–B2 • 40 اختصار واقعي بالصوت'),
        icon: Icons.forum_rounded,
        color: Colors.teal.shade700,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StreetGermanScreen(appState: appState))),
      ),

      // GRAMMAR (3 clean hubs merged from 10)
      _HubTool(
        cat: 'GRAMMAR',
        title: trUi('استوديو القواعد الشامل'),
        subtitle: trUi('Pro + مختبرات + ملخص + فخاخ'),
        searchKeywords: 'grammar tekamolo labs cheat sheet traps قواعد مختبر بطاقة فخاخ أخطاء',
        icon: Icons.auto_fix_high_rounded,
        color: Colors.deepPurpleAccent,
        mergedCount: 4,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('القواعد Pro'),
                  icon: Icons.auto_fix_high_rounded,
                  builder: (_) => GrammarProStudioScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('مختبر القواعد'),
                  icon: Icons.science_rounded,
                  builder: (_) => GrammarLabsScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('بطاقة القواعد'),
                  icon: Icons.fact_check_rounded,
                  builder: (_) => CheatSheetScreen(appState: appState),
                ),
                HubSubTab(
                  label: isAr ? trUi('فخاخ العرب') : trUi('الأخطاء الشائعة'),
                  icon: Icons.warning_amber_rounded,
                  builder: (_) => ArabicTrapsScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'GRAMMAR',
        title: trUi('مركز الأفعال الشامل'),
        subtitle: trUi('تحدي 1000 فعل + مُصرّف + حروف الجر'),
        searchKeywords: 'verb blitz conjugator prepositions أفعال مصرف حروف جر',
        icon: Icons.table_chart_rounded,
        color: Colors.deepPurple,
        mergedCount: 3,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('تحدي الأفعال'),
                  icon: Icons.bolt_rounded,
                  builder: (_) => VerbBlitzScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('مُصرّف الأفعال'),
                  icon: Icons.table_chart_rounded,
                  builder: (_) => VerbConjugatorScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('حروف الجر'),
                  icon: Icons.link_rounded,
                  builder: (_) => VerbsPrepositionsScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'GRAMMAR',
        title: trUi('ساحة الألعاب السريعة'),
        subtitle: trUiFmt('60ث + توصيل + الأدوات 🏆 {0}', [appState.blitzHighScore]),
        searchKeywords: 'blitz match article game ألعاب 60 ثانية توصيل أدوات',
        icon: Icons.sports_esports_rounded,
        color: Colors.deepOrangeAccent,
        mergedCount: 3,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('60 ثانية'),
                  icon: Icons.flash_on_rounded,
                  builder: (_) => Blitz60Screen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('توصيل الأزواج'),
                  icon: Icons.extension_rounded,
                  builder: (_) => MatchMadnessGame(appState: appState),
                ),
                HubSubTab(
                  label: trUi('تحدي الأدوات'),
                  icon: Icons.style_rounded,
                  builder: (_) => ArticleBlitzGame(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),

      // READ (4 clean items merged from 5)
      _HubTool(
        cat: 'READ',
        title: trUi('القاموس الأوفلاين'),
        subtitle: trUiFmt('{0} مفردة بالصوت', [appState.allVocab.length]),
        icon: Icons.menu_book_rounded,
        color: Colors.green,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DictionaryScreen(appState: appState))),
      ),
      _HubTool(
        cat: 'READ',
        title: trUi('قارئ الأخبار والمقالات'),
        subtitle: trUi('A2–B2 • أخبار DW وترجمة فورية'),
        icon: Icons.article_rounded,
        color: Colors.indigo.shade700,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ArticleReaderScreen(appState: appState))),
      ),
      _HubTool(
        cat: 'READ',
        title: trUi('استوديو الكتابة والخطابات'),
        subtitle: trUi('Schreiben + خطابات رسمية + Du/Sie'),
        searchKeywords: 'writing schreiben letters كتابة خطابات رسمية',
        icon: Icons.edit_note_rounded,
        color: Colors.deepOrange,
        mergedCount: 2,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('استوديو الكتابة'),
                  icon: Icons.edit_note_rounded,
                  builder: (_) => SchreibenStudioScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('الخطابات Pro'),
                  icon: Icons.mark_email_read_rounded,
                  builder: (_) => AiWritingProScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'READ',
        title: trUi('استوديو الذاكرة'),
        subtitle: trUi('Cloze + دفتري + ليلي'),
        icon: Icons.psychology_rounded,
        color: Colors.teal,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemoryStudioScreen(appState: appState))),
      ),

      // EXAM (4 clean items merged from 7)
      _HubTool(
        cat: 'EXAM',
        title: trUi('مركز الامتحانات الشامل'),
        subtitle: trUi('نماذج + إنقاذ التحدث + امتحان 45د'),
        searchKeywords: 'exam panic sprachbausteine امتحانات إنقاذ تحدث',
        icon: Icons.workspace_premium_rounded,
        color: Colors.amber.shade800,
        mergedCount: 2,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('مركز الامتحانات'),
                  icon: Icons.workspace_premium_rounded,
                  builder: (_) => ExamMasterScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('إنقاذ و45د'),
                  icon: Icons.shield_rounded,
                  builder: (_) => ExamPanicTimedScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'EXAM',
        title: trUi('علاج الأخطاء والتدريب الذكي'),
        subtitle: trUiFmt('{0} خطأ • نقاط ضعف • خلط ذكي', [appState.dueMistakes]),
        searchKeywords: 'mistakes weakness interleaving أخطاء ضعف خلط',
        icon: Icons.healing_rounded,
        color: Colors.red,
        mergedCount: 3,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => UnifiedToolHubScreen(
              tabs: [
                HubSubTab(
                  label: trUi('دفتر الأخطاء الذكي'),
                  icon: Icons.healing_rounded,
                  builder: (_) => MistakeBankScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('نقاط الضعف'),
                  icon: Icons.track_changes_rounded,
                  builder: (_) => WeaknessDrillScreen(appState: appState),
                ),
                HubSubTab(
                  label: trUi('الخلط الذكي'),
                  icon: Icons.shuffle_rounded,
                  builder: (_) => InterleavingMixScreen(appState: appState),
                ),
              ],
            ),
          ),
        ),
      ),
      _HubTool(
        cat: 'EXAM',
        title: trUi('الحياة في ألمانيا'),
        subtitle: trUi('مصالح + إنترفيو + سكن'),
        icon: Icons.public_rounded,
        color: Colors.blueGrey,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GermanyLifeScreen(appState: appState))),
      ),
      _HubTool(
        cat: 'EXAM',
        title: trUi('رادار المهارات'),
        subtitle: trUi('مخطط 6 مهارات + عداد'),
        icon: Icons.radar_rounded,
        color: Colors.purple,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SkillRadarScreen(appState: appState))),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final heroes = [
      (
        cat: 'LISTEN',
        title: trUi('الشادوينج'),
        subtitle: trUi('أصوات ألمان حقيقية'),
        image: 'assets/images/speaking_studio.jpg',
        badge: trUi('🎙️ 32 درس'),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VideoShadowingScreen(appState: appState))),
      ),
      (
        cat: 'EXAM',
        title: trUi('بنك الأسئلة'),
        subtitle: trUiFmt('{0} سؤال عشوائي', [appState.questionBank.length]),
        image: 'assets/images/arcade_arena.jpg',
        badge: trUiFmt('🎯 {0} محلول', [appState.seenBankQuestionIds.length]),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => QuestionBankScreen(appState: appState))),
      ),
      (
        cat: 'READ',
        title: trUi('القصص التفاعلية'),
        subtitle: trUiFmt('{0} قصة A1–C2', [appState.stories.length]),
        image: 'assets/images/stories_banner.jpg',
        badge: trUiFmt('📖 {0}/{1}', [appState.completedStories.length, appState.stories.length]),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StoriesListScreen(appState: appState, onJumpToGemini: onJumpToGemini))),
      ),
      (
        cat: 'READ',
        title: trUi('وصف الصور'),
        subtitle: trUiFmt('{0} مشهد + Gemini', [appState.pictureScenes.length]),
        image: 'assets/images/scenes/scene_04.jpg',
        badge: trUiFmt('🖼️ {0}/{1}', [appState.seenSceneIds.length, appState.pictureScenes.length]),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PictureDescriptionScreen(appState: appState))),
      ),
    ];

    final filteredHeroes = heroes.where((h) => _matchesFilter(h.cat, h.title, h.subtitle)).toList();
    final filteredTools = _allTools(context).where((t) => _matchesFilter(t.cat, t.title, t.subtitle, t.searchKeywords)).toList();

    final sectionDefs = [
      (key: 'LISTEN', title: trUi('🎧 الاستماع والنطق والمحادثة')),
      (key: 'GRAMMAR', title: trUi('📐 القواعد والأفعال والألعاب')),
      (key: 'READ', title: trUi('📖 القراءة والكتابة والمفردات')),
      (key: 'EXAM', title: trUi('🎓 الامتحانات والمراجعة الذكية')),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(trUi('ساحة التفاعل والألعاب والأدوات'))),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          ListTile(leading:const Icon(Icons.auto_stories),title:Text(trUi('قصص وتدريبات إضافية')),subtitle:const Text('A1 – C2'),onTap:()=>Navigator.push(context, MaterialPageRoute(builder:(_)=>const PlusCourse()))),
          // Compact Search Bar
          TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: trUi('مسح البحث'),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              hintText: trUi('ابحث عن أداة أو تمرين...'),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Category Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in [
                  {'k': 'ALL', 'l': trUi('الكل')},
                  {'k': 'LISTEN', 'l': trUi('🎧 استماع ونطق')},
                  {'k': 'GRAMMAR', 'l': trUi('📐 قواعد وأفعال')},
                  {'k': 'READ', 'l': trUi('📖 قراءة وكتابة')},
                  {'k': 'EXAM', 'l': trUi('🎓 امتحانات وألمانيا')},
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(c['l']!, style: const TextStyle(fontSize: 12)),
                      selected: _cat == c['k'],
                      onSelected: (_) => setState(() => _cat = c['k']!),
                    ),
                  ),
              ],
            ),
          ),

          // Sleek Horizontal Featured Studios Strip
          if (filteredHeroes.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 160 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.8),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filteredHeroes.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  final h = filteredHeroes[i];
                  return _featuredCarouselCard(
                    context,
                    title: h.title,
                    subtitle: h.subtitle,
                    image: h.image,
                    badge: h.badge,
                    onTap: h.onTap,
                  );
                },
              ),
            ),
          ],

          if (_cat == 'ALL' && _query.trim().isEmpty && !appState.zenMode) ...[
            const SizedBox(height: 12),
            _buildWeeklyChallengesCard(context),
          ],

          if (filteredTools.isEmpty && filteredHeroes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.search_off_rounded, size: 44, color: Colors.grey.shade500),
                    const SizedBox(height: 8),
                    Text(trUi('لا توجد أدوات مطابقة لبحثك.'), style: TextStyle(color: DmTheme.mutedText(context))),
                  ],
                ),
              ),
            )
          else
            for (final sec in sectionDefs)
              if (filteredTools.any((t) => t.cat == sec.key)) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Text(
                    sec.title,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
                GridView(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 146 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.7),
                  ),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: filteredTools
                      .where((t) => t.cat == sec.key)
                      .map((t) => _bentoTile(context, t))
                      .toList(),
                ),
              ],
        ],
      ),
    );
  }

  Widget _featuredCarouselCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String image,
    required String badge,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 224,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: DmTheme.border(context)),
          boxShadow: DmTheme.isDark(context)
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(image, fit: BoxFit.cover, excludeFromSemantics: true),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.10),
                      const Color(0xFF060E14).withValues(alpha: 0.88),
                    ],
                  ),
                ),
              ),
              PositionedDirectional(
                top: 10,
                end: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 10.8, fontWeight: FontWeight.w700)),
                ),
              ),
              Positioned(
                bottom: 12,
                left: 12,
                right: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bentoTile(BuildContext context, _HubTool t) {
    final isDark = DmTheme.isDark(context);
    return Container(
      decoration: BoxDecoration(
        color: DmTheme.cardBg(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.color.withValues(alpha: isDark ? 0.28 : 0.18)),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            t.color.withValues(alpha: isDark ? 0.12 : 0.06),
            DmTheme.cardBg(context),
          ],
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: t.onTap,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: t.color.withValues(alpha: isDark ? 0.22 : 0.14),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(t.icon, color: t.color, size: 22),
                  ),
                  if (t.mergedCount > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: t.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${t.mergedCount}x',
                        style: TextStyle(fontSize: 10.8, fontWeight: FontWeight.w800, color: DmTheme.contrastText(context, t.color)),
                      ),
                    ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, height: 1.25), maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 3),
                  Text(t.subtitle, style: TextStyle(fontSize: 11.2, color: DmTheme.mutedText(context)), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
