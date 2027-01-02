import 'dart:math';
import 'curriculum_models.dart';

class QuestionBankItem {
  final String id;
  final String level;
  final String category;
  final String type;
  final String question;
  final String? word;
  final List<String> options;
  final String answer;
  final String explanation;
  final String hintAr;

  QuestionBankItem({
    required this.id,
    required this.level,
    required this.category,
    required this.type,
    required this.question,
    this.word,
    required this.options,
    required this.answer,
    required this.explanation,
    this.hintAr = '',
  });

  factory QuestionBankItem.fromJson(Map<String, dynamic> j) => QuestionBankItem(
        id: j['id'] as String,
        level: j['level'] as String,
        category: j['category'] as String,
        type: (j['type'] as String?) ?? 'mcq',
        question: j['question'] as String,
        word: j['word'] as String?,
        options: (j['options'] as List<dynamic>).map((e) => e.toString()).toList(),
        answer: j['answer'] as String,
        explanation: j['explanation'] as String,
        hintAr: (j['hintAr'] as String?) ?? '',
      );
}

class PictureScene {
  final String id;
  final String imageAsset;
  final String level;
  final String titleDe;
  final String titleAr;
  final String sceneContextDe;
  final List<String> keyVocab;
  final String sampleAnswerDe;

  PictureScene({
    required this.id,
    required this.imageAsset,
    required this.level,
    required this.titleDe,
    required this.titleAr,
    required this.sceneContextDe,
    required this.keyVocab,
    required this.sampleAnswerDe,
  });

  factory PictureScene.fromJson(Map<String, dynamic> j) => PictureScene(
        id: j['id'] as String,
        imageAsset: j['imageAsset'] as String,
        level: j['level'] as String,
        titleDe: j['titleDe'] as String,
        titleAr: j['titleAr'] as String,
        sceneContextDe: j['sceneContextDe'] as String,
        keyVocab: (j['keyVocab'] as List<dynamic>).map((e) => e.toString()).toList(),
        sampleAnswerDe: j['sampleAnswerDe'] as String,
      );
}

class IrregularVerb {
  final String inf;
  final String ar;
  final String pr;
  final String pt;
  final String pf;
  final String k2;
  final String imp;
  final String ex;

  IrregularVerb({
    required this.inf,
    required this.ar,
    required this.pr,
    required this.pt,
    required this.pf,
    required this.k2,
    required this.imp,
    required this.ex,
  });

  factory IrregularVerb.fromJson(Map<String, dynamic> j) => IrregularVerb(
        inf: j['inf'] as String,
        ar: j['ar'] as String,
        pr: j['pr'] as String,
        pt: j['pt'] as String,
        pf: j['pf'] as String,
        k2: j['k2'] as String,
        imp: j['imp'] as String,
        ex: j['ex'] as String,
      );
}

class ArabicTrap {
  final String titleAr;
  final String wrongDe;
  final String rightDe;
  final String whyAr;

  ArabicTrap({required this.titleAr, required this.wrongDe, required this.rightDe, required this.whyAr});

  factory ArabicTrap.fromJson(Map<String, dynamic> j) => ArabicTrap(
        titleAr: j['titleAr'] as String,
        wrongDe: j['wrongDe'] as String,
        rightDe: j['rightDe'] as String,
        whyAr: j['whyAr'] as String,
      );
}

class PlacementQuestion {
  final String level;
  final String q;
  final List<String> opts;
  final String ans;

  PlacementQuestion({required this.level, required this.q, required this.opts, required this.ans});

  factory PlacementQuestion.fromJson(Map<String, dynamic> j) => PlacementQuestion(
        level: j['level'] as String,
        q: j['q'] as String,
        opts: (j['opts'] as List<dynamic>).map((e) => e.toString()).toList(),
        ans: j['ans'] as String,
      );
}

class CheatSheetSection {
  final String titleAr;
  final List<List<String>> rows;

  CheatSheetSection({required this.titleAr, required this.rows});

  factory CheatSheetSection.fromJson(Map<String, dynamic> j) => CheatSheetSection(
        titleAr: j['titleAr'] as String,
        rows: (j['rows'] as List<dynamic>).map((r) => (r as List<dynamic>).map((c) => c.toString()).toList()).toList(),
      );
}

class SimpleExamQuestion {
  final String q;
  final List<String> opts;
  final String ans;
  final String exp;
  final String hintAr;

  SimpleExamQuestion({
    required this.q,
    required this.opts,
    required this.ans,
    this.exp = '',
    this.hintAr = '',
  });

