import 'exam_rules.dart';

/// Marks use the scale of each profile. A missing response stays ungraded.
class ExamPaper {
  final ExamRules rules;
  final int number;
  final Map<String, dynamic> data;
  ExamPaper(this.rules, this.number, Map<String, dynamic> bank)
      : data = bank[rules.id(number)] as Map<String, dynamic>;
  String get id => rules.id(number);
  String get topic => data['topic'];
  List<String> tasks(String skill) => List<String>.from(data[skill]);
  List<Map<String, dynamic>> groups(String skill) =>
      List<Map<String, dynamic>>.from(data[skill]);
  Iterable<Map<String, dynamic>> items(String skill) =>
      groups(skill).expand((g) => List<Map<String, dynamic>>.from(g['items']));
  List<String> get blocks => rules.minutes.keys.toList();
  Iterable<String> get objective =>
      rules.maxima.keys.where((k) => k != 'Schreiben' && k != 'Sprechen');
  num? mark(String skill, Map<String, String> answers) {
    num correct = 0, total = 0;
    for (final item in items(skill)) {
      final a = answers[item['q']];
      if (a == null || !item['opts'].contains(a)) return null;
      final w = item['weight'] as num;
      total += w;
      if (a == item['ans']) correct += w;
    }
    if (total == 0) return null;
    if (rules.gaps) return correct;
    final result = correct * rules.maxima[skill]! / total;
    return rules.modules
        ? result.round()
        : double.parse(result.toStringAsFixed(2));
  }
}
