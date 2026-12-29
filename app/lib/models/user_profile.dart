import 'dart:convert';
import 'dart:math' as math;

enum ActivityLevel {
  sedentary(1.2),
  light(1.375),
  moderate(1.55),
  active(1.725),
  veryActive(1.9);

  final double multiplier;
  const ActivityLevel(this.multiplier);

  static ActivityLevel fromKey(String? key) {
    for (final v in ActivityLevel.values) {
      if (v.name == key) return v;
    }
    return ActivityLevel.moderate;
  }

  String label(bool isAr) {
    switch (this) {
      case ActivityLevel.sedentary:
        return isAr ? 'خامل (عمل مكتبي)' : 'Sedentary (Desk job)';
      case ActivityLevel.light:
        return isAr ? 'خفيف (1–3 أيام/أسبوع)' : 'Light (1–3 days/wk)';
      case ActivityLevel.moderate:
        return isAr ? 'متوسط (3–5 أيام/أسبوع)' : 'Moderate (3–5 days/wk)';
      case ActivityLevel.active:
        return isAr ? 'نشيط (6–7 أيام/أسبوع)' : 'Active (6–7 days/wk)';
      case ActivityLevel.veryActive:
        return isAr ? 'نشيط جداً (تمرين شاق)' : 'Very Active (Intense)';
    }
  }
}

enum WeightGoal {
  lose,
  maintain,
  gain;

  static WeightGoal fromKey(String? key) {
    for (final v in WeightGoal.values) {
      if (v.name == key) return v;
    }
    return WeightGoal.maintain;
  }

  String label(bool isAr) {
    switch (this) {
      case WeightGoal.lose:
        return isAr ? 'إنقاص الوزن' : 'Lose Weight';
      case WeightGoal.maintain:
        return isAr ? 'ثبات الوزن' : 'Maintain Weight';
      case WeightGoal.gain:
        return isAr ? 'زيادة الوزن' : 'Gain Weight';
    }
  }
}

class NutritionPlanResult {
  final double bmi;
  final String bmiCategoryAr;
  final String bmiCategoryEn;
  final double bmr;
  final double tdee;
  final double targetCalories;
  final double targetProteinG;
  final double targetCarbsG;
  final double targetFatG;
  final bool weightLossRestricted;
  final bool deficitClamped;

  const NutritionPlanResult({
    required this.bmi,
    required this.bmiCategoryAr,
    required this.bmiCategoryEn,
    required this.bmr,
    required this.tdee,
    required this.targetCalories,
    required this.targetProteinG,
    required this.targetCarbsG,
    required this.targetFatG,
    required this.weightLossRestricted,
    required this.deficitClamped,
  });
}

class UserProfile {
  final String name;
  final String sex; // 'male' | 'female'
  final int age;
  final double heightCm;
  final double weightKg;
  final ActivityLevel activityLevel;
  final WeightGoal goal;
  final bool isPregnantOrLactating;
  final List<String> allergens;
  final String dietPref; // 'none' | 'vegetarian' | 'vegan' | 'low_carb' | 'high_protein'

  const UserProfile({
    this.name = '',
    this.sex = 'male',
    this.age = 24,
    this.heightCm = 172,
    this.weightKg = 70,
    this.activityLevel = ActivityLevel.moderate,
    this.goal = WeightGoal.maintain,
    this.isPregnantOrLactating = false,
    this.allergens = const [],
    this.dietPref = 'none',
  });

  /// Safety rule: Never recommend weight loss or intermittent fasting for minors (<18)
  /// or during pregnancy / lactation.
  bool get isRestrictedGroup => age < 18 || isPregnantOrLactating;

  WeightGoal get safeGoal =>
      (isRestrictedGroup && goal == WeightGoal.lose) ? WeightGoal.maintain : goal;

  UserProfile copyWith({
    String? name,
    String? sex,
    int? age,
    double? heightCm,
    double? weightKg,
    ActivityLevel? activityLevel,
    WeightGoal? goal,
    bool? isPregnantOrLactating,
    List<String>? allergens,
    String? dietPref,
  }) {
    return UserProfile(
      name: name ?? this.name,
      sex: sex ?? this.sex,
      age: age ?? this.age,
      heightCm: heightCm ?? this.heightCm,
      weightKg: weightKg ?? this.weightKg,
      activityLevel: activityLevel ?? this.activityLevel,
      goal: goal ?? this.goal,
      isPregnantOrLactating:
          isPregnantOrLactating ?? this.isPregnantOrLactating,
      allergens: allergens ?? this.allergens,
      dietPref: dietPref ?? this.dietPref,
    );
  }

