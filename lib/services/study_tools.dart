import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class KeyVault {
  static const store = FlutterSecureStorage();

  static Future<String> read(SharedPreferences prefs, String key) async {
    final old = prefs.getString(key);
    try {
      final encrypted = await store.read(key: key);
      if (old != null) {
        if (encrypted == null) {
          await write(prefs, key, old);
        } else {
          await prefs.remove(key);
        }
      }
      return encrypted ?? old ?? '';
    } catch (_) {
      // Keep a legacy key available for a later migration if the vault is locked.
      return old ?? '';
    }
  }

  static Future<void> write(
      SharedPreferences prefs, String key, String value) async {
    if (value.isEmpty) {
      await prefs.remove(key);
      await store.delete(key: key);
    } else {
      await store.write(key: key, value: value);
      if (await store.read(key: key) != value)
        throw StateError('Vault verification failed');
      await prefs.remove(key);
    }
  }
}

class AdaptivePlacement {
  static const levels = ['A1', 'A2', 'B1', 'B2'];
  int index = 1;
  int attempts = 0;
  int hits = 0;
  final Map<String, int> correct = {};
  final Map<String, int> total = {};
  String get level => levels[index];
  void answer(String skill, bool right) {
    total[skill] = (total[skill] ?? 0) + 1;
    correct[skill] = (correct[skill] ?? 0) + (right ? 1 : 0);
    attempts++;
    if (right) hits++;
    if (attempts == 4) {
      index = (index +
              (hits >= 3
                  ? 1
                  : hits < 2
                      ? -1
                      : 0))
          .clamp(0, 3);
      attempts = hits = 0;
    }
  }
}

({int lesson, int cards, int practice, int mistakes}) studyPlan(
    int goal, int cards, int mistakes) {
  final review = cards > 0 ? (goal * .2).floor() : 0;
  final fix = mistakes > 0 ? (goal * (mistakes >= 5 ? .3 : .2)).floor() : 0;
  final practice = (goal * .3).floor();
  return (
    lesson: goal - review - fix - practice,
    cards: review,
    practice: practice,
    mistakes: fix
  );
}


class StudySkills {
  static const plan = [
    'wortschatz','grammar','order','lesen','hoeren','alltag',
    'grammar','order','lesen','hoeren','alltag','wortschatz',
    'order','lesen','hoeren','alltag','wortschatz','grammar',
    'lesen','hoeren','alltag','wortschatz','grammar','grammar',
  ];
  static String group(String category) => switch (category) {
    'lesen' || 'hoeren' || 'alltag' || 'wortschatz' => category,
    'satzbau' || 'nebensatz' || 'relativsatz' => 'order',
    _ => 'grammar',
  };
  static String label(String category) => const {
    'wortschatz':'Wortschatz','grammar':'Grammatik','order':'Satzbau',
    'lesen':'Lesen','hoeren':'Hören','alltag':'Alltag','trennbar':'Trennbare Verben',
    'adjektive':'Adjektive','passiv':'Passiv','konjunktiv':'Konjunktiv II',
    'relativsatz':'Relativsätze','nebensatz':'Nebensätze','artikel':'Artikel',
    'verben':'Verben','plural':'Plural','kasus':'Kasus','praepositionen':'Präpositionen',
    'satzbau':'Satzbau',
  }[category] ?? category;
}
