import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sahni/models/food_models.dart';
import 'package:sahni/services/backup_service.dart';
import 'package:sahni/services/daily_log_service.dart';
import 'package:sahni/services/sahni_database.dart';

void main() {
  sqfliteFfiInit();

  test('Phase 4: JSON backup export/import round-trip and CSV export work losslessly', () async {
    final db = await SahniDatabase.openForTesting(databaseFactoryFfi);
    final log = DailyLogService(dbOverride: db);
    final backup = BackupService(dbOverride: db);

    final day = DateTime(2026, 12, 26);
    await log.addEntry(MealLogEntry(
      entryId: 'bkp_1',
      dateKey: '2026-12-26',
      mealType: MealType.lunch,
      foodId: 'yemeni_saltah',
      nameAr: 'سلتة يمنية',
      nameEn: 'Yemeni Saltah',
      grams: 350,
      calories: 320,
      protein: 26,
      carbs: 24,
      fat: 12,
      fiber: 4.5,
      sugar: null,
      sodium: 620,
      timestamp: day,
    ));

    final jsonStr = await backup.exportAllToJsonString();
    final csvStr = await backup.exportMealsToCsvString();

    expect(csvStr, contains('سلتة يمنية'));
    expect(csvStr, contains('N/A')); // null sugar exported transparently as N/A

    // Wipe table and restore from JSON
    await db.delete('meal_logs');
    expect((await log.getEntriesForDate(day)).isEmpty, isTrue);

    final restored = await backup.importFromJsonString(jsonStr);
    expect(restored, greaterThanOrEqualTo(1));
    final after = await log.getEntriesForDate(day);
    expect(after.length, equals(1));
    expect(after.first.nameAr, equals('سلتة يمنية'));
    expect(after.first.sugar, isNull);

    await db.close();
  });
}
