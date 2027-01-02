import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/models/exam_rules.dart';
import 'package:deutschmeister/models/exam_paper.dart';
import 'package:deutschmeister/services/course_extension.dart';
import 'package:deutschmeister/services/curriculum_repository.dart';
import 'package:deutschmeister/services/exam_session.dart';
import 'package:deutschmeister/screens/exam_paper_screen.dart';
import 'package:deutschmeister/screens/personal_teacher_screen.dart';
import 'package:deutschmeister/screens/dictionary_screen.dart';
import 'package:deutschmeister/screens/srs_review_screen.dart';
import 'package:deutschmeister/screens/unit_detail_screen.dart';
import 'package:deutschmeister/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = CurriculumRepository();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final lang in CourseExtension.languages) {
    test(
        'Integrated course, activities, localized contexts and question bank $lang',
        () async {
      final levels = await repo.loadAllLevels(lang: lang);
      expect(levels.map((l) => l.level), CourseExtension.levels);
      expect(levels.expand((l) => l.units).map((u) => u.id).toSet().length, 72);
      final vocab = repo.getAllVocab(levels);
      final contexts = await CourseExtension.contexts(lang);
      expect(vocab.length, 1080);
      expect(contexts.length, 1941);
      expect(
          [...vocab, ...contexts]
              .map((e) => e.word.toLowerCase())
              .toSet()
              .length,
          3000);
      expect([...vocab, ...contexts].map((e) => e.id).toSet().length, 3021);
      for (final card in contexts) {
        if (!card.exampleDe.contains(card.word) ||
            card.exampleDe == card.exampleAr ||
            card.exampleAr.trim().isEmpty) {
          fail(card.id);
        }
      }
      final q = await repo.loadQuestionBank(lang: lang);
      expect(q.length, 10000);
      expect(q.map((e) => e.id).toSet().length, 10000);
      expect(q.map((e) => e.question).toSet().length, 10000);
      for (final e in q.skip(5000)) {
        if (!e.options.contains(e.answer) ||
            e.options.toSet().length != 4 ||
            e.explanation.isEmpty) {
          fail(e.id);
        }
        if (e.category == 'hoeren') {
          final value = e.word!;
          final match = RegExp(r'Position (\d+)\?$').firstMatch(e.question)!;
          final index = int.parse(match[1]!) - 1;
          expect(value.split(RegExp(r'\s+'))[index], contains(e.answer),
              reason: e.id);
          if (!value.contains(e.answer) ||
              e.options
                      .where(
                          (o) => value.toLowerCase().contains(o.toLowerCase()))
                      .length !=
                  1) {
            fail(e.id);
          }
        }
      }
      for (final l in levels.skip(4)) {
        expect(l.units.length, 12);
        for (final u in l.units) {
          expect(u.exercises.length, 7);
          for (final e in u.exercises) {
            expect(e.options.toSet().length, e.options.length);
            expect(e.options.contains(e.answer), isTrue);
            if (e.category == 'vocab') expect(e.questionAr, contains('___'));
          }
          expect(u.dialogue.length, 4);
          expect(u.grammar.single.examples.length, 2);
        }
      }
      final stories = await repo.loadStories(lang: lang);
      expect(stories.map((e) => e.id).toSet().length, 80);
      expect(stories.every((s) => s.questions.isNotEmpty && s.lines.isNotEmpty),
          true);
      final extra = await repo.loadExtraAcademic(lang: lang);
      expect(extra.schreibenTasks.where((e) => e.level.startsWith('C')).length,
          24);
      expect(extra.diktatSentences.where((e) => e.level.startsWith('C')).length,
          120);
      final verbs = await CourseExtension.verbs();
      final base = jsonDecode(await CurriculumRepository.loadLocalizedDataAsset(
          'verb_blitz_400.json',
          lang: lang)) as List;
      final combined = [...base, ...verbs];
      expect(combined.length, 1793);
      expect(
          combined
              .map((e) => e['inf'].toString().trim().toLowerCase())
              .toSet()
              .length,
          1000);
      expect(combined.map((e) => e['id']).toSet().length, 1793);
      for (final row in verbs.skip(600)) {
        expect(row['opts'].toSet().length, 4);
        expect(row['sent'], contains('___'));
      }
      for (final pair in {
        'fernsehen': 'sehe fern',
        'anerkennen': 'erkenne an',
        'anfechten': 'fechte an',
        'werden': 'werde',
        'handeln': 'handle',
        'sterben': 'sterbe'
      }.entries) {
        expect(
            verbs.firstWhere((e) => e['inf'] == pair.key)['ans'], pair.value);
      }
      expect(verbs.every((e) => e['opts'].contains(e['ans'])), true);
    });
  }
  test('Reject partial bank and malformed records', () {
    expect(() => CourseExtension.parseQuestions('[]'), throwsFormatException);
    expect(() => CourseExtension.parseQuestions('{'), throwsFormatException);
  });
  test(
      'B2 to C2 progression, teacher, context SRS and backup survive language switch',
      () async {
    final s = AppState()..levels = await repo.loadAllLevels();
    expect(s.isTeacherLevelUnlocked('C1'), false);
    expect(s.isTeacherLevelUnlocked('C2'), false);
    expect(s.isTeacherLevelUnlocked('X9'), false);
    s.completedUnits.addAll(s.levels[3].units.map((e) => e.id));
    expect(s.isTeacherLevelUnlocked('C1'), true);
    expect(s.unlockedUnitCountForLevel('C1'), 1);
    final r = ExamRules.get('A', 'C1');
    expect(
        await s.recordSimulation(r, 1, {for (final k in r.maxima.keys) k: 59}),
        false);
    expect(s.isTeacherLevelUnlocked('C2'), false);
    expect(
        await s.recordSimulation(r, 1, {for (final k in r.maxima.keys) k: 60}),
        true);
    expect(s.isTeacherLevelUnlocked('C2'), true);
    await s.setActiveLevel('C2');
    s.memory.answer('C2', 'lesen', true);
    final id = (await CourseExtension.contexts('ar')).first.id;
    await s.recordSrsReview(id, 4);
    final b = AppState();
    expect(await b.importBackupJson(s.exportBackupJson()), true);
    expect(b.activeLevel, 'C2');
    expect(b.isTeacherLevelUnlocked('C2'), true);
    expect(b.memory.stats('C2')['lesen'], (1, 1));
    expect(b.srsStates.containsKey(id), true);
    await b.setNativeLanguage('fr');
    expect(b.contextCards.first.id, id);
    expect(b.activeLevel, 'C2');
    expect(b.questionBank.length, 10000);
    expect(b.levels.last.units.first.vocabulary.first.arabic, 'chroniqueur');
  });
  test(
      'All four C papers have scorable unique tasks, locked sections and recoverable attempts',
      () async {
    final bank = await loadPaperBank();
    expect(bank.length, 20);
    final ids = <String>{};
    for (final l in ['C1', 'C2']) {
      final r = ExamRules.get('A', l);
      for (final i in [1, 2]) {
        final p = ExamPaper(r, i, bank);
        final s = ExamSession(p, true, 100);
        for (final skill in p.objective) {
          expect(p.mark(skill, {}), isNull);
          for (final q in p.items(skill)) {
            expect(ids.add(q['q']), true);
            expect(q['opts'].contains(q['ans']), true);
            s.answers[q['q']] = q['ans'];
          }
          expect(p.mark(skill, s.answers), 100);
        }
        for (final g in p.groups('Hören')) {
          expect(g['turns'].join(' '), g['text']);
          s.heard.add(g['title']);
          s.plays[g['title']] = g['plays'];
          expect(s.canPlay(g), false);
        }
        for (final t in p.tasks('Schreiben')) {
          s.answers[t] = 'Private Antwort';
        }
        s.spoken.addAll([0, 1]);
        for (final _ in p.blocks) {
          s.advance(s.entered + 1000);
        }
        final restored = ExamSession.restore(p, s.encode());
        expect(restored.step, p.blocks.length);
        expect(jsonEncode(restored.report({})),
            isNot(contains('Private Antwort')));
        expect(
            r.evaluate({for (final k in r.maxima.keys) k: 60}), Verdict.passed);
      }
    }
    expect(ids.length, 32);
  });
  testWidgets('320px RTL C1 and C2 teacher, unit and exam selector', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 780));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final levels = await CourseExtension.curriculum('ar');
    final s = AppState()
      ..levels = levels
      ..completedUnits.addAll(levels.first.units.map((u) => u.id))
      ..activeLevel = 'C2';
    s.completedMockExamIds.add(ExamRules.get('A', 'B2').id(1));
    Future<void> show(Widget w) async {
      await t.pumpWidget(MaterialApp(
          home: Directionality(textDirection: TextDirection.rtl, child: w)));
      await t.pumpAndSettle();
    }

    await show(PersonalTeacherScreen(appState: s));
    expect(find.text('C1'), findsWidgets);
    expect(find.text('C2'), findsWidgets);
    await show(UnitDetailScreen(
        unit: levels.last.units.first, appState: s, onJumpToGemini: () {}));
    await show(PaperPicker(s, 'C2'));
    expect(find.text('Modell A · C2'), findsOneWidget);
    await t.tap(find.text('C1'));
    await t.pumpAndSettle();
    expect(find.text('Modell A · C1'), findsOneWidget);
  });
  testWidgets('Dictionary context search and dedicated SRS practice',
      (t) async {
    final s = AppState()
      ..levels = await CourseExtension.curriculum('ar')
      ..contextCards = await CourseExtension.contexts('ar');
    await t.pumpWidget(MaterialApp(home: DictionaryScreen(appState: s)));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), s.contextCards.first.exampleDe);
    await t.pumpAndSettle();
    expect(find.text(s.contextCards.first.word), findsOneWidget);
    await t.pumpWidget(
        MaterialApp(home: SrsReviewScreen(appState: s, onJumpToGemini: () {})));
    await t.pumpAndSettle();
    final button = find.text('Kontext');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.textContaining('___'), findsWidgets);
  });
  test('QA regressions: context translations and C1/C2 paper evidence',
      () async {
    final enContexts = await CourseExtension.contexts('en');
    final frContexts = await CourseExtension.contexts('fr');
    final trContexts = await CourseExtension.contexts('tr');
    expect(
      enContexts.firstWhere((c) => c.word == 'also').exampleAr,
      "It's been raining all day, so I'm taking my umbrella.",
    );
    expect(
      frContexts.firstWhere((c) => c.word == 'ausverkauft').exampleAr,
      'Le concert était complet.',
    );
    expect(
      trContexts.firstWhere((c) => c.word == 'Bananen').exampleAr,
      'Rami bir kilo kırmızı elma, iki muz ve sıcak bir ekmek alıyor.',
    );
    expect(
      enContexts.firstWhere((c) => c.word == 'bekommen').exampleAr,
      'She got a very good grade.',
    );
    expect(
      frContexts.firstWhere((c) => c.word == 'bekommen').exampleAr,
      'Elle a eu une excellente note.',
    );
    expect(
      trContexts.firstWhere((c) => c.word == 'bekommen').exampleAr,
      'Harika bir not aldı.',
    );
    expect(
      enContexts.firstWhere((c) => c.word == 'erhalten').exampleAr,
      'She received a scholarship.',
    );
    expect(
      frContexts.firstWhere((c) => c.word == 'erhalten').exampleAr,
      "Elle a obtenu une bourse d'études.",
    );
    expect(
      trContexts.firstWhere((c) => c.word == 'erhalten').exampleAr,
      'Burs kazandı.',
    );
    expect(
      enContexts.firstWhere((c) => c.word == 'gemacht').exampleAr,
      "I got my driver's license.",
    );
    expect(
      trContexts.firstWhere((c) => c.word == 'hier').exampleAr,
      'Burada park etmek serbest mi?',
    );
    expect(
      frContexts.firstWhere((c) => c.word == 'müde').exampleAr,
      'Je suis très fatigué.',
    );
    expect(
      trContexts.firstWhere((c) => c.word == 'müde').exampleAr,
      'Çok yorgunum.',
    );
    for (final entry in {
      'en': enContexts,
      'fr': frContexts,
      'tr': trContexts,
    }.entries) {
      for (final card in entry.value) {
        final text = card.exampleAr.trim();
        expect(text.startsWith('Ich habe '), isFalse,
            reason: '${entry.key} ${card.word}: $text');
        expect(text.startsWith('Ich bin '), isFalse,
            reason: '${entry.key} ${card.word}: $text');
      }
    }

    final papers =
        jsonDecode(await rootBundle.loadString('assets/course/papers.json'))
            as Map<String, dynamic>;
    const ids = ['sim4:A:C1:1', 'sim4:A:C1:2', 'sim4:A:C2:1', 'sim4:A:C2:2'];
    for (final id in ids) {
      final paper = papers[id] as Map<String, dynamic>;
      for (final skill in ['Lesen', 'Hören']) {
        final sections = paper[skill] as List<dynamic>;
        for (final rawSection in sections) {
          final section = rawSection as Map<String, dynamic>;
          final text = section['text'] as String;
          final items = section['items'] as List<dynamic>;
          for (final rawItem in items) {
            final item = rawItem as Map<String, dynamic>;
            final evidence = (item['evidence'] as String).trim();
            expect(evidence, isNotEmpty, reason: '$id $skill ${item['q']}');
            expect(evidence, isNot(text.trim()),
                reason: '$id $skill ${item['q']}');
            expect(evidence.length, lessThan(text.length),
                reason: '$id $skill ${item['q']}');
            expect(evidence.toLowerCase(), isNot(contains('goethe')),
                reason: '$id $skill ${item['q']}');
            expect(evidence.toLowerCase(), isNot(contains('telc')),
                reason: '$id $skill ${item['q']}');
          }
        }
      }
    }
  });
}
