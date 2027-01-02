import 'curriculum_models.dart';

class StoryQuestionItem {
  final String id;
  final String question;
  final List<String> options;
  final String answer;
  final String explanation;
  final String hintAr;

  StoryQuestionItem({
    required this.id,
    required this.question,
    required this.options,
    required this.answer,
    required this.explanation,
    this.hintAr = '',
  });

  factory StoryQuestionItem.fromJson(Map<String, dynamic> j) => StoryQuestionItem(
        id: (j['id'] as String?) ?? '',
        question: (j['question'] as String?) ?? (j['questionAr'] as String?) ?? '',
        options: (j['options'] as List<dynamic>).map((e) => e.toString()).toList(),
        answer: j['answer'] as String,
        explanation: (j['explanation'] as String?) ?? (j['explanationAr'] as String?) ?? '',
        hintAr: (j['hintAr'] as String?) ?? '',
      );
}

class StoryGrammarPoint {
  final String title;
  final String rule;
  final String example;

  StoryGrammarPoint({required this.title, required this.rule, required this.example});

  factory StoryGrammarPoint.fromJson(Map<String, dynamic> j) => StoryGrammarPoint(
        title: j['title'] as String,
        rule: j['rule'] as String,
        example: j['example'] as String,
      );
}

class InteractiveStory {
  final String id;
  final String level;
  final String titleDe;
  final String titleAr;
  final String summaryAr;
  final String imageAsset;
  final int xpReward;
  final List<DialogueLine> lines;
  final List<StoryQuestionItem> questions;
  final List<StoryGrammarPoint> storyGrammar;

  InteractiveStory({
    required this.id,
    required this.level,
    required this.titleDe,
    required this.titleAr,
    required this.summaryAr,
    required this.imageAsset,
    required this.xpReward,
    required this.lines,
    required this.questions,
    required this.storyGrammar,
  });

  factory InteractiveStory.fromJson(Map<String, dynamic> json) {
    final multiQs = ((json['questions'] as List<dynamic>?) ?? [])
        .map((e) => StoryQuestionItem.fromJson(e as Map<String, dynamic>))
        .toList();
    if (multiQs.isEmpty && json['question'] != null) {
      multiQs.add(StoryQuestionItem.fromJson(json['question'] as Map<String, dynamic>));
    }
    final gram = ((json['storyGrammar'] as List<dynamic>?) ?? [])
        .map((e) => StoryGrammarPoint.fromJson(e as Map<String, dynamic>))
        .toList();
    return InteractiveStory(
      id: json['id'] as String,
      level: json['level'] as String,
      titleDe: json['titleDe'] as String,
      titleAr: json['titleAr'] as String,
      summaryAr: json['summaryAr'] as String,
      imageAsset: json['imageAsset'] as String,
      xpReward: json['xpReward'] as int,
      lines: (json['lines'] as List<dynamic>)
          .map((e) => DialogueLine.fromJson(e as Map<String, dynamic>))
          .toList(),
      questions: multiQs,
      storyGrammar: gram,
    );
  }
}
