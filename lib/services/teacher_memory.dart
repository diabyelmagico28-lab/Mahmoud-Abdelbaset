// Aggregates only. No conversation text, audio, API credentials or student names.
class TeacherMemory {
  static const topics = {
    'artikel',
    'wortschatz',
    'plural',
    'praepositionen',
    'kasus',
    'verben',
    'satzbau',
    'adjektive',
    'relativsatz',
    'passiv',
    'konjunktiv',
    'nebensatz',
    'trennbar',
    'lesen',
    'hoeren',
    'alltag',
    'grammar',
    'vocab',
    'dialogue',
    'pronunciation',
    'calls'
  };
  // Append only. Existing indices are stored in progress backups.
  static const pronunciationWords = [
    'Ich',
    'möchte',
    'bitte',
    'einen',
    'Termin',
    'vereinbaren',
    'habe',
    'seit',
    'gestern',
    'Fieber',
    'und',
    'Halsschmerzen',
    'Haben',
    'Sie',
    'morgen',
    'Vormittag',
    'noch',
    'etwas',
    'frei',
    'Ja',
    'ist',
    'die',
    'Zwei',
    'Zimmer',
    'Wohnung',
    'Wie',
    'hoch',
    'Warmmiete',
    'inklusive',
    'Nebenkosten',
    'Wann',
    'könnte',
    'besichtigen',
    'eine',
    'Frage',
    'zu',
    'meinem',
    'nächste',
    'Woche',
    'Welche',
    'Unterlagen',
    'muss',
    'mitbringen',
    'Können',
    'wir',
    'den',
    'auf',
    'Donnerstag',
    'verschieben',
    'Mein',
    'WLAN',
    'funktioniert',
    'heute',
    'nicht',
    'mehr',
    'Router',
    'schon',
    'neu',
    'gestartet',
    'kann',
    'ein',
    'Techniker',
    'vorbeikommen',
    'Tisch',
    'für',
    'Personen',
    'reservieren',
    'Abend',
    'um',
    'neunzehn',
    'Uhr',
    'auch',
    'vegetarische',
    'Gerichte',
    'selbstverständlich',
    'Vielen',
    'Dank',
    'Ihren',
    'Anruf',
    'freue',
    'mich',
    'sehr',
    'über',
    'Ihr',
    'Interesse',
    'an',
    'meiner',
    'Bewerbung',
    'Am',
    'Dienstag',
    'zehn',
    'passt',
    'es',
    'mir',
    'gut',
    'meinen',
    'Aufenthaltstitel',
    'verlängern',
    'Nachweise',
    'brauche',
    'Girokonto',
    'eröffnen',
    'Was',
    'kostet',
    'das',
    'Konto',
    'im',
    'Monat',
    'arbeite',
    'gern',
    'Team',
    'bereits',
    'Praktikum',
    'gemacht',
    'läuft',
    'Einarbeitung',
    'ab',
    'Uns',
    'fehlen',
    'letzten',
    'Zahlen',
    'schlage',
    'vor',
    'dass',
    'Frist',
    'Könnten',
    'Freitag',
    'einigen',
    'Fieberthermometer',
    'viel',
    'abholen',
    'nach',
    'Köln',
    'fahren',
    'meine',
    'Fahrkarte',
    'umbuchen',
    'Änderung',
    'Heizung',
    'bleibt',
    'kalt',
    'jemand',
    'vier',
    'bin',
    'Hause',
    'Leider',
    'zweite',
    'Lieferung',
    'beschädigt',
    'würde',
    'Rückerstattung',
    'vorziehen',
    'Bis',
    'schriftlich',
    'bestätigen'
  ];
  static final _wordIds = {
    for (var i = 0; i < pronunciationWords.length; i++)
      pronunciationWords[i].toLowerCase(): 'sound_$i'
  };
  static bool _sound(String key) => key.contains(':sound_');
  static const levels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
  final _days = <String, Map<String, (int, int)>>{};
  static String day(DateTime d) => d.toIso8601String().substring(0, 10);
  TeacherMemory();
  factory TeacherMemory.decode(Object? json) {
    if (json is! Map || json.length > 60) throw const FormatException();
    final m = TeacherMemory();
    for (final e in json.entries) {
      final date = DateTime.parse(e.key as String);
      if (day(date) != e.key || e.value is! Map) throw const FormatException();
      final row = m._days[e.key] = {};
      for (final item in (e.value as Map).entries) {
        final parts = (item.key as String).split(':');
        final pair = item.value;
        if (parts.length != 2 ||
            !levels.contains(parts.first) ||
            (!topics.contains(parts.last) &&
                !_wordIds.containsValue(parts.last)) ||
            pair is! List ||
            pair.length != 2) {
          throw const FormatException();
        }
        final a = pair[0] as int, b = pair[1] as int;
        if (a < 0 || b <= 0 || a > b || (_sound(item.key) && b != 1)) {
          throw const FormatException();
        }
        row[item.key] = (a, b);
      }
    }
    return m;
  }
  Map<String, dynamic> toJson() => _days.map(
      (d, row) => MapEntry(d, row.map((k, v) => MapEntry(k, [v.$1, v.$2]))));
  void answer(String level, String topic, bool correct, {DateTime? now}) {
    if (!levels.contains(level) ||
        !topics.contains(topic) ||
        topic == 'calls') {
      return;
    }
    _add(level, topic, correct ? 1 : 0, 1, now ?? DateTime.now());
  }

