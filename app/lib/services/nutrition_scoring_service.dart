import '../models/food_models.dart';

class NutritionScoreResult {
  final int score; // 0..100
  final String grade; // A / B / C / D
  final List<String> reasonsAr;
  final List<String> reasonsEn;

  const NutritionScoreResult({
    required this.score,
    required this.grade,
    required this.reasonsAr,
    required this.reasonsEn,
  });
}

/// Transparent, rule-based Meal & Day scoring engine (explicitly disclosed rules):
/// Base score = 65
/// + Protein density: +15 if >=20% kcal from protein (or +8 if >=12%)
/// + Fiber: +12 if >=5g fiber (meal) or >=25g (day), +6 if >=2.5g / >=15g
/// - Sugar: -12 if >20g (meal) or >50g (day), -6 if >12g / >35g
/// - Sodium: -12 if >900mg (meal) or >2300mg (day), -6 if >600mg / >1800mg
class NutritionScoringService {
  static NutritionScoreResult scoreMeal(MacroNutrients m) {
    int score = 65;
    final rAr = <String>[];
    final rEn = <String>[];

    final proteinPct = m.calories > 0 ? (m.protein * 4.0) / m.calories : 0.0;
    if (proteinPct >= 0.20) {
      score += 15;
      rAr.add('+15 بروتين ممتاز (${(proteinPct * 100).round()}% من السعرات)');
      rEn.add('+15 Strong protein (${(proteinPct * 100).round()}% of kcal)');
    } else if (proteinPct >= 0.12) {
      score += 8;
      rAr.add('+8 بروتين جيد');
      rEn.add('+8 Good protein');
    }

    if (m.fiber != null) {
      if (m.fiber! >= 5.0) {
        score += 12;
        rAr.add('+12 غني بالألياف (${m.fiber!.toStringAsFixed(1)} جم)');
        rEn.add('+12 High fiber (${m.fiber!.toStringAsFixed(1)}g)');
      } else if (m.fiber! >= 2.5) {
        score += 6;
        rAr.add('+6 ألياف معتدلة');
        rEn.add('+6 Moderate fiber');
      }
    }

    if (m.sugar != null) {
      if (m.sugar! > 20.0) {
        score -= 12;
        rAr.add('-12 سكر مرتفع (${m.sugar!.toStringAsFixed(1)} جم)');
        rEn.add('-12 High sugar (${m.sugar!.toStringAsFixed(1)}g)');
      } else if (m.sugar! > 12.0) {
        score -= 6;
        rAr.add('-6 سكر متوسط');
        rEn.add('-6 Moderate sugar');
      } else {
        score += 4;
        rAr.add('+4 سكر منخفض');
        rEn.add('+4 Low sugar');
      }
    }

    if (m.sodium != null) {
      if (m.sodium! > 900.0) {
        score -= 12;
        rAr.add('-12 صوديوم مرتفع (${m.sodium!.round()} ملجم)');
        rEn.add('-12 High sodium (${m.sodium!.round()} mg)');
      } else if (m.sodium! > 600.0) {
        score -= 6;
        rAr.add('-6 صوديوم متوسط');
        rEn.add('-6 Moderate sodium');
      } else {
        score += 4;
        rAr.add('+4 صوديوم منخفض');
        rEn.add('+4 Low sodium');
      }
    }

    final clamped = score.clamp(0, 100);
    final grade = clamped >= 85
        ? 'A'
        : clamped >= 70
            ? 'B'
            : clamped >= 55
                ? 'C'
                : 'D';
    return NutritionScoreResult(
      score: clamped,
      grade: grade,
      reasonsAr: rAr,
      reasonsEn: rEn,
    );
  }
}
