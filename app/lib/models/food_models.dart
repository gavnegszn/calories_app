enum MealType {
  breakfast,
  lunch,
  dinner,
  snack;

  String get dbValue => name;

  static MealType fromDb(String? v) {
    switch (v) {
      case 'breakfast':
        return MealType.breakfast;
      case 'lunch':
        return MealType.lunch;
      case 'dinner':
        return MealType.dinner;
      case 'snack':
        return MealType.snack;
      default:
        return MealType.lunch;
    }
  }

  static MealType defaultForHour(int hour) {
    if (hour >= 5 && hour < 11) return MealType.breakfast;
    if (hour >= 11 && hour < 17) return MealType.lunch;
    if (hour >= 17 && hour < 22) return MealType.dinner;
    return MealType.snack;
  }

  String label(bool isAr) {
    switch (this) {
      case MealType.breakfast:
        return isAr ? 'فطور' : 'Breakfast';
      case MealType.lunch:
        return isAr ? 'غداء' : 'Lunch';
      case MealType.dinner:
        return isAr ? 'عشاء' : 'Dinner';
      case MealType.snack:
        return isAr ? 'سناك' : 'Snack';
    }
  }
}

class HouseholdMeasure {
  final String nameAr;
  final String nameEn;
  final double grams;
  final String source;

  const HouseholdMeasure({
    required this.nameAr,
    required this.nameEn,
    required this.grams,
    required this.source,
  });

  Map<String, dynamic> toJson() => {
        'name_ar': nameAr,
        'name_en': nameEn,
        'grams': grams,
        'source': source,
      };

  factory HouseholdMeasure.fromJson(Map<String, dynamic> j) => HouseholdMeasure(
        nameAr: j['name_ar'] as String,
        nameEn: j['name_en'] as String,
        grams: (j['grams'] as num).toDouble(),
        source: j['source'] as String? ?? 'USDA FoodData Central',
      );
}

class MacroNutrients {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final double? sugar;
  final double? sodium; // mg

  const MacroNutrients({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
    this.sugar,
    this.sodium,
  });

  static const zero = MacroNutrients(
    calories: 0,
    protein: 0,
    carbs: 0,
    fat: 0,
  );

  MacroNutrients scale(double grams) {
    final factor = grams / 100.0;
    return MacroNutrients(
      calories: calories * factor,
      protein: protein * factor,
      carbs: carbs * factor,
      fat: fat * factor,
      fiber: fiber != null ? fiber! * factor : null,
      sugar: sugar != null ? sugar! * factor : null,
      sodium: sodium != null ? sodium! * factor : null,
    );
  }

  MacroNutrients operator +(MacroNutrients other) => MacroNutrients(
        calories: calories + other.calories,
        protein: protein + other.protein,
        carbs: carbs + other.carbs,
        fat: fat + other.fat,
        fiber: (fiber == null && other.fiber == null)
            ? null
            : (fiber ?? 0) + (other.fiber ?? 0),
        sugar: (sugar == null && other.sugar == null)
            ? null
            : (sugar ?? 0) + (other.sugar ?? 0),
        sodium: (sodium == null && other.sodium == null)
            ? null
            : (sodium ?? 0) + (other.sodium ?? 0),
      );

  factory MacroNutrients.fromJson(Map<String, dynamic> json) {
    return MacroNutrients(
      calories: (json['calories'] as num).toDouble(),
      protein: (json['protein'] as num).toDouble(),
      carbs: (json['carbs'] as num).toDouble(),
      fat: (json['fat'] as num).toDouble(),
      fiber: (json['fiber'] as num?)?.toDouble(),
      sugar: (json['sugar'] as num?)?.toDouble(),
      sodium: (json['sodium'] as num?)?.toDouble(),
    );
  }
}

