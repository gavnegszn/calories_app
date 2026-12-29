import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'native_bridge_service.dart';
import 'sahni_database.dart';

class BackupService {
  final Database? dbOverride;

  BackupService({this.dbOverride});

  static const _tables = [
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

  Future<Database> get _db async =>
      dbOverride ?? await SahniDatabase.instance.database;

  Future<String> exportAllToJsonString() async {
    final db = await _db;
    final Map<String, dynamic> dump = {
      'app': 'sahni',
      'schema_version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'tables': <String, dynamic>{},
    };
    for (final t in _tables) {
      final rows = await db.query(t);
      (dump['tables'] as Map<String, dynamic>)[t] = rows;
    }
    return const JsonEncoder.withIndent('  ').convert(dump);
  }

  Future<String> exportJsonToFileAndShare() async {
    final jsonStr = await exportAllToJsonString();
    final dir = await getApplicationDocumentsDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/sahni_backup_$ts.json');
    await file.writeAsString(jsonStr, encoding: utf8);
    await NativeBridgeService.shareFile(
      filePath: file.path,
      mimeType: 'application/json',
      title: 'Sahni Backup JSON',
    );
    return file.path;
  }

  Future<int> importFromJsonString(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic> || decoded['tables'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid Sahni backup JSON format');
    }
    final tablesMap = decoded['tables'] as Map<String, dynamic>;
    final db = await _db;
    int totalRows = 0;

    await db.transaction((txn) async {
      for (final t in _tables) {
        final rows = tablesMap[t];
        if (rows is! List) continue;
        await txn.delete(t);
        for (final row in rows) {
          if (row is Map<String, dynamic>) {
            await txn.insert(
              t,
              row,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            totalRows++;
          }
        }
      }
    });
    return totalRows;
  }

  String _csvEscape(Object? v) {
    if (v == null) return '';
    final s = v.toString();
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  Future<String> exportMealsToCsvString() async {
    final db = await _db;
    final rows = await db.query('meal_logs', orderBy: 'date_key DESC, timestamp DESC');
    final buf = StringBuffer();
    // UTF-8 BOM so Excel renders Arabic cleanly
    buf.write('\uFEFF');
    buf.writeln('date,meal_type,name_ar,name_en,grams,calories,protein,carbs,fat,fiber,sugar,sodium');
    for (final r in rows) {
      buf.writeln([
        r['date_key'],
        r['meal_type'],
        r['name_ar'],
        r['name_en'],
        r['grams'],
        r['calories'],
        r['protein'],
        r['carbs'],
        r['fat'],
        r['fiber'] ?? 'N/A',
        r['sugar'] ?? 'N/A',
        r['sodium'] ?? 'N/A',
      ].map(_csvEscape).join(','));
    }
    return buf.toString();
  }

  Future<String> exportCsvToFileAndShare() async {
    final csvStr = await exportMealsToCsvString();
    final dir = await getApplicationDocumentsDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/sahni_meals_$ts.csv');
    await file.writeAsString(csvStr, encoding: utf8);
    await NativeBridgeService.shareFile(
      filePath: file.path,
      mimeType: 'text/csv',
      title: 'Sahni Meals CSV',
    );
    return file.path;
  }
}
