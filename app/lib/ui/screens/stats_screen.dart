import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../models/user_profile.dart';
import '../../services/daily_log_service.dart';
import '../../services/nutrition_service.dart';
import '../../services/tracking_service.dart';
import '../theme/sahni_theme.dart';
import '../widgets/allergen_guard.dart';
import 'pro_tools_screens.dart';

class StatsScreen extends StatefulWidget {
  final DailyLogService logService;
  final TrackingService trackingService;
  final NutritionService nutritionService;
  final double calorieGoal;
  final double proteinGoal;
  final int waterGoal;
  final AppStrings strings;
  final Future<void> Function() onDataChanged;

  const StatsScreen({
    super.key,
    required this.logService,
    required this.trackingService,
    required this.nutritionService,
    required this.calorieGoal,
    required this.proteinGoal,
    required this.waterGoal,
    required this.strings,
    required this.onDataChanged,
  });

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  int _windowDays = 7; // 7 (weekly) or 30 (monthly)
  bool _loading = true;
  int _streak = 0;
  UserProfile _profile = const UserProfile();
  List<DayCalorieSummary> _history = [];
  List<WeightEntry> _weights = [];
  List<ExerciseEntry> _todayExercises = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final hist = await widget.logService.getLastNDaysSummary(_windowDays);
    final streak = await widget.logService.getLoggingStreak();
    final weights = await widget.trackingService.getWeightHistory();
    final ex = await widget.trackingService.getExercisesForDate(DateTime.now());
    final prof = await widget.logService.getProfile();
    if (!mounted) return;
    setState(() {
      _history = hist;
      _streak = streak;
      _weights = weights;
      _todayExercises = ex;
      _profile = prof;
      _loading = false;
    });
  }

  Future<void> _addWeightDialog() async {
    final s = widget.strings;
    final ctrl = TextEditingController(
      text: _weights.isNotEmpty ? _weights.last.weightKg.toStringAsFixed(1) : '70.0',
    );
    final ok = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.isAr ? 'تسجيل الوزن اليوم' : 'Log Today\'s Weight'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: s.isAr ? 'كجم' : 'kg'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.isAr ? 'إلغاء' : 'Cancel')),
          ElevatedButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text);
              if (v != null && v >= 20 && v <= 300) Navigator.pop(ctx, v);
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (ok != null) {
      await widget.trackingService.addWeight(ok);
      await _load();
    }
  }

  Future<void> _addExerciseDialog() async {
    final s = widget.strings;
    final presets = [
      ('مشي سريع', 'Brisk Walking', 4.5), // kcal/min approx
      ('جري', 'Running', 10.0),
      ('تمارين مقاومة / جيم', 'Strength Training', 6.0),
      ('كرة قدم', 'Football', 8.5),
      ('سباحة', 'Swimming', 8.0),
      ('دراجة', 'Cycling', 7.5),
    ];
    int selectedIdx = 0;
    final durCtrl = TextEditingController(text: '30');
    final kcalCtrl = TextEditingController(text: '135');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.isAr ? 'تسجيل نشاط رياضي' : 'Log Exercise'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: selectedIdx,
                items: List.generate(
                  presets.length,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(s.isAr ? presets[i].$1 : presets[i].$2),
                  ),
                ),
                onChanged: (v) {
                  if (v == null) return;
                  final mins = int.tryParse(durCtrl.text) ?? 30;
                  setD(() {
                    selectedIdx = v;
                    kcalCtrl.text = (mins * presets[v].$3).round().toString();
                  });
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: durCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: s.isAr ? 'المدة (دقيقة)' : 'Minutes'),
                      onChanged: (v) {
                        final mins = int.tryParse(v) ?? 0;
                        kcalCtrl.text = (mins * presets[selectedIdx].$3).round().toString();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: kcalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: s.isAr ? 'سعرات محروقة' : 'Burned kcal'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.isAr ? 'إلغاء' : 'Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.save)),
          ],
        ),
      ),
    );

    if (saved == true) {
      final mins = (int.tryParse(durCtrl.text) ?? 30).clamp(1, 480);
      final kcal = (double.tryParse(kcalCtrl.text) ?? 100.0).clamp(1.0, 4000.0).toDouble();
      await widget.trackingService.addExercise(
        nameAr: presets[selectedIdx].$1,
        nameEn: presets[selectedIdx].$2,
        durationMin: mins,
        caloriesBurned: kcal,
      );
      await _load();
      await widget.onDataChanged();
    }
    durCtrl.dispose();
    kcalCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;

    if (_loading) {
      return Center(child: CircularProgressIndicator(color: p.primary));
    }

    final activeDays = _history.where((d) => d.mealCount > 0).toList();
    final avgKcal = activeDays.isNotEmpty
        ? activeDays.fold<double>(0, (sum, d) => sum + d.calories) / activeDays.length
        : 0.0;

    // Goal adherence %: active days within +/- 15% of daily calorie goal
    final adherentDays = activeDays.where((d) {
      final low = widget.calorieGoal * 0.85;
      final high = widget.calorieGoal * 1.15;
      return d.calories >= low && d.calories <= high;
    }).length;
    final adherencePct = activeDays.isEmpty ? 0 : ((adherentDays / activeDays.length) * 100).round();

    final maxBar = math.max(
      widget.calorieGoal,
      _history.fold<double>(500, (m, d) => math.max(m, d.calories)),
    );
    final todayBurned = _todayExercises.fold<double>(0, (sum, e) => sum + e.caloriesBurned);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 125),
        children: [
          // Weekly / Monthly Toggle
          Row(
            children: [
              Expanded(
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 7, label: Text(s.isAr ? 'أسبوعي (7 أيام)' : 'Weekly (7d)')),
                    ButtonSegment(value: 30, label: Text(s.isAr ? 'شهري (30 يوماً)' : 'Monthly (30d)')),
                  ],
                  selected: {_windowDays},
                  onSelectionChanged: (set) {
                    setState(() => _windowDays = set.first);
                    _load();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // KPI Cards: Streak, Adherence %, Avg Kcal
          Row(
            children: [
              Expanded(
                child: _statCard(
                  p,
                  s.isAr ? 'سلسلة الالتزام' : 'Streak',
                  '$_streak',
                  s.isAr ? 'أيام' : 'days',
                  p.accentAmber,
                  Icons.local_fire_department_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statCard(
                  p,
                  s.isAr ? 'نسبة الالتزام' : 'Adherence',
                  '$adherencePct%',
                  '${activeDays.length}/$_windowDays',
                  p.primary,
                  Icons.verified_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _statCard(
                  p,
                  s.avgDailyKcal,
                  avgKcal.round().toString(),
                  s.kcal,
                  p.accentCyan,
                  Icons.insights_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Calorie Trend Chart (7d or 30d)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _windowDays == 7
                      ? s.statsTitle
                      : (s.isAr ? 'تطور السعرات — آخر 30 يوماً' : '30-Day Calorie Trend'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 150,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: _history.map((day) {
                      final ratio = (day.calories / maxBar).clamp(0.04, 1.0);
                      final isToday = day == _history.last;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: _windowDays == 7 ? 4 : 1),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: ratio,
                                    child: Container(
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: isToday
                                              ? [p.primary, p.accentCyan]
                                              : [
                                                  p.primary.withValues(alpha: 0.55),
                                                  p.primary.withValues(alpha: 0.25),
                                                ],
                                        ),
                                        borderRadius: BorderRadius.circular(_windowDays == 7 ? 8 : 3),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (_windowDays == 7) ...[
                                const SizedBox(height: 6),
                                Text(
                                  '${day.date.day}/${day.date.month}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: isToday ? FontWeight.w900 : FontWeight.w600,
                                    color: isToday ? p.primary : p.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Weight Progress Card + CustomPainter Chart
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.monitor_weight_rounded, color: p.accentCyan, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.isAr ? 'تتبع الوزن' : 'Weight Progress',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _addWeightDialog,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(s.isAr ? 'تسجيل وزن' : 'Log Weight'),
                    ),
                  ],
                ),
                if (_weights.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        s.isAr ? 'سجّل وزنك لمتابعة منحنى التقدم' : 'Log your weight to see your trend chart',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ),
                  )
                else ...[
                  Text(
                    '${_weights.last.weightKg.toStringAsFixed(1)} ${s.isAr ? "كجم" : "kg"}'
                    '${_weights.length > 1 ? " (${(_weights.last.weightKg - _weights.first.weightKg) >= 0 ? "+" : ""}${(_weights.last.weightKg - _weights.first.weightKg).toStringAsFixed(1)})" : ""}',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.primary),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 120,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _WeightLinePainter(entries: _weights, palette: p),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Manual Exercise Logger Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.fitness_center_rounded, color: p.accentAmber, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.isAr ? 'النشاط الرياضي اليوم' : 'Today\'s Exercise',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          Text(
                            s.isAr
                                ? 'المحروق: ${todayBurned.round()} سعرة'
                                : 'Burned: ${todayBurned.round()} kcal',
                            style: TextStyle(fontSize: 11, color: p.accentAmber, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _addExerciseDialog,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(s.isAr ? 'إضافة تمرين' : 'Add'),
                    ),
                  ],
                ),
                if (_todayExercises.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ..._todayExercises.map((ex) => Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: p.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${s.isAr ? ex.nameAr : ex.nameEn} • ${ex.durationMin} ${s.isAr ? "د" : "m"}',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                              ),
                            ),
                            Text(
                              '-${ex.caloriesBurned.round()} ${s.kcal}',
                              style: TextStyle(fontWeight: FontWeight.w900, color: p.accentAmber, fontSize: 13),
                            ),
                            IconButton(
                              onPressed: () async {
                                if (ex.id != null) {
                                  final ok = await AllergenGuard.confirmDelete(
                                    context,
                                    isAr: s.isAr,
                                    titleAr: 'حذف التمرين؟',
                                    titleEn: 'Delete Exercise?',
                                    messageAr: 'هل أنت متأكد من حذف تمرين "${ex.nameAr}"؟',
                                    messageEn: 'Are you sure you want to delete "${ex.nameEn}"?',
                                  );
                                  if (!ok) return;
                                  await widget.trackingService.deleteExercise(ex.id!);
                                  await _load();
                                  await widget.onDataChanged();
                                }
                              },
                              icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.accentCoral),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Pro Nutrition Tools Hub (Planner, Fasting [adults only], Compare, Measurements, Album, Badges/Report)
          Text(
            s.isAr ? 'أدوات وجبتي المتقدمة' : 'Wajbati Pro Tools',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.85,
            children: [
              _toolTile(
                p,
                Icons.calendar_view_week_rounded,
                p.primary,
                s.isAr ? 'مخطط وجبات ومشتريات' : 'Meal Plan & Groceries',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WeeklyPlannerScreen(
                      nutritionService: widget.nutritionService,
                      calorieGoal: widget.calorieGoal,
                      userAllergens: _profile.allergens,
                      strings: s,
                    ),
                  ),
                ),
              ),
              _toolTile(
                p,
                Icons.compare_arrows_rounded,
                p.accentCyan,
                s.isAr ? 'مقارنة طعامين' : 'Compare Foods',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => FoodCompareScreen(
                      nutritionService: widget.nutritionService,
                      strings: s,
                    ),
                  ),
                ),
              ),
              _toolTile(
                p,
                Icons.emoji_events_rounded,
                p.accentAmber,
                s.isAr ? 'أوسمة وتقرير أسبوعي' : 'Badges & Report PNG',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BadgesAndReportScreen(
                      logService: widget.logService,
                      calorieGoal: widget.calorieGoal,
                      proteinGoal: widget.proteinGoal,
                      waterGoal: widget.waterGoal,
                      strings: s,
                    ),
                  ),
                ),
              ),
              _toolTile(
                p,
                Icons.straighten_rounded,
                p.accentCoral,
                s.isAr ? 'قياسات الجسم' : 'Body Measurements',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BodyMeasurementsScreen(
                      trackingService: widget.trackingService,
                      strings: s,
                    ),
                  ),
                ),
              ),
              _toolTile(
                p,
                Icons.photo_album_rounded,
                p.primary,
                s.isAr ? 'ألبوم صور الوجبات' : 'Meal Photo Album',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => MealAlbumScreen(strings: s)),
                ),
              ),
              if (!_profile.isRestrictedGroup)
                _toolTile(
                  p,
                  Icons.timer_rounded,
                  p.accentCyan,
                  s.isAr ? 'مؤقت الصيام المتقطع' : 'Fasting Timer',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FastingTimerScreen(profile: _profile, strings: s),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toolTile(
    SahniPalette p,
    IconData icon,
    Color color,
    String title,
    VoidCallback onTap,
  ) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statCard(
    SahniPalette p,
    String title,
    String value,
    String sub,
    Color color,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: p.textPrimary)),
          Text(sub, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(title, style: TextStyle(fontSize: 11, color: p.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class _WeightLinePainter extends CustomPainter {
  final List<WeightEntry> entries;
  final SahniPalette palette;

  _WeightLinePainter({required this.entries, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.isEmpty) return;
    final minW = entries.map((e) => e.weightKg).reduce(math.min) - 1.0;
    final maxW = entries.map((e) => e.weightKg).reduce(math.max) + 1.0;
    final span = math.max(1.0, maxW - minW);

    final linePaint = Paint()
      ..color = palette.primary
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final dotPaint = Paint()..color = palette.accentCyan;
    final path = Path();

    for (int i = 0; i < entries.length; i++) {
      final x = entries.length == 1
          ? size.width / 2
          : 12 + (i / (entries.length - 1)) * (size.width - 24);
      final y = size.height - 12 - ((entries[i].weightKg - minW) / span) * (size.height - 24);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      canvas.drawCircle(Offset(x, y), 4.5, dotPaint);
    }
    if (entries.length > 1) {
      canvas.drawPath(path, linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _WeightLinePainter old) => old.entries != entries;
}