class FoodNutrition {
  final String id;
  final String nameAr;
  final String nameEn;
  final List<String> synonyms;
  final String category; // 'fruit' | 'global' | 'arabic' | 'vegetable' | 'protein' | 'grain' | 'dairy' | 'custom' | 'recipe'
  final MacroNutrients per100g;
  final int smallGrams;
  final int mediumGrams;
  final int largeGrams;
  final List<HouseholdMeasure> householdMeasures;
  final List<String> allergens;
  final String source;
  final String usdaFdcId;
  final bool isEstimated;
  final bool isCustom;
  final bool isRecipe;
  final String? noteAr;

  const FoodNutrition({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    this.synonyms = const [],
    required this.category,
    required this.per100g,
    required this.smallGrams,
    required this.mediumGrams,
    required this.largeGrams,
    this.householdMeasures = const [],
    this.allergens = const [],
    required this.source,
    required this.usdaFdcId,
    required this.isEstimated,
    this.isCustom = false,
    this.isRecipe = false,
    this.noteAr,
  });

  static String _inferCategory(String id) {
    const fruits = {
      'apple',
      'banana',
      'orange',
      'strawberry',
      'grapes',
      'watermelon',
      'mango',
      'pomegranate',
    };
    const arabic = {'falafel', 'hummus', 'baklava', 'samosa'};
    if (fruits.contains(id)) return 'fruit';
    if (arabic.contains(id)) return 'arabic';
    return 'global';
  }

  factory FoodNutrition.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final portions = json['portions_g'] as Map<String, dynamic>? ??
        const {'small': 100, 'medium': 150, 'large': 250};
    final rawFdc = json['usda_fdc_id'];
    final fdcStr = rawFdc == null
        ? 'N/A'
        : (rawFdc is List ? rawFdc.join(', ') : rawFdc.toString());
    final rawMeasures = json['household_measures'] as List<dynamic>? ?? const [];
    final rawSyn = json['synonyms'] as List<dynamic>? ?? const [];
    final rawAllergens = json['allergens'] as List<dynamic>? ?? const [];

    return FoodNutrition(
      id: id,
      nameAr: json['name_ar'] as String,
      nameEn: json['name_en'] as String,
      synonyms: rawSyn.map((e) => e.toString()).toList(),
      category: (json['category'] as String?) ?? _inferCategory(id),
      per100g: MacroNutrients.fromJson(json['per_100g'] as Map<String, dynamic>),
      smallGrams: (portions['small'] as num).toInt(),
      mediumGrams: (portions['medium'] as num).toInt(),
      largeGrams: (portions['large'] as num).toInt(),
      householdMeasures: rawMeasures
          .map((m) => HouseholdMeasure.fromJson(m as Map<String, dynamic>))
          .toList(),
      allergens: rawAllergens.map((e) => e.toString()).toList(),
      source: json['source'] as String? ?? 'USDA FoodData Central',
      usdaFdcId: fdcStr,
      isEstimated: json['is_estimated'] as bool? ?? false,
      isCustom: json['is_custom'] as bool? ?? false,
      isRecipe: json['is_recipe'] as bool? ?? false,
      noteAr: json['note_ar'] as String?,
    );
  }
}

class PredictionItem {
  final String id;
  final String nameAr;
  final String nameEn;
  final double confidence;

  const PredictionItem({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.confidence,
  });
}

class ClassificationResult {
  final List<PredictionItem> top3;
  final List<PredictionItem> detectedItems;
  final bool isUnknown;
  final double threshold;
  final int inferenceMs;

  const ClassificationResult({
    required this.top3,
    required this.detectedItems,
    required this.isUnknown,
    required this.threshold,
    required this.inferenceMs,
  });

  bool get isMultiItem => detectedItems.length > 1;
}

class MealLogEntry {
  final String entryId;
  final String dateKey; // YYYY-MM-DD
  final MealType mealType;
  final String foodId;
  final String nameAr;
  final String nameEn;
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double? fiber;
  final double? sugar;
  final double? sodium;
  final String? imagePath;
  final DateTime timestamp;

