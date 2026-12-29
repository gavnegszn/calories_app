import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/services/nutrition_scoring_service.dart';
import 'package:sahni/services/pin_lock_service.dart';
import 'package:sahni/services/sahni_database.dart';
import 'package:sahni/services/tracking_service.dart';

void main() {
  sqfliteFfiInit();

  group('Phase 5: Scoring Rules, PIN Hash Lock & Body Measurements', () {
    test('Transparent meal scoring rewards high protein/fiber and penalizes high sugar/sodium', () {
      const healthy = MacroNutrients(
        calories: 320,
        protein: 32,
        carbs: 28,
        fat: 8,
        fiber: 7.5,
        sugar: 4.0,
        sodium: 250,
      );
      final hRes = NutritionScoringService.scoreMeal(healthy);
      expect(hRes.score, greaterThanOrEqualTo(85));
      expect(hRes.grade, equals('A'));

      const junk = MacroNutrients(
        calories: 650,
        protein: 8,
        carbs: 80,
        fat: 32,
        fiber: 1.0,
        sugar: 35.0,
        sodium: 1300,
      );
      final jRes = NutritionScoringService.scoreMeal(junk);
      expect(jRes.score, lessThan(55));
      expect(jRes.grade, equals('D'));
    });

    test('SHA-256 PIN lock stores hash securely and verifies correctly', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await PinLockService.isPinEnabled(), isFalse);
      await PinLockService.setPin('4829');
      expect(await PinLockService.isPinEnabled(), isTrue);
      expect(await PinLockService.verifyPin('4829'), isTrue);
      expect(await PinLockService.verifyPin('1111'), isFalse);
      await PinLockService.clearPin();
      expect(await PinLockService.isPinEnabled(), isFalse);
    });

    test('Body measurements persist and load cleanly from SQLite', () async {
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
      final t = TrackingService(dbOverride: db);
      await t.addMeasurement(waistCm: 84.5, chestCm: 98.0, armCm: 34.0);
      final list = await t.getMeasurements();
      expect(list.length, equals(1));
      expect(list.first.waistCm, equals(84.5));
      await db.close();
    });
  });
}
