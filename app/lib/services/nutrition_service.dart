import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import '../models/food_models.dart';
import 'sahni_database.dart';

class NutritionService {
  final Database? dbOverride;
  final Map<String, FoodNutrition> _foods = {};
  final Set<String> _favoriteIds = {};

  NutritionService({this.dbOverride});

  Future<Database> get _db async =>
      dbOverride ?? await SahniDatabase.instance.database;

  bool get isLoaded => _foods.isNotEmpty;
  int get totalFoodsCount => _foods.length;

  Future<void> load() async {
    if (_foods.isEmpty) {
      // 1. Core 20 AI-model foods
      final rawCore = await rootBundle.loadString('assets/nutrition.json');
      final Map<String, dynamic> coreMap =
          jsonDecode(rawCore) as Map<String, dynamic>;
      coreMap.forEach((key, value) {
        _foods[key] = FoodNutrition.fromJson(value as Map<String, dynamic>);
      });

      // 2. Expanded 300+ USDA Foundation Foods + Yemeni recipes catalog
      try {
        final rawCatalog =
            await rootBundle.loadString('assets/usda_catalog.json');
        final List<dynamic> list = jsonDecode(rawCatalog) as List<dynamic>;
        for (final item in list) {
          final food = FoodNutrition.fromJson(item as Map<String, dynamic>);
          _foods.putIfAbsent(food.id, () => food);
        }
      } catch (_) {}
    }

    await reloadUserFoodsAndFavorites();
  }

  Future<void> reloadUserFoodsAndFavorites() async {
    final db = await _db;

    // Load favorites
    _favoriteIds.clear();
    final favRows = await db.query('favorite_foods');
    for (final r in favRows) {
      _favoriteIds.add(r['food_id'] as String);
    }

    // Remove previously loaded custom items before refreshing
    _foods.removeWhere((_, f) => f.isCustom);

    // Load user custom foods & recipes
    final customRows = await db.query('custom_foods', orderBy: 'created_at DESC');
    for (final r in customRows) {
      final isRec = ((r['is_recipe'] as num?)?.toInt() ?? 0) == 1;
      final food = FoodNutrition(
        id: r['id'] as String,
        nameAr: r['name_ar'] as String,
        nameEn: r['name_en'] as String,
        category: r['category'] as String,
        per100g: MacroNutrients(
          calories: (r['calories'] as num).toDouble(),
          protein: (r['protein'] as num).toDouble(),
          carbs: (r['carbs'] as num).toDouble(),
          fat: (r['fat'] as num).toDouble(),
          fiber: (r['fiber'] as num?)?.toDouble(),
          sugar: (r['sugar'] as num?)?.toDouble(),
          sodium: (r['sodium'] as num?)?.toDouble(),
        ),
        smallGrams: (r['small_g'] as num).toInt(),
        mediumGrams: (r['medium_g'] as num).toInt(),
        largeGrams: (r['large_g'] as num).toInt(),
        source: r['source'] as String,
        usdaFdcId: isRec ? 'Recipe' : 'User',
        isEstimated: ((r['is_estimated'] as num?)?.toInt() ?? 0) == 1,
        isCustom: true,
        isRecipe: isRec,
      );
      _foods[food.id] = food;
    }
  }

  FoodNutrition? getById(String id) => _foods[id];

  bool isFavorite(String id) => _favoriteIds.contains(id);

  Future<void> toggleFavorite(String foodId) async {
    final db = await _db;
    if (_favoriteIds.contains(foodId)) {
      _favoriteIds.remove(foodId);
      await db.delete('favorite_foods', where: 'food_id = ?', whereArgs: [foodId]);
    } else {
      _favoriteIds.add(foodId);
      await db.insert(
        'favorite_foods',
        {'food_id': foodId, 'created_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  List<FoodNutrition> get favoriteFoods =>
      _favoriteIds.map((id) => _foods[id]).whereType<FoodNutrition>().toList();

  Future<List<FoodNutrition>> getRecentFoods({int limit = 20}) async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT food_id, MAX(timestamp) as last_ts FROM meal_logs GROUP BY food_id ORDER BY last_ts DESC LIMIT ?',
      [limit],
    );
    return rows
        .map((r) => _foods[r['food_id'] as String])
        .whereType<FoodNutrition>()
        .toList();
  }

  Future<void> saveCustomFood(FoodNutrition food, {String? recipeJson}) async {
    final db = await _db;
    await db.insert(
      'custom_foods',
      {
        'id': food.id,
        'name_ar': food.nameAr,
        'name_en': food.nameEn,
        'category': food.category,
        'calories': food.per100g.calories,
        'protein': food.per100g.protein,
        'carbs': food.per100g.carbs,
        'fat': food.per100g.fat,
        'fiber': food.per100g.fiber,
        'sugar': food.per100g.sugar,
        'sodium': food.per100g.sodium,
        'small_g': food.smallGrams,
        'medium_g': food.mediumGrams,
        'large_g': food.largeGrams,
        'is_recipe': food.isRecipe ? 1 : 0,
        'recipe_json': recipeJson,
        'source': food.source,
        'is_estimated': food.isEstimated ? 1 : 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _foods[food.id] = food;
  }

  Future<void> deleteCustomFood(String id) async {
    final db = await _db;
    await db.delete('custom_foods', where: 'id = ?', whereArgs: [id]);
    _foods.remove(id);
  }

  List<FoodNutrition> get allFoods {
    final list = _foods.values.toList();
    list.sort((a, b) => a.nameAr.compareTo(b.nameAr));
    return list;
  }

  List<FoodNutrition> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return allFoods;
    return allFoods.where((f) {
      if (f.nameAr.toLowerCase().contains(q)) return true;
      if (f.nameEn.toLowerCase().contains(q)) return true;
      if (f.id.toLowerCase().contains(q)) return true;
      for (final syn in f.synonyms) {
        if (syn.toLowerCase().contains(q)) return true;
      }
      return false;
    }).toList();
  }

  /// Suggests lower-calorie alternatives in the same category (used in Phase 5 comparator).
  List<FoodNutrition> suggestLowerCalorieSwaps(FoodNutrition base, {int limit = 4}) {
    final sameCat = _foods.values
        .where((f) =>
            f.id != base.id &&
            f.category == base.category &&
            f.per100g.calories < base.per100g.calories * 0.85)
        .toList()
      ..sort((a, b) => a.per100g.calories.compareTo(b.per100g.calories));
    return sameCat.take(limit).toList();
  }

  /// Simple rule-based suggestions matching remaining calories & protein budget (Phase 3).
  List<FoodNutrition> suggestForRemaining({
    required double remainingKcal,
    required double remainingProtein,
    List<String> excludedAllergens = const [],
    int limit = 6,
  }) {
    if (remainingKcal <= 30) return [];
    final highProteinNeed = remainingProtein >= 15;
    final candidates = _foods.values.where((f) {
      if (excludedAllergens.isNotEmpty &&
          f.allergens.any((a) => excludedAllergens.contains(a))) {
        return false;
      }
      final medKcal = f.per100g.calories * (f.mediumGrams / 100.0);
      return medKcal > 15 && medKcal <= remainingKcal * 1.05;
    }).toList();

    candidates.sort((a, b) {
      if (highProteinNeed) {
        final pa = a.per100g.protein / (a.per100g.calories + 1);
        final pb = b.per100g.protein / (b.per100g.calories + 1);
        return pb.compareTo(pa);
      }
      return a.per100g.calories.compareTo(b.per100g.calories);
    });
    return candidates.take(limit).toList();
  }
}