  void _add(String level, String topic, int a, int b, DateTime now) {
    final row = _days.putIfAbsent(day(now), () => {});
    final key = '$level:$topic';
    final old = row[key] ?? (0, 0);
    row[key] = (old.$1 + a, old.$2 + b);
    if (_days.length > 60) _days.remove((_days.keys.toList()..sort()).first);
  }

  Map<String, (int, int)> stats(String level, {int days = 14, DateTime? now}) {
    final end = now ?? DateTime.now();
    final first = day(DateTime(end.year, end.month, end.day - days + 1));
    final out = <String, (int, int)>{};
    for (final date in _days.entries) {
      if (date.key.compareTo(first) < 0 || date.key.compareTo(day(end)) > 0) {
        continue;
      }
      for (final e in date.value.entries) {
        if (_sound(e.key) ||
            !e.key.startsWith('$level:') ||
            e.key.endsWith(':calls')) {
          continue;
        }
        final topic = e.key.split(':').last;
        final old = out[topic] ?? (0, 0);
        out[topic] = (old.$1 + e.value.$1, old.$2 + e.value.$2);
      }
    }
    return out;
  }

  void pronunciation(
      String level, Iterable<String> tokens, List<String> difficult,
      {DateTime? now}) {
    if (!levels.contains(level)) return;
    final targets = tokens.map((w) => w.toLowerCase()).toSet();
    final retry = difficult.map((w) => w.toLowerCase()).toSet();
    if (targets.isEmpty || !targets.containsAll(retry)) return;
    final date = now ?? DateTime.now();
    _add(level, 'pronunciation', retry.isEmpty ? 1 : 0, 1, date);
    final row = _days[day(date)];
    if (row == null) return;
    for (final word in targets) {
      final id = _wordIds[word];
      if (id == null) continue;
      // An unflagged word in a partial result is not proof of mastery.
      if (retry.contains(word)) {
        row['$level:$id'] = (0, 1);
      } else if (retry.isEmpty &&
          (row.containsKey('$level:$id') ||
              _days.values.any((r) => r.containsKey('$level:$id')))) {
        row['$level:$id'] = (1, 1);
      }
    }
  }

  List<String> pronunciationReview(String level, {DateTime? now}) {
    final end = now ?? DateTime.now();
    final start = day(DateTime(end.year, end.month, end.day - 13));
    final seen = <String>{};
    final out = <String>[];
    for (final date in _days.keys.toList()..sort((a, b) => b.compareTo(a))) {
      if (date.compareTo(start) < 0 || date.compareTo(day(end)) > 0) continue;
      for (final e in _days[date]!.entries) {
        if (!e.key.startsWith('$level:sound_') ||
            !seen.add(e.key) ||
            e.value.$1 != 0) {
          continue;
        }
        out.add(pronunciationWords[int.parse(e.key.split('_').last)]);
      }
    }
    return out;
  }

