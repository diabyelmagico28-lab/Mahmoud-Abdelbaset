import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import '../models/academic_models.dart';
import '../models/curriculum_models.dart';
import '../models/story_models.dart';

/// German immersion lessons share a text across all four UI languages.
/// IDs never depend on the selected translation.
class CourseExtension {
  static const levels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
  static const languages = ['ar', 'en', 'fr', 'tr'];
  static const previous = {
    'A2': 'A1',
    'B1': 'A2',
    'B2': 'B1',
    'C1': 'B2',
    'C2': 'C1'
  };
  static int language(String lang) => max(0, languages.indexOf(lang));
  static Future<String> raw(String key) async {
    final b = await rootBundle.load('assets/course/$key.json');
    return utf8.decode(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));
  }

  static Future<List<QuestionBankItem>>? _questions;
  static Future<List<QuestionBankItem>> questions() async {
    try {
      return await (_questions ??= _load());
    } catch (_) {
      _questions = null;
      rethrow;
    }
  }

  static Future<List<QuestionBankItem>> _load() async =>
      compute(parseQuestions, await raw('questions'));
  static List<QuestionBankItem> parseQuestions(String raw) {
    final rows = jsonDecode(raw) as List;
    if (rows.length != 5000) throw const FormatException('Incomplete bank');
    return [
      for (final (i, q) in rows.indexed)
        QuestionBankItem(
            id: 'qb_${5001 + i}',
            level: q[0],
            category: q[1],
            type: q[1] == 'artikel' ? 'article' : 'mcq',
            question: q[2],
            options: List<String>.from(q[3]),
            answer: q[4],
            explanation: q[5],
            word: q[6] == '' ? null : q[6])
    ];
  }

  static Future<List<Map<String, dynamic>>> verbs() async {
    final qs = await questions();
    final extra = jsonDecode(await raw('verbs')) as List;
    if (extra.length != 773 ||
        extra.any((r) =>
            r.length != 5 ||
            !levels.contains(r[0]) ||
            r[4].toSet().length != 4 ||
            !r[4].contains(r[3]))) {
      throw const FormatException('Incomplete verb set');
    }
    return [
      for (final q in qs.where((q) => q.category == 'verben'))
        {
          'id': 'vb_${q.id}',
          'inf': q.question.split(' · ').first,
          'infAr': q.level,
          'level': q.level,
          'sent': q.question,
          'opts': q.options.toList(),
          'ans': q.answer,
          'ar': q.question
              .split(' · ')
              .skip(1)
              .takeWhile((v) => v != '___')
              .join(' · ')
        },
      for (final row in extra)
        {
          'id': 'present_${row[1]}',
          'level': row[0],
          'inf': row[1],
          'infAr': row[0],
          'sent': '${row[1]} · Präsens · ${row[2]} ___',
          'opts': List<String>.from(row[4]),
          'ans': row[3],
          'ar': 'Präsens · ${row[2]}'
        }
    ];
  }

  static Future<List<VocabItem>> contexts(String lang) async {
    final rows = jsonDecode(await raw('context')) as List;
    final column = 3 + language(lang);
    return [
      for (final row in rows)
        VocabItem.fromJson({
          'id': 'context_${row[1].toString().toLowerCase()}',
          'word': row[1],
          'arabic': row[column],
          'exampleDe': row[2],
          'exampleAr': row[column],
          'partOfSpeech': 'Kontext'
        }, row[0], 'context')
    ];
  }

  static Future<Map> advanced() async =>
      jsonDecode(await raw('advanced')) as Map;
  static Future<List<CefrLevel>> curriculum(String lang) async {
    final map = await advanced();
    final column = 1 + language(lang);
    return [
      for (final level in ['C1', 'C2'])
        CefrLevel.fromJson({
          'level': level,
          'titleAr': level == 'C1'
              ? 'C1 · Argumentation'
              : 'C2 · Stil und Interpretation',
          'titleDe':
              level == 'C1' ? 'Argumentation' : 'Stil und Interpretation',
          'descriptionAr': level == 'C1'
              ? 'Quellen bewerten, präzise formulieren und Einwände abwägen.'
              : 'Zwischentöne erfassen, Lesarten vergleichen und Standpunkte nuancieren.',
          'colorHex': level == 'C1' ? '#036B70' : '#673AB7',
          'units': [
            for (final (i, u) in (map[level] as List).indexed)
              _unit(level, i + 1, u, column)
          ]
        })
    ];
  }

  static Map<String, dynamic> _unit(
      String level, int number, Map unit, int column) {
    final List r = unit['row'], terms = unit['terms'];
    final id = '${level.toLowerCase()}_u$number';
    final random = Random(number + (level == 'C1' ? 100 : 200));
    Map<String, dynamic> ex(String suffix, String category, String prompt,
            List options, String why) =>
        {
          'id': '${id}_$suffix',
          'category': category,
          'type': 'mcq',
          'questionAr': prompt,
          'options': options.toList()..shuffle(random),
          'answer': options.first,
          'explanationAr': why
        };
    final grammar = ex('rule', 'grammar', r[7], [r[8], r[9]], r[6]);
    final quiz = [
      ex('read', 'dialogue', '${r[1]}\n${r[2]}', [r[3], r[4]], r[1]),
      grammar,
      for (final (i, t) in terms.indexed)
        ex(
            'v$i',
            'vocab',
            '${(t.last as String).replaceFirst(t[0].split(" ")[1], "___")}  ·  ${t[column]}',
            [
              t[0].split(' ')[1],
              for (final other in terms)
                if (other != t) other[0].split(' ')[1]
            ],
            t.last)
    ];
    return {
      'id': id,
      'level': level,
      'number': number,
      'titleDe': r[0],
      'titleAr': r[5],
      'subtitleAr': r[10],
      'estimatedMinutes': 30,
      'xpReward': 100,
      'vocabPassageDe': r[1],
      'vocabPassageAr': '',
      'vocabulary': [
        for (final (i, t) in terms.indexed)
          {
            'id': '${id}_v${i + 1}',
            'article': t[0].split(' ').first,
            'word': t[0].split(' ')[1],
            'arabic': t[column],
            'exampleDe': t.last,
            'exampleAr': '${t[0]} · ${t[column]}',
            'partOfSpeech': 'Nomen'
          }
      ],
      'grammar': [
        {
          'titleAr': r[5],
          'titleDe': r[5],
          'explanationAr': r[6],
          'examples': [
            {'de': r[8], 'ar': r[6]},
            {'de': r[11], 'ar': r[10]}
          ],
          'proTipAr': r[10],
          'exercises': [grammar]
        }
      ],
      'dialogue': [
        for (final (i, line) in [r[2], r[3], r[7], r[8]].indexed)
          {'speaker': i.isEven ? 'Lea' : 'Jan', 'de': line, 'ar': ''}
      ],
      'exercises': quiz
    };
  }

  static Future<void> addWriting(ExtraAcademicData extra, String lang) async {
    final map = await advanced();
    for (final l in ['C1', 'C2']) {
      for (final (i, u) in (map[l] as List).indexed) {
        final r = u['row'];
        extra.schreibenTasks.add(SchreibenTask.fromJson({
          'id': 'write_${l}_$i',
          'level': l,
          'typeDe': 'Kurzkommentar',
          'titleAr': r[0],
          'promptDe': '${r[1]}\n${r[10]}',
          'promptAr': r[6],
          'minWords': 15,
          'pointsDe': [r[2], r[5]],
          'sampleDe': r[11],
          'redemittel': [
            for (final t in u['terms'])
              {'de': t[0], 'ar': t[1 + language(lang)]}
          ]
        }));
        for (final (j, t) in (u['terms'] as List).indexed) {
          extra.diktatSentences.add(DiktatSentence.fromJson({
            'id': 'dict_${l}_${i}_$j',
            'level': l,
            'de': t.last,
            'ar': t[1 + language(lang)],
            'focusAr': t[0]
          }));
        }
      }
    }
  }

  static Future<List<InteractiveStory>> stories() async {
    final b = await rootBundle.load('assets/exams/plus.json');
    final map = jsonDecode(
        utf8.decode(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes)));
    return [
      for (final l in levels)
        for (final (i, r) in (map[l]['stories'] as List).indexed)
          InteractiveStory.fromJson({
            'id': 'short_${l}_$i',
            'level': l,
            'titleDe': r[0],
            'titleAr': 'Kurzgeschichte · $l',
            'summaryAr': r[2],
            'imageAsset': l.startsWith('C')
                ? 'assets/images/hero_banner.jpg'
                : 'assets/images/level_${l.toLowerCase()}.jpg',
            'xpReward': 15,
            'lines': [
              {'speaker': 'Erzählung', 'de': r[1], 'ar': r[2]}
            ],
            'questions': [
              for (final j in [2, if (r.length == 12) 7])
                {
                  'id': 'short_${l}_${i}_$j',
                  'question': r[j],
                  'answer': r[j + 1],
                  'options': [r[j + 1], r[j + 2]]..shuffle(Random(i + j)),
                  'explanation': j == 2 ? r[1] : r[6]
                }
            ],
            'storyGrammar': [
              if (r.length == 12)
                {'title': r[5], 'rule': r[6], 'example': r[11]}
            ]
          })
    ];
  }
}
