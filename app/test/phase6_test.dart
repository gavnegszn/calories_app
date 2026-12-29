import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/services/sahni_database.dart';
import 'package:sahni/ui/screens/crop_box_screen.dart';
import 'package:sahni/ui/widgets/allergen_guard.dart';

void main() {
  sqfliteFfiInit();

  group('Phase 6: Dual v2/v4 Model Assets & Consent-Based Correction Logging', () {
    test('Both v2 (Single Dish) and v4 (Multi-Item) TFLite models exist and are < 15 MB', () {
      final v2 = File('assets/model.tflite');
      final v4 = File('assets/model_v4.tflite');
      expect(v2.existsSync(), isTrue);
      expect(v4.existsSync(), isTrue);
      expect(v2.lengthSync() / (1024 * 1024), lessThan(15.0));
      expect(v4.lengthSync() / (1024 * 1024), lessThan(15.0));
    });

    test('Correction samples persist cleanly in SQLite for future local retraining', () async {
      final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
      await db.insert('correction_samples', {
        'image_path': '/local/corrections/fried_chicken/corr_1.jpg',
        'predicted_id': 'falafel',
        'corrected_id': 'fried_chicken',
        'created_at': DateTime.now().toIso8601String(),
      });
      final rows = await db.query('correction_samples');
      expect(rows.length, equals(1));
      expect(rows.first['predicted_id'], equals('falafel'));
      expect(rows.first['corrected_id'], equals('fried_chicken'));
      await db.close();
    });

    test('cropNormalizedBytes crops valid image cleanly including extreme edge bounds', () {
      final sample = img.Image(width: 200, height: 150);
      final jpg = Uint8List.fromList(img.encodeJpg(sample, quality: 85));

      final cropped = cropNormalizedBytes(
        jpg,
        leftFrac: 0.1,
        topFrac: 0.1,
        widthFrac: 0.5,
        heightFrac: 0.5,
      );
      final decoded = img.decodeImage(cropped);
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(100));
      expect(decoded.height, equals(75));

      // Extreme edge box near bottom-right corner must NOT throw ArgumentError
      final edgeCrop = cropNormalizedBytes(
        jpg,
        leftFrac: 0.98,
        topFrac: 0.98,
        widthFrac: 0.25,
        heightFrac: 0.25,
      );
      expect(img.decodeImage(edgeCrop), isNotNull);
    });

    test('AllergenGuard detects matching allergens and formats Arabic/English labels', () {
      const pizza = FoodNutrition(
        id: 'pizza',
        nameAr: 'بيتزا',
        nameEn: 'Pizza',
        category: 'global',
        per100g: MacroNutrients(calories: 266, protein: 11, carbs: 33, fat: 10),
        smallGrams: 100,
        mediumGrams: 150,
        largeGrams: 250,
        allergens: ['gluten', 'dairy'],
        source: 'USDA',
        usdaFdcId: '1',
        isEstimated: false,
      );
      final hits = AllergenGuard.matchesFor(pizza, ['dairy', 'peanuts']);
      expect(hits, equals(['dairy']));
      expect(AllergenGuard.formatList(hits, true), equals('ألبان'));
      expect(AllergenGuard.formatList(hits, false), equals('Dairy'));
    });
  });
}
