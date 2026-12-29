import 'package:sqflite/sqflite.dart';

import '../models/food_models.dart';
import 'sahni_database.dart';

class WeightEntry {
  final int? id;
  final String dateKey;
  final double weightKg;
  final String? note;

  const WeightEntry({
    this.id,
    required this.dateKey,
    required this.weightKg,
    this.note,
  });

  factory WeightEntry.fromDb(Map<String, dynamic> m) => WeightEntry(
        id: (m['id'] as num?)?.toInt(),
        dateKey: m['date_key'] as String,
        weightKg: (m['weight_kg'] as num).toDouble(),
        note: m['note'] as String?,
      );
}

class ExerciseEntry {
  final int? id;
  final String dateKey;
  final String nameAr;
  final String nameEn;
  final int durationMin;
  final double caloriesBurned;
  final DateTime timestamp;

  const ExerciseEntry({
    this.id,
    required this.dateKey,
    required this.nameAr,
    required this.nameEn,
    required this.durationMin,
    required this.caloriesBurned,
    required this.timestamp,
  });

  factory ExerciseEntry.fromDb(Map<String, dynamic> m) => ExerciseEntry(
        id: (m['id'] as num?)?.toInt(),
        dateKey: m['date_key'] as String,
        nameAr: m['name_ar'] as String,
        nameEn: m['name_en'] as String,
        durationMin: (m['duration_min'] as num).toInt(),
        caloriesBurned: (m['calories_burned'] as num).toDouble(),
        timestamp: DateTime.parse(m['timestamp'] as String),
      );
}

class BodyMeasurementEntry {
  final int? id;
  final String dateKey;
  final double? waistCm;
  final double? chestCm;
  final double? hipCm;
  final double? armCm;

  const BodyMeasurementEntry({
    this.id,
    required this.dateKey,
    this.waistCm,
    this.chestCm,
    this.hipCm,
    this.armCm,
  });

  factory BodyMeasurementEntry.fromDb(Map<String, dynamic> m) =>
      BodyMeasurementEntry(
        id: (m['id'] as num?)?.toInt(),
        dateKey: m['date_key'] as String,
        waistCm: (m['waist_cm'] as num?)?.toDouble(),
        chestCm: (m['chest_cm'] as num?)?.toDouble(),
        hipCm: (m['hip_cm'] as num?)?.toDouble(),
        armCm: (m['arm_cm'] as num?)?.toDouble(),
      );
}

class TrackingService {
  final Database? dbOverride;

  TrackingService({this.dbOverride});

  Future<Database> get _db async =>
      dbOverride ?? await SahniDatabase.instance.database;

  // --- Weight ---
  Future<void> addWeight(double weightKg, {DateTime? date, String? note}) async {
    final db = await _db;
    final dk = MealLogEntry.formatDateKey(date ?? DateTime.now());
    await db.insert('weight_logs', {
      'date_key': dk,
      'weight_kg': weightKg,
      'note': note,
    });
  }

  Future<List<WeightEntry>> getWeightHistory({int limit = 60}) async {
    final db = await _db;
    final rows = await db.query(
      'weight_logs',
      orderBy: 'date_key ASC, id ASC',
      limit: limit,
    );
    return rows.map(WeightEntry.fromDb).toList();
  }

  Future<void> deleteWeight(int id) async {
    final db = await _db;
    await db.delete('weight_logs', where: 'id = ?', whereArgs: [id]);
  }

  // --- Exercise ---
  Future<void> addExercise({
    required String nameAr,
    required String nameEn,
    required int durationMin,
    required double caloriesBurned,
    DateTime? date,
  }) async {
    final db = await _db;
    final now = DateTime.now();
    final dk = MealLogEntry.formatDateKey(date ?? now);
    await db.insert('exercise_logs', {
      'date_key': dk,
      'name_ar': nameAr,
      'name_en': nameEn,
      'duration_min': durationMin,
      'calories_burned': caloriesBurned,
      'timestamp': now.toIso8601String(),
    });
  }

  Future<List<ExerciseEntry>> getExercisesForDate(DateTime date) async {
    final db = await _db;
    final rows = await db.query(
      'exercise_logs',
      where: 'date_key = ?',
      whereArgs: [MealLogEntry.formatDateKey(date)],
      orderBy: 'id DESC',
    );
    return rows.map(ExerciseEntry.fromDb).toList();
  }

  Future<void> deleteExercise(int id) async {
    final db = await _db;
    await db.delete('exercise_logs', where: 'id = ?', whereArgs: [id]);
  }

  // --- Body Measurements ---
  Future<void> addMeasurement({
    double? waistCm,
    double? chestCm,
    double? hipCm,
    double? armCm,
    DateTime? date,
  }) async {
    final db = await _db;
    final dk = MealLogEntry.formatDateKey(date ?? DateTime.now());
    await db.insert('body_measurements', {
      'date_key': dk,
      'waist_cm': waistCm,
      'chest_cm': chestCm,
      'hip_cm': hipCm,
      'arm_cm': armCm,
    });
  }

  Future<List<BodyMeasurementEntry>> getMeasurements({int limit = 40}) async {
    final db = await _db;
    final rows = await db.query(
      'body_measurements',
      orderBy: 'date_key ASC, id ASC',
      limit: limit,
    );
    return rows.map(BodyMeasurementEntry.fromDb).toList();
  }

  Future<void> deleteMeasurement(int id) async {
    final db = await _db;
    await db.delete('body_measurements', where: 'id = ?', whereArgs: [id]);
  }
}
