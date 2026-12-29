import 'package:flutter_test/flutter_test.dart';
import 'package:sahni/models/food_models.dart';

void main() {
  test('MacroNutrients scales accurately by portion weight', () {
    const apple100 = MacroNutrients(
      calories: 52.0,
      protein: 0.3,
      carbs: 14.0,
      fat: 0.2,
    );
    final scaled = apple100.scale(200.0);
    expect(scaled.calories, closeTo(104.0, 0.01));
    expect(scaled.protein, closeTo(0.6, 0.01));
    expect(scaled.carbs, closeTo(28.0, 0.01));
    expect(scaled.fat, closeTo(0.4, 0.01));
  });
}