  String focus(String level) {
    final weak = stats(level)
        .entries
        .where((e) => e.value.$2 > e.value.$1)
        .toList()
      ..sort((a, b) =>
          (b.value.$2 - b.value.$1).compareTo(a.value.$2 - a.value.$1));
    if (weak.isEmpty) return '';
    return 'Practice when relevant ($level, correct/attempts, last 14 days): ${weak.take(3).map((e) => "${e.key} ${e.value.$1}/${e.value.$2}").join(", ")}. Give a short example, then let the learner try.';
  }

  List<String> order(
      String level, List<Map<String, dynamic>> rows, Set<String> due) {
    final data = stats(level);
    final attempts = data.values.fold<int>(0, (s, p) => s + p.$2);
    final hits = data.values.fold<int>(0, (s, p) => s + p.$1);
    final challenge = attempts >= 5 && hits / attempts >= 0.8;
    final support = attempts >= 5 && hits / attempts < 0.6;
    int priority(Map<String, dynamic> q) {
      final p = data[q['topic']];
      if (due.contains(q['id'])) return 100;
      if (p != null && p.$1 * 2 < p.$2) return 60;
      if (challenge) return (q['opts'] as List).length;
      if (support) return -(q['opts'] as List).length;
      return 0;
    }

    final indexes = List.generate(rows.length, (i) => i)
      ..sort((a, b) {
        final diff = priority(rows[b]) - priority(rows[a]);
        return diff == 0 ? a.compareTo(b) : diff;
      });
    return indexes.take(5).map((i) => rows[i]['id'] as String).toList();
  }

  List<int> plan(String level, int goal, int studied) {
    final left = (goal - studied.clamp(0, 1440)).clamp(0, 1440);
    final behind =
        stats(level).values.any((p) => p.$2 - p.$1 >= 2 && p.$1 * 5 < p.$2 * 3);
    final weights = pronunciationReview(level).isNotEmpty
        ? [2, 2, 2, 4]
        : behind
            ? [2, 2, 4, 2]
            : [2, 4, 2, 2];
    final result = List.filled(4, 0);
    for (int i = 0; i < left; i++) {
      var best = 0;
      for (int j = 1; j < 4; j++) {
        if (weights[j] * (result[best] + 1) > weights[best] * (result[j] + 1)) {
          best = j;
        }
      }
      result[best]++;
    }
    return result;
  }

  int calls(String level) {
    return _days.values
        .fold<int>(0, (n, row) => n + (row['$level:calls']?.$1 ?? 0));
  }

  void conversation(String level, int turns) {
    if (levels.contains(level) && turns > 0) {
      _add(level, 'calls', 1, turns, DateTime.now());
    }
  }

  Map<String, (int, int)> skills(String level) {
    final out = <String, (int, int)>{};
    for (final e in stats(level).entries) {
      final key = switch (e.key) {
        'wortschatz' || 'vocab' || 'alltag' => 'vocab',
        'hoeren' => 'listening',
        'lesen' => 'reading',
        'dialogue' => 'dialogue',
        'pronunciation' => 'pronunciation',
        _ => 'grammar',
      };
      final old = out[key] ?? (0, 0);
      out[key] = (old.$1 + e.value.$1, old.$2 + e.value.$2);
    }
    final entries = out.entries.toList()
      ..sort((a, b) =>
          (a.value.$1 / a.value.$2).compareTo(b.value.$1 / b.value.$2));
    return Map.fromEntries(entries);
  }

  List<({String day, int hits, int tries, int calls, int turns})> history(
      String level) {
    final result =
        <({String day, int hits, int tries, int calls, int turns})>[];
    for (final d in _days.keys.toList()..sort((a, b) => b.compareTo(a))) {
      int hits = 0, tries = 0;
      final row = _days[d]!;
      for (final e in row.entries) {
        if (_sound(e.key) ||
            !e.key.startsWith('$level:') ||
            e.key.endsWith(':calls')) {
          continue;
        }
        hits += e.value.$1;
        tries += e.value.$2;
      }
      final calls = row['$level:calls'] ?? (0, 0);
      if (tries + calls.$1 > 0) {
        result.add((
          day: d,
          hits: hits,
          tries: tries,
          calls: calls.$1,
          turns: calls.$2
        ));
      }
    }
    return result;
  }
}