  // Shuffle a copy once per attempt. Balance correct slots for equal-size sets.
  static List<SimpleExamQuestion> attempt(List<SimpleExamQuestion> source, Random rng) {
    final slots = <int,List<int>>{};
    return source.map((item) {
      final options = List<String>.of(item.opts);
      if (!options.remove(item.ans)) return item;
      options.shuffle(rng);
      final count = item.opts.length;
      final remaining = slots.putIfAbsent(count, () => <int>[]);
      if (remaining.isEmpty) {
        remaining.addAll(List.generate(count, (i) => i)..shuffle(rng));
      }
      options.insert(remaining.removeLast(), item.ans);
      return SimpleExamQuestion(q: item.q, opts: options, ans: item.ans,
          exp: item.exp, hintAr: item.hintAr);
    }).toList();
  }

  factory SimpleExamQuestion.fromJson(Map<String, dynamic> j) => SimpleExamQuestion(
        q: j['q'] as String,
        opts: (j['opts'] as List<dynamic>).map((e) => e.toString()).toList(),
        ans: j['ans'] as String,
        exp: (j['exp'] as String?) ?? '',
        hintAr: (j['hintAr'] as String?) ?? '',
      );
}

class MockExam {
  final String id;
  final String level;
  final int number;
  final String titleAr;
  final String lesenText;
  final SimpleExamQuestion lesenQ;
  final List<SimpleExamQuestion> lesenQuestions;
  final String hoerenText;
  final SimpleExamQuestion hoerenQ;
  final List<SimpleExamQuestion> hoerenQuestions;
  final int lesenMinutes;
  final int hoerenMinutes;
  final int schreibenMinutes;
  final String schreibenPromptAr;
  final String sprechenPromptAr;
  final List<DialogueLine> examDialogue;

  MockExam({
    required this.id,
    required this.level,
    required this.number,
    required this.titleAr,
    required this.lesenText,
    required this.lesenQ,
    required this.lesenQuestions,
    required this.hoerenText,
    required this.hoerenQ,
    required this.hoerenQuestions,
    this.lesenMinutes = 12,
    this.hoerenMinutes = 10,
    this.schreibenMinutes = 20,
    required this.schreibenPromptAr,
    required this.sprechenPromptAr,
    required this.examDialogue,
  });

