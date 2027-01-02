import '../services/course_extension.dart';
import '../services/plus_progress.dart';
import '../services/exam_session.dart';
import '../models/exam_rules.dart';
import '../services/study_tools.dart';
import '../services/teacher_memory.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/academic_models.dart';
import '../models/curriculum_models.dart';
import '../models/story_models.dart';
import '../services/app_strings.dart';
import '../services/curriculum_repository.dart';
import '../services/edge_tts_service.dart';
import '../services/sound_service.dart';
import '../services/srs_engine.dart';
import '../services/gemini_service.dart';
import '../services/notification_service.dart';
import '../services/tts_service.dart';

/// Developer-only unlock tools. Compile-time flag, OFF in every store build.
/// Enable locally with: flutter run --dart-define=DM_DEV_TOOLS=true
const bool kDevToolsEnabled = bool.fromEnvironment('DM_DEV_TOOLS', defaultValue: false);

class AppState extends ChangeNotifier {
  static const _kXp = 'dm_xp';
  static const _kStreak = 'dm_streak';
  static const _kStreakFreezes = 'dm_streak_freezes';
  static const _kLastActive = 'dm_last_active';
  static const _kDailyGoalMin = 'dm_daily_goal_min';
  static const _kTodayMin = 'dm_today_min';
  static const _kCompletedUnits = 'dm_completed_units';
  static const _kUnitLastReviewed = 'dm_unit_last_reviewed';
  static const _kCompletedStories = 'dm_completed_stories';
  static const _kMistakeIds = 'dm_mistake_ids';
  static const _kSrsMap = 'dm_srs_map';
  static const _kApiKey = 'dm_gemini_api_key';
  static const _kModel = 'dm_gemini_model';
  static const _kDarkMode = 'dm_dark_mode';
  static const _kSoundEnabled = 'dm_sound_enabled';
  static const _kTtsRate = 'dm_tts_rate';
  static const _kSelectedLevel = 'dm_selected_level';
  static const _kBlitzHighScore = 'dm_blitz_high_score';
  static const _kBlitz60HighScore = 'dm_blitz60_high_score';
  static const _kCompletedMockExams = 'dm_completed_mock_exams';
  static const _kSeenBankQs = 'dm_seen_bank_qs';
  static const _kSeenScenes = 'dm_seen_scenes';
  static const _kSeenStoryQs = 'dm_seen_story_qs';
  static const _kAiProviderMode = 'dm_ai_provider_mode';
  static const _kCallModel = 'dm_gemini_call_model';
  static const _kGroqKey = 'dm_groq_api_key';
  static const _kGroqModel = 'dm_groq_model';
  static const _kOpenRouterKey = 'dm_openrouter_api_key';
  static const _kOpenRouterModel = 'dm_openrouter_model';
  static const _kTtsPitch = 'dm_tts_pitch';
  static const _kTtsVoiceName = 'dm_tts_voice_name';
  static const _kTtsVoiceLocale = 'dm_tts_voice_locale';
  static const _kUseGeminiTts = 'dm_use_gemini_tts';
  static const _kGeminiTtsVoice = 'dm_gemini_tts_voice';
  static const _kVideoTranscripts = 'dm_video_transcripts';
  static const _kSavedShadowingVideos = 'dm_saved_shadowing_videos';
  static const _kShadowingVault = 'dm_shadowing_vault';
  static const _kThemePreset = 'dm_theme_preset';
  static const _kZenMode = 'dm_zen_mode';
  static const _kFontScale = 'dm_font_scale';
  static const _kAiPersona = 'dm_ai_persona';
  static const _kAiDailyGemini = 'dm_ai_daily_gemini';
  static const _kAiDailyGroq = 'dm_ai_daily_groq';
  static const _kAiDailyOpenRouter = 'dm_ai_daily_openrouter';
  static const _kStudyHeatmap = 'dm_study_heatmap';
  static const _kAiDailyDate = 'dm_ai_daily_date';
  static const _kBookmarkedQs = 'dm_bookmarked_qs';
  static const _kVideoResume = 'dm_video_resume';
  static const _kVideoBookmarks = 'dm_video_bookmarks';
  static const _kVideoBestScores = 'dm_video_best_scores';
  static const _kLastBackupIso = 'dm_last_backup_iso';
  static const _kCustomSrsVocab = 'dm_custom_srs_vocab';
  static const _kExamTargetDate = 'dm_exam_target_date';
  static const _kPlacementDone = 'dm_placement_done';
  static const _kPlacementLevel = 'dm_placement_level';
  static const _kDevUnlockAll = 'dm_dev_unlock_all';
  static const _kMemory = 'dm_teacher_memory_760';
  TeacherMemory memory = TeacherMemory();

  Future<void> recordVoiceAttempt(String level,Iterable<String> tokens,List<String> difficult) async {
    memory.pronunciation(level,tokens,difficult);
    await _saveMemory();
    notifyListeners();
  }

  Future<void> countVoiceRequest() async {
    try{await _incrementAiUsage('Gemini');}catch(_){debugPrint('Voice usage unavailable');}
  }

  Future<void> rememberConversation(String level,int turns) async {
    if(turns<=0||!TeacherMemory.levels.contains(level))return;
    memory.conversation(level,turns);
    await _saveMemory();
    notifyListeners();
  }

