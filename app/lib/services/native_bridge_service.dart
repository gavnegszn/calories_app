import 'package:flutter/services.dart';

/// Zero-dependency bridge to native Android Kotlin features:
/// 1. AlarmManager + NotificationManager daily meal & water reminders
/// 2. Native Android Share Sheet (text / image PNG / JSON / CSV via FileProvider)
/// 3. Native Home Screen AppWidget sync (remaining calories & water)
class NativeBridgeService {
  static const _channel = MethodChannel('com.sahni/native');

  static Future<bool> scheduleDailyReminder({
    required int id,
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('scheduleReminder', {
        'id': id,
        'hour': hour,
        'minute': minute,
        'title': title,
        'body': body,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> cancelReminder(int id) async {
    try {
      await _channel.invokeMethod('cancelReminder', {'id': id});
    } catch (_) {}
  }

  static Future<bool> shareFile({
    required String filePath,
    required String mimeType,
    required String title,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('shareFile', {
        'path': filePath,
        'mimeType': mimeType,
        'title': title,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> updateHomeWidget({
    required int consumedKcal,
    required int goalKcal,
    required int waterCups,
    required int waterGoal,
  }) async {
    try {
      await _channel.invokeMethod('updateWidget', {
        'consumedKcal': consumedKcal,
        'goalKcal': goalKcal,
        'waterCups': waterCups,
        'waterGoal': waterGoal,
      });
    } catch (_) {}
  }
}
