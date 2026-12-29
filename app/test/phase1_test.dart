import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/models/user_profile.dart';
import 'package:sahni/services/daily_log_service.dart';
import 'package:sahni/services/sahni_database.dart';

void main() {
  sqfliteFfiInit();

  group('Phase 1: Mifflin-St Jeor BMI / BMR / TDEE & Safety Guards', () {
    test('Calculates exact Mifflin-St Jeor BMR for male and female', () {
      const male = UserProfile(
        sex: 'male',
        age: 25,
        heightCm: 175,
        weightKg: 70,
        activityLevel: ActivityLevel.moderate,
        goal: WeightGoal.maintain,
      );
      final mp = male.calculatePlan();
      // 10*70 + 6.25*175 - 5*25 + 5 = 700 + 1093.75 - 125 + 5 = 1673.75 -> 1674
      expect(mp.bmr, closeTo(1674, 1));
      expect(mp.tdee, closeTo(1673.75 * 1.55, 2));
      expect(mp.bmi, closeTo(22.9, 0.1));
      expect(mp.weightLossRestricted, isFalse);

      const female = UserProfile(
        sex: 'female',
        age: 30,
        heightCm: 165,
        weightKg: 60,
        activityLevel: ActivityLevel.light,
        goal: WeightGoal.lose,
      );
      final fp = female.calculatePlan();
      // 10*60 + 6.25*165 - 5*30 - 161 = 600 + 1031.25 - 150 - 161 = 1320.25
      expect(fp.bmr, closeTo(1320, 1));
      expect(fp.targetCalories, greaterThanOrEqualTo(1200));
    });

    test('Blocks weight-loss deficit for minors (<18) and pregnant/lactating', () {
      const teen = UserProfile(
        sex: 'male',
        age: 16,
        heightCm: 170,
        weightKg: 75,
        goal: WeightGoal.lose,
      );
      final tp = teen.calculatePlan();
      expect(tp.weightLossRestricted, isTrue);
      expect(teen.safeGoal, equals(WeightGoal.maintain));
      expect(tp.targetCalories, equals(tp.tdee));

      const pregnant = UserProfile(
        sex: 'female',
        age: 28,
        heightCm: 162,
        weightKg: 68,
        isPregnantOrLactating: true,
        goal: WeightGoal.lose,
      );
      final pp = pregnant.calculatePlan();
      expect(pp.weightLossRestricted, isTrue);
      expect(pregnant.safeGoal, equals(WeightGoal.maintain));
      expect(pp.targetCalories, equals(pp.tdee));
    });
  });

  group('Phase 1: SQLite Migration from SharedPreferences & CRUD', () {
    test('Migrates legacy SharedPreferences logs & water losslessly into SQLite', () async {
      final legacyEntry = {
        'entryId': 'legacy_001',
        'foodId': 'apple',
        'nameAr': 'تفاح',
        'nameEn': 'Apple',
        'grams': 182.0,
        'calories': 105.9,
        'protein': 0.2,
        'carbs': 28.0,
        'fat': 0.4,
        'timestamp': '2026-12-25T09:15:00.000',
      };
      SharedPreferences.setMockInitialValues({
        'sahni_log_2026-12-25': jsonEncode([legacyEntry]),
        'sahni_water_2026-12-25': 6,
      });
      final prefs = await SharedPreferences.getInstance();
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);

      final migrated = await SahniDatabase.migrateFromSharedPreferencesIfNeeded(
        db,
        prefsOverride: prefs,
      );
      expect(migrated, equals(1));

      // Second call must be idempotent (0 duplicates)
      final secondRun = await SahniDatabase.migrateFromSharedPreferencesIfNeeded(
        db,
        prefsOverride: prefs,
      );
      expect(secondRun, equals(0));

      final service = DailyLogService(dbOverride: db);
      final dt = DateTime(2026, 12, 25);
      final entries = await service.getEntriesForDate(dt);
      expect(entries.length, equals(1));
      expect(entries.first.foodId, equals('apple'));
      expect(entries.first.mealType, equals(MealType.breakfast)); // 09:15 -> breakfast

      final water = await service.getWaterForDate(dt);
      expect(water, equals(6));

      // Edit logged meal weight & category
      final edited = entries.first.rescaledToGrams(364.0, newMealType: MealType.snack);
      await service.updateEntry(edited);
      final afterEdit = await service.getEntriesForDate(dt);
      expect(afterEdit.first.mealType, equals(MealType.snack));
      expect(afterEdit.first.calories, closeTo(211.8, 0.2));

      await db.close();
    });
  });
}
