import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/exam_paper.dart';
import 'study_tools.dart';

int wordCount(String s) =>
    RegExp(r"[A-Za-zÄÖÜäöüßẞ]+(?:[-’'][A-Za-zÄÖÜäöüßẞ]+)*|[0-9]+")
        .allMatches(s)
        .length;

class ExamSession {
  final ExamPaper paper;
  final bool timed;
  final int started;
  int step = 0, deadline = 0, last;
  final answers = <String, String>{},
      plays = <String, int>{},
      manual = <String, num>{};
  final heard = <String>{}, spoken = <int>{};
  final elapsed = <String, int>{};
  int entered;
  ExamSession(this.paper, this.timed, int now)
      : started = now,
        last = now,
        entered = now {
    deadline = now + duration;
  }
  int get duration => step >= paper.blocks.length
      ? 0
      : paper.rules.minutes[paper.blocks[step]]! * 60000;
  String get id => '${paper.id}-$started';
  int seconds(int now) {
    if (now < last && timed) {
      deadline = now;
    }
    if (now > last) last = now;
    return ((deadline - now) / 1000).ceil().clamp(0, duration ~/ 1000);
  }

  bool advance(int now) {
    if (step >= paper.blocks.length) return false;
    elapsed[paper.blocks[step]] = ((now - entered) ~/ 1000).clamp(0, 604800);
    step++;
    entered = now;
    last = now;
    deadline = now + duration;
    return true;
  }

  bool canPlay(Map g) => !timed || (plays[g['title']] ?? 0) < g['plays'];
  String get fingerprint =>
      jsonEncode([paper.id, paper.rules.minutes, paper.data]);
  late final String revision = _revision();
  String _revision() {
    int hash = 17;
    for (final c in fingerprint.codeUnits) {
      hash = (hash * 31 + c) & 0x7fffffff;
    }
    return '$hash';
  }

  String encode() => jsonEncode({
        'id': paper.id,
        'rev': revision,
        'start': started,
        'last': last,
        'entered': entered,
        'deadline': deadline,
        'step': step,
        'timed': timed,
        'answers': answers,
        'heard': heard.toList(),
        'plays': plays,
        'spoken': spoken.toList(),
        'manual': manual,
        'elapsed': elapsed
      });
  static ExamSession restore(ExamPaper p, String raw) {
    if (raw.length > 180000) throw const FormatException();
    final d = jsonDecode(raw);
    final s = ExamSession(p, d['timed'], d['start']);
    if (d['id'] != p.id || d['rev'] != s.revision) {
      throw const FormatException();
    }
    s.step = d['step'];
    s.entered = d['entered'];
    s.last = d['last'];
    s.deadline = d['deadline'];
    if (s.step < 0 ||
        s.step > p.blocks.length ||
        s.started < 0 ||
        s.last < s.entered ||
        s.entered < s.started ||
        s.deadline != s.entered + s.duration) {
      throw const FormatException();
    }
    final legal = {
      for (final k in p.objective)
        for (final q in p.items(k)) q['q']: q['opts']
    };
    for (final e in Map<String, String>.from(d['answers']).entries) {
      if (p.tasks('Schreiben').contains(e.key)
          ? e.value.length > 12000
          : legal[e.key]?.contains(e.value) != true) {
        throw const FormatException();
      }
      s.answers[e.key] = e.value;
    }
    s.plays.addAll(Map<String, int>.from(d['plays']));
    s.heard.addAll(List<String>.from(d['heard']));
    final audio = {for (final g in p.groups('Hören')) g['title']: g['plays']};
    if (s.plays.entries.any((e) =>
            !audio.containsKey(e.key) ||
            e.value < 1 ||
            (s.timed && e.value > audio[e.key])) ||
        s.heard.any((t) => !s.plays.containsKey(t))) {
      throw const FormatException();
    }
    s.spoken.addAll(List<int>.from(d['spoken']));
    if (s.spoken.any((v) => v < 0 || v >= p.tasks('Sprechen').length)) {
      throw const FormatException();
    }
    s.manual.addAll(Map<String, num>.from(d['manual']));
    if (s.manual.entries.any((e) =>
        !['Schreiben', 'Sprechen'].contains(e.key) ||
        e.value < 0 ||
        e.value > p.rules.maxima[e.key]!)) {
      throw const FormatException();
    }
    s.elapsed.addAll(Map<String, int>.from(d['elapsed']));
    if (s.elapsed.entries.any(
        (e) => !p.blocks.contains(e.key) || e.value < 0 || e.value > 604800)) {
      throw const FormatException();
    }
    for (final block in p.blocks.take(s.step)) {
      if (!s.elapsed.containsKey(block)) throw const FormatException();
      for (final skill in block.split(' + ')) {
        if (skill == 'Vorbereitung') continue;
        if (skill == 'Schreiben') {
          if (p.tasks(skill).any((t) => (s.answers[t] ?? '').trim().isEmpty)) {
            throw const FormatException();
          }
        } else if (skill == 'Sprechen') {
          if (s.spoken.length != p.tasks(skill).length) {
            throw const FormatException();
          }
        } else if (p.mark(skill, s.answers) == null ||
            skill == 'Hören' && !s.heard.containsAll(audio.keys)) {
          throw const FormatException();
        }
      }
    }
    if (s.step < p.blocks.length && s.manual.isNotEmpty) {
      throw const FormatException();
    }
    return s;
  }

