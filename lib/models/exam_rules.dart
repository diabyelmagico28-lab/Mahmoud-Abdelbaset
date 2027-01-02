enum Verdict { incomplete, passed, retry }

class ExamRules {
  final String model, level;
  const ExamRules._(this.model, this.level);
  static final all = List<ExamRules>.unmodifiable(<ExamRules>[
    for (final m in ['A', 'B'])
      for (final l in ['A1', 'A2', 'B1', 'B2']) ExamRules._(m, l)
  ]);
  static final available = List<ExamRules>.unmodifiable(
      [...all, const ExamRules._('A', 'C1'), const ExamRules._('A', 'C2')]);
  static ExamRules get(String m, String l) =>
      available.firstWhere((ExamRules r) => r.model == m && r.level == l);
  bool get advanced => level.startsWith('B') || level.startsWith('C');
  bool get modules => model == 'A' && advanced;
  bool get gaps => model == 'B' && advanced;
  String get name => 'Modell $model · $level';
  String id(int n) {
    if (n != 1 && n != 2) throw RangeError.range(n, 1, 2);
    return 'sim4:$model:$level:$n';
  }

  Map<String, int> get minutes => switch ((model, level)) {
        ('A', 'C1') || ('A', 'C2') => {
            'Lesen': 15,
            'Hören': 10,
            'Schreiben': level == 'C1' ? 35 : 45,
            'Vorbereitung': 5,
            'Sprechen': 10
          },
        ('A', 'A1') => {
            'Hören': 20,
            'Lesen': 25,
            'Schreiben': 20,
            'Sprechen': 15
          },
        ('A', 'A2') => {
            'Lesen': 30,
            'Hören': 30,
            'Schreiben': 30,
            'Sprechen': 15
          },
        ('A', _) => {
            'Lesen': 65,
            'Hören': 40,
            'Schreiben': level == 'B1' ? 60 : 75,
            'Vorbereitung': 15,
            'Sprechen': 15
          },
        ('B', 'A1') || ('B', 'A2') => {
            'Hören': 20,
            'Lesen + Schreiben': level == 'A1' ? 45 : 50,
            'Sprechen': 15
          },
        _ => {
            'Lesen + Sprachbausteine': 90,
            'Hören': level == 'B1' ? 30 : 20,
            'Schreiben': 30,
            'Vorbereitung': 20,
            'Sprechen': 15
          }
      };
  Map<String, int> get maxima {
    if (gaps) {
      return {
        'Lesen': 75,
        'Sprachbausteine': 30,
        'Hören': 75,
        'Schreiben': 45,
        'Sprechen': 75
      };
    }
    return {
      for (final s in ['Lesen', 'Hören', 'Schreiben', 'Sprechen'])
        s: modules
            ? 100
            : model == 'B'
                ? 15
                : 25
    };
  }

  String get thresholds => modules
      ? '≥ 60/100 × 4'
      : gaps
          ? '≥ 135/225 + ≥ 45/75'
          : model == 'B'
              ? '≥ 36/60'
              : level == 'A1'
                  ? '≥ 60/100'
                  : '≥ 45/75 + ≥ 15/25';
  Verdict evaluate(Map<String, num?> scores) {
    final limits = maxima;
    if (scores.length != limits.length) return Verdict.incomplete;
    num total = 0;
    for (final e in limits.entries) {
      final v = scores[e.key];
      if (v == null || !v.isFinite || v < 0 || v > e.value) {
        return Verdict.incomplete;
      }
      total += v;
    }
    final oral = scores['Sprechen']!;
    final pass = modules
        ? scores.values.every((v) => v! >= 60)
        : gaps
            ? total - oral >= 135 && oral >= 45
            : model == 'B'
                ? total >= 36
                : level == 'A1'
                    ? total >= 60
                    : total - oral >= 45 && oral >= 15;
    return pass ? Verdict.passed : Verdict.retry;
  }
}