  const MealLogEntry({
    required this.entryId,
    required this.dateKey,
    this.mealType = MealType.lunch,
    required this.foodId,
    required this.nameAr,
    required this.nameEn,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber,
    this.sugar,
    this.sodium,
    this.imagePath,
    required this.timestamp,
  });

  static String formatDateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  MealLogEntry copyWith({
    String? dateKey,
    MealType? mealType,
    double? grams,
    double? calories,
    double? protein,
    double? carbs,
    double? fat,
    double? fiber,
    double? sugar,
    double? sodium,
    String? imagePath,
  }) {
    return MealLogEntry(
      entryId: entryId,
      dateKey: dateKey ?? this.dateKey,
      mealType: mealType ?? this.mealType,
      foodId: foodId,
      nameAr: nameAr,
      nameEn: nameEn,
      grams: grams ?? this.grams,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      fiber: fiber ?? this.fiber,
      sugar: sugar ?? this.sugar,
      sodium: sodium ?? this.sodium,
      imagePath: imagePath ?? this.imagePath,
      timestamp: timestamp,
    );
  }

  /// Proportionally rescales all macros when editing gram weight.
  MealLogEntry rescaledToGrams(double newGrams, {MealType? newMealType}) {
    final safeOld = grams > 0 ? grams : 100.0;
    final ratio = newGrams / safeOld;
    return copyWith(
      grams: newGrams,
      mealType: newMealType ?? mealType,
      calories: calories * ratio,
      protein: protein * ratio,
      carbs: carbs * ratio,
      fat: fat * ratio,
      fiber: fiber != null ? fiber! * ratio : null,
      sugar: sugar != null ? sugar! * ratio : null,
      sodium: sodium != null ? sodium! * ratio : null,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'entry_id': entryId,
        'date_key': dateKey,
        'meal_type': mealType.dbValue,
        'food_id': foodId,
        'name_ar': nameAr,
        'name_en': nameEn,
        'grams': grams,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'fiber': fiber,
        'sugar': sugar,
        'sodium': sodium,
        'image_path': imagePath,
        'timestamp': timestamp.toIso8601String(),
      };

  factory MealLogEntry.fromDbMap(Map<String, dynamic> m) => MealLogEntry(
        entryId: m['entry_id'] as String,
        dateKey: m['date_key'] as String,
        mealType: MealType.fromDb(m['meal_type'] as String?),
        foodId: m['food_id'] as String,
        nameAr: m['name_ar'] as String,
        nameEn: m['name_en'] as String,
        grams: (m['grams'] as num).toDouble(),
        calories: (m['calories'] as num).toDouble(),
        protein: (m['protein'] as num).toDouble(),
        carbs: (m['carbs'] as num).toDouble(),
        fat: (m['fat'] as num).toDouble(),
        fiber: (m['fiber'] as num?)?.toDouble(),
        sugar: (m['sugar'] as num?)?.toDouble(),
        sodium: (m['sodium'] as num?)?.toDouble(),
        imagePath: m['image_path'] as String?,
        timestamp: DateTime.parse(m['timestamp'] as String),
      );

  /// Legacy SharedPreferences JSON parser for lossless migration.
  factory MealLogEntry.fromLegacyJson(Map<String, dynamic> json, String fallbackDateKey) {
    final ts = DateTime.parse(json['timestamp'] as String);
    return MealLogEntry(
      entryId: json['entryId'] as String,
      dateKey: fallbackDateKey,
      mealType: MealType.defaultForHour(ts.hour),
      foodId: json['foodId'] as String,
      nameAr: json['nameAr'] as String,
      nameEn: json['nameEn'] as String,
      grams: (json['grams'] as num).toDouble(),
      calories: (json['calories'] as num).toDouble(),
      protein: (json['protein'] as num).toDouble(),
      carbs: (json['carbs'] as num).toDouble(),
      fat: (json['fat'] as num).toDouble(),
      timestamp: ts,
    );
  }
}