  Future<void> _saveMemory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kMemory, jsonEncode(memory.toJson()));
    } catch (_) {
      // A storage failure must not interrupt the exercise or its normal scoring.
      debugPrint('Teacher history could not be saved');
    }
  }

  Future<void> _rememberAnswer(String id, bool correct) {
    for (final q in questionBank) {
      if (q.id == id) {
        memory.answer(q.level, q.category, correct);
        return _saveMemory();
      }
    }
    for (final level in levels) {
      for (final unit in level.units) {
        for (final e in unit.exercises.followedBy(unit.grammar.expand((g) => g.exercises))) {
          if (e.id == id) {
            memory.answer(level.level, e.category, correct);
            return _saveMemory();
          }
        }
      }
    }
    return Future.value();
  }

  static const _kTeacherProgress = 'dm_teacher_progress';
  static const _kUseEdgeTts = 'dm_use_edge_tts';
  static const _kEdgeDeVoice = 'dm_edge_de_voice';
  static const _kEdgeArVoice = 'dm_edge_ar_voice';
  static const _kLastAppSeenIso = 'dm_last_app_seen_iso';
  static const _kNotifReminders = 'dm_notif_reminders';
  static const _kNotifTeacherCall = 'dm_notif_teacher_call';
  static const _kOnboardingDone = 'dm_onboarding_done';
  static const _kLearningGoal = 'dm_learning_goal';
  static const _kStudentName = 'dm_student_name';
  static const _kWeeklyKey = 'dm_weekly_key';
  static const _kWeeklyUnits = 'dm_weekly_units';
  static const _kWeeklyReviews = 'dm_weekly_reviews';
  static const _kWeeklyXp = 'dm_weekly_xp';
  static const _kWeeklyClaimed = 'dm_weekly_claimed';
  static const _kWelcomeRefreshDismissed = 'dm_welcome_refresh_dismissed';
  static const _kNativeLang = 'dm_native_lang';

  bool isLoading = true;
  List<CefrLevel> levels = [];
  List<InteractiveStory> stories = [];
  ExtraAcademicData? extraData;
  List<QuestionBankItem> questionBank = [];
  List<MockExam> mockExams = [];
  List<PictureScene> pictureScenes = [];

  int xp = 0;
  int streak = 1;
  int streakFreezes = 2;
  int dailyGoalMinutes = 10;
  int todayMinutes = 0;
  int blitzHighScore = 0;
  int blitz60HighScore = 0;

  Set<String> completedUnits = {};
  Map<String, DateTime> unitLastReviewed = {};
  Set<String> completedStories = {};
  Set<String> mistakeIds = {};
  static const _masteredKey='dm_mastered_mistakes';
  final masteredMistakes=<String>{};
  static const _reviewKey = 'dm_review_schedule';
  final Map<String,int> reviewAt = {};
  final Map<String,int> reviewStep = {};
  bool dueMistake(String id) => (reviewAt[id] ?? 0) <= DateTime.now().millisecondsSinceEpoch;
  int get dueMistakes => mistakeIds.where(dueMistake).length;
  Map<String,dynamic> get schedule => {'at': reviewAt, 'step': reviewStep};
  void restoreSchedule(dynamic data) {
    reviewAt.clear();
    reviewStep.clear();
    if (data is! Map) return;
    for (final id in mistakeIds) {
      final time = data['at'] is Map ? data['at'][id] : null;
      final step = data['step'] is Map ? data['step'][id] : null;
      if (time is int && step is int && step >= 1 && step <= 3) {
        reviewAt[id] = time;
        reviewStep[id] = step;
      }
    }
  }

  ({String id,String question,List<String> options,String answer,String explanation})? grammarReview(String level) {
    const grammar={'artikel','plural','praepositionen','kasus','verben','satzbau','adjektive','relativsatz','passiv','konjunktiv','nebensatz','trennbar','grammar'};
    final ids=mistakeIds.where(dueMistake).toSet();
    if(ids.isEmpty)return null;
    final candidates=<({String id,String question,List<String> options,String answer,String explanation})>[];
    for(final q in questionBank){
      if(q.level==level && ids.contains(q.id)&&grammar.contains(q.category)){
        candidates.add((id:q.id,question:q.question,options:q.options,answer:q.answer,explanation:q.explanation));
      }
    }
    for(final e in CurriculumRepository().getAllExercises(levels,filterLevel:level)){
      if(ids.contains(e.id)&&grammar.contains(e.category)){
        candidates.add((id:e.id,question:e.questionAr,options:e.options,answer:e.answer,explanation:e.explanationAr));
      }
    }
    candidates.removeWhere((q)=>q.options.length<2||!q.options.contains(q.answer));
    candidates.sort((a,b)=>(mistakeCounts[b.id]??0).compareTo(mistakeCounts[a.id]??0));
    return candidates.isEmpty?null:candidates.first;
  }

  List<VocabItem> teacherWords(LessonUnit unit){
    final eligible=levels.where((l)=>l.level==unit.level)
        .expand((l)=>l.units.take(unlockedUnitCountForLevel(l.level)))
        .expand((u)=>u.vocabulary);
    final due=eligible.where((v)=>srsStates[v.id]?.isDue==true).toList()
      ..sort((a,b){
        final x=srsStates[a.id]!,y=srsStates[b.id]!;
        final gap=x.repetitions.compareTo(y.repetitions);
        return gap!=0?gap:x.nextReview.compareTo(y.nextReview);
      });
    final seen=<String>{};
    return due.followedBy(unit.vocabulary.where((v)=>!srsStates.containsKey(v.id)))
        .followedBy(unit.vocabulary).where((v)=>seen.add(v.id)).take(5).toList();
  }

  String callFocus(String level) {
    final next=grammarReview(level);
    if(next!=null)return 'Übe passend zum Gespräch: ${GeminiService.compact(next.answer,60)}.';
    return memory.focus(level);
  }

  String get teachingFocus {
    if (mistakeIds.isEmpty) return '';
    final ids = mistakeIds.where(dueMistake).toList()
      ..sort((a,b) => (mistakeCounts[b] ?? 0).compareTo(mistakeCounts[a] ?? 0));
    if (ids.isEmpty) return '';
    final id = ids.first;
    for (final q in questionBank) {
      if (q.id == id) return 'Übe bei Gelegenheit: ${q.category}, Beispiel: ${q.answer}.';
    }
    for (final e in allExercises) {
      if (e.id == id) return 'Übe bei Gelegenheit: ${e.category}, Beispiel: ${e.answer}.';
    }
    return '';
  }

  static const _countsKey = 'dm_mistake_counts';
  final Map<String, int> mistakeCounts = {};

  void _restoreCounts(Object? source) {
    mistakeCounts.clear();
    for (final id in mistakeIds) {
      final n = source is Map ? source[id] : null;
      mistakeCounts[id] = n is int && n > 0 ? n : 1;
    }
  }
  Set<String> completedMockExamIds = {};
  Set<String> seenBankQuestionIds = {};
  Set<String> seenSceneIds = {};
  Set<String> seenStoryQuestionIds = {};
  Map<String, SrsCardState> srsStates = {};

  String geminiApiKey = '';
  String geminiModel = 'gemini-3.8-flash';
  String geminiCallModel = 'gemini-3.5-flash-lite';
  bool isDarkMode = false;
  bool soundEnabled = true;
  double ttsRate = 0.48;
  String activeLevel = 'A1';
  String aiProviderMode = 'auto'; // 'auto' | 'gemini' | 'groq' | 'openrouter'
  String groqApiKey = '';
  String groqModel = 'openai/gpt-oss-120b';
  String openRouterApiKey = '';
  String openRouterModel = 'openrouter/free';
  double ttsPitch = 1.0;
  String? ttsVoiceName;
  String? ttsVoiceLocale;
  bool useGeminiTts = false; // Default: Enhanced/Premium offline device voice
  String geminiTtsVoice = 'Kore';
  bool useEdgeTts = false;
  String edgeGermanVoice = 'de-DE-KatjaNeural';
  String edgeArabicVoice = 'ar-EG-SalmaNeural';
  bool shouldShowIncomingTeacherCall = false;
  int hoursSinceLastVisit = 0;
  bool notifRemindersEnabled = true;
  bool notifTeacherCallEnabled = true;
  bool onboardingDone = false;
  String learningGoalAr = '';
  String studentName = '';
  String weeklyChallengeKey = '';
  int weeklyUnitsDone = 0;
  int weeklyReviewsDone = 0;
  int weeklyXpEarned = 0;
  Set<String> weeklyClaimedIds = {};
  String welcomeRefreshDismissedDate = '';
  String nativeLanguage = 'ar'; // 'ar' | 'en' | 'tr' | 'fr'
  Map<String, String> videoTranscriptCache = {};
  List<Map<String, String>> savedShadowingVideos = [];
  List<Map<String, String>> shadowingVault = [];
  List<Map<String, String>> offlineFaqs = [];
  String themePreset = 'navy'; // navy | berlin | emerald | paper
  bool zenMode = false;
  double readingFontScale = 1.0;
  String aiPersona = 'egyptian_tutor';
  int aiDailyGeminiCount = 0;
  int aiDailyGroqCount = 0;
  int aiDailyOpenRouterCount = 0;
  Map<String, int> studyHeatmap = {};
  Set<String> bookmarkedQuestionIds = {};
  Map<String, int> videoResumeSeconds = {};
  Map<String, List<int>> videoBookmarks = {};
  Map<String, int> videoBestScores = {};
  String? lastBackupIso;
  String? examTargetDateIso;
  bool placementCompleted = false;
  String? placementUnlockedLevel;
  bool devUnlockAll = false;
  Map<String, dynamic> teacherSavedProgress = {};
  List<VocabItem> contextCards = [];
  List<VocabItem> customSrsVocab = [];

  String? pendingGeminiContext;
  String? pendingGeminiPrompt;
  int _langEpoch = 0;
  List<VocabItem>? _memoVocab;
  List<ExerciseItem>? _memoExercises;
  int _memoLevelsRefHash = -1;
  int _memoCustomVocabLen = -1;

  void _invalidateDerivedCaches() {
    _memoVocab = null;
    _memoExercises = null;
  }

  static bool shouldTriggerIncomingCall({
    required bool notifTeacherCallEnabled,
    required int hoursAbsent,
    required int currentHour,
  }) =>
      notifTeacherCallEnabled && hoursAbsent >= 24 && currentHour >= 12 && currentHour < 22;

  Future<void> init() async {
    isLoading = true;
    notifyListeners();

    try {
    final prefs = await SharedPreferences.getInstance();
    await _recoverRestore(prefs);
    final savedLangInit = prefs.getString(_kNativeLang) ?? 'ar';
    nativeLanguage = AppStrings.supportedCodes.contains(savedLangInit) ? savedLangInit : 'ar';
    await AppStrings.loadUiTranslations(nativeLanguage);
    await _loadCurriculumData(nativeLanguage);

    xp = prefs.getInt(_kXp) ?? 0;
    streak = prefs.getInt(_kStreak) ?? 1;
    streakFreezes = prefs.getInt(_kStreakFreezes) ?? 2;
    dailyGoalMinutes = prefs.getInt(_kDailyGoalMin) ?? 10;
    todayMinutes = prefs.getInt(_kTodayMin) ?? 0;
    blitzHighScore = prefs.getInt(_kBlitzHighScore) ?? 0;
    blitz60HighScore = prefs.getInt(_kBlitz60HighScore) ?? 0;
    completedUnits = (prefs.getStringList(_kCompletedUnits) ?? []).toSet();
    completedStories = (prefs.getStringList(_kCompletedStories) ?? []).toSet();
    masteredMistakes
      ..clear()
      ..addAll(prefs.getStringList(_masteredKey) ?? []);
    mistakeIds = (prefs.getStringList(_kMistakeIds) ?? []).toSet();
    try {
      _restoreCounts(jsonDecode(prefs.getString(_countsKey) ?? '{}'));
    } on FormatException {
      _restoreCounts(null);
    }
    completedMockExamIds = (prefs.getStringList(_kCompletedMockExams) ?? []).toSet();
    seenBankQuestionIds = (prefs.getStringList(_kSeenBankQs) ?? []).toSet();
    seenSceneIds = (prefs.getStringList(_kSeenScenes) ?? []).toSet();
    seenStoryQuestionIds = (prefs.getStringList(_kSeenStoryQs) ?? []).toSet();
    try {
      restoreSchedule(jsonDecode(prefs.getString(_reviewKey) ?? '{}'));
    } on FormatException {
      restoreSchedule(null);
    }
    geminiApiKey = await KeyVault.read(prefs, _kApiKey);
    final savedM = prefs.getString(_kModel) ?? 'gemini-3.8-flash';
    geminiModel = (savedM.startsWith('gemini-2.') || savedM.isEmpty) ? 'gemini-3.8-flash' : savedM;
    final savedCallM = prefs.getString(_kCallModel) ?? 'gemini-3.5-flash-lite';
    geminiCallModel = (savedCallM.startsWith('gemini-2.') || savedCallM.isEmpty) ? 'gemini-3.5-flash-lite' : savedCallM;
    isDarkMode = prefs.getBool(_kDarkMode) ?? false;
    soundEnabled = prefs.getBool(_kSoundEnabled) ?? true;
    ttsRate = prefs.getDouble(_kTtsRate) ?? 0.48;
    activeLevel = prefs.getString(_kSelectedLevel) ?? 'A1';

    aiProviderMode = prefs.getString(_kAiProviderMode) ?? 'auto';
    groqApiKey = await KeyVault.read(prefs, _kGroqKey);
    groqModel = prefs.getString(_kGroqModel) ?? 'openai/gpt-oss-120b';
    openRouterApiKey = await KeyVault.read(prefs, _kOpenRouterKey);
    openRouterModel = prefs.getString(_kOpenRouterModel) ?? 'openrouter/free';
    if (aiProviderMode == 'deepseek') aiProviderMode = 'auto';
    ttsPitch = prefs.getDouble(_kTtsPitch) ?? 1.0;
    ttsVoiceName = prefs.getString(_kTtsVoiceName);
    ttsVoiceLocale = prefs.getString(_kTtsVoiceLocale);
    useGeminiTts = prefs.getBool(_kUseGeminiTts) ?? false;
    geminiTtsVoice = prefs.getString(_kGeminiTtsVoice) ?? 'Kore';
    useEdgeTts = EdgeTtsService.available && (prefs.getBool(_kUseEdgeTts) ?? false);
    edgeGermanVoice = prefs.getString(_kEdgeDeVoice) ?? 'de-DE-KatjaNeural';
    edgeArabicVoice = prefs.getString(_kEdgeArVoice) ?? AppStrings.defaultEdgeVoiceForNative(nativeLanguage);
    notifRemindersEnabled = prefs.getBool(_kNotifReminders) ?? true;
    notifTeacherCallEnabled = prefs.getBool(_kNotifTeacherCall) ?? true;
    learningGoalAr = prefs.getString(_kLearningGoal) ?? '';
    onboardingDone = (prefs.getBool(_kOnboardingDone) ?? false) || xp > 0 || completedUnits.isNotEmpty;
    studentName = prefs.getString(_kStudentName) ?? '';
    welcomeRefreshDismissedDate = prefs.getString(_kWelcomeRefreshDismissed) ?? '';
    learningGoalAr = AppStrings.localizeOnboardingGoal(learningGoalAr, nativeLanguage);
    final curWeek = isoWeekKey(DateTime.now());
    weeklyChallengeKey = prefs.getString(_kWeeklyKey) ?? '';
    if (weeklyChallengeKey != curWeek) {
      weeklyChallengeKey = curWeek;
      weeklyUnitsDone = 0;
      weeklyReviewsDone = 0;
      weeklyXpEarned = 0;
      weeklyClaimedIds = {};
      await prefs.setString(_kWeeklyKey, curWeek);
      await prefs.setInt(_kWeeklyUnits, 0);
      await prefs.setInt(_kWeeklyReviews, 0);
      await prefs.setInt(_kWeeklyXp, 0);
      await prefs.setStringList(_kWeeklyClaimed, []);
    } else {
      weeklyUnitsDone = prefs.getInt(_kWeeklyUnits) ?? 0;
      weeklyReviewsDone = prefs.getInt(_kWeeklyReviews) ?? 0;
      weeklyXpEarned = prefs.getInt(_kWeeklyXp) ?? 0;
      weeklyClaimedIds = (prefs.getStringList(_kWeeklyClaimed) ?? []).toSet();
    }
    final lastSeenRaw = prefs.getString(_kLastAppSeenIso);
    final nowDt = DateTime.now();
    if (lastSeenRaw != null && lastSeenRaw.isNotEmpty) {
      final prevDt = DateTime.tryParse(lastSeenRaw);
      if (prevDt != null) {
        final hrs = nowDt.difference(prevDt).inHours;
        hoursSinceLastVisit = hrs;
        if (shouldTriggerIncomingCall(
          notifTeacherCallEnabled: notifTeacherCallEnabled,
          hoursAbsent: hrs,
          currentHour: nowDt.hour,
        )) {
          shouldShowIncomingTeacherCall = true;
        }
      }
    }
    await prefs.setString(_kLastAppSeenIso, nowDt.toIso8601String());
    final rawVt = prefs.getString(_kVideoTranscripts);
    if (rawVt != null && rawVt.isNotEmpty) {
      try {
        videoTranscriptCache = Map<String, String>.from(jsonDecode(rawVt) as Map);
      } catch (_) {}
    }
    final rawSv = prefs.getString(_kSavedShadowingVideos);
    if (rawSv != null && rawSv.isNotEmpty) {
      try {
        savedShadowingVideos = (jsonDecode(rawSv) as List).map((e) => Map<String, String>.from(e as Map)).toList();
      } catch (_) {}
    }
    final rawVault = prefs.getString(_kShadowingVault);
    if (rawVault != null && rawVault.isNotEmpty) {
      try {
        shadowingVault = (jsonDecode(rawVault) as List).map((e) => Map<String, String>.from(e as Map)).toList();
      } catch (_) {}
    }
    themePreset = prefs.getString(_kThemePreset) ?? 'navy';
    zenMode = prefs.getBool(_kZenMode) ?? false;
    readingFontScale = prefs.getDouble(_kFontScale) ?? 1.0;
    aiPersona = prefs.getString(_kAiPersona) ?? 'egyptian_tutor';
    if(aiPersona.endsWith('_examiner'))aiPersona='dm_examiner';
    bookmarkedQuestionIds = (prefs.getStringList(_kBookmarkedQs) ?? []).toSet();
    lastBackupIso = prefs.getString(_kLastBackupIso);
    examTargetDateIso = prefs.getString(_kExamTargetDate);
    placementCompleted = prefs.getBool(_kPlacementDone) ?? false;
    placementUnlockedLevel = prefs.getString(_kPlacementLevel);
    devUnlockAll = kDevToolsEnabled && (prefs.getBool(_kDevUnlockAll) ?? false);
    try {
      memory = TeacherMemory.decode(jsonDecode(prefs.getString(_kMemory) ?? '{}'));
    } catch (_) {
      memory = TeacherMemory();
    }
    final rawTp = prefs.getString(_kTeacherProgress);
    if (rawTp != null && rawTp.isNotEmpty) {
      try {
        teacherSavedProgress = Map<String, dynamic>.from(jsonDecode(rawTp) as Map);
      } catch (_) {}
    }
    final savedAiDate = prefs.getString(_kAiDailyDate);
    if (savedAiDate == _dateKey(DateTime.now())) {
      aiDailyGeminiCount = prefs.getInt(_kAiDailyGemini) ?? 0;
      aiDailyGroqCount = prefs.getInt(_kAiDailyGroq) ?? 0;
      aiDailyOpenRouterCount = prefs.getInt(_kAiDailyOpenRouter) ?? 0;
    } else {
      aiDailyGeminiCount = 0;
      aiDailyGroqCount = 0;
      aiDailyOpenRouterCount = 0;
    }
    final rawRes = prefs.getString(_kVideoResume);
    if (rawRes != null && rawRes.isNotEmpty) {
      try {
        videoResumeSeconds = (jsonDecode(rawRes) as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) {}
    }
    final rawVb = prefs.getString(_kVideoBookmarks);
    if (rawVb != null && rawVb.isNotEmpty) {
      try {
        videoBookmarks = (jsonDecode(rawVb) as Map).map((k, v) => MapEntry(k.toString(), (v as List).map((e) => (e as num).toInt()).toList()));
      } catch (_) {}
    }
    final rawHm = prefs.getString(_kStudyHeatmap);
    if (rawHm != null && rawHm.isNotEmpty) {
      try {
        studyHeatmap = (jsonDecode(rawHm) as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) {}
    }
    final rawBest = prefs.getString(_kVideoBestScores);
    if (rawBest != null && rawBest.isNotEmpty) {
      try {
        videoBestScores = (jsonDecode(rawBest) as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
      } catch (_) {}
    }
    final rawCust = prefs.getString(_kCustomSrsVocab);
    if (rawCust != null && rawCust.isNotEmpty) {
      try {
        customSrsVocab = (jsonDecode(rawCust) as List)
            .map((e) => VocabItem.fromJson(Map<String, dynamic>.from(e as Map), (e['level'] ?? 'B1').toString(), 'custom_vault'))
            .toList();
      } catch (_) {}
    }

    _syncTtsConfig();
    SoundService().enabled = soundEnabled;

    final rawSrs = prefs.getString(_kSrsMap);
    if (rawSrs != null && rawSrs.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSrs) as Map<String, dynamic>;
        srsStates = decoded.map((k, v) => MapEntry(k, SrsCardState.fromJson(v as Map<String, dynamic>)));
      } catch (_) {}
    }

    final rawRev = prefs.getString(_kUnitLastReviewed);
    if (rawRev != null && rawRev.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRev) as Map<String, dynamic>;
        unitLastReviewed = decoded.map((k, v) => MapEntry(k, DateTime.parse(v as String)));
      } catch (_) {}
    }

    await _ensureCurrentDay(prefs);
    } catch (e) {
      debugPrint('AppState.init error: $e');
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _ensureCurrentDay(SharedPreferences prefs) async {
    final todayStr = _dateKey(DateTime.now());
    final lastStr = prefs.getString(_kLastActive);
    if (lastStr == null) {
      streak = 1;
      todayMinutes = 0;
      await prefs.setString(_kLastActive, todayStr);
      await prefs.setInt(_kStreak, streak);
    } else if (lastStr != todayStr) {
      todayMinutes = 0;
      await prefs.setInt(_kTodayMin, 0);
      final lastDate = DateTime.tryParse(lastStr);
      if (lastDate != null) {
        final nowLocal = DateTime.now();
        final todayDate = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
        final prevDate = DateTime(lastDate.year, lastDate.month, lastDate.day);
        final diff = (todayDate.difference(prevDate).inHours / 24).round();
        if (diff == 1) {
          streak += 1;
        } else if (diff == 2 && streakFreezes > 0) {
          streakFreezes -= 1;
          await prefs.setInt(_kStreakFreezes, streakFreezes);
        } else if (diff > 1) {
          streak = 1;
        }
      }
      await prefs.setString(_kLastActive, todayStr);
      await prefs.setInt(_kStreak, streak);
    }
  }

  String _dateKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String tr(String key) => AppStrings.t(nativeLanguage, key);

  bool get isRtl => AppStrings.isRtl(nativeLanguage);

  bool curriculumLoadFailed = false;
  int _loadId = 0;

  Future<void> retryCurriculum() async {
    await _loadCurriculumData(nativeLanguage);
    notifyListeners();
  }

  Future<void> _loadCurriculumData(String lang) async {
    final id = ++_loadId;
    final epoch = _langEpoch;
    final repo = CurriculumRepository();
    repo.clearCacheForLanguage(lang);
    try {
      final data = await (
        CourseExtension.contexts(lang),
        repo.loadAllLevels(lang: lang),
        repo.loadStories(lang: lang),
        repo.loadExtraAcademic(lang: lang),
        repo.loadQuestionBank(lang: lang),
        repo.loadMockExams(lang: lang),
        repo.loadPictureScenes(lang: lang),
        CurriculumRepository.loadLocalizedDataAsset('offline_faq.json', lang: lang),
      ).wait;
      if (epoch != _langEpoch || id != _loadId) return;
      final faq = (jsonDecode(data.$8) as List)
          .map((e) => Map<String, String>.from(e as Map)).toList();
      if (data.$1.length < 1941 || data.$2.length != 6 ||
          data.$3.length < 80 || data.$5.length < 10000 ||
          data.$6.isEmpty || data.$7.isEmpty || faq.isEmpty) {
        throw const FormatException('Incomplete curriculum');
      }
      contextCards = data.$1;
      levels = data.$2;
      stories = data.$3;
      extraData = data.$4;
      questionBank = data.$5;
      mockExams = data.$6;
      pictureScenes = data.$7;
      offlineFaqs = faq;
      curriculumLoadFailed = false;
      _invalidateDerivedCaches();
    } catch (error) {
      if (epoch != _langEpoch || id != _loadId) return;
      curriculumLoadFailed = true;
      debugPrint('Curriculum unavailable ($lang): ${error.runtimeType}');
    }
  }

  Future<void> setNativeLanguage(String code) async {
    if (!AppStrings.supportedCodes.contains(code)) return;
    final epoch = ++_langEpoch;
    final newEdgeVoice = AppStrings.defaultEdgeVoiceForNative(code);
    final newGoal = AppStrings.localizeOnboardingGoal(learningGoalAr, code);
    await AppStrings.loadUiTranslations(code);
    if (epoch != _langEpoch) return;
    nativeLanguage = code;
    edgeArabicVoice = newEdgeVoice;
    learningGoalAr = newGoal;
    final prefs = await SharedPreferences.getInstance();
    if (epoch != _langEpoch) return;
    await prefs.setString(_kNativeLang, code);
    await prefs.setString(_kEdgeArVoice, edgeArabicVoice);
    if (learningGoalAr.isNotEmpty) {
      await prefs.setString(_kLearningGoal, learningGoalAr);
    }
    _syncTtsConfig();
    if (epoch != _langEpoch) return;
    await _loadCurriculumData(code);
    if (epoch != _langEpoch) return;
    await NotificationService().rescheduleAll(
      remindersEnabled: notifRemindersEnabled,
      absenceCallEnabled: notifTeacherCallEnabled,
      nativeLanguage: nativeLanguage,
    );
    notifyListeners();
  }

  String get rankTitleAr => AppStrings.rankTitle(nativeLanguage, xp);

  List<VocabItem> get allVocab {
    final lHash = identityHashCode(levels);
    if (_memoVocab == null || _memoLevelsRefHash != lHash || _memoCustomVocabLen != customSrsVocab.length) {
      _memoLevelsRefHash = lHash;
      _memoCustomVocabLen = customSrsVocab.length;
      _memoVocab = [...customSrsVocab, ...CurriculumRepository().getAllVocab(levels)];
      _memoExercises = CurriculumRepository().getAllExercises(levels);
    }
    return _memoVocab!;
  }

  List<ExerciseItem> get allExercises {
    final lHash = identityHashCode(levels);
    if (_memoExercises == null || _memoLevelsRefHash != lHash) {
      _memoLevelsRefHash = lHash;
      _memoCustomVocabLen = customSrsVocab.length;
      _memoVocab = [...customSrsVocab, ...CurriculumRepository().getAllVocab(levels)];
      _memoExercises = CurriculumRepository().getAllExercises(levels);
    }
    return _memoExercises!;
  }

  /// Ebbinghaus Forgetting Curve Battery (0.0 to 1.0) for a completed unit
  double unitMemoryStrength(String unitId) {
    if (!completedUnits.contains(unitId)) return 0.0;
    final last = unitLastReviewed[unitId];
    if (last == null) return 0.85;
    final days = DateTime.now().difference(last).inHours / 24.0;
    // Exponential-like decay: 100% day 0 -> ~70% day 3 -> ~45% day 7 -> floor 20%
    final strength = 1.0 / (1.0 + days * 0.16);
    return strength.clamp(0.2, 1.0);
  }

  int get dueFlashcardsCount {
    int count = 0;
    for (final v in allVocab) {
      final st = srsStates[v.id];
      if (st == null || st.isDue) count++;
    }
    return count;
  }

  int get masteredVocabCount => srsStates.values.where((s) => s.isMastered).length;
  int get learningVocabCount => srsStates.values.where((s) => !s.isMastered).length;

  double levelProgress(String levelCode) {
    final lvl = levels.cast<CefrLevel?>().firstWhere((e) => e?.level == levelCode, orElse: () => null);
    if (lvl == null || lvl.units.isEmpty) return 0;
    final done = lvl.units.where((u) => completedUnits.contains(u.id)).length;
    return done / lvl.units.length;
  }

  String levelImageAsset(String levelCode) {
    switch (levelCode.toUpperCase()) {
      case 'A1':
        return 'assets/images/level_a1.jpg';
      case 'A2':
        return 'assets/images/level_a2.jpg';
      case 'B1':
        return 'assets/images/level_b1.jpg';
      case 'B2':
        return 'assets/images/level_b2.jpg';
      default:
        return 'assets/images/hero_banner.jpg';
    }
  }

  VocabItem? lookupWord(String rawToken) {
    final clean = rawToken.toLowerCase().replaceAll(RegExp(r'[^a-zäöüß]'), '');
    if (clean.length < 2) return null;
    for (final v in allVocab) {
      final w = v.word.toLowerCase().replaceAll(RegExp(r'[^a-zäöüß]'), '');
      if (w == clean) return v;
    }
    return null;
  }

  Future<void> addXp(int amount, {int addMinutes = 1}) async {
    final prefs = await SharedPreferences.getInstance();
    await _ensureCurrentDay(prefs);
    xp += amount;
    todayMinutes += addMinutes;
    await _ensureCurrentWeek(prefs);
    weeklyXpEarned += amount;
    await prefs.setInt(_kWeeklyXp, weeklyXpEarned);
    if (addMinutes > 0) {
      final dk = _dateKey(DateTime.now());
      studyHeatmap[dk] = (studyHeatmap[dk] ?? 0) + addMinutes;
      await prefs.setString(_kStudyHeatmap, jsonEncode(studyHeatmap));
    }
    await prefs.setInt(_kXp, xp);
    await prefs.setInt(_kTodayMin, todayMinutes);
    notifyListeners();
  }

  Future<void> setDailyGoalMinutes(int mins) async {
    dailyGoalMinutes = mins;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kDailyGoalMin, mins);
    notifyListeners();
  }

  Future<void> recordMistake(String exerciseId) async {
    final saved = _rememberAnswer(exerciseId, false);
    reviewAt.remove(exerciseId);
    reviewStep.remove(exerciseId);
    masteredMistakes.remove(exerciseId);
    mistakeIds.add(exerciseId);
    mistakeCounts[exerciseId] = (mistakeCounts[exerciseId] ?? 0) + 1;
    await saved;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kMistakeIds, mistakeIds.toList());
      await prefs.setStringList(_masteredKey,masteredMistakes.toList());
    await prefs.setString(_countsKey, jsonEncode(mistakeCounts));
      await prefs.setString(_reviewKey, jsonEncode(schedule));
    notifyListeners();
  }

  Future<void> clearMistake(String exerciseId) async {
    final saved = _rememberAnswer(exerciseId, true);
    if (!mistakeIds.contains(exerciseId) || !dueMistake(exerciseId)) {
      await saved;
      return;
    }
    final step = reviewStep[exerciseId] ?? 0;
    if (step < 3) {
      reviewStep[exerciseId] = step + 1;
      reviewAt[exerciseId] = DateTime.now().add(Duration(days: const [1, 3, 7][step])).millisecondsSinceEpoch;
      await saved;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_reviewKey, jsonEncode(schedule));
      notifyListeners();
      return;
    }
    reviewAt.remove(exerciseId);
    reviewStep.remove(exerciseId);
    if (mistakeIds.remove(exerciseId)) {
      masteredMistakes.add(exerciseId);
      mistakeCounts.remove(exerciseId);
      await saved;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kMistakeIds, mistakeIds.toList());
      await prefs.setStringList(_masteredKey,masteredMistakes.toList());
      await prefs.setString(_countsKey, jsonEncode(mistakeCounts));
      await prefs.setString(_reviewKey, jsonEncode(schedule));
      notifyListeners();
    }
  }

  Future<void> _addStudyMinutesToHeatmap(SharedPreferences prefs, int mins) async {
    await _ensureCurrentDay(prefs);
    todayMinutes += mins;
    await prefs.setInt(_kTodayMin, todayMinutes);
    if (mins > 0) {
      final dk = _dateKey(DateTime.now());
      studyHeatmap[dk] = (studyHeatmap[dk] ?? 0) + mins;
      await prefs.setString(_kStudyHeatmap, jsonEncode(studyHeatmap));
    }
  }

  Future<void> updateBlitzHighScore(int score) async {
    if (score > blitzHighScore) {
      blitzHighScore = score;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kBlitzHighScore, blitzHighScore);
      notifyListeners();
    }
  }

  Future<void> updateBlitz60HighScore(int score) async {
    if (score > blitz60HighScore) {
      blitz60HighScore = score;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kBlitz60HighScore, blitz60HighScore);
      notifyListeners();
    }
  }

  Future<void> completeUnit(LessonUnit unit) async {
    final isNew = !completedUnits.contains(unit.id);
    final gained = isNew ? unit.xpReward : 30;
    completedUnits.add(unit.id);
    unitLastReviewed[unit.id] = DateTime.now();
    xp += gained;
    final prefs = await SharedPreferences.getInstance();
    await _ensureCurrentWeek(prefs);
    weeklyUnitsDone += 1;
    weeklyXpEarned += gained;
    await prefs.setInt(_kWeeklyUnits, weeklyUnitsDone);
    await prefs.setInt(_kWeeklyXp, weeklyXpEarned);
    await prefs.setStringList(_kCompletedUnits, completedUnits.toList());
    await prefs.setString(
      _kUnitLastReviewed,
      jsonEncode(unitLastReviewed.map((k, v) => MapEntry(k, v.toIso8601String()))),
    );
    await prefs.setInt(_kXp, xp);
    await _addStudyMinutesToHeatmap(prefs, 4);
    notifyListeners();
  }

  Future<void> completeStory(InteractiveStory story) async {
    final isNew = !completedStories.contains(story.id);
    final gained = isNew ? story.xpReward : 25;
    completedStories.add(story.id);
    xp += gained;
    final prefs = await SharedPreferences.getInstance();
    await _ensureCurrentWeek(prefs);
    weeklyXpEarned += gained;
    await prefs.setInt(_kWeeklyXp, weeklyXpEarned);
    await prefs.setStringList(_kCompletedStories, completedStories.toList());
    await prefs.setInt(_kXp, xp);
    await _addStudyMinutesToHeatmap(prefs, 3);
    notifyListeners();
  }

  Future<void> recordSrsReview(String vocabId, int quality) async {
    final updated = SrsEngine.review(srsStates[vocabId], vocabId, quality);
    srsStates[vocabId] = updated;
    final gained = quality >= 3 ? 5 : 2;
    xp += gained;
    final prefs = await SharedPreferences.getInstance();
    await _ensureCurrentWeek(prefs);
    weeklyReviewsDone += 1;
    weeklyXpEarned += gained;
    await prefs.setInt(_kWeeklyReviews, weeklyReviewsDone);
    await prefs.setInt(_kWeeklyXp, weeklyXpEarned);
    final encoded = jsonEncode(srsStates.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString(_kSrsMap, encoded);
    await prefs.setInt(_kXp, xp);
    await _addStudyMinutesToHeatmap(prefs, 1);
    notifyListeners();
  }

  Future<void> setActiveLevel(String levelCode) async {
    activeLevel = levelCode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSelectedLevel, levelCode);
    notifyListeners();
  }

  Future<void> updateGeminiSettings({required String apiKey, required String model, String? callModel}) async {
    final prefs = await SharedPreferences.getInstance();
    await KeyVault.write(prefs, _kApiKey, apiKey.trim());
    geminiApiKey = apiKey.trim();
    geminiModel = model;
    await prefs.setString(_kModel, geminiModel);
    if (callModel != null && callModel.trim().isNotEmpty) {
      geminiCallModel = callModel.trim();
      await prefs.setString(_kCallModel, geminiCallModel);
    }
    _syncTtsConfig();
    notifyListeners();
  }

  Future<void> setGeminiModel(String model) async {
    if (model.trim().isEmpty) return;
    geminiModel = model.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kModel, geminiModel);
    notifyListeners();
  }

  Future<void> setGeminiCallModel(String model) async {
    if (model.trim().isEmpty) return;
    geminiCallModel = model.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCallModel, geminiCallModel);
    notifyListeners();
  }

  Future<void> toggleDarkMode(bool value) async {
    isDarkMode = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDarkMode, isDarkMode);
    notifyListeners();
  }

  Future<void> toggleSound(bool value) async {
    soundEnabled = value;
    SoundService().enabled = soundEnabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSoundEnabled, soundEnabled);
    notifyListeners();
  }

  Future<void> setTtsRate(double rate) async {
    ttsRate = rate;
    TtsService().defaultRate = rate;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kTtsRate, ttsRate);
    notifyListeners();
  }

  void openGeminiWithContext(String contextText, String initialPrompt) {
    pendingGeminiContext = contextText;
    pendingGeminiPrompt = initialPrompt;
    notifyListeners();
  }

  void clearPendingGemini() {
    pendingGeminiContext = null;
    pendingGeminiPrompt = null;
  }



  Future<void> markMockExamCompleted(String examId) async {
    if(!mockExams.any((e)=>e.id==examId)) return;
    completedMockExamIds.add('quick:$examId');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kCompletedMockExams, completedMockExamIds.toList());
    notifyListeners();
  }

  bool practiced(String id)=>completedMockExamIds.contains(id)||completedMockExamIds.contains('quick:$id');

  Iterable<String> _simIds(String level)=>ExamRules.available.where((r)=>r.level==level).expand((r)=>[r.id(1),r.id(2)]);

  Future<bool> recordSimulation(ExamRules rules,int number,Map<String,num?> marks) async {
    if(rules.evaluate(marks)!=Verdict.passed)return false;
    final id=rules.id(number);
    final prefs=await SharedPreferences.getInstance();
    if(completedMockExamIds.contains(id))return true;
    completedMockExamIds.add(id);
    try {
      if(!await prefs.setStringList(_kCompletedMockExams,completedMockExamIds.toList())){
        completedMockExamIds.remove(id);return false;
      }
    } catch(_){completedMockExamIds.remove(id);rethrow;}
    notifyListeners();
    return true;
  }

  Future<void> resetLevelMockExams(String level) async {
    final ids = mockExams.where((e) => e.level == level).map((e) => e.id).toSet();
    completedMockExamIds.removeAll([...ids,...ids.map((id)=>'quick:$id'),..._simIds(level)]);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kCompletedMockExams, completedMockExamIds.toList());
    notifyListeners();
  }

  Future<void> markBankQuestionsSeen(Iterable<String> ids) async {
    seenBankQuestionIds.addAll(ids);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSeenBankQs, seenBankQuestionIds.toList());
    notifyListeners();
  }

  Future<void> resetSeenBankQuestions(String level) async {
    if (level == 'ALL') {
      seenBankQuestionIds.clear();
    } else {
      final ids = questionBank.where((q) => q.level == level).map((q) => q.id).toSet();
      seenBankQuestionIds.removeAll(ids);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSeenBankQs, seenBankQuestionIds.toList());
    notifyListeners();
  }

  Future<void> markSceneSeen(String sceneId) async {
    seenSceneIds.add(sceneId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSeenScenes, seenSceneIds.toList());
    notifyListeners();
  }

  Future<void> resetSeenScenes() async {
    seenSceneIds.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSeenScenes);
    notifyListeners();
  }

  Future<void> markStoryQuestionsSeen(Iterable<String> ids) async {
    seenStoryQuestionIds.addAll(ids);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSeenStoryQs, seenStoryQuestionIds.toList());
    notifyListeners();
  }

  Future<void> resetStorySeenQuestions(String storyId) async {
    seenStoryQuestionIds.removeWhere((id) => id.startsWith('${storyId}_'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSeenStoryQs, seenStoryQuestionIds.toList());
    notifyListeners();
  }

  /// Builds a real-time summary of the user's progress, weak spots, and memory battery for Gemini
  String buildStudentProgressSummary({String? level}) {
    final completedTitles = <String>[];
    final decayingUnits = <String>[];
    for (final lvl in levels) {
      for (final u in lvl.units) {
        if (completedUnits.contains(u.id)) {
          completedTitles.add(trUiFmt('{0} وحدة {1}: {2}', [u.level, u.number, u.titleAr]));
          final mem = unitMemoryStrength(u.id);
          if (mem < 0.72) {
            decayingUnits.add(trUiFmt('{0} وحدة {1} ({2} - قوة التذكر {3}%)', [u.level, u.number, u.titleAr, (mem * 100).round()]));
          }
        }
      }
    }
    final targetLevel=level??activeLevel;
    final missedQuestions = CurriculumRepository().getAllExercises(levels,filterLevel:targetLevel)
        .where((e) => mistakeIds.contains(e.id))
        .take(8)
        .map((e) => trUiFmt('- {0} (الصحيح: {1})', [e.questionAr, e.answer]))
        .toList();

    final buf = StringBuffer();
    buf.writeln(trUi('=== ملف تقدم الطالب الحقيقي داخل التطبيق ==='));
    buf.writeln(trUiFmt('المستوى النشط حالياً: {0} | الرتبة: {1}', [targetLevel, rankTitleAr]));
    buf.writeln(trUiFmt('إجمالي XP: {0} | سلسلة الأيام: {1} يوم | الهدف اليومي: {2} / {3} دقيقة', [xp, streak, todayMinutes, dailyGoalMinutes]));
    buf.writeln(trUiFmt('الوحدات المكتملة: {0} من 48 | القصص المكتملة: {1} من {2}', [completedUnits.length, completedStories.length, stories.length]));
    buf.writeln(trUiFmt('المفردات ({0}): متقَنة {1} | قيد التعلم {2} | مستحقة للمراجعة الآن {3}', [allVocab.length, masteredVocabCount, learningVocabCount, dueFlashcardsCount]));
    buf.writeln(trUiFmt('أعلى نتيجة في تحدي الأدوات (Der/Die/Das Blitz): {0}', [blitzHighScore]));
    if (completedTitles.isNotEmpty) {
      final recent = completedTitles.length > 6 ? completedTitles.sublist(completedTitles.length - 6) : completedTitles;
      buf.writeln(trUiFmt('آخر الوحدات التي أتمها الطالب: {0}', [recent.join(nativeLanguage == 'ar' ? ' ، ' : ', ')]));
    }
    if (decayingUnits.isNotEmpty) {
      buf.writeln(trUiFmt('وحدات بطارية ذاكرتها نزلت وتحتاج مراجعة قريبة: {0}', [decayingUnits.take(5).join(nativeLanguage == 'ar' ? ' ، ' : ', ')]));
    }
    if (missedQuestions.isNotEmpty) {
      buf.writeln(trUiFmt('نقاط ضعف الطالب الحالية في بنك الأخطاء ({0} خطأ):', [mistakeIds.length]));
      for (final m in missedQuestions) {
        buf.writeln(m);
      }
    } else if (mistakeIds.isNotEmpty) {
      final rule=grammarReview(targetLevel);
      if(rule!=null) buf.writeln(GeminiService.compact(rule.explanation,160));
    } else {
      buf.writeln(trUi('بنك الأخطاء: فارغ حالياً (أداء ممتاز!).'));
    }
    final focus = memory.focus(targetLevel);
    if (focus.isNotEmpty) buf.writeln(focus);
    return buf.toString();
  }

  List<Map<String, dynamic>> _encodeCustomSrsVocab() {
    return customSrsVocab
        .map((v) => {
              'id': v.id,
              'level': v.level,
              'article': v.article,
              'word': v.word,
              'plural': v.plural,
              'arabic': v.arabic,
              'pronunciationHint': v.pronunciationHint,
              'exampleDe': v.exampleDe,
              'exampleAr': v.exampleAr,
              'partOfSpeech': v.partOfSpeech,
            })
        .toList();
  }

  /// Export full progress as portable JSON backup (saveable to Google Drive / Keep / Notes)
  String exportBackupJson() => jsonEncode(_backupFields());

  Map<String, dynamic> _backupFields() {
    return {
      'app': 'DeutschMeisterUltimate',
      'version': 4,
      'teacherMemory': memory.toJson(),
      'teacherSession': teacherSavedProgress,
      'exportedAt': DateTime.now().toIso8601String(),
      'xp': xp,
      'streak': streak,
      'streakFreezes': streakFreezes,
      'dailyGoalMinutes': dailyGoalMinutes,
      'blitzHighScore': blitzHighScore,
      'blitz60HighScore': blitz60HighScore,
      'activeLevel': activeLevel,
      'completedUnits': completedUnits.toList(),
      'completedStories': completedStories.toList(),
      'completedMockExamIds': completedMockExamIds.toList(),
      'mistakeIds': mistakeIds.toList(),
      'masteredMistakes':masteredMistakes.toList(),
      'mistakeCounts': mistakeCounts,
      'reviewSchedule': schedule,
      'bookmarkedQuestionIds': bookmarkedQuestionIds.toList(),
      'studyHeatmap': studyHeatmap,
      'examTargetDateIso': examTargetDateIso,
      'placementCompleted': placementCompleted,
      'placementUnlockedLevel': placementUnlockedLevel,
      'shadowingVault': shadowingVault,
      'customSrsVocab': _encodeCustomSrsVocab(),
      'unitLastReviewed': unitLastReviewed.map((k, v) => MapEntry(k, v.toIso8601String())),
      'srsStates': srsStates.map((k, v) => MapEntry(k, v.toJson())),
      'studentName': studentName,
      'weeklyChallengeKey': weeklyChallengeKey,
      'weeklyUnitsDone': weeklyUnitsDone,
      'weeklyReviewsDone': weeklyReviewsDone,
      'weeklyXpEarned': weeklyXpEarned,
      'weeklyClaimedIds': weeklyClaimedIds.toList(),
      'nativeLanguage': nativeLanguage,
      'learningGoalAr': learningGoalAr,
      'themePreset': themePreset,
      'zenMode': zenMode,
      'readingFontScale': readingFontScale,
    };
  }

  static const maxBackupBytes = 16 * 1024 * 1024;
  static const _restoreJournal = 'dm_restore_rollback_v1';
  static bool _restoring = false;

  static Future<void> _put(SharedPreferences prefs, String key, Object? value) async {
    final ok = await switch (value) {
      null => prefs.remove(key),
      int v => prefs.setInt(key, v),
      bool v => prefs.setBool(key, v),
      double v => prefs.setDouble(key, v),
      String v => prefs.setString(key, v),
      List v => prefs.setStringList(key, v.cast<String>()),
      _ => throw FormatException('Unsupported preference type'),
    };
    if (!ok) throw StateError('Preference write failed');
  }

  static Future<void> _recoverRestore(SharedPreferences prefs) async {
    final raw = prefs.getString(_restoreJournal);
    if (raw == null) return;
    final previous = jsonDecode(raw) as Map<String, dynamic>;
    for (final entry in previous.entries) {
      await _put(prefs, entry.key, entry.value);
    }
    await _put(prefs, _restoreJournal, null);
  }

  static Future<void> _persistRestore(SharedPreferences prefs, Map<String, Object?> changes) async {
    await _recoverRestore(prefs);
    final original = {for (final key in changes.keys) key: prefs.get(key)};
    try {
      await _put(prefs, _restoreJournal, jsonEncode(original));
      for (final entry in changes.entries) {
        await _put(prefs, entry.key, entry.value);
      }
      await _put(prefs, _restoreJournal, null);
    } catch (_) {
      // Legacy preferences optimistically update the cache even on false.
      await prefs.reload();
      await _recoverRestore(prefs);
      rethrow;
    }
  }

  Future<bool> importBackupJson(String raw) async {
    if (_restoring || raw.length > maxBackupBytes ||
        (raw.length > maxBackupBytes ~/ 3 && utf8.encode(raw).length > maxBackupBytes)) {
      return false;
    }
    _restoring = true;
    try {
      return await _restoreValidated(raw);
    } finally {
      _restoring = false;
    }
  }

  Future<bool> _restoreValidated(String raw) async {
    try {
      final data = jsonDecode(raw.trim()) as Map<String, dynamic>;
      if (data['app'] != 'DeutschMeisterUltimate') return false;
      final version = data['version'];
      if (version is! int || version < 1 || version > 4) return false;
      final session=data.putIfAbsent('teacherSession',()=> <String,dynamic>{});
      if (session is! Map<String,dynamic>) return false;
      if (session.isNotEmpty) {
        if (!TeacherMemory.levels.contains(session['level']) ||
            session['unitIdx'] is! int || session['unitIdx']<0 ||
            session['step'] is! int || session['step']<0 || session['step']>3 ||
            session['quiz'] is! Map || session['quiz'].length>5 ||
            (session['ids']!=null && (session['ids'] is! List || session['ids'].length>5))) {
          return false;
        }
        if ((session['quiz'] as Map).values.any((v)=>v is! String)) return false;
      }
      final restoredMemory = TeacherMemory.decode(data.putIfAbsent('teacherMemory', () => <String,dynamic>{}));
      if (version == 4) {
        final fields = _backupFields();
        for (final entry in fields.entries) {
          if (!data.containsKey(entry.key)) return false;
          final incoming = data[entry.key];
          final expected = entry.value;
          if (entry.key == 'examTargetDateIso' || entry.key == 'placementUnlockedLevel') {
            if (incoming != null && incoming is! String) return false;
          } else if ((expected is String && incoming is! String) ||
              (expected is bool && incoming is! bool) ||
              (expected is int && incoming is! int) ||
              (expected is double && incoming is! num) ||
              (expected is List && incoming is! List) ||
              (expected is Map && incoming is! Map)) {
            return false;
          }
        }
      } else {
        // Older schemas did not carry every review field. Keep existing
        // progress for fields absent in the original export.
        final existing = _backupFields();
        for (final key in ['masteredMistakes', 'mistakeCounts', 'reviewSchedule',
            'unitLastReviewed', 'srsStates']) {
          data.putIfAbsent(key, () => existing[key]);
        }
      }
      for (final field in ['completedUnits', 'completedStories', 'mistakeIds',
          'completedMockExamIds', 'masteredMistakes', 'bookmarkedQuestionIds', 'weeklyClaimedIds']) {
        if (version < 4 && !data.containsKey(field) &&
            !['completedUnits', 'completedStories', 'mistakeIds'].contains(field)) {
          continue;
        }
        final ids = data[field];
        if (ids is! List || ids.any((v) => v is! String || v.isEmpty)) return false;
      }
      if (version == 4) {
        for (final key in ['mistakeCounts','reviewSchedule','studyHeatmap','unitLastReviewed','srsStates']) {
          if (data[key] is! Map) return false;
        }
      }

      for (final field in ['streakFreezes','blitzHighScore','blitz60HighScore',
          'weeklyUnitsDone','weeklyReviewsDone','weeklyXpEarned']) {
        final count = data[field];
        if (count != null && (count is! int || count < 0)) return false;
      }
      final placement = data['placementUnlockedLevel'];
      if (placement != null && !CourseExtension.levels.contains(placement)) {
        return false;
      }
      final target = data['examTargetDateIso'];
      if (target != null && (target is! String || DateTime.tryParse(target) == null)) {
        return false;
      }
      final review = data['reviewSchedule'];
      if (review is! Map || review['at'] is! Map || review['step'] is! Map) {
        return false;
      }
      final times = review['at'] as Map;
      final steps = review['step'] as Map;
      if (times.length != steps.length) return false;
      for (final entry in steps.entries) {
        final step = entry.value;
        final at = times[entry.key];
        if (step is! int || step < 1 || step > 3 || at is! int || at < 0) {
          return false;
        }
      }

      // Parse and validate EVERY field into local variables BEFORE mutating state.
      final nextXp = (data['xp'] as int?) ?? xp;
      final nextStreak = (data['streak'] as int?) ?? streak;
      final nextFreezes = (data['streakFreezes'] as int?) ?? streakFreezes;
      final nextDailyGoal = (data['dailyGoalMinutes'] as int?) ?? dailyGoalMinutes;
      final nextBlitz = (data['blitzHighScore'] as int?) ?? blitzHighScore;
      final nextBlitz60 = data['blitz60HighScore'] is int ? data['blitz60HighScore'] as int : blitz60HighScore;
      final nextActiveLevel = (data['activeLevel'] as String?) ?? activeLevel;
      if (nextDailyGoal <= 0 || nextXp < 0 || nextStreak < 0 ||
          !CourseExtension.levels.contains(nextActiveLevel)) {
        return false;
      }
      final nextCompletedUnits = ((data['completedUnits'] as List<dynamic>?) ?? []).map((e) => e.toString()).toSet();
      final nextCompletedStories = ((data['completedStories'] as List<dynamic>?) ?? []).map((e) => e.toString()).toSet();
      final nextCompletedMockExams = data['completedMockExamIds'] is List
          ? (data['completedMockExamIds'] as List).map((e) => e.toString()).toSet()
          : Set<String>.from(completedMockExamIds);
      final nextMistakeIds = ((data['mistakeIds'] as List<dynamic>?) ?? []).map((e) => e.toString()).toSet();
      final nextMastered = (data['masteredMistakes'] as List? ?? []).whereType<String>().toSet();
      final nextBookmarks = data['bookmarkedQuestionIds'] is List
          ? (data['bookmarkedQuestionIds'] as List).map((e) => e.toString()).toSet()
          : Set<String>.from(bookmarkedQuestionIds);
      final nextHeatmap = data['studyHeatmap'] is Map
          ? (data['studyHeatmap'] as Map).map((k, v) => MapEntry(k.toString(), (v as num).toInt()))
          : Map<String, int>.from(studyHeatmap);
      final nextExamDate = data.containsKey('examTargetDateIso')
          ? (data['examTargetDateIso'] is String ? data['examTargetDateIso'] as String : null)
          : examTargetDateIso;
      final nextPlacementDone = data['placementCompleted'] is bool ? data['placementCompleted'] as bool : placementCompleted;
      final nextPlacementLevel = data.containsKey('placementUnlockedLevel')
          ? (data['placementUnlockedLevel'] is String ? data['placementUnlockedLevel'] as String : null)
          : placementUnlockedLevel;
      final nextShadowVault = data['shadowingVault'] is List
          ? (data['shadowingVault'] as List).map((e) => Map<String, String>.from(e as Map)).toList()
          : List<Map<String, String>>.from(shadowingVault);
      final nextCustomSrs = data['customSrsVocab'] is List
          ? (data['customSrsVocab'] as List)
              .map((e) => VocabItem.fromJson(Map<String, dynamic>.from(e as Map), (e['level'] ?? 'B1').toString(), 'custom_vault'))
              .toList()
          : List<VocabItem>.from(customSrsVocab);
      final revMap = (data['unitLastReviewed'] as Map<String, dynamic>?) ?? {};
      final nextUnitLastReviewed = revMap.map((k, v) => MapEntry(k, DateTime.parse(v as String)));
      final srsMap = (data['srsStates'] as Map<String, dynamic>?) ?? {};
      final nextSrsStates = srsMap.map((k, v) => MapEntry(k, SrsCardState.fromJson(v as Map<String, dynamic>)));
      final nextStudentName = data['studentName'] is String ? data['studentName'] as String : studentName;
      final nextWeeklyKey = data['weeklyChallengeKey'] is String ? data['weeklyChallengeKey'] as String : weeklyChallengeKey;
      final nextWeeklyUnits = data['weeklyUnitsDone'] is int ? data['weeklyUnitsDone'] as int : weeklyUnitsDone;
      final nextWeeklyReviews = data['weeklyReviewsDone'] is int ? data['weeklyReviewsDone'] as int : weeklyReviewsDone;
      final nextWeeklyXp = data['weeklyXpEarned'] is int ? data['weeklyXpEarned'] as int : weeklyXpEarned;
      final nextWeeklyClaimed = data['weeklyClaimedIds'] is List
          ? (data['weeklyClaimedIds'] as List).map((e) => e.toString()).toSet()
          : Set<String>.from(weeklyClaimedIds);
      final backupLang = data['nativeLanguage'];
      final nextLang = (backupLang is String && AppStrings.supportedCodes.contains(backupLang)) ? backupLang : nativeLanguage;
      final nextEdgeArVoice = (backupLang is String && AppStrings.supportedCodes.contains(backupLang))
          ? AppStrings.defaultEdgeVoiceForNative(nextLang)
          : edgeArabicVoice;
      final rawGoal = data['learningGoalAr'] is String ? data['learningGoalAr'] as String : learningGoalAr;
      final nextGoal = AppStrings.localizeOnboardingGoal(rawGoal, nextLang);
      final nextThemePreset = data['themePreset'] is String ? data['themePreset'] as String : themePreset;
      final nextZenMode = data['zenMode'] is bool ? data['zenMode'] as bool : zenMode;
      final nextFontScale = data['readingFontScale'] is num
          ? (data['readingFontScale'] as num).toDouble().clamp(0.85, 1.4)
          : readingFontScale;
      final nextOnboardingDone = onboardingDone || nextXp > 0 || nextCompletedUnits.isNotEmpty || nextGoal.isNotEmpty;

      final staged = AppState()
        ..mistakeIds = nextMistakeIds
        ..customSrsVocab = nextCustomSrs
        .._restoreCounts(data['mistakeCounts'])
        ..restoreSchedule(data['reviewSchedule']);
      final changes = <String, Object?>{};
      changes[_kTeacherProgress] = session.isEmpty ? null : jsonEncode(session);
      changes[_kMemory] = jsonEncode(restoredMemory.toJson());
      changes[_kNativeLang] = nextLang;
      changes[_kEdgeArVoice] = nextEdgeArVoice;
      changes[_kLearningGoal] = nextGoal;
      changes[_kThemePreset] = nextThemePreset;
      changes[_kZenMode] = nextZenMode;
      changes[_kFontScale] = nextFontScale;
      if (nextOnboardingDone) {
        changes[_kOnboardingDone] = true;
      }
      changes[_kStudentName] = nextStudentName;
      changes[_kWeeklyKey] = nextWeeklyKey;
      changes[_kWeeklyUnits] = nextWeeklyUnits;
      changes[_kWeeklyReviews] = nextWeeklyReviews;
      changes[_kWeeklyXp] = nextWeeklyXp;
      changes[_kWeeklyClaimed] = nextWeeklyClaimed.toList();
      changes[_kXp] = nextXp;
      changes[_kStreak] = nextStreak;
      changes[_kStreakFreezes] = nextFreezes;
      changes[_kDailyGoalMin] = nextDailyGoal;
      changes[_kBlitzHighScore] = nextBlitz;
      changes[_kBlitz60HighScore] = nextBlitz60;
      changes[_kSelectedLevel] = nextActiveLevel;
      changes[_kCompletedUnits] = nextCompletedUnits.toList();
      changes[_kCompletedStories] = nextCompletedStories.toList();
      changes[_kCompletedMockExams] = nextCompletedMockExams.toList();
      changes[_kMistakeIds] = nextMistakeIds.toList();
      changes[_masteredKey] = nextMastered.toList();
      changes[_countsKey] = jsonEncode(staged.mistakeCounts);
      changes[_reviewKey] = jsonEncode(staged.schedule);
      changes[_kBookmarkedQs] = nextBookmarks.toList();
      changes[_kStudyHeatmap] = jsonEncode(nextHeatmap);
      changes[_kExamTargetDate] = nextExamDate;
      changes[_kPlacementDone] = nextPlacementDone;
      changes[_kPlacementLevel] = nextPlacementLevel;
      changes[_kShadowingVault] = jsonEncode(nextShadowVault);
      changes[_kCustomSrsVocab] = jsonEncode(staged._encodeCustomSrsVocab());
      changes[_kUnitLastReviewed] = jsonEncode(nextUnitLastReviewed.map((k, v) => MapEntry(k, v.toIso8601String())));
      changes[_kSrsMap] = jsonEncode(nextSrsStates.map((k, v) => MapEntry(k, v.toJson())));
      final prefs = await SharedPreferences.getInstance();
      await _persistRestore(prefs, changes);

      // Publish only after all writes have succeeded.
      teacherSavedProgress = session;
      memory = restoredMemory;
      xp = nextXp;
      streak = nextStreak;
      streakFreezes = nextFreezes;
      dailyGoalMinutes = nextDailyGoal;
      blitzHighScore = nextBlitz;
      blitz60HighScore = nextBlitz60;
      activeLevel = nextActiveLevel;
      completedUnits = nextCompletedUnits;
      completedStories = nextCompletedStories;
      completedMockExamIds = nextCompletedMockExams;
      mistakeIds = nextMistakeIds;
      masteredMistakes
        ..clear()
        ..addAll(nextMastered);
      mistakeCounts
        ..clear()
        ..addAll(staged.mistakeCounts);
      restoreSchedule(staged.schedule);
      bookmarkedQuestionIds = nextBookmarks;
      studyHeatmap = nextHeatmap;
      examTargetDateIso = nextExamDate;
      placementCompleted = nextPlacementDone;
      placementUnlockedLevel = nextPlacementLevel;
      shadowingVault = nextShadowVault;
      customSrsVocab = nextCustomSrs;
      unitLastReviewed = nextUnitLastReviewed;
      srsStates = nextSrsStates;
      studentName = nextStudentName;
      weeklyChallengeKey = nextWeeklyKey;
      weeklyUnitsDone = nextWeeklyUnits;
      weeklyReviewsDone = nextWeeklyReviews;
      weeklyXpEarned = nextWeeklyXp;
      weeklyClaimedIds = nextWeeklyClaimed;
      ++_langEpoch;
      nativeLanguage = nextLang;
      edgeArabicVoice = nextEdgeArVoice;
      learningGoalAr = nextGoal;
      themePreset = nextThemePreset;
      zenMode = nextZenMode;
      readingFontScale = nextFontScale;
      onboardingDone = nextOnboardingDone;
      _invalidateDerivedCaches();

      await AppStrings.loadUiTranslations(nativeLanguage);
      await _loadCurriculumData(nativeLanguage);
      _syncTtsConfig();
      try {
        await NotificationService().rescheduleAll(
          remindersEnabled: notifRemindersEnabled,
          absenceCallEnabled: notifTeacherCallEnabled,
          nativeLanguage: nativeLanguage,
        );
      } catch (_) {}
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> resetProgress() async {
    final journalPrefs=await SharedPreferences.getInstance();
    if(journalPrefs.containsKey(ExamJournal.draft)) await ExamJournal.save(null);
    for(final k in journalPrefs.getKeys().where((k)=>k==ExamJournal.key||k.startsWith(ExamJournal.plan)||k.startsWith(PlusProgress.prefix))){
      if(!await journalPrefs.remove(k)) throw StateError('Exam reset failed');
    }
    xp = 0;
    streak = 1;
    streakFreezes = 2;
    todayMinutes = 0;
    blitzHighScore = 0;
    blitz60HighScore = 0;
    activeLevel = 'A1';
    completedUnits.clear();
    unitLastReviewed.clear();
    completedStories.clear();
    completedMockExamIds.clear();
    seenBankQuestionIds.clear();
    seenSceneIds.clear();
    seenStoryQuestionIds.clear();
    masteredMistakes.clear();
    mistakeIds.clear();
    restoreSchedule(null);
    mistakeCounts.clear();
    bookmarkedQuestionIds.clear();
    studyHeatmap.clear();
    memory = TeacherMemory();
    teacherSavedProgress.clear();
    weeklyChallengeKey = '';
    weeklyUnitsDone = 0;
    weeklyReviewsDone = 0;
    weeklyXpEarned = 0;
    weeklyClaimedIds.clear();
    customSrsVocab.clear();
    placementCompleted = false;
    placementUnlockedLevel = null;
    examTargetDateIso = null;
    studentName = '';
    learningGoalAr = '';
    shadowingVault.clear();
    videoResumeSeconds.clear();
    videoBookmarks.clear();
    videoBestScores.clear();
    srsStates.clear();
    final prefs = await SharedPreferences.getInstance();
    for (final k in [
      _kXp,
      _kStreak,
      _kStreakFreezes,
      _kTodayMin,
      _kBlitzHighScore,
      _kBlitz60HighScore,
      _kSelectedLevel,
      _kCompletedUnits,
      _kUnitLastReviewed,
      _kCompletedStories,
      _kCompletedMockExams,
      _kSeenBankQs,
      _kSeenScenes,
      _kSeenStoryQs,
      _kMistakeIds,
      _countsKey,
      _masteredKey,
      _reviewKey,
      _kBookmarkedQs,
      _kStudyHeatmap,
      _kTeacherProgress,
      _kMemory,
      _kWeeklyKey,
      _kWeeklyUnits,
      _kWeeklyReviews,
      _kWeeklyXp,
      _kWeeklyClaimed,
      _kCustomSrsVocab,
      _kPlacementDone,
      _kPlacementLevel,
      _kExamTargetDate,
      _kStudentName,
      _kLearningGoal,
      _kShadowingVault,
      _kVideoResume,
      _kVideoBookmarks,
      _kVideoBestScores,
      _kSrsMap,
      'dm_gemini_chat_history',
      'dm_ai_reports_log',
    ]) {
      await prefs.remove(k);
    }
    notifyListeners();
  }

  void _syncTtsConfig() {
    final tts = TtsService();
    tts.defaultRate = ttsRate;
    tts.defaultPitch = ttsPitch;
    tts.useGeminiTts = useGeminiTts;
    tts.geminiApiKey = geminiApiKey;
    tts.geminiVoiceName = geminiTtsVoice;
    tts.useEdgeTts = useEdgeTts;
    tts.edgeGermanVoice = edgeGermanVoice;
    tts.edgeArabicVoice = edgeArabicVoice;
    if (ttsVoiceName != null && ttsVoiceLocale != null) {
      tts.selectedVoiceName = ttsVoiceName;
      tts.selectedVoiceLocale = ttsVoiceLocale;
    }
  }

  bool get hasAnyAiKey =>
      geminiApiKey.trim().isNotEmpty ||
      groqApiKey.trim().isNotEmpty ||
      openRouterApiKey.trim().isNotEmpty;

  Future<void> setAiProviderMode(String mode) async {
    aiProviderMode = mode;
    if (mode == 'auto' || mode == 'gemini') GeminiService.resetGeminiCooldown();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAiProviderMode, mode);
    notifyListeners();
  }

  Future<void> setGroqConfig(String key, String model) async {
    final prefs = await SharedPreferences.getInstance();
    await KeyVault.write(prefs, _kGroqKey, key.trim());
    groqApiKey = key.trim();
    groqModel = model;
    await prefs.setString(_kGroqModel, groqModel);
    notifyListeners();
  }

  Future<void> setOpenRouterConfig(String key, String model) async {
    final prefs = await SharedPreferences.getInstance();
    await KeyVault.write(prefs, _kOpenRouterKey, key.trim());
    openRouterApiKey = key.trim();
    openRouterModel = model;
    await prefs.setString(_kOpenRouterModel, openRouterModel);
    notifyListeners();
  }

  /// 1-Tap Sentence Mining from Shadowing -> adds directly to Custom SRS Vocab + Review Queue!
  Future<void> addSentenceToSrs(String de, String ar, {String? level}) async {
    final cleanDe = de.trim();
    if (cleanDe.isEmpty) return;
    if (customSrsVocab.any((v) => v.word.toLowerCase() == cleanDe.toLowerCase())) return;
    final id = 'mined_${DateTime.now().millisecondsSinceEpoch}';
    final lvl = level ?? activeLevel;
    final item = VocabItem(
      id: id,
      level: lvl,
      unitId: 'shadowing_mined',
      article: '',
      word: cleanDe,
      plural: '',
      arabic: ar.trim().isEmpty ? trUi('جملة محفوظة من الشادوينج') : ar.trim(),
      pronunciationHint: '',
      exampleDe: cleanDe,
      exampleAr: ar.trim(),
      partOfSpeech: 'Shadowing',
      defDe: '',
    );
    customSrsVocab.insert(0, item);
    srsStates[id] = SrsCardState(
      vocabId: id,
      repetitions: 0,
      intervalDays: 1,
      easeFactor: 2.5,
      nextReview: DateTime.now(),
    );
    final prefs = await SharedPreferences.getInstance();
    _invalidateDerivedCaches();
    await prefs.setString(_kCustomSrsVocab, jsonEncode(_encodeCustomSrsVocab()));
    await prefs.setString(_kSrsMap, jsonEncode(srsStates.map((k, v) => MapEntry(k, v.toJson()))));
    notifyListeners();
  }

  /// Computes a realistic 0..100% readiness score for the user's current CEFR level exam (DeutschMeister).
  Future<void> setDevUnlockAll(bool enabled) async {
    if (!kDevToolsEnabled) enabled = false;
    devUnlockAll = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDevUnlockAll, enabled);
    notifyListeners();
  }

  Future<void> saveTeacherProgress(String level, int unitIdx, int step, Map<int, String> quizAns, {List<String> ids = const []}) async {
    teacherSavedProgress = {
      'level': level,
      'unitIdx': unitIdx,
      'step': step,
      'ids': ids,
      'language': nativeLanguage,
      'quiz': quizAns.map((k, v) => MapEntry(k.toString(), v)),
    };
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTeacherProgress, jsonEncode(teacherSavedProgress));
  }

  Future<void> markPlacementDone() async {
    placementCompleted = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPlacementDone, true);
    notifyListeners();
  }

  Future<void> applyPlacementResult(String levelCode) async {
    const order = CourseExtension.levels;
    final safeLvl = order.contains(levelCode) ? levelCode : 'A1';
    placementCompleted = true;
    placementUnlockedLevel = safeLvl;
    activeLevel = safeLvl;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPlacementDone, true);
    await prefs.setString(_kPlacementLevel, safeLvl);
    await prefs.setString(_kSelectedLevel, safeLvl);
    notifyListeners();
  }

  bool hasPassedLevelExam(String levelCode) {
    return _simIds(levelCode).any(completedMockExamIds.contains);
  }

  bool isTeacherLevelUnlocked(String levelCode) {
    if (devUnlockAll) return true;
    if (levelCode == 'A1') return true;
    if (placementUnlockedLevel != null) {
      const order = CourseExtension.levels;
      final targetIdx = order.indexOf(levelCode);
      final placedIdx = order.indexOf(placementUnlockedLevel!);
      if (targetIdx != -1 && placedIdx != -1 && targetIdx <= placedIdx) return true;
    }
    const prevMap = CourseExtension.previous;
    final prev = prevMap[levelCode];
    if (prev == null) return false;
    // Preserve earned access from pre-4.1 backups without issuing a simulation result.
    if (hasPassedLevelExam(prev) || mockExams.any((e)=>e.level==prev && completedMockExamIds.contains(e.id))) return true;
    final prevLvl = levels.cast<CefrLevel?>().firstWhere((l) => l?.level == prev, orElse: () => null);
    if (prevLvl != null && prevLvl.units.isNotEmpty && prevLvl.units.every((u) => completedUnits.contains(u.id))) {
      return true;
    }
    return false;
  }

  int unlockedUnitCountForLevel(String levelCode) {
    if (!isTeacherLevelUnlocked(levelCode)) return 0;
    final lvl = levels.cast<CefrLevel?>().firstWhere((l) => l?.level == levelCode, orElse: () => null);
    if (lvl == null || lvl.units.isEmpty) return 0;
    if (devUnlockAll) return lvl.units.length;
    int highestCompleted = -1;
    for (int i = 0; i < lvl.units.length; i++) {
      if (completedUnits.contains(lvl.units[i].id)) highestCompleted = i;
    }
    return (highestCompleted + 2).clamp(1, lvl.units.length);
  }

  int computeExamReadinessPct() {
    final lvlUnits = levels
        .cast<CefrLevel?>()
        .firstWhere((l) => l?.level == activeLevel, orElse: () => null)
        ?.units ?? [];
    final doneUnits = lvlUnits.where((u) => completedUnits.contains(u.id)).length;
    final unitRatio = lvlUnits.isEmpty ? 0.0 : (doneUnits / lvlUnits.length);

    final lvlStories = stories.where((s) => s.level == activeLevel).toList();
    final doneStories = lvlStories.where((s) => completedStories.contains(s.id)).length;
    final storyRatio = lvlStories.isEmpty ? 0.0 : (doneStories / lvlStories.length);

    final passed = _simIds(activeLevel).where(completedMockExamIds.contains).length + mockExams.where((e) => e.level == activeLevel && completedMockExamIds.contains(e.id)).length;
    final seen = pictureScenes.where((e) => e.level == activeLevel && seenSceneIds.contains(e.id)).length;
    final mastered = allVocab.where((v) => v.level == activeLevel && srsStates[v.id]?.isMastered == true).length;
    final examRatio = (passed / 4.0).clamp(0.0, 1.0);
    final sceneRatio = (seen / 12.0).clamp(0.0, 1.0);
    final vocabRatio = (mastered / 120.0).clamp(0.0, 1.0);

    final weighted = (unitRatio * 0.35) + (vocabRatio * 0.25) + (storyRatio * 0.15) + (examRatio * 0.15) + (sceneRatio * 0.10);
    return (weighted * 100).round().clamp(0, 100);
  }

  Future<void> setTtsPitch(double pitch) async {
    ttsPitch = pitch;
    TtsService().defaultPitch = pitch;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kTtsPitch, pitch);
    notifyListeners();
  }

  Future<void> setTtsVoice(String name, String locale) async {
    ttsVoiceName = name;
    ttsVoiceLocale = locale;
    await TtsService().applyPreferredVoice(name, locale);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTtsVoiceName, name);
    await prefs.setString(_kTtsVoiceLocale, locale);
    notifyListeners();
  }

  Future<void> setUseGeminiTts(bool enabled) async {
    useGeminiTts = enabled;
    _syncTtsConfig();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUseGeminiTts, enabled);
    notifyListeners();
  }

  Future<void> setGeminiTtsVoice(String voice) async {
    geminiTtsVoice = voice;
    _syncTtsConfig();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGeminiTtsVoice, voice);
    notifyListeners();
  }
  Future<void> setNotifRemindersEnabled(bool v) async {
    notifRemindersEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kNotifReminders, v);
    await NotificationService().rescheduleAll(
      remindersEnabled: notifRemindersEnabled,
      absenceCallEnabled: notifTeacherCallEnabled,
      nativeLanguage: nativeLanguage,
    );
    notifyListeners();
  }

  Future<void> setNotifTeacherCallEnabled(bool v) async {
    notifTeacherCallEnabled = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kNotifTeacherCall, v);
    await NotificationService().rescheduleAll(
      remindersEnabled: notifRemindersEnabled,
      absenceCallEnabled: notifTeacherCallEnabled,
      nativeLanguage: nativeLanguage,
    );
    notifyListeners();
  }

  int get dueUnlockedFlashcardsCount {
    final now = DateTime.now();
    int count = 0;
    for (final lvl in levels) {
      final unlockedCount = unlockedUnitCountForLevel(lvl.level);
      for (int i = 0; i < unlockedCount && i < lvl.units.length; i++) {
        for (final v in lvl.units[i].vocabulary) {
          final st = srsStates[v.id];
          if (st == null || !st.nextReview.isAfter(now)) count++;
        }
      }
    }
    for (final v in customSrsVocab) {
      final st = srsStates[v.id];
      if (st == null || !st.nextReview.isAfter(now)) count++;
    }
    return count;
  }

  Future<void> completeOnboarding({required int minutes, required String goal}) async {
    onboardingDone = true;
    dailyGoalMinutes = minutes;
    learningGoalAr = goal;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDone, true);
    await prefs.setInt(_kDailyGoalMin, minutes);
    await prefs.setString(_kLearningGoal, goal);
    notifyListeners();
  }

  void consumeIncomingTeacherCall() {
    shouldShowIncomingTeacherCall = false;
  }

  bool isUnitUnlockedInLevel(String levelCode, int unitIndex) {
    if (devUnlockAll) return true;
    return unitIndex < unlockedUnitCountForLevel(levelCode);
  }

  Future<void> setUseEdgeTts(bool enabled) async {
    useEdgeTts = enabled && EdgeTtsService.available;
    _syncTtsConfig();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUseEdgeTts, useEdgeTts);
    notifyListeners();
  }

  Future<void> setEdgeGermanVoice(String voice) async {
    edgeGermanVoice = voice;
    _syncTtsConfig();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEdgeDeVoice, voice);
    notifyListeners();
  }

  Future<void> setEdgeArabicVoice(String voice) async {
    edgeArabicVoice = voice;
    _syncTtsConfig();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEdgeArVoice, voice);
    notifyListeners();
  }

  Future<void> saveVideoTranscript(String cacheKey, String transcript) async {
    videoTranscriptCache[cacheKey] = transcript;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kVideoTranscripts, jsonEncode(videoTranscriptCache));
    notifyListeners();
  }

  /// Unified AI call wired across the entire app (Gemini + Groq + OpenRouter + Smart Auto-Fallback + live progress summary)
  Future<String> askAi({
    bool includeProgress = true,
    required GeminiTutorMode mode,
    required String userText,
    List<ChatMessage> history = const [],
    String? levelOverride,
    String? lessonContext,
  }) async {
    _syncTtsConfig();
    late String provider;
    final res = await GeminiService.sendMessage(
      onProvider: (label) => provider = label,
      apiKey: geminiApiKey,
      model: mode == GeminiTutorMode.liveCall ? geminiCallModel : geminiModel,
      mode: mode,
      level: levelOverride ?? activeLevel,
      history: history,
      userText: userText,
      lessonContext: mode == GeminiTutorMode.liveCall
          ? '${GeminiService.compact(lessonContext ?? '', 650)}\n${includeProgress?callFocus(levelOverride??activeLevel):''}'
          : lessonContext,
      progressSummary: !includeProgress || mode == GeminiTutorMode.liveCall ? null : buildStudentProgressSummary(level:levelOverride),
      providerMode: aiProviderMode,
      groqApiKey: groqApiKey,
      groqModel: groqModel,
      openRouterApiKey: openRouterApiKey,
      openRouterModel: openRouterModel,
      persona: aiPersona,
      nativeLanguage: nativeLanguage,
    );
    await _incrementAiUsage(provider);
    return res;
  }

  /// Streaming AI call for instant sentence-by-sentence voice tutor replies (supports optional bilingual audio clip).
  Stream<String> streamAi({
    required GeminiTutorMode mode,
    required String userText,
    Uint8List? audioBytes,
    String audioMimeType = 'audio/mp4',
    List<ChatMessage> history = const [],
    String? levelOverride,
    String? lessonContext,
  }) async* {
    _syncTtsConfig();
    late String provider;
    bool completed = false;
    try {
      await for (final chunk in GeminiService.streamMessage(
        onProvider: (label) => provider = label,
        apiKey: geminiApiKey,
        model: mode == GeminiTutorMode.liveCall ? geminiCallModel : geminiModel,
        mode: mode,
        level: levelOverride ?? activeLevel,
        history: history,
        userText: userText,
        audioBytes: audioBytes,
        audioMimeType: audioMimeType,
        lessonContext: mode == GeminiTutorMode.liveCall
          ? '${GeminiService.compact(lessonContext ?? '', 650)}\n${callFocus(levelOverride??activeLevel)}'
          : lessonContext,
        progressSummary: mode == GeminiTutorMode.liveCall ? null : buildStudentProgressSummary(level:levelOverride),
        providerMode: aiProviderMode,
        groqApiKey: groqApiKey,
        groqModel: groqModel,
        openRouterApiKey: openRouterApiKey,
        openRouterModel: openRouterModel,
        persona: aiPersona,
        nativeLanguage: nativeLanguage,
      )) {
        yield chunk;
      }
      completed = true;
    } finally {
      if (completed) {
        await _incrementAiUsage(provider);
      }
    }
  }

  static Future<void> _usageQueue = Future<void>.value();
  Future<void> _incrementAiUsage(String providerLabel) {
    final task = _usageQueue.then((_) => _writeUsage(providerLabel));
    _usageQueue = task.catchError((Object _) {});
    return task;
  }

  Future<void> _writeUsage(String providerLabel) async {
    final prefs = await SharedPreferences.getInstance();
    final today = _dateKey(DateTime.now());
    try {
      if (prefs.getString(_kAiDailyDate) != today) {
        for (final key in [_kAiDailyGemini, _kAiDailyGroq, _kAiDailyOpenRouter]) {
          await _put(prefs, key, 0);
        }
        await _put(prefs, _kAiDailyDate, today);
      }
      final key = providerLabel.startsWith('Groq') ? _kAiDailyGroq
          : providerLabel.startsWith('OpenRouter') ? _kAiDailyOpenRouter : _kAiDailyGemini;
      await _put(prefs, key, (prefs.getInt(key) ?? 0) + 1);
      aiDailyGeminiCount = prefs.getInt(_kAiDailyGemini) ?? 0;
      aiDailyGroqCount = prefs.getInt(_kAiDailyGroq) ?? 0;
      aiDailyOpenRouterCount = prefs.getInt(_kAiDailyOpenRouter) ?? 0;
    } catch (_) {
      // A counter write failure must not discard an already delivered reply.
      await prefs.reload();
      return;
    }
    notifyListeners();
  }

  Future<void> resetCompletedMockExamsForLevel(String level) async {
    final idsForLevel = mockExams.where((e) => e.level == level).map((e) => e.id).toSet();
    completedMockExamIds.removeAll(idsForLevel);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kCompletedMockExams, completedMockExamIds.toList());
    notifyListeners();
  }

  Future<void> saveShadowingVideo(String videoId, String title, String url) async {
    savedShadowingVideos.removeWhere((v) => v['id'] == videoId);
    savedShadowingVideos.insert(0, {'id': videoId, 'title': title, 'url': url});
    if (savedShadowingVideos.length > 30) savedShadowingVideos = savedShadowingVideos.sublist(0, 30);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSavedShadowingVideos, jsonEncode(savedShadowingVideos));
    notifyListeners();
  }

  Future<void> removeShadowingVideo(String videoId) async {
    savedShadowingVideos.removeWhere((v) => v['id'] == videoId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSavedShadowingVideos, jsonEncode(savedShadowingVideos));
    notifyListeners();
  }

  bool isInShadowingVault(String deSentence) {
    return shadowingVault.any((e) => e['de'] == deSentence.trim());
  }

  Future<void> toggleShadowingVault(String deSentence, String arTranslation, String source) async {
    final clean = deSentence.trim();
    if (clean.isEmpty) return;
    if (isInShadowingVault(clean)) {
      shadowingVault.removeWhere((e) => e['de'] == clean);
    } else {
      shadowingVault.insert(0, {'de': clean, 'ar': arTranslation, 'source': source});
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kShadowingVault, jsonEncode(shadowingVault));
    notifyListeners();
  }

  Color get themeSeedColor {
    switch (themePreset) {
      case 'berlin':
        return const Color(0xFF6366F1);
      case 'emerald':
        return const Color(0xFF059669);
      case 'paper':
        return const Color(0xFFB45309);
      default:
        return const Color(0xFF1A237E);
    }
  }

  Future<void> setThemePreset(String preset) async {
    themePreset = preset;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemePreset, preset);
    notifyListeners();
  }

  Future<void> setZenMode(bool v) async {
    zenMode = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kZenMode, v);
    notifyListeners();
  }

  Future<void> setReadingFontScale(double v) async {
    readingFontScale = v.clamp(0.85, 1.4);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kFontScale, readingFontScale);
    notifyListeners();
  }

  Future<void> setAiPersona(String p) async {
    aiPersona = p;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAiPersona, p);
    notifyListeners();
  }

  Future<void> toggleBookmarkedQuestion(String qId) async {
    if (bookmarkedQuestionIds.contains(qId)) {
      bookmarkedQuestionIds.remove(qId);
    } else {
      bookmarkedQuestionIds.add(qId);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kBookmarkedQs, bookmarkedQuestionIds.toList());
    notifyListeners();
  }

  Future<void> saveVideoResume(String videoKey, int seconds) async {
    videoResumeSeconds[videoKey] = seconds;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kVideoResume, jsonEncode(videoResumeSeconds));
  }

  Future<void> addVideoBookmark(String videoKey, int seconds) async {
    final list = List<int>.from(videoBookmarks[videoKey] ?? []);
    if (!list.contains(seconds)) {
      list.add(seconds);
      list.sort();
      videoBookmarks[videoKey] = list;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kVideoBookmarks, jsonEncode(videoBookmarks));
      notifyListeners();
    }
  }

  Future<void> recordVideoBestScore(String cueKey, int score) async {
    final prev = videoBestScores[cueKey] ?? 0;
    if (score > prev) {
      videoBestScores[cueKey] = score;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kVideoBestScores, jsonEncode(videoBestScores));
      notifyListeners();
    }
  }

  Future<void> exportVaultSentenceToSrs(String deSentence, String arTranslation) async {
    final cleanDe = deSentence.trim();
    if (cleanDe.isEmpty) return;
    final hash = EdgeTtsService.sha256HexUpper(cleanDe.toLowerCase()).substring(0, 12);
    final id = 'vault_$hash';
    if (customSrsVocab.any((v) => v.id == id || v.word.toLowerCase() == cleanDe.toLowerCase())) return;
    final item = VocabItem(
      id: id,
      level: activeLevel,
      unitId: 'custom_vault',
      article: '',
      word: cleanDe,
      plural: '',
      arabic: arTranslation.isNotEmpty ? arTranslation : trUi('جملة من استوديو الشادوينج'),
      pronunciationHint: '',
      exampleDe: cleanDe,
      exampleAr: arTranslation,
      partOfSpeech: trUi('جملة'),
    );
    customSrsVocab.insert(0, item);
    srsStates[id] = SrsCardState(
      vocabId: id,
      repetitions: 0,
      intervalDays: 1,
      easeFactor: 2.5,
      nextReview: DateTime.now(),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCustomSrsVocab, jsonEncode(_encodeCustomSrsVocab()));
    await prefs.setString(_kSrsMap, jsonEncode(srsStates.map((k, v) => MapEntry(k, v.toJson()))));
    notifyListeners();
  }

  Future<void> markBackupExportedNow() async {
    final stamp = DateTime.now().toIso8601String();
    final prefs = await SharedPreferences.getInstance();
    try {
      if (!await prefs.setString(_kLastBackupIso, stamp)) {
        await prefs.reload();
        return;
      }
    } catch (_) {
      await prefs.reload();
      rethrow;
    }
    lastBackupIso = stamp;
    notifyListeners();
  }

  Future<void> addPersonalWord({
    required String article,
    required String word,
    required String arabic,
    String exampleDe = '',
  }) async {
    final id = 'my_${DateTime.now().millisecondsSinceEpoch}';
    final item = VocabItem(
      id: id,
      level: activeLevel,
      unitId: 'custom_vault',
      article: article.trim(),
      word: word.trim(),
      plural: '',
      arabic: arabic.trim(),
      pronunciationHint: '',
      exampleDe: exampleDe.trim().isNotEmpty ? exampleDe.trim() : (article.isNotEmpty ? '$article $word' : word),
      exampleAr: arabic.trim(),
      partOfSpeech: trUi('كلمتي'),
    );
    customSrsVocab.insert(0, item);
    final prefs = await SharedPreferences.getInstance();
    _invalidateDerivedCaches();
    await prefs.setString(_kCustomSrsVocab, jsonEncode(_encodeCustomSrsVocab()));
    notifyListeners();
  }

  Future<void> setExamTargetDate(DateTime dt) async {
    final prefs = await SharedPreferences.getInstance();
    final value = dt.toIso8601String();
    if (!await prefs.setString(_kExamTargetDate, value)) {
      throw StateError('Date not saved');
    }
    examTargetDateIso = value;
    notifyListeners();
  }

  /// Pure ISO-like week identifier (YYYY-Www, Monday-start) for automatic weekly challenge resets.
  static String isoWeekKey(DateTime dt) {
    final normalized = DateTime(dt.year, dt.month, dt.day);
    final monday = normalized.subtract(Duration(days: normalized.weekday - 1));
    final firstDayOfYear = DateTime(monday.year, 1, 1);
    final weekNum = ((monday.difference(firstDayOfYear).inDays) ~/ 7) + 1;
    return '${monday.year}-W${weekNum.toString().padLeft(2, '0')}';
  }

  Future<void> _ensureCurrentWeek(SharedPreferences prefs) async {
    final cur = isoWeekKey(DateTime.now());
    if (weeklyChallengeKey != cur) {
      weeklyChallengeKey = cur;
      weeklyUnitsDone = 0;
      weeklyReviewsDone = 0;
      weeklyXpEarned = 0;
      weeklyClaimedIds = {};
      await prefs.setString(_kWeeklyKey, cur);
      await prefs.setInt(_kWeeklyUnits, 0);
      await prefs.setInt(_kWeeklyReviews, 0);
      await prefs.setInt(_kWeeklyXp, 0);
      await prefs.setStringList(_kWeeklyClaimed, []);
    }
  }

  Future<void> setStudentName(String name) async {
    studentName = name.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kStudentName, studentName);
    notifyListeners();
  }

  bool get needsWelcomeBackRefresh {
    final today = _dateKey(DateTime.now());
    if (welcomeRefreshDismissedDate == today) return false;
    return hoursSinceLastVisit >= 72 && (xp > 0 || completedUnits.isNotEmpty);
  }

  Future<void> dismissWelcomeBackRefresh() async {
    welcomeRefreshDismissedDate = _dateKey(DateTime.now());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kWelcomeRefreshDismissed, welcomeRefreshDismissedDate);
    notifyListeners();
  }

  Future<bool> claimWeeklyChallenge(String challengeId, int bonusXp) async {
    if (weeklyClaimedIds.contains(challengeId)) return false;
    final prefs = await SharedPreferences.getInstance();
    await _ensureCurrentWeek(prefs);
    if (weeklyClaimedIds.contains(challengeId)) return false;
    weeklyClaimedIds.add(challengeId);
    xp += bonusXp;
    weeklyXpEarned += bonusXp;
    await prefs.setStringList(_kWeeklyClaimed, weeklyClaimedIds.toList());
    await prefs.setInt(_kXp, xp);
    await prefs.setInt(_kWeeklyXp, weeklyXpEarned);
    notifyListeners();
    return true;
  }

  /// Deterministic offline Sentence of the Day pulled from activeLevel (or allVocab).
  VocabItem? sentenceOfTheDay({DateTime? now}) {
    final dt = now ?? DateTime.now();
    final all = allVocab.where((v) => v.exampleDe.trim().isNotEmpty && v.exampleAr.trim().isNotEmpty).toList();
    if (all.isEmpty) return null;
    final levelPool = all.where((v) => v.level == activeLevel).toList();
    final pool = levelPool.isNotEmpty ? levelPool : all;
    final dayOfYear = dt.difference(DateTime(dt.year, 1, 1)).inDays;
    return pool[dayOfYear % pool.length];
  }

  /// Aggregates monthly progress metrics from studyHeatmap and core counters.
  Map<String, dynamic> monthlyRecapStats({DateTime? now}) {
    final dt = now ?? DateTime.now();
    final prefix = '${dt.year}-${dt.month.toString().padLeft(2, '0')}-';
    int monthMinutes = 0;
    int activeDays = 0;
    studyHeatmap.forEach((dateKey, mins) {
      if (dateKey.startsWith(prefix) && mins > 0) {
        monthMinutes += mins;
        activeDays += 1;
      }
    });
    final monthLabelAr = '${AppStrings.monthName(nativeLanguage, dt.month)} ${dt.year}';
    return {
      'monthLabelAr': monthLabelAr,
      'monthMinutes': monthMinutes,
      'activeDays': activeDays,
      'totalXp': xp,
      'completedUnitsCount': completedUnits.length,
      'masteredWords': masteredVocabCount,
      'streak': streak,
      'activeLevel': activeLevel,
    };
  }
}
