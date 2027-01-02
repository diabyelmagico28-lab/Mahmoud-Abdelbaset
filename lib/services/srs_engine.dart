import '../models/curriculum_models.dart';
import 'app_strings.dart';

/// Scientific SM-2 Spaced Repetition Algorithm
/// quality: 1 = Again, 3 = Hard, 4 = Good, 5 = Easy
class SrsEngine {
  static SrsCardState review(SrsCardState? current, String vocabId, int quality) {
    final now = DateTime.now();
    int reps = current?.repetitions ?? 0;
    int interval = current?.intervalDays ?? 0;
    double ef = current?.easeFactor ?? 2.5;

    if (quality < 3) {
      reps = 0;
      interval = 0;
      return SrsCardState(
        vocabId: vocabId,
        repetitions: reps,
        intervalDays: interval,
        easeFactor: ef,
        nextReview: now.add(const Duration(minutes: 10)),
      );
    } else {
      if (reps == 0) {
        interval = 1;
      } else if (reps == 1) {
        interval = 6;
      } else {
        interval = (interval * ef).round().clamp(1, 365);
      }
      if (quality == 3) {
        interval = (interval * 0.8).round().clamp(1, 365);
      } else if (quality == 5) {
        interval = (interval * 1.3).round().clamp(2, 365);
      }
      reps += 1;
      ef = ef + (0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02));
      if (ef < 1.3) ef = 1.3;

      return SrsCardState(
        vocabId: vocabId,
        repetitions: reps,
        intervalDays: interval,
        easeFactor: ef,
        nextReview: now.add(Duration(days: interval)),
      );
    }
  }

  static String previewIntervalLabel(SrsCardState? current, int quality, {String? lang}) {
    final next = review(current, current?.vocabId ?? '', quality);
    final l = lang ?? AppStrings.currentLang;
    if (quality < 3) {
      switch (l) {
        case 'en':
          return '10 min';
        case 'tr':
          return '10 dk';
        case 'fr':
          return '10 min';
        default:
          return trUi('10 د');
      }
    }
    if (next.intervalDays == 1) {
      switch (l) {
        case 'en':
          return 'Tomorrow';
        case 'tr':
          return 'Yarın';
        case 'fr':
          return 'Demain';
        default:
          return trUi('غداً');
      }
    }
    if (next.intervalDays < 30) {
      switch (l) {
        case 'en':
          return '${next.intervalDays}d';
        case 'tr':
          return '${next.intervalDays} gün';
        case 'fr':
          return '${next.intervalDays} j';
        default:
          return trUiFmt('{0} أيام', [next.intervalDays]);
      }
    }
    final months = (next.intervalDays / 30).round();
    switch (l) {
      case 'en':
        return '${months}mo';
      case 'tr':
        return '$months ay';
      case 'fr':
        return '$months mois';
      default:
        return trUiFmt('{0} شهر', [months]);
    }
  }
}