  factory MockExam.fromJson(Map<String, dynamic> j) {
    final lq = SimpleExamQuestion.fromJson(j['lesenQ'] as Map<String, dynamic>);
    final hq = SimpleExamQuestion.fromJson(j['hoerenQ'] as Map<String, dynamic>);
    final lList = ((j['lesenQuestions'] as List<dynamic>?) ?? [])
        .map((e) => SimpleExamQuestion.fromJson(e as Map<String, dynamic>))
        .toList();
    final hList = ((j['hoerenQuestions'] as List<dynamic>?) ?? [])
        .map((e) => SimpleExamQuestion.fromJson(e as Map<String, dynamic>))
        .toList();
    return MockExam(
      id: (j['id'] as String?) ?? '${j['level']}_1',
      level: j['level'] as String,
      number: (j['number'] as int?) ?? 1,
      titleAr: j['titleAr'] as String,
      lesenText: j['lesenText'] as String,
      lesenQ: lq,
      lesenQuestions: SimpleExamQuestion.attempt(lList.isNotEmpty ? lList : [lq], Random()),
      hoerenText: j['hoerenText'] as String,
      hoerenQ: hq,
      hoerenQuestions: SimpleExamQuestion.attempt(hList.isNotEmpty ? hList : [hq], Random()),
      lesenMinutes: (j['lesenMinutes'] as int?) ?? 12,
      hoerenMinutes: (j['hoerenMinutes'] as int?) ?? 10,
      schreibenMinutes: (j['schreibenMinutes'] as int?) ?? 20,
      schreibenPromptAr: j['schreibenPromptAr'] as String,
      sprechenPromptAr: j['sprechenPromptAr'] as String,
      examDialogue: (j['examDialogue'] as List<dynamic>)
          .map((e) => DialogueLine.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class VerbPrepositionItem {
  final String verb;
  final String prep;
  final String caseType;
  final String ar;
  final String level;
  final String questionWord;
  final String exDe;
  final String exAr;

  VerbPrepositionItem({
    required this.verb,
    required this.prep,
    required this.caseType,
    required this.ar,
    required this.level,
    required this.questionWord,
    required this.exDe,
    required this.exAr,
  });

  factory VerbPrepositionItem.fromJson(Map<String, dynamic> j) => VerbPrepositionItem(
        verb: j['verb'] as String,
        prep: j['prep'] as String,
        caseType: j['caseType'] as String,
        ar: j['ar'] as String,
        level: j['level'] as String,
        questionWord: (j['questionWord'] as String?) ?? '',
        exDe: j['exDe'] as String,
        exAr: j['exAr'] as String,
      );
}

class SchreibenRedemittel {
  final String de;
  final String ar;

  SchreibenRedemittel({required this.de, required this.ar});

  factory SchreibenRedemittel.fromJson(Map<String, dynamic> j) => SchreibenRedemittel(
        de: j['de'] as String,
        ar: j['ar'] as String,
      );
}

class SchreibenTask {
  final String id;
  final String level;
  final String typeDe;
  final String titleAr;
  final String promptDe;
  final String promptAr;
  final int minWords;
  final List<String> pointsDe;
  final List<SchreibenRedemittel> redemittel;
  final String sampleDe;

  SchreibenTask({
    required this.id,
    required this.level,
    required this.typeDe,
    required this.titleAr,
    required this.promptDe,
    required this.promptAr,
    required this.minWords,
    required this.pointsDe,
    required this.redemittel,
    required this.sampleDe,
  });

  factory SchreibenTask.fromJson(Map<String, dynamic> j) => SchreibenTask(
        id: j['id'] as String,
        level: j['level'] as String,
        typeDe: j['typeDe'] as String,
        titleAr: j['titleAr'] as String,
        promptDe: j['promptDe'] as String,
        promptAr: j['promptAr'] as String,
        minWords: (j['minWords'] as int?) ?? 40,
        pointsDe: ((j['pointsDe'] as List<dynamic>?) ?? []).map((e) => e.toString()).toList(),
        redemittel: ((j['redemittel'] as List<dynamic>?) ?? [])
            .map((e) => SchreibenRedemittel.fromJson(e as Map<String, dynamic>))
            .toList(),
        sampleDe: (j['sampleDe'] as String?) ?? '',
      );
}

class DiktatSentence {
  final String id;
  final String level;
  final String de;
  final String ar;
  final String focusAr;

  DiktatSentence({
    required this.id,
    required this.level,
    required this.de,
    required this.ar,
    required this.focusAr,
  });

  factory DiktatSentence.fromJson(Map<String, dynamic> j) => DiktatSentence(
        id: j['id'] as String,
        level: j['level'] as String,
        de: j['de'] as String,
        ar: j['ar'] as String,
        focusAr: (j['focusAr'] as String?) ?? '',
      );
}

class ExtraAcademicData {
  final List<IrregularVerb> verbs;
  final List<ArabicTrap> arabicTraps;
  final List<PlacementQuestion> placementTest;
  final List<CheatSheetSection> cheatSheet;
  final List<MockExam> mockExams;
  final List<VerbPrepositionItem> verbsWithPrepositions;
  final List<SchreibenTask> schreibenTasks;
  final List<DiktatSentence> diktatSentences;

  ExtraAcademicData({
    required this.verbs,
    required this.arabicTraps,
    required this.placementTest,
    required this.cheatSheet,
    required this.mockExams,
    required this.verbsWithPrepositions,
    required this.schreibenTasks,
    required this.diktatSentences,
  });

  factory ExtraAcademicData.fromJson(Map<String, dynamic> j) => ExtraAcademicData(
        verbs: (j['verbs'] as List<dynamic>).map((e) => IrregularVerb.fromJson(e as Map<String, dynamic>)).toList(),
        arabicTraps: (j['arabicTraps'] as List<dynamic>).map((e) => ArabicTrap.fromJson(e as Map<String, dynamic>)).toList(),
        placementTest: (j['placementTest'] as List<dynamic>).map((e) => PlacementQuestion.fromJson(e as Map<String, dynamic>)).toList(),
        cheatSheet: (j['cheatSheet'] as List<dynamic>).map((e) => CheatSheetSection.fromJson(e as Map<String, dynamic>)).toList(),
        mockExams: (j['mockExams'] as List<dynamic>).map((e) => MockExam.fromJson(e as Map<String, dynamic>)).toList(),
        verbsWithPrepositions: ((j['verbsWithPrepositions'] as List<dynamic>?) ?? [])
            .map((e) => VerbPrepositionItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        schreibenTasks: ((j['schreibenTasks'] as List<dynamic>?) ?? [])
            .map((e) => SchreibenTask.fromJson(e as Map<String, dynamic>))
            .toList(),
        diktatSentences: ((j['diktatSentences'] as List<dynamic>?) ?? [])
            .map((e) => DiktatSentence.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
