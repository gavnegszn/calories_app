import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/app_strings.dart';
import '../../models/food_models.dart';
import '../../models/user_profile.dart';
import '../../services/daily_log_service.dart';
import '../../services/native_bridge_service.dart';
import '../../services/nutrition_service.dart';
import '../../services/sahni_database.dart';
import '../../services/tracking_service.dart';
import '../theme/sahni_theme.dart';

// ============================================================================
// 1. Weekly Meal Planner + Auto-Generated Grocery List
// ============================================================================
class WeeklyPlannerScreen extends StatefulWidget {
  final NutritionService nutritionService;
  final double calorieGoal;
  final List<String> userAllergens;
  final AppStrings strings;

  const WeeklyPlannerScreen({
    super.key,
    required this.nutritionService,
    required this.calorieGoal,
    this.userAllergens = const [],
    required this.strings,
  });

  @override
  State<WeeklyPlannerScreen> createState() => _WeeklyPlannerScreenState();
}

class _WeeklyPlannerScreenState extends State<WeeklyPlannerScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<Map<String, dynamic>> _planRows = [];
  final Set<String> _checkedGroceries = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadPlan();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    final db = await SahniDatabase.instance.database;
    final rows = await db.query('meal_plans', orderBy: 'day_of_week ASC, id ASC');
    if (rows.isEmpty) {
      await _generatePlan();
      return;
    }
    if (mounted) {
      setState(() {
        _planRows = rows;
        _loading = false;
      });
    }
  }

  Future<void> _generatePlan() async {
    setState(() => _loading = true);
    final allRaw = widget.nutritionService.allFoods;
    final safeFoods = widget.userAllergens.isEmpty
        ? allRaw
        : allRaw
            .where((f) => !f.allergens.any((a) => widget.userAllergens.contains(a)))
            .toList();
    final foods = safeFoods.isNotEmpty ? safeFoods : allRaw;
    final fruits = foods.where((f) => f.category == 'fruit').toList();
    final proteins = foods.where((f) => f.category == 'protein' || f.category == 'arabic').toList();
    final globals = foods.where((f) => f.category == 'global' || f.category == 'grain').toList();
    final pool = foods.isEmpty ? <FoodNutrition>[] : foods;

    FoodNutrition pick(List<FoodNutrition> list, int seed) {
      final src = list.isNotEmpty ? list : pool;
      return src[seed % src.length];
    }

    final db = await SahniDatabase.instance.database;
    await db.delete('meal_plans');

    final mealTargets = [
      (MealType.breakfast, widget.calorieGoal * 0.25, globals),
      (MealType.lunch, widget.calorieGoal * 0.40, proteins),
      (MealType.dinner, widget.calorieGoal * 0.25, globals),
      (MealType.snack, widget.calorieGoal * 0.10, fruits),
    ];

    for (int day = 1; day <= 7; day++) {
      for (int mIdx = 0; mIdx < mealTargets.length; mIdx++) {
        final (mt, targetKcal, srcList) = mealTargets[mIdx];
        if (pool.isEmpty) continue;
        final f = pick(srcList, day * 5 + mIdx * 3);
        final grams = f.per100g.calories > 0
            ? ((targetKcal / f.per100g.calories) * 100.0).clamp(50.0, 450.0)
            : 150.0;
        final scaled = f.per100g.scale(grams);
        await db.insert('meal_plans', {
          'day_of_week': day,
          'meal_type': mt.dbValue,
          'food_id': f.id,
          'name_ar': f.nameAr,
          'name_en': f.nameEn,
          'grams': grams.roundToDouble(),
          'calories': scaled.calories,
          'protein': scaled.protein,
          'carbs': scaled.carbs,
          'fat': scaled.fat,
        });
      }
    }

    final rows = await db.query('meal_plans', orderBy: 'day_of_week ASC, id ASC');
    if (mounted) {
      setState(() {
        _planRows = rows;
        _checkedGroceries.clear();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    final dayNamesAr = ['السبت', 'الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
    final dayNamesEn = ['Saturday', 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];

    // Aggregate grocery list across all 7 days
    final Map<String, ({String nameAr, String nameEn, double totalG})> groceries = {};
    for (final r in _planRows) {
      final fid = r['food_id'] as String;
      final g = (r['grams'] as num).toDouble();
      final prev = groceries[fid];
      groceries[fid] = (
        nameAr: r['name_ar'] as String,
        nameEn: r['name_en'] as String,
        totalG: (prev?.totalG ?? 0) + g,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAr ? 'مخطط الوجبات الأسبوعي' : 'Weekly Meal Planner'),
        actions: [
          IconButton(
            tooltip: s.isAr ? 'توليد خطة جديدة' : 'Regenerate Plan',
            onPressed: _generatePlan,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: p.primary,
          labelColor: p.primary,
          unselectedLabelColor: p.textSecondary,
          tabs: [
            Tab(text: s.isAr ? 'الخطة (7 أيام)' : '7-Day Plan'),
            Tab(text: s.isAr ? 'قائمة المشتريات (${groceries.length})' : 'Groceries (${groceries.length})'),
          ],
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: p.primary))
          : TabBarView(
              controller: _tabCtrl,
              children: [
                ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: 7,
                  itemBuilder: (_, idx) {
                    final dayNum = idx + 1;
                    final dayItems = _planRows.where((r) => (r['day_of_week'] as num).toInt() == dayNum).toList();
                    final dayKcal = dayItems.fold<double>(0, (sum, r) => sum + (r['calories'] as num).toDouble());
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                s.isAr ? dayNamesAr[idx] : dayNamesEn[idx],
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                              ),
                              Text(
                                '${dayKcal.round()} ${s.kcal}',
                                style: TextStyle(fontWeight: FontWeight.w800, color: p.primary, fontSize: 13),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...dayItems.map((r) {
                            final mt = MealType.fromDb(r['meal_type'] as String?);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 58,
                                    child: Text(
                                      mt.label(s.isAr),
                                      style: TextStyle(fontSize: 11, color: p.textSecondary, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      '${s.isAr ? r['name_ar'] : r['name_en']} (${(r['grams'] as num).round()}${s.gramShort})',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${(r['calories'] as num).round()}',
                                    style: TextStyle(fontSize: 12, color: p.accentCyan, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    );
                  },
                ),
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: groceries.entries.map((e) {
                    final checked = _checkedGroceries.contains(e.key);
                    return CheckboxListTile(
                      value: checked,
                      activeColor: p.primary,
                      title: Text(
                        s.isAr ? e.value.nameAr : e.value.nameEn,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          decoration: checked ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      subtitle: Text(
                        '${e.value.totalG.round()} ${s.gramShort}',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            _checkedGroceries.add(e.key);
                          } else {
                            _checkedGroceries.remove(e.key);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
    );
  }
}

// ============================================================================
// 2. Intermittent Fasting Timer (Strictly Blocked for <18 / Pregnant / Lactating)
// ============================================================================
class FastingTimerScreen extends StatefulWidget {
  final UserProfile profile;
  final AppStrings strings;

  const FastingTimerScreen({
    super.key,
    required this.profile,
    required this.strings,
  });

  @override
  State<FastingTimerScreen> createState() => _FastingTimerScreenState();
}

class _FastingTimerScreenState extends State<FastingTimerScreen> {
  int _targetHours = 16;
  int? _activeId;
  DateTime? _startTime;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadActive();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadActive() async {
    final db = await SahniDatabase.instance.database;
    final rows = await db.query(
      'fasting_sessions',
      where: 'completed = 0',
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isNotEmpty && mounted) {
      setState(() {
        _activeId = (rows.first['id'] as num).toInt();
        _startTime = DateTime.parse(rows.first['start_time'] as String);
        _targetHours = (rows.first['target_hours'] as num).toInt();
      });
      _startTicker();
    }
  }

  void _startTicker() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _startFasting() async {
    final now = DateTime.now();
    final db = await SahniDatabase.instance.database;
    final id = await db.insert('fasting_sessions', {
      'start_time': now.toIso8601String(),
      'target_hours': _targetHours,
      'completed': 0,
    });
    setState(() {
      _activeId = id;
      _startTime = now;
    });
    _startTicker();
  }

  Future<void> _stopFasting() async {
    if (_activeId == null) return;
    final db = await SahniDatabase.instance.database;
    await db.update(
      'fasting_sessions',
      {'end_time': DateTime.now().toIso8601String(), 'completed': 1},
      where: 'id = ?',
      whereArgs: [_activeId],
    );
    _timer?.cancel();
    setState(() {
      _activeId = null;
      _startTime = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;

    if (widget.profile.isRestrictedGroup) {
      return Scaffold(
        appBar: AppBar(title: Text(s.isAr ? 'الصيام المتقطع' : 'Intermittent Fasting')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              s.isAr
                  ? 'هذه الميزة غير متاحة لمن هم دون 18 عاماً أو أثناء الحمل والرضاعة حفاظاً على السلامة.'
                  : 'This feature is disabled for users under 18 or during pregnancy/lactation for safety.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.accentAmber, fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ),
      );
    }

    final elapsed = _startTime != null ? DateTime.now().difference(_startTime!) : Duration.zero;
    final target = Duration(hours: _targetHours);
    final progress = (elapsed.inSeconds / target.inSeconds).clamp(0.0, 1.0);
    final rem = target > elapsed ? target - elapsed : Duration.zero;
    String fmt(Duration d) {
      final h = d.inHours.toString().padLeft(2, '0');
      final m = (d.inMinutes % 60).toString().padLeft(2, '0');
      final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
      return '$h:$m:$sec';
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.isAr ? 'مؤقت الصيام المتقطع' : 'Intermittent Fasting')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                Text(
                  _startTime == null
                      ? (s.isAr ? 'جاهز للبدء' : 'Ready to Start')
                      : (s.isAr ? 'الوقت المنقضي' : 'Elapsed Time'),
                  style: TextStyle(color: p.textSecondary, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Text(
                  fmt(elapsed),
                  style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, color: p.primary),
                ),
                const SizedBox(height: 8),
                Text(
                  s.isAr ? 'المتبقي: ${fmt(rem)}' : 'Remaining: ${fmt(rem)}',
                  style: TextStyle(color: p.accentCyan, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 10,
                    backgroundColor: p.surfaceElevated,
                    valueColor: AlwaysStoppedAnimation<Color>(p.primary),
                  ),
                ),
                const SizedBox(height: 20),
                if (_startTime == null) ...[
                  SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(value: 14, label: Text('14:10')),
                      ButtonSegment(value: 16, label: Text('16:8')),
                      ButtonSegment(value: 18, label: Text('18:6')),
                    ],
                    selected: {_targetHours},
                    onSelectionChanged: (set) => setState(() => _targetHours = set.first),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _startFasting,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.primary,
                        foregroundColor: p.isDark ? p.bg : Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(s.isAr ? 'ابدأ الصيام' : 'Start Fast', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
                ] else
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _stopFasting,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.accentCoral,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      icon: const Icon(Icons.stop_rounded),
                      label: Text(s.isAr ? 'إنهاء الصيام' : 'End Fast', style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. Side-by-Side Food Comparator + Lower-Calorie Alternatives
// ============================================================================
class FoodCompareScreen extends StatefulWidget {
  final NutritionService nutritionService;
  final AppStrings strings;

  const FoodCompareScreen({
    super.key,
    required this.nutritionService,
    required this.strings,
  });

  @override
  State<FoodCompareScreen> createState() => _FoodCompareScreenState();
}

class _FoodCompareScreenState extends State<FoodCompareScreen> {
  FoodNutrition? _foodA;
  FoodNutrition? _foodB;

  @override
  void initState() {
    super.initState();
    final all = widget.nutritionService.allFoods;
    if (all.length >= 2) {
      _foodA = widget.nutritionService.getById('burger') ?? all[0];
      _foodB = widget.nutritionService.getById('fried_chicken') ?? all[1];
    }
  }

  Future<void> _pickFood(bool isFirst) async {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    String q = '';
    final picked = await showModalBottomSheet<FoodNutrition>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final items = widget.nutritionService.search(q).take(40).toList();
          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            expand: false,
            builder: (_, scroll) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: s.searchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: p.surfaceElevated,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    ),
                    onChanged: (v) => setM(() => q = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.builder(
                      controller: scroll,
                      itemCount: items.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(s.isAr ? items[i].nameAr : items[i].nameEn, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${items[i].per100g.calories.round()} ${s.kcal} / 100${s.gramShort}'),
                        onTap: () => Navigator.pop(ctx, items[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (picked != null) {
      setState(() {
        if (isFirst) {
          _foodA = picked;
        } else {
          _foodB = picked;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    final a = _foodA;
    final b = _foodB;
    final swaps = a != null ? widget.nutritionService.suggestLowerCalorieSwaps(a) : <FoodNutrition>[];

    return Scaffold(
      appBar: AppBar(title: Text(s.isAr ? 'مقارنة طعامين (لكل 100 جم)' : 'Compare Two Foods (per 100g)')),
      body: a == null || b == null
          ? const SizedBox.shrink()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickFood(true),
                        child: Text(s.isAr ? a.nameAr : a.nameEn, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text('VS', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickFood(false),
                        child: Text(s.isAr ? b.nameAr : b.nameEn, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    children: [
                      _cmpRow(p, s.kcal, a.per100g.calories, b.per100g.calories, lowerBetter: true),
                      _cmpRow(p, s.protein, a.per100g.protein, b.per100g.protein, lowerBetter: false),
                      _cmpRow(p, s.carbs, a.per100g.carbs, b.per100g.carbs, lowerBetter: true),
                      _cmpRow(p, s.fat, a.per100g.fat, b.per100g.fat, lowerBetter: true),
                      _cmpRow(p, s.isAr ? 'ألياف' : 'Fiber', a.per100g.fiber, b.per100g.fiber, lowerBetter: false, na: s.isAr ? 'غير متوفر' : 'N/A'),
                      _cmpRow(p, s.isAr ? 'سكر' : 'Sugar', a.per100g.sugar, b.per100g.sugar, lowerBetter: true, na: s.isAr ? 'غير متوفر' : 'N/A'),
                      _cmpRow(p, s.isAr ? 'صوديوم' : 'Sodium', a.per100g.sodium, b.per100g.sodium, lowerBetter: true, na: s.isAr ? 'غير متوفر' : 'N/A'),
                    ],
                  ),
                ),
                if (swaps.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    s.isAr ? 'بدائل أقل سعرات لـ ${a.nameAr}:' : 'Lower-calorie swaps for ${a.nameEn}:',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  ...swaps.map((sw) => ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        tileColor: p.surface,
                        title: Text(s.isAr ? sw.nameAr : sw.nameEn, style: const TextStyle(fontWeight: FontWeight.w700)),
                        trailing: Text(
                          '${sw.per100g.calories.round()} ${s.kcal}',
                          style: TextStyle(color: p.primary, fontWeight: FontWeight.w900),
                        ),
                      )),
                ],
              ],
            ),
    );
  }

  Widget _cmpRow(
    SahniPalette p,
    String label,
    double? va,
    double? vb, {
    required bool lowerBetter,
    String na = 'N/A',
  }) {
    final aWin = va != null && vb != null && (lowerBetter ? va < vb : va > vb);
    final bWin = va != null && vb != null && (lowerBetter ? vb < va : vb > va);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              va != null ? va.toStringAsFixed(1) : na,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w900, color: aWin ? p.primary : p.textPrimary),
            ),
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textSecondary, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Text(
              vb != null ? vb.toStringAsFixed(1) : na,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w900, color: bWin ? p.primary : p.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 4. Body Measurements Tracker + Chart
// ============================================================================
class BodyMeasurementsScreen extends StatefulWidget {
  final TrackingService trackingService;
  final AppStrings strings;

  const BodyMeasurementsScreen({
    super.key,
    required this.trackingService,
    required this.strings,
  });

  @override
  State<BodyMeasurementsScreen> createState() => _BodyMeasurementsScreenState();
}

class _BodyMeasurementsScreenState extends State<BodyMeasurementsScreen> {
  List<BodyMeasurementEntry> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await widget.trackingService.getMeasurements();
    if (mounted) setState(() => _items = list);
  }

  Future<void> _addDialog() async {
    final s = widget.strings;
    final waist = TextEditingController();
    final chest = TextEditingController();
    final hip = TextEditingController();
    final arm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.isAr ? 'تسجيل قياسات الجسم (سم)' : 'Log Body Measurements (cm)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: waist, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.isAr ? 'الخصر (سم)' : 'Waist (cm)')),
            TextField(controller: chest, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.isAr ? 'الصدر (سم)' : 'Chest (cm)')),
            TextField(controller: hip, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.isAr ? 'الأرداف (سم)' : 'Hip (cm)')),
            TextField(controller: arm, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.isAr ? 'الذراع (سم)' : 'Arm (cm)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.isAr ? 'إلغاء' : 'Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.save)),
        ],
      ),
    );
    if (ok == true) {
      final w = double.tryParse(waist.text);
      final c = double.tryParse(chest.text);
      final h = double.tryParse(hip.text);
      final a = double.tryParse(arm.text);
      if (w != null || c != null || h != null || a != null) {
        await widget.trackingService.addMeasurement(waistCm: w, chestCm: c, hipCm: h, armCm: a);
        await _load();
      }
    }
    waist.dispose();
    chest.dispose();
    hip.dispose();
    arm.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    final waistPoints = _items.where((e) => e.waistCm != null).map((e) => e.waistCm!).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAr ? 'قياسات الجسم' : 'Body Measurements'),
        actions: [IconButton(onPressed: _addDialog, icon: const Icon(Icons.add_rounded))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (waistPoints.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.isAr ? 'منحنى محيط الخصر (سم)' : 'Waist Trend (cm)',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 110,
                    width: double.infinity,
                    child: CustomPaint(painter: _SimpleLinePainter(values: waistPoints, palette: p)),
                  ),
                ],
              ),
            ),
          if (_items.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(s.isAr ? 'اضغط + لتسجيل أول قياس' : 'Tap + to log your first measurement', style: TextStyle(color: p.textSecondary)),
              ),
            )
          else
            ..._items.reversed.map((m) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.dateKey, style: TextStyle(fontWeight: FontWeight.w800, color: p.primary, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        '${s.isAr ? "خصر" : "Waist"}: ${m.waistCm ?? "-"}  •  ${s.isAr ? "صدر" : "Chest"}: ${m.chestCm ?? "-"}  •  ${s.isAr ? "أرداف" : "Hip"}: ${m.hipCm ?? "-"}  •  ${s.isAr ? "ذراع" : "Arm"}: ${m.armCm ?? "-"}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                )),
        ],
      ),
    );
  }
}

class _SimpleLinePainter extends CustomPainter {
  final List<double> values;
  final SahniPalette palette;
  _SimpleLinePainter({required this.values, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final minV = values.reduce(math.min) - 1;
    final maxV = values.reduce(math.max) + 1;
    final span = math.max(1.0, maxV - minV);
    final lp = Paint()
      ..color = palette.accentCyan
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    final dp = Paint()..color = palette.primary;
    final path = Path();
    for (int i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : 12 + (i / (values.length - 1)) * (size.width - 24);
      final y = size.height - 12 - ((values[i] - minV) / span) * (size.height - 24);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 4.5, dp);
    }
    if (values.length > 1) canvas.drawPath(path, lp);
  }

  @override
  bool shouldRepaint(covariant _SimpleLinePainter old) => old.values != values;
}

// ============================================================================
// 5. Meal Photo Album
// ============================================================================
class MealAlbumScreen extends StatefulWidget {
  final AppStrings strings;
  const MealAlbumScreen({super.key, required this.strings});

  @override
  State<MealAlbumScreen> createState() => _MealAlbumScreenState();
}

class _MealAlbumScreenState extends State<MealAlbumScreen> {
  List<MealLogEntry> _photoMeals = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = await SahniDatabase.instance.database;
    final rows = await db.query(
      'meal_logs',
      where: 'image_path IS NOT NULL AND image_path != ""',
      orderBy: 'timestamp DESC',
      limit: 60,
    );
    if (mounted) {
      setState(() => _photoMeals = rows.map(MealLogEntry.fromDbMap).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    return Scaffold(
      appBar: AppBar(title: Text(s.isAr ? 'ألبوم صور الوجبات' : 'Meal Photo Album')),
      body: _photoMeals.isEmpty
          ? Center(
              child: Text(
                s.isAr ? 'صوّر وجباتك لتظهر تلقائياً في الألبوم' : 'Snap meals to build your photo album',
                style: TextStyle(color: p.textSecondary),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(14),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.9,
              ),
              itemCount: _photoMeals.length,
              itemBuilder: (_, i) {
                final m = _photoMeals[i];
                final f = File(m.imagePath!);
                return Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: f.existsSync()
                            ? Image.file(f, width: double.infinity, fit: BoxFit.cover)
                            : Container(
                                color: p.surfaceElevated,
                                child: const Center(child: Icon(Icons.broken_image_rounded)),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.isAr ? m.nameAr : m.nameEn,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                            Text(
                              '${m.calories.round()} ${s.kcal} • ${m.dateKey}',
                              style: TextStyle(fontSize: 10, color: p.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

// ============================================================================
// 6. Weekly Badges, Challenges & Shareable PNG Weekly Report
// ============================================================================
class BadgesAndReportScreen extends StatefulWidget {
  final DailyLogService logService;
  final double calorieGoal;
  final double proteinGoal;
  final int waterGoal;
  final AppStrings strings;

  const BadgesAndReportScreen({
    super.key,
    required this.logService,
    required this.calorieGoal,
    required this.proteinGoal,
    required this.waterGoal,
    required this.strings,
  });

  @override
  State<BadgesAndReportScreen> createState() => _BadgesAndReportScreenState();
}

class _BadgesAndReportScreenState extends State<BadgesAndReportScreen> {
  final _reportKey = GlobalKey();
  List<DayCalorieSummary> _days = [];
  int _streak = 0;
  int _waterGoodDays = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final days = await widget.logService.getLast7DaysSummary();
    final streak = await widget.logService.getLoggingStreak();
    int wGood = 0;
    for (final d in days) {
      final w = await widget.logService.getWaterForDate(d.date);
      if (w >= widget.waterGoal) wGood++;
    }
    if (mounted) {
      setState(() {
        _days = days;
        _streak = streak;
        _waterGoodDays = wGood;
        _loading = false;
      });
    }
  }

  Future<void> _shareReportPng() async {
    try {
      final boundary = _reportKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/sahni_weekly_report.png');
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await NativeBridgeService.shareFile(
        filePath: file.path,
        mimeType: 'image/png',
        title: 'Sahni Weekly Report',
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    if (_loading) {
      return Scaffold(body: Center(child: CircularProgressIndicator(color: p.primary)));
    }

    final activeDays = _days.where((d) => d.mealCount > 0).length;
    final avgKcal = activeDays > 0
        ? _days.fold<double>(0, (sum, d) => sum + d.calories) / activeDays
        : 0.0;
    final proteinDays = _days.where((d) => d.protein >= widget.proteinGoal * 0.85).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAr ? 'الأوسمة والتقرير الأسبوعي' : 'Badges & Weekly Report'),
        actions: [
          IconButton(
            tooltip: s.isAr ? 'مشاركة التقرير كصورة PNG' : 'Share Report PNG',
            onPressed: _shareReportPng,
            icon: const Icon(Icons.share_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          RepaintBoundary(
            key: _reportKey,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [p.primary.withValues(alpha: 0.18), p.surface],
                ),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: p.primary.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.eco_rounded, color: p.primary),
                      const SizedBox(width: 8),
                      Text(
                        s.isAr ? 'تقرير صحني الأسبوعي' : 'Sahni Weekly Report',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    s.isAr
                        ? 'متوسط السعرات: ${avgKcal.round()} سعرة/يوم  •  أيام التسجيل: $activeDays / 7  •  السلسلة: $_streak يوم'
                        : 'Avg: ${avgKcal.round()} kcal/day • Active: $activeDays/7 • Streak: $_streak d',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  _challengeTile(p, s.isAr ? 'تحدي الالتزام بالتسجيل' : 'Logging Consistency', activeDays, 7, p.primary),
                  const SizedBox(height: 8),
                  _challengeTile(p, s.isAr ? 'تحدي البروتين الأسبوعي' : 'Weekly Protein Goal', proteinDays, 5, p.accentCyan),
                  const SizedBox(height: 8),
                  _challengeTile(p, s.isAr ? 'تحدي شرب الماء' : 'Weekly Hydration', _waterGoodDays, 5, p.accentAmber),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _shareReportPng,
              style: ElevatedButton.styleFrom(
                backgroundColor: p.primary,
                foregroundColor: p.isDark ? p.bg : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
              icon: const Icon(Icons.share_rounded),
              label: Text(
                s.isAr ? 'مشاركة التقرير الأسبوعي كصورة' : 'Share Weekly Report Image',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _challengeTile(SahniPalette p, String title, int val, int goal, Color c) {
    final unlocked = val >= goal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(unlocked ? Icons.emoji_events_rounded : Icons.flag_rounded, size: 17, color: unlocked ? c : p.textSecondary),
            const SizedBox(width: 6),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            Text('$val / $goal', style: TextStyle(fontWeight: FontWeight.w800, color: c, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: (val / goal).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: p.surfaceElevated,
            valueColor: AlwaysStoppedAnimation<Color>(c),
          ),
        ),
      ],
    );
  }
}
