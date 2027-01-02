import '../services/app_strings.dart';
class CefrLevel {
  final String level;
  final String titleAr;
  final String titleDe;
  final String descriptionAr;
  final String colorHex;
  final List<LessonUnit> units;

  CefrLevel({
    required this.level,
    required this.titleAr,
    required this.titleDe,
    required this.descriptionAr,
    required this.colorHex,
    required this.units,
  });

  factory CefrLevel.fromJson(Map<String, dynamic> json) {
    return CefrLevel(
      level: json['level'] as String,
      titleAr: json['titleAr'] as String,
      titleDe: json['titleDe'] as String,
      descriptionAr: json['descriptionAr'] as String,
      colorHex: json['colorHex'] as String,
      units: (json['units'] as List<dynamic>)
          .map((e) => LessonUnit.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class NamedDialogue {
  final String titleAr;
  final String contextAr;
  final List<DialogueLine> lines;

  NamedDialogue({required this.titleAr, this.contextAr = '', required this.lines});

  factory NamedDialogue.fromJson(Map<String, dynamic> json) {
    return NamedDialogue(
      titleAr: json['titleAr'] as String,
      contextAr: (json['contextAr'] as String?) ?? '',
      lines: (json['lines'] as List<dynamic>)
          .map((e) => DialogueLine.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class LessonUnit {
  final String id;
  final String level;
  final int number;
  final String titleDe;
  final String titleAr;
  final String subtitleAr;
  final int estimatedMinutes;
  final int xpReward;
  final List<VocabItem> vocabulary;
  final List<GrammarTopic> grammar;
  final List<DialogueLine> dialogue;
  final List<NamedDialogue> dialogues;
  final List<ExerciseItem> exercises;
  final String vocabPassageDe;
  final String vocabPassageAr;

  LessonUnit({
    required this.id,
    required this.level,
    required this.number,
    required this.titleDe,
    required this.titleAr,
    required this.subtitleAr,
    required this.estimatedMinutes,
    required this.xpReward,
    required this.vocabulary,
    required this.grammar,
    required this.dialogue,
    required this.dialogues,
    required this.exercises,
    this.vocabPassageDe = '',
    this.vocabPassageAr = '',
  });

  factory LessonUnit.fromJson(Map<String, dynamic> json) {
    final primaryDialogue = ((json['dialogue'] as List<dynamic>?) ?? [])
        .map((e) => DialogueLine.fromJson(e as Map<String, dynamic>))
        .toList();
    final multiDialogues = ((json['dialogues'] as List<dynamic>?) ?? [])
        .map((e) => NamedDialogue.fromJson(e as Map<String, dynamic>))
        .toList();
    return LessonUnit(
      id: json['id'] as String,
      level: json['level'] as String,
      number: json['number'] as int,
      titleDe: json['titleDe'] as String,
      titleAr: json['titleAr'] as String,
      subtitleAr: json['subtitleAr'] as String,
      estimatedMinutes: json['estimatedMinutes'] as int,
      xpReward: json['xpReward'] as int,
      vocabulary: (json['vocabulary'] as List<dynamic>)
          .map((e) => VocabItem.fromJson(e as Map<String, dynamic>, json['level'] as String, json['id'] as String))
          .toList(),
      grammar: (json['grammar'] as List<dynamic>)
          .map((e) => GrammarTopic.fromJson(e as Map<String, dynamic>))
          .toList(),
      dialogue: primaryDialogue,
      dialogues: multiDialogues.isNotEmpty
          ? multiDialogues
          : [NamedDialogue(titleAr: trUi('المحادثة'), lines: primaryDialogue)],
      exercises: (json['exercises'] as List<dynamic>)
          .map((e) => ExerciseItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      vocabPassageDe: (json['vocabPassageDe'] as String?) ?? '',
      vocabPassageAr: (json['vocabPassageAr'] as String?) ?? '',
    );
  }
}

class VocabItem {
  final String id;
  final String level;
  final String unitId;
  final String article;
  final String word;
  final String plural;
  final String arabic;
  final String pronunciationHint;
  final String exampleDe;
  final String exampleAr;
  final String partOfSpeech;
  final String defDe;

  VocabItem({
    required this.id,
    required this.level,
    required this.unitId,
    required this.article,
    required this.word,
    required this.plural,
    required this.arabic,
    required this.pronunciationHint,
    required this.exampleDe,
    required this.exampleAr,
    required this.partOfSpeech,
    this.defDe = '',
  });

  String get fullGerman => article.isNotEmpty ? '$article $word' : word;

  factory VocabItem.fromJson(Map<String, dynamic> json, String level, String unitId) {
    return VocabItem(
      id: json['id'] as String,
      level: level,
      unitId: unitId,
      article: (json['article'] as String?) ?? '',
      word: json['word'] as String,
      plural: (json['plural'] as String?) ?? '',
      arabic: json['arabic'] as String,
      pronunciationHint: (json['pronunciationHint'] as String?) ?? '',
      exampleDe: json['exampleDe'] as String,
      exampleAr: json['exampleAr'] as String,
      partOfSpeech: (json['partOfSpeech'] as String?) ?? '',
      defDe: (json['defDe'] as String?) ?? '',
    );
  }
}

class GrammarExample {
  final String de;
  final String ar;
  final String noteAr;

  GrammarExample({required this.de, required this.ar, this.noteAr = ''});

  factory GrammarExample.fromJson(Map<String, dynamic> json) {
    return GrammarExample(
      de: json['de'] as String,
      ar: json['ar'] as String,
      noteAr: (json['noteAr'] as String?) ?? '',
    );
  }
}

class GrammarTopic {
  final String titleAr;
  final String titleDe;
  final String explanationAr;
  final String formula;
  final List<List<String>> table;
  final List<GrammarExample> examples;
  final String proTipAr;
  final String commonMistakeAr;
  final List<ExerciseItem> exercises;

  GrammarTopic({
    required this.titleAr,
    required this.titleDe,
    required this.explanationAr,
    required this.formula,
    required this.table,
    required this.examples,
    required this.proTipAr,
    this.commonMistakeAr = '',
    this.exercises = const [],
  });

  factory GrammarTopic.fromJson(Map<String, dynamic> json) {
    return GrammarTopic(
      titleAr: json['titleAr'] as String,
      titleDe: json['titleDe'] as String,
      explanationAr: json['explanationAr'] as String,
      formula: (json['formula'] as String?) ?? '',
      table: ((json['table'] as List<dynamic>?) ?? [])
          .map((row) => (row as List<dynamic>).map((c) => c.toString()).toList())
          .toList(),
      examples: ((json['examples'] as List<dynamic>?) ?? [])
          .map((e) => GrammarExample.fromJson(e as Map<String, dynamic>))
          .toList(),
      proTipAr: (json['proTipAr'] as String?) ?? '',
      commonMistakeAr: (json['commonMistakeAr'] as String?) ?? '',
      exercises: ((json['exercises'] as List<dynamic>?) ?? [])
          .map((e) => ExerciseItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class DialogueLine {
  final String speaker;
  final String de;
  final String ar;

  DialogueLine({required this.speaker, required this.de, required this.ar});

  factory DialogueLine.fromJson(Map<String, dynamic> json) {
    return DialogueLine(
      speaker: json['speaker'] as String,
      de: json['de'] as String,
      ar: json['ar'] as String,
    );
  }
}

class ExerciseItem {
  final String id;
  final String type;
  final String questionAr;
  final String? word;
  final List<String> options;
  final List<String> words;
  final String answer;
  final String explanationAr;
  final String category;
  final String grammarRef;

  ExerciseItem({
    required this.id,
    required this.type,
    required this.questionAr,
    this.word,
    required this.options,
    required this.words,
    required this.answer,
    required this.explanationAr,
    this.category = '',
    this.grammarRef = '',
  });

  factory ExerciseItem.fromJson(Map<String, dynamic> json) {
    return ExerciseItem(
      id: json['id'] as String,
      type: json['type'] as String,
      questionAr: json['questionAr'] as String,
      word: json['word'] as String?,
      options: ((json['options'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
      words: ((json['words'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
      answer: json['answer'] as String,
      explanationAr: json['explanationAr'] as String,
      category: (json['category'] as String?) ?? '',
      grammarRef: (json['grammarRef'] as String?) ?? '',
    );
  }
}

class SrsCardState {
  final String vocabId;
  final int repetitions;
  final int intervalDays;
  final double easeFactor;
  final DateTime nextReview;

  SrsCardState({
    required this.vocabId,
    required this.repetitions,
    required this.intervalDays,
    required this.easeFactor,
    required this.nextReview,
  });

  bool get isDue => !DateTime.now().isBefore(nextReview);
  bool get isMastered => repetitions >= 3 && intervalDays >= 6;

  Map<String, dynamic> toJson() => {
        'vocabId': vocabId,
        'repetitions': repetitions,
        'intervalDays': intervalDays,
        'easeFactor': easeFactor,
        'nextReview': nextReview.toIso8601String(),
      };

  factory SrsCardState.fromJson(Map<String, dynamic> json) {
    return SrsCardState(
      vocabId: json['vocabId'] as String,
      repetitions: json['repetitions'] as int,
      intervalDays: json['intervalDays'] as int,
      easeFactor: (json['easeFactor'] as num).toDouble(),
      nextReview: DateTime.parse(json['nextReview'] as String),
    );
  }
}

class ChatMessage {
  final String role;
  final String text;
  final DateTime timestamp;

  ChatMessage({required this.role, required this.text, required this.timestamp});
}
