import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:deutschmeister/services/curriculum_repository.dart';
import 'package:deutschmeister/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = CurriculumRepository();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Asset failure preserves the previous course and retry restores it',
      () async {
    final s = AppState()..levels = await repo.loadAllLevels();
    final old = s.levels;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    try {
      await s.retryCurriculum();
      expect(s.curriculumLoadFailed, true);
      expect(identical(s.levels, old), true);
    } finally {
      messenger.setMockMessageHandler('flutter/assets', null);
    }
    await s.retryCurriculum();
    expect(s.curriculumLoadFailed, false);
    expect(s.questionBank.length, 10000);
    await Future.wait([s.setNativeLanguage('tr'), s.setNativeLanguage('fr')]);
    expect(s.nativeLanguage, 'fr');
    expect(s.levels.last.units.first.vocabulary.first.arabic, 'chroniqueur');
  });
}
