import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/services/daily_log_service.dart';
import 'package:sahni/services/nutrition_service.dart';
import 'package:sahni/services/sahni_database.dart';
import 'package:sahni/services/tracking_service.dart';

void main() {
  sqfliteFfiInit();

  group('Phase 3: Weight Tracking, Exercise, Streak & Smart Suggestions', () {
    test('Tracks weight history, exercises, and consecutive logging streak in SQLite', () async {
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
      final tracking = TrackingService(dbOverride: db);
      final log = DailyLogService(dbOverride: db);

      // Weight tracking
      await tracking.addWeight(75.5, date: DateTime(2026, 12, 20));
      await tracking.addWeight(74.8, date: DateTime(2026, 12, 26));
      final weights = await tracking.getWeightHistory();
      expect(weights.length, equals(2));
      expect(weights.first.weightKg, equals(75.5));
      expect(weights.last.weightKg, equals(74.8));

      // Exercise logging
      final today = DateTime.now();
      await tracking.addExercise(
        nameAr: 'جري',
        nameEn: 'Running',
        durationMin: 30,
        caloriesBurned: 300,
        date: today,
      );
      final exList = await tracking.getExercisesForDate(today);
      expect(exList.length, equals(1));
      expect(exList.first.caloriesBurned, equals(300));

      // 3-day consecutive streak ending today
      for (int i = 0; i < 3; i++) {
        final d = today.subtract(Duration(days: i));
        await log.addEntry(MealLogEntry(
          entryId: 'streak_$i',
          dateKey: MealLogEntry.formatDateKey(d),
          mealType: MealType.lunch,
          foodId: 'apple',
          nameAr: 'تفاح',
          nameEn: 'Apple',
          grams: 150,
          calories: 87,
          protein: 0.2,
          carbs: 23,
          fat: 0.3,
          timestamp: d,
        ));
      }
      final streak = await log.getLoggingStreak();
      expect(streak, equals(3));

      await db.close();
    });

    test('Smart suggestions prioritize protein-dense foods fitting remaining budget', () async {
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
      final nut = NutritionService(dbOverride: db);

      await nut.saveCustomFood(const FoodNutrition(
        id: 'lean_chicken',
        nameAr: 'صدر دجاج مشوي',
        nameEn: 'Grilled Chicken Breast',
        category: 'protein',
        per100g: MacroNutrients(calories: 165, protein: 31, carbs: 0, fat: 3.6),
        smallGrams: 100,
        mediumGrams: 150,
        largeGrams: 200,
        source: 'USDA',
        usdaFdcId: '171477',
        isEstimated: false,
        isCustom: true,
      ));
      await nut.saveCustomFood(const FoodNutrition(
        id: 'heavy_cake',
        nameAr: 'كيك دسم',
        nameEn: 'Rich Cake',
        category: 'global',
        per100g: MacroNutrients(calories: 450, protein: 4, carbs: 55, fat: 24),
        smallGrams: 100,
        mediumGrams: 200,
        largeGrams: 300,
        source: 'USDA',
        usdaFdcId: '0',
        isEstimated: false,
        isCustom: true,
      ));

      final ideas = nut.suggestForRemaining(remainingKcal: 300, remainingProtein: 30);
      expect(ideas.length, equals(1));
      expect(ideas.first.id, equals('lean_chicken'));

      await db.close();
    });
  });
}
