class CallPractice {
  static const levels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
  static double rate(String level, {bool slow = false}) {
    final normal = switch (level) {
      'A1' => 0.82,
      'A2' => 0.9,
      'B1' => 0.96,
      'C1' => 1.04,
      'C2' => 1.08,
      _ => 1.0
    };
    return slow ? normal - 0.12 : normal;
  }

  static String instruction(String level, int turns) {
    final stage = switch (level) {
      'A1' =>
        'Verwende nur kurze Hauptsätze und bekannte Wörter. Biete zwei einfache Optionen an.',
      'A2' => 'Frage nach einem konkreten Detail wie Zeit, Menge oder Preis.',
      'B1' => 'Bitte um eine Begründung oder eine Alternative.',
      'B2' =>
        'Fordere eine begründete Lösung für einen realistischen Zielkonflikt.',
      'C1' =>
        'Fordere eine differenzierte Abwägung und frage nach der Belastbarkeit eines Belegs.',
      'C2' =>
        'Greife eine implizite Annahme auf und bitte um eine präzisere, stilistisch angemessene Entgegnung.',
      _ => 'Verwende klare Alltagssprache.'
    };
    return stage +
        (turns >= 5
            ? " Fasse die Vereinbarung kurz zusammen und schließe das Gespräch ab, sobald das Ziel erreicht ist."
            : " Stelle höchstens eine Frage pro Antwort.");
  }

  // Use only authored scenario hints, never the caller's transcript.
  static List<String> focusWords(Iterable<String> hints) {
    final words = RegExp(r'[A-Za-zÄÖÜäöüß]+')
        .allMatches(hints.take(3).join(' '))
        .map((m) => m[0]!)
        .toList();
    final selected = <String>[];
    for (final sound in ['ü', 'ö', 'ch']) {
      for (final word in words) {
        final key = word.toLowerCase();
        if (key.contains(sound) &&
            !selected.any((s) => s.toLowerCase() == key)) {
          selected.add(word);
          break;
        }
      }
    }
    return selected;
  }
}

/// Offline prompts for free calls that have no scripted scenario.
String levelExercise(String level, int turns) {
  final short = turns < 3;
  return switch (level) {
    'A1' => short ? 'Ich möchte einen Termin.' : 'Wie viel kostet es?',
    'A2' => short
        ? 'Ich möchte morgen nach Köln fahren.'
        : 'Kann ich meine Fahrkarte umbuchen?',
    'B1' =>
      short ? 'Ich arbeite gern im Team.' : 'Könnte jemand heute vorbeikommen?',
    'B2' => short
        ? 'Ich würde eine Rückerstattung vorziehen.'
        : 'Könnten wir uns auf Freitag einigen?',
    'C1' => short
        ? 'Die Daten legen eine vorsichtige Deutung nahe.'
        : 'Inwiefern wäre ein Vergleich vertretbar?',
    'C2' => short
        ? 'Der Einwand greift meines Erachtens zu kurz.'
        : 'Wie ließe sich der Widerspruch auflösen?',
    _ => 'Ich möchte einen Termin.',
  };
}