  Map<String, dynamic> report(Map<String, num?> marks) => {
        'id': id,
        'level': paper.rules.level,
        'model': paper.rules.model,
        'number': paper.number,
        'at': started,
        'timed': timed,
        'elapsed': elapsed,
        'verdict': paper.rules.evaluate(marks).name,
        'pct': {
          for (final k in paper.rules.maxima.keys)
            k: marks[k] == null
                ? null
                : (marks[k]! * 100 / paper.rules.maxima[k]!).floor()
        },
        'skipped': {
          for (final k in paper.objective)
            k: paper.items(k).where((q) => !answers.containsKey(q['q'])).length
        },
        'mistakes': {
          for (final k in paper.objective)
            k: [
              for (final pair in paper.items(k).indexed)
                if (answers.containsKey(pair.$2['q']) &&
                    answers[pair.$2['q']] != pair.$2['ans'])
                  pair.$1
            ]
        }
      };
}

class ExamJournal {
  static const key = 'dm_exam_history_v1',
      draft = 'dm_exam_draft_v1',
      plan = 'dm_exam_days_v1';
  static Future<void>? _queue;
  static Future<void> save(String? raw) {
    final op = (_queue ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (raw != null && !await prefs.setBool(draft, true)) {
        throw StateError("Draft marker");
      }
      if (raw == null) {
        await KeyVault.store.delete(key: draft);
      } else {
        await KeyVault.store.write(key: draft, value: raw);
      }
      if (await KeyVault.store.read(key: draft) != raw) {
        throw StateError('Draft write failed');
      }
      if (raw == null && !await prefs.remove(draft)) {
        throw StateError('Draft reset');
      }
    });
    late final Future<void> pending;
    pending = op.catchError((Object _) {
      /* Original operation is returned to the caller. */
    }).whenComplete(() {
      if (identical(_queue, pending)) _queue = null;
    });
    _queue = pending;
    return op;
  }

  static Future<String?> read() async {
    await _queue;
    return KeyVault.store.read(key: draft);
  }

  static List<Map<String, dynamic>> history(SharedPreferences prefs) {
    final rows = jsonDecode(prefs.getString(key) ?? '[]') as List;
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static Future<void> append(Map<String, dynamic> row) async {
    final prefs = await SharedPreferences.getInstance();
    final old = history(prefs);
    final data =
        jsonEncode([row, ...old.where((e) => e['id'] != row['id']).take(99)]);
    if (!await prefs.setString(key, data)) {
      throw StateError('History not saved');
    }
  }

  static List<String> priorities(List<Map<String, dynamic>> rows, String level,
      {String? model}) {
    final recent = rows
        .where((r) =>
            r['level'] == level && (model == null || model == r['model']))
        .take(5);
    final sums = <String, int>{}, counts = <String, int>{};
    for (final row in recent) {
      for (final e in (row['pct'] as Map).entries) {
        if (e.value is! int) continue;
        sums[e.key] = (sums[e.key] ?? 0) + (e.value as int);
        counts[e.key] = (counts[e.key] ?? 0) + 1;
      }
    }
    return sums.keys.toList()
      ..sort(
          (a, b) => (sums[a]! / counts[a]!).compareTo(sums[b]! / counts[b]!));
  }
}
