import 'course_extension.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/academic_models.dart';
import '../models/curriculum_models.dart';
import '../models/story_models.dart';

CefrLevel _parseCefrLevel(String raw) => CefrLevel.fromJson(jsonDecode(raw) as Map<String, dynamic>);

List<InteractiveStory> _parseStories(String raw) =>
    (jsonDecode(raw) as List<dynamic>).map((e) => InteractiveStory.fromJson(e as Map<String, dynamic>)).toList();

ExtraAcademicData _parseExtraAcademic(String raw) =>
    ExtraAcademicData.fromJson(jsonDecode(raw) as Map<String, dynamic>);

List<QuestionBankItem> _parseQuestionBank(String raw) =>
    (jsonDecode(raw) as List<dynamic>).map((e) => QuestionBankItem.fromJson(e as Map<String, dynamic>)).toList();

List<MockExam> _parseMockExams(String raw) =>
    (jsonDecode(raw) as List<dynamic>).map((e) => MockExam.fromJson(e as Map<String, dynamic>)).toList();

List<PictureScene> _parsePictureScenes(String raw) =>
    (jsonDecode(raw) as List<dynamic>).map((e) => PictureScene.fromJson(e as Map<String, dynamic>)).toList();

class CurriculumRepository {
  static final CurriculumRepository _instance = CurriculumRepository._internal();
  factory CurriculumRepository() => _instance;
  CurriculumRepository._internal();

  final Map<String, List<CefrLevel>> _cachedLevels = {};
  final Map<String, List<InteractiveStory>> _cachedStories = {};
  final Map<String, ExtraAcademicData> _cachedExtra = {};
  final Map<String, List<QuestionBankItem>> _cachedBank = {};
  final Map<String, List<MockExam>> _cachedExams = {};
  final Map<String, List<PictureScene>> _cachedScenes = {};

  void clearCacheForLanguage(String lang) {
    _cachedLevels.remove(lang);
    _cachedStories.remove(lang);
    _cachedExtra.remove(lang);
    _cachedBank.remove(lang);
    _cachedExams.remove(lang);
    _cachedScenes.remove(lang);
  }

  /// Loads `assets/data/<lang>/<fileName>` for non-Arabic languages,
  /// automatically falling back to `assets/data/<fileName>` if not found.
  static Future<String> loadLocalizedDataAsset(String fileName, {String lang = 'ar'}) async {
    if (lang != 'ar') {
      try {
        return await rootBundle.loadString('assets/data/$lang/$fileName', cache: false);
      } catch (_) {
        // Fallback cleanly to default Arabic asset
      }
    }
    return rootBundle.loadString('assets/data/$fileName', cache: false);
  }

  Future<List<CefrLevel>> loadAllLevels({String lang = 'ar'}) async {
    final hit = _cachedLevels[lang];
    if (hit != null) return hit;
    const files = [
      'curriculum_a1.json',
      'curriculum_a2.json',
      'curriculum_b1.json',
      'curriculum_b2.json',
    ];
    final rawList = await Future.wait(files.map((f) => loadLocalizedDataAsset(f, lang: lang)));
    final levels = (await Future.wait(rawList.map((raw) => compute(_parseCefrLevel, raw)))).toList();
    levels.addAll(await CourseExtension.curriculum(lang));
    _cachedLevels[lang] = levels;
    return levels;
  }

  Future<List<InteractiveStory>> loadStories({String lang = 'ar'}) async {
    final hit = _cachedStories[lang];
    if (hit != null) return hit;
    final raw = await loadLocalizedDataAsset('stories.json', lang: lang);
    final parsed = await compute(_parseStories, raw);
    parsed.addAll(await CourseExtension.stories());
    _cachedStories[lang] = parsed;
    return parsed;
  }

  Future<ExtraAcademicData> loadExtraAcademic({String lang = 'ar'}) async {
    final hit = _cachedExtra[lang];
    if (hit != null) return hit;
    final raw = await loadLocalizedDataAsset('extra_academic.json', lang: lang);
    final parsed = await compute(_parseExtraAcademic, raw);
    await CourseExtension.addWriting(parsed,lang);
    _cachedExtra[lang] = parsed;
    return parsed;
  }

  Future<List<QuestionBankItem>> loadQuestionBank({String lang = 'ar'}) async {
    final hit = _cachedBank[lang];
    if (hit != null) return hit;
    final raw = await loadLocalizedDataAsset('question_bank.json', lang: lang);
    final parsed = await compute(_parseQuestionBank, raw);
    parsed.addAll(await CourseExtension.questions());
    _cachedBank[lang] = parsed;
    return parsed;
  }

  Future<List<MockExam>> loadMockExams({String lang = 'ar'}) async {
    final hit = _cachedExams[lang];
    if (hit != null) return hit;
    final raw = await loadLocalizedDataAsset('mock_exams.json', lang: lang);
    final parsed = await compute(_parseMockExams, raw);
    _cachedExams[lang] = parsed;
    return parsed;
  }

  Future<List<PictureScene>> loadPictureScenes({String lang = 'ar'}) async {
    final hit = _cachedScenes[lang];
    if (hit != null) return hit;
    final raw = await loadLocalizedDataAsset('picture_scenes.json', lang: lang);
    final parsed = await compute(_parsePictureScenes, raw);
    _cachedScenes[lang] = parsed;
    return parsed;
  }

  List<VocabItem> getAllVocab(List<CefrLevel> levels, {String? filterLevel}) {
    final List<VocabItem> items = [];
    for (final lvl in levels) {
      if (filterLevel != null && filterLevel != 'ALL' && lvl.level != filterLevel) continue;
      for (final unit in lvl.units) {
        items.addAll(unit.vocabulary);
      }
    }
    return items;
  }

  List<ExerciseItem> getAllExercises(List<CefrLevel> levels, {String? filterLevel}) {
    final List<ExerciseItem> items = [];
    final Set<String> seenIds = {};
    for (final lvl in levels) {
      if (filterLevel != null && filterLevel != 'ALL' && lvl.level != filterLevel) continue;
      for (final unit in lvl.units) {
        for (final g in unit.grammar) {
          for (final ex in g.exercises) {
            if (seenIds.add(ex.id)) items.add(ex);
          }
        }
        for (final ex in unit.exercises) {
          if (seenIds.add(ex.id)) items.add(ex);
        }
      }
    }
    return items;
  }
}
