import 'package:shared_preferences/shared_preferences.dart';

/// One best objective score for each set. No learner text or voice data.
class PlusProgress {
  static const prefix = 'dm_plus_v1.';
  static String id(String level, String kind, int start, int mode) {
    if (!const ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'].contains(level) ||
        !const ['stories', 'tests', 'verbs', 'words'].contains(kind) ||
        start < 0 ||
        start >= 10000 ||
        mode < 0 ||
        mode > (kind == 'words' ? 2 : 0)) {
      throw const FormatException();
    }
    return '$prefix$level.$kind.$start.$mode';
  }

  static int? best(SharedPreferences prefs, String key) {
    final value = prefs.get(key);
    if (value == null) return null;
    if (value is! int || value < 0 || value > 100)
      throw const FormatException();
    return value;
  }

  static Future<void> record(String key, int correct, int total) async {
    if (!key.startsWith(prefix) ||
        total < 1 ||
        total > 10 ||
        correct < 0 ||
        correct > total) {
      throw const FormatException();
    }
    final prefs = await SharedPreferences.getInstance();
    final pct = correct * 100 ~/ total;
    if ((best(prefs, key) ?? -1) >= pct) return;
    try {
      if (!await prefs.setInt(key, pct)) throw StateError('Progress not saved');
    } catch (_) {
      await prefs.reload();
      rethrow;
    }
  }
}
