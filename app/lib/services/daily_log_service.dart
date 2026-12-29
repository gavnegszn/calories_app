import 'package:sqflite/sqflite.dart';

import '../models/food_models.dart';
import '../models/user_profile.dart';
import 'sahni_database.dart';

class DayCalorieSummary {
  final DateTime date;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double caloriesBurned;
  final int mealCount;

  const DayCalorieSummary({
    required this.date,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.caloriesBurned = 0,
    required this.mealCount,
  });
}

class DailyLogService {
  final Database? dbOverride;

  DailyLogService({this.dbOverride});

  Future<Database> get _db async =>
      dbOverride ?? await SahniDatabase.instance.database;

  String keyForDate(DateTime dt) => MealLogEntry.formatDateKey(dt);

  Future<List<MealLogEntry>> getEntriesForDate(DateTime date) async {
    final db = await _db;
    final rows = await db.query(
      'meal_logs',
      where: 'date_key = ?',
      whereArgs: [keyForDate(date)],
      orderBy: 'timestamp DESC',
    );
    return rows.map(MealLogEntry.fromDbMap).toList();
  }

  Future<List<MealLogEntry>> getTodayEntries() =>
      getEntriesForDate(DateTime.now());

  Future<void> addEntry(MealLogEntry entry) async {
    final db = await _db;
    await db.insert(
      'meal_logs',
      entry.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateEntry(MealLogEntry entry) async {
    final db = await _db;
    await db.update(
      'meal_logs',
      entry.toDbMap(),
      where: 'entry_id = ?',
      whereArgs: [entry.entryId],
    );
  }

  Future<void> removeEntry(String entryId) async {
    final db = await _db;
    await db.delete(
      'meal_logs',
      where: 'entry_id = ?',
      whereArgs: [entryId],
    );
  }

  Future<void> clearDate(DateTime date) async {
    final db = await _db;
    await db.delete(
      'meal_logs',
      where: 'date_key = ?',
      whereArgs: [keyForDate(date)],
    );
  }

  Future<void> clearToday() => clearDate(DateTime.now());

  Future<int> getWaterForDate(DateTime date) async {
    final db = await _db;
    final rows = await db.query(
      'water_logs',
      where: 'date_key = ?',
      whereArgs: [keyForDate(date)],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['cups'] as num?)?.toInt() ?? 0;
  }

  Future<void> setWaterForDate(DateTime date, int cups) async {
    final db = await _db;
    await db.insert(
      'water_logs',
      {'date_key': keyForDate(date), 'cups': cups.clamp(0, 25)},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Set<String>> getLoggedDateKeys() async {
    final db = await _db;
    final rows = await db.rawQuery('SELECT DISTINCT date_key FROM meal_logs');
    return rows.map((r) => r['date_key'] as String).toSet();
  }

  Future<List<DayCalorieSummary>> getLastNDaysSummary(int days) async {
    final now = DateTime.now();
    final db = await _db;
    final List<DayCalorieSummary> result = [];
    for (int i = days - 1; i >= 0; i--) {
      final day =
          DateTime(now.year, now.month, now.day).subtract(Duration(days: i));
      final dk = keyForDate(day);
      final entries = await getEntriesForDate(day);
      final exRows = await db.query(
        'exercise_logs',
        where: 'date_key = ?',
        whereArgs: [dk],
      );
      final burned = exRows.fold<double>(
        0,
        (s, r) => s + ((r['calories_burned'] as num?)?.toDouble() ?? 0),
      );
      result.add(DayCalorieSummary(
        date: day,
        calories: entries.fold<double>(0, (s, e) => s + e.calories),
        protein: entries.fold<double>(0, (s, e) => s + e.protein),
        carbs: entries.fold<double>(0, (s, e) => s + e.carbs),
        fat: entries.fold<double>(0, (s, e) => s + e.fat),
        caloriesBurned: burned,
        mealCount: entries.length,
      ));
    }
    return result;
  }

  Future<List<DayCalorieSummary>> getLast7DaysSummary() =>
      getLastNDaysSummary(7);

  /// Calculates consecutive logging streak up to today (or yesterday if today not logged yet).
  Future<int> getLoggingStreak() async {
    final logged = await getLoggedDateKeys();
    if (logged.isEmpty) return 0;
    final now = DateTime.now();
    DateTime cursor = DateTime(now.year, now.month, now.day);
    if (!logged.contains(keyForDate(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    int streak = 0;
    while (logged.contains(keyForDate(cursor))) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  /// Copies all meals from [sourceDate] (optionally filtered by [mealType]) to [targetDate].
  Future<int> copyMealsFromDate(
    DateTime sourceDate,
    DateTime targetDate, {
    MealType? mealType,
  }) async {
    final src = await getEntriesForDate(sourceDate);
    final filtered = mealType == null
        ? src
        : src.where((e) => e.mealType == mealType).toList();
    final now = DateTime.now();
    final targetKey = keyForDate(targetDate);
    for (int i = 0; i < filtered.length; i++) {
      final item = filtered[i];
      await addEntry(MealLogEntry(
        entryId: '${now.microsecondsSinceEpoch}_cp_$i',
        dateKey: targetKey,
        mealType: item.mealType,
        foodId: item.foodId,
        nameAr: item.nameAr,
        nameEn: item.nameEn,
        grams: item.grams,
        calories: item.calories,
        protein: item.protein,
        carbs: item.carbs,
        fat: item.fat,
        fiber: item.fiber,
        sugar: item.sugar,
        sodium: item.sodium,
        imagePath: item.imagePath,
        timestamp: now,
      ));
    }
    return filtered.length;
  }

  Future<UserProfile> getProfile() async {
    final db = await _db;
    final rows = await db.query('user_profile', where: 'id = 1', limit: 1);
    if (rows.isEmpty) return const UserProfile();
    return UserProfile.fromDbMap(rows.first);
  }

  Future<void> saveProfile(UserProfile profile) async {
    final db = await _db;
    await db.insert(
      'user_profile',
      profile.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
