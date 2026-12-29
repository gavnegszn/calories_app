import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettingsService extends ChangeNotifier {
  static const _langKey = 'sahni_lang';
  static const _darkKey = 'sahni_dark_mode';
  static const _kcalKey = 'sahni_goal_kcal';
  static const _protKey = 'sahni_goal_prot';
  static const _carbsKey = 'sahni_goal_carbs';
  static const _fatKey = 'sahni_goal_fat';
  static const _waterGoalKey = 'sahni_goal_water';

  String _languageCode = 'ar';
  bool _isDarkMode = true;
  double _calorieGoal = 2000;
  double _proteinGoal = 120;
  double _carbsGoal = 250;
  double _fatGoal = 65;
  int _waterGoal = 8;
  int _todayWater = 0;

  String get languageCode => _languageCode;
  bool get isArabic => _languageCode == 'ar';
  bool get isDarkMode => _isDarkMode;
  double get calorieGoal => _calorieGoal;
  double get proteinGoal => _proteinGoal;
  double get carbsGoal => _carbsGoal;
  double get fatGoal => _fatGoal;
  int get waterGoal => _waterGoal;
  int get todayWater => _todayWater;

  String _todayWaterKey() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return 'sahni_water_$y-$m-$d';
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _languageCode = prefs.getString(_langKey) ?? 'ar';
    _isDarkMode = prefs.getBool(_darkKey) ?? true;
    _calorieGoal = prefs.getDouble(_kcalKey) ?? 2000;
    _proteinGoal = prefs.getDouble(_protKey) ?? 120;
    _carbsGoal = prefs.getDouble(_carbsKey) ?? 250;
    _fatGoal = prefs.getDouble(_fatKey) ?? 65;
    _waterGoal = prefs.getInt(_waterGoalKey) ?? 8;
    _todayWater = prefs.getInt(_todayWaterKey()) ?? 0;
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    if (_languageCode == code) return;
    _languageCode = code;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_langKey, code);
    notifyListeners();
  }

  Future<void> setDarkMode(bool dark) async {
    if (_isDarkMode == dark) return;
    _isDarkMode = dark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkKey, dark);
    notifyListeners();
  }

  Future<void> updateGoals({
    required double calories,
    required double protein,
    required double carbs,
    required double fat,
    required int water,
  }) async {
    _calorieGoal = calories;
    _proteinGoal = protein;
    _carbsGoal = carbs;
    _fatGoal = fat;
    _waterGoal = water;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kcalKey, calories);
    await prefs.setDouble(_protKey, protein);
    await prefs.setDouble(_carbsKey, carbs);
    await prefs.setDouble(_fatKey, fat);
    await prefs.setInt(_waterGoalKey, water);
    notifyListeners();
  }

  Future<void> adjustWater(int delta) async {
    final next = (_todayWater + delta).clamp(0, 20);
    if (next == _todayWater) return;
    _todayWater = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_todayWaterKey(), next);
    notifyListeners();
  }
}
