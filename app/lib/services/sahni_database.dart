import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/food_models.dart';

class SahniDatabase {
  static const _dbName = 'sahni_v2.db';
  static const _dbVersion = 1;
  static const _migrationFlag = 'sahni_migrated_to_sqlite_v1';

  static final SahniDatabase instance = SahniDatabase._();
  SahniDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    final dbDir = await getDatabasesPath();
    final path = '$dbDir/$_dbName';
    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: _onCreate,
    );
    await migrateFromSharedPreferencesIfNeeded(_db!);
    return _db!;
  }

  /// Opens an isolated database (e.g. in-memory for unit tests).
  static Future<Database> openForTesting(DatabaseFactory factory) async {
    return factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: _onCreate,
      ),
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE meal_logs (
        entry_id TEXT PRIMARY KEY,
        date_key TEXT NOT NULL,
        meal_type TEXT NOT NULL,
        food_id TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        grams REAL NOT NULL,
        calories REAL NOT NULL,
        protein REAL NOT NULL,
        carbs REAL NOT NULL,
        fat REAL NOT NULL,
        fiber REAL,
        sugar REAL,
        sodium REAL,
        image_path TEXT,
        timestamp TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_meal_logs_date ON meal_logs(date_key)');

    await db.execute('''
      CREATE TABLE user_profile (
        id INTEGER PRIMARY KEY,
        name TEXT,
        sex TEXT NOT NULL,
        age INTEGER NOT NULL,
        height_cm REAL NOT NULL,
        weight_kg REAL NOT NULL,
        activity_level TEXT NOT NULL,
        goal_type TEXT NOT NULL,
        is_pregnant_or_lactating INTEGER NOT NULL DEFAULT 0,
        allergens TEXT,
        diet_pref TEXT NOT NULL DEFAULT 'none',
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE water_logs (
        date_key TEXT PRIMARY KEY,
        cups INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE custom_foods (
        id TEXT PRIMARY KEY,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        category TEXT NOT NULL,
        calories REAL NOT NULL,
        protein REAL NOT NULL,
        carbs REAL NOT NULL,
        fat REAL NOT NULL,
        fiber REAL,
        sugar REAL,
        sodium REAL,
        small_g INTEGER NOT NULL,
        medium_g INTEGER NOT NULL,
        large_g INTEGER NOT NULL,
        is_recipe INTEGER NOT NULL DEFAULT 0,
        recipe_json TEXT,
        source TEXT NOT NULL,
        is_estimated INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE favorite_foods (
        food_id TEXT PRIMARY KEY,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE weight_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date_key TEXT NOT NULL,
        weight_kg REAL NOT NULL,
        note TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE body_measurements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date_key TEXT NOT NULL,
        waist_cm REAL,
        chest_cm REAL,
        hip_cm REAL,
        arm_cm REAL
      )
    ''');

    await db.execute('''
      CREATE TABLE exercise_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date_key TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        duration_min INTEGER NOT NULL,
        calories_burned REAL NOT NULL,
        timestamp TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE meal_plans (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        day_of_week INTEGER NOT NULL,
        meal_type TEXT NOT NULL,
        food_id TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        grams REAL NOT NULL,
        calories REAL NOT NULL,
        protein REAL NOT NULL,
        carbs REAL NOT NULL,
        fat REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE fasting_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        start_time TEXT NOT NULL,
        end_time TEXT,
        target_hours INTEGER NOT NULL,
        completed INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE correction_samples (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        image_path TEXT NOT NULL,
        predicted_id TEXT NOT NULL,
        corrected_id TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// Losslessly migrates legacy SharedPreferences (`sahni_log_*` and `sahni_water_*`)
  /// into SQLite once without deleting user preferences.
  static Future<int> migrateFromSharedPreferencesIfNeeded(
    Database db, {
    SharedPreferences? prefsOverride,
  }) async {
    final prefs = prefsOverride ?? await SharedPreferences.getInstance();
    if (prefs.getBool(_migrationFlag) == true) return 0;

    int migratedCount = 0;
    final keys = prefs.getKeys().toList();

    await db.transaction((txn) async {
      for (final key in keys) {
        if (key.startsWith('sahni_log_')) {
          final dateKey = key.substring('sahni_log_'.length);
          final raw = prefs.getString(key);
          if (raw == null || raw.isEmpty) continue;
          try {
            final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
            for (final item in list) {
              final entry = MealLogEntry.fromLegacyJson(
                item as Map<String, dynamic>,
                dateKey,
              );
              await txn.insert(
                'meal_logs',
                entry.toDbMap(),
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
              migratedCount++;
            }
          } catch (_) {}
        } else if (key.startsWith('sahni_water_')) {
          final dateKey = key.substring('sahni_water_'.length);
          final cups = prefs.getInt(key);
          if (cups != null && cups > 0) {
            await txn.insert(
              'water_logs',
              {'date_key': dateKey, 'cups': cups},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });

    await prefs.setBool(_migrationFlag, true);
    return migratedCount;
  }

  Future<void> wipeAllUserData() async {
    final db = await database;
    const tables = [
      'meal_logs',
      'user_profile',
      'water_logs',
      'custom_foods',
      'favorite_foods',
      'weight_logs',
      'body_measurements',
      'exercise_logs',
      'meal_plans',
      'fasting_sessions',
      'correction_samples',
    ];
    await db.transaction((txn) async {
      for (final t in tables) {
        await txn.delete(t);
      }
    });
  }
}
