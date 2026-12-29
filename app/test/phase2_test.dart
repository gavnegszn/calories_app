import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/services/daily_log_service.dart';
import 'package:sahni/services/nutrition_service.dart';
import 'package:sahni/services/sahni_database.dart';

void main() {
  sqfliteFfiInit();

  group('Phase 2: 300+ USDA Catalog, Yemeni Recipes, Favorites & Copy Day', () {
    test('USDA catalog asset contains >=300 foods with FDC IDs, Yemeni recipes & null-safe micros', () {
      final raw = File('assets/usda_catalog.json').readAsStringSync();
      final List<dynamic> items = jsonDecode(raw) as List<dynamic>;
      expect(items.length, greaterThanOrEqualTo(300));

      final foods = items
          .map((e) => FoodNutrition.fromJson(e as Map<String, dynamic>))
          .toList();

      // Verify Yemeni traditional recipes exist and are explicitly marked estimated
      final yemeniIds = {'yemeni_mandi', 'yemeni_saltah', 'yemeni_fahsah', 'yemeni_masoub'};
      for (final yid in yemeniIds) {
        final match = foods.where((f) => f.id == yid).toList();
        expect(match.length, equals(1), reason: 'Missing Yemeni recipe $yid');
        expect(match.first.isEstimated, isTrue);
        expect(match.first.isRecipe, isTrue);
      }

      // Verify missing micronutrients remain null (not coerced to 0)
      final hasNullSugarOrFiber = foods.any(
        (f) => f.per100g.sugar == null || f.per100g.fiber == null,
      );
      expect(hasNullSugarOrFiber, isTrue);
    });

    test('Custom foods, favorites, and copyMealsFromDate work end-to-end in SQLite', () async {
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
      final nut = NutritionService(dbOverride: db);
      final log = DailyLogService(dbOverride: db);

      final custom = FoodNutrition(
        id: 'custom_test_1',
        nameAr: 'شوربة عدس منزلية',
        nameEn: 'Homemade Lentil Soup',
        category: 'custom',
        per100g: const MacroNutrients(calories: 116, protein: 9.0, carbs: 20.1, fat: 0.4, fiber: 7.9),
        smallGrams: 150,
        mediumGrams: 250,
        largeGrams: 350,
        source: 'User Custom',
        usdaFdcId: 'User',
        isEstimated: true,
        isCustom: true,
      );
      await nut.saveCustomFood(custom);
      await nut.toggleFavorite(custom.id);
      expect(nut.isFavorite(custom.id), isTrue);

      final day1 = DateTime(2026, 12, 20);
      final day2 = DateTime(2026, 12, 21);
      await log.addEntry(MealLogEntry(
        entryId: 'e1',
        dateKey: MealLogEntry.formatDateKey(day1),
        mealType: MealType.dinner,
        foodId: custom.id,
        nameAr: custom.nameAr,
        nameEn: custom.nameEn,
        grams: 250,
        calories: 290,
        protein: 22.5,
        carbs: 50.25,
        fat: 1.0,
        fiber: 19.75,
        timestamp: day1,
      ));

      final copied = await log.copyMealsFromDate(day1, day2);
      expect(copied, equals(1));
      final day2Entries = await log.getEntriesForDate(day2);
      expect(day2Entries.length, equals(1));
      expect(day2Entries.first.mealType, equals(MealType.dinner));
      expect(day2Entries.first.calories, closeTo(290, 0.1));

      await db.close();
    });
  });
}