  /// Calculates BMI, Mifflin-St Jeor BMR, TDEE, and safe daily targets.
  NutritionPlanResult calculatePlan() {
    final hM = math.max(0.5, heightCm / 100.0);
    final bmi = weightKg / (hM * hM);

    String catAr, catEn;
    if (bmi < 18.5) {
      catAr = 'نقص وزن';
      catEn = 'Underweight';
    } else if (bmi < 25.0) {
      catAr = 'وزن طبيعي';
      catEn = 'Normal';
    } else if (bmi < 30.0) {
      catAr = 'زيادة وزن';
      catEn = 'Overweight';
    } else {
      catAr = 'سمنة';
      catEn = 'Obese';
    }

    // Mifflin-St Jeor Equation
    final base = (10.0 * weightKg) + (6.25 * heightCm) - (5.0 * age);
    final bmr = sex == 'female' ? (base - 161.0) : (base + 5.0);
    final tdee = bmr * activityLevel.multiplier;

    final restricted = isRestrictedGroup;
    final effectiveGoal = safeGoal;

    double targetKcal = tdee;
    bool deficitClamped = false;

    if (effectiveGoal == WeightGoal.lose) {
      // Safe deficit: max 500 kcal (or 20% of TDEE, whichever is gentler)
      final safeDeficit = math.min(500.0, tdee * 0.20);
      final rawTarget = tdee - safeDeficit;
      final floorKcal = sex == 'female' ? 1200.0 : 1500.0;
      if (rawTarget < floorKcal) {
        targetKcal = floorKcal;
        deficitClamped = true;
      } else {
        targetKcal = rawTarget;
      }
    } else if (effectiveGoal == WeightGoal.gain) {
      targetKcal = tdee + 300.0;
    }

    // Balanced evidence-based macro split
    final proteinFactor = dietPref == 'high_protein' ? 2.0 : 1.6;
    final proteinG = (weightKg * proteinFactor).clamp(50.0, 220.0);
    final fatRatio = dietPref == 'low_carb' ? 0.32 : 0.25;
    final fatG = (targetKcal * fatRatio) / 9.0;
    final remainingKcal = math.max(120.0, targetKcal - (proteinG * 4.0) - (fatG * 9.0));
    final carbsG = remainingKcal / 4.0;

    return NutritionPlanResult(
      bmi: double.parse(bmi.toStringAsFixed(1)),
      bmiCategoryAr: catAr,
      bmiCategoryEn: catEn,
      bmr: bmr.roundToDouble(),
      tdee: tdee.roundToDouble(),
      targetCalories: targetKcal.roundToDouble(),
      targetProteinG: proteinG.roundToDouble(),
      targetCarbsG: carbsG.roundToDouble(),
      targetFatG: fatG.roundToDouble(),
      weightLossRestricted: restricted,
      deficitClamped: deficitClamped,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': 1,
        'name': name,
        'sex': sex,
        'age': age,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'activity_level': activityLevel.name,
        'goal_type': safeGoal.name,
        'is_pregnant_or_lactating': isPregnantOrLactating ? 1 : 0,
        'allergens': jsonEncode(allergens),
        'diet_pref': dietPref,
        'updated_at': DateTime.now().toIso8601String(),
      };

  factory UserProfile.fromDbMap(Map<String, dynamic> m) {
    List<String> parsedAllergens = [];
    final rawA = m['allergens'] as String?;
    if (rawA != null && rawA.isNotEmpty) {
      try {
        parsedAllergens = (jsonDecode(rawA) as List<dynamic>)
            .map((e) => e.toString())
            .toList();
      } catch (_) {}
    }
    return UserProfile(
      name: (m['name'] as String?) ?? '',
      sex: (m['sex'] as String?) ?? 'male',
      age: (m['age'] as num?)?.toInt() ?? 24,
      heightCm: (m['height_cm'] as num?)?.toDouble() ?? 172,
      weightKg: (m['weight_kg'] as num?)?.toDouble() ?? 70,
      activityLevel: ActivityLevel.fromKey(m['activity_level'] as String?),
      goal: WeightGoal.fromKey(m['goal_type'] as String?),
      isPregnantOrLactating: ((m['is_pregnant_or_lactating'] as num?)?.toInt() ?? 0) == 1,
      allergens: parsedAllergens,
      dietPref: (m['diet_pref'] as String?) ?? 'none',
    );
  }
}
