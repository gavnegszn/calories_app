import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_strings.dart';
import '../../models/food_models.dart';
import '../../services/app_settings_service.dart';
import '../../services/daily_log_service.dart';
import '../../services/food_classifier_service.dart';
import '../../services/native_bridge_service.dart';
import '../../services/nutrition_service.dart';
import '../../services/tracking_service.dart';
import '../theme/sahni_theme.dart';
import '../widgets/allergen_guard.dart';
import '../widgets/calorie_ring.dart';
import 'crop_box_screen.dart';
import 'food_catalog_screen.dart';
import 'scan_result_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppSettingsService settings;

  const HomeScreen({super.key, required this.settings});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _classifier = FoodClassifierService();
  final _nutrition = NutritionService();
  final _logService = DailyLogService();
  final _trackingService = TrackingService();
  final _picker = ImagePicker();

  int _tabIndex = 0;
  bool _loading = true;
  bool _scanning = false;
  DateTime _selectedDate = DateTime.now();
  int _selectedDateWater = 0;
  int _streak = 0;
  double _selectedBurnedKcal = 0;
  List<String> _userAllergens = [];
  List<MealLogEntry> _entries = [];

  bool get _isSelectedToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  @override
  void initState() {
    super.initState();
    _initServices();
  }

  Future<void> _initServices() async {
    await Future.wait([
      _nutrition.load(),
      _classifier.load(),
    ]);
    await _refreshLogs();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _refreshLogs() async {
    final entries = await _logService.getEntriesForDate(_selectedDate);
    final water = await _logService.getWaterForDate(_selectedDate);
    final streak = await _logService.getLoggingStreak();
    final ex = await _trackingService.getExercisesForDate(_selectedDate);
    final burned = ex.fold<double>(0, (s, e) => s + e.caloriesBurned);
    final prof = await _logService.getProfile();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _selectedDateWater = water;
      _streak = streak;
      _selectedBurnedKcal = burned;
      _userAllergens = prof.allergens;
    });
    if (_isSelectedToday) {
      final consumed = entries.fold<double>(0, (s, e) => s + e.calories).round();
      NativeBridgeService.updateHomeWidget(
        consumedKcal: consumed,
        goalKcal: widget.settings.calorieGoal.round(),
        waterCups: water,
        waterGoal: widget.settings.waterGoal,
      );
    }
  }

  Future<void> _selectDate(DateTime dt) async {
    setState(() => _selectedDate = DateTime(dt.year, dt.month, dt.day));
    await _refreshLogs();
  }

  Future<void> _pickCalendarDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
    );
    if (picked != null) {
      await _selectDate(picked);
    }
  }

  Future<void> _adjustSelectedWater(int delta) async {
    final next = (_selectedDateWater + delta).clamp(0, 25);
    await _logService.setWaterForDate(_selectedDate, next);
    if (!mounted) return;
    setState(() => _selectedDateWater = next);
  }

  @override
  void dispose() {
    _classifier.dispose();
    super.dispose();
  }

  Future<void> _openScanSheet({MealType? presetMealType}) async {
    final p = SahniPalette.of(context);
    final s = AppStrings(widget.settings.isArabic);

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 16),
              _scanActionTile(
                p,
                icon: Icons.camera_alt_rounded,
                color: p.primary,
                title: s.takePhoto,
                subtitle: s.takePhotoSub,
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              const SizedBox(height: 10),
              _scanActionTile(
                p,
                icon: Icons.photo_library_rounded,
                color: p.accentCyan,
                title: s.pickGallery,
                subtitle: s.pickGallerySub,
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
              const SizedBox(height: 10),
              _scanActionTile(
                p,
                icon: Icons.restaurant_menu_rounded,
                color: p.accentAmber,
                title: s.addManual,
                subtitle: s.searchHint,
                onTap: () => Navigator.pop(ctx, 'manual'),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'camera') {
      await _scanFood(ImageSource.camera, presetMealType: presetMealType);
    } else if (action == 'gallery') {
      await _scanFood(ImageSource.gallery, presetMealType: presetMealType);
    } else if (action == 'manual') {
      setState(() => _tabIndex = 2);
    }
  }

  Widget _scanActionTile(
    SahniPalette p, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded, size: 15, color: p.textSecondary),
          ],
        ),
      ),
    );
  }

  Future<void> _scanFood(ImageSource source, {MealType? presetMealType}) async {
    if (_scanning) return;
    final s = AppStrings(widget.settings.isArabic);
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 90,
      );
      if (file == null) return;

      final rawBytes = await file.readAsBytes();
      if (!mounted) return;

      // Phase 6: Interactive user crop box + Single Dish (v2) / Multi-Item (v4) selector
      final cropRes = await Navigator.of(context).push<CropBoxResult>(
        MaterialPageRoute(
          builder: (_) => CropBoxScreen(
            imageBytes: rawBytes,
            strings: s,
          ),
        ),
      );
      if (cropRes == null || !mounted) return;

      setState(() => _scanning = true);
      final result = await _classifier.classifyBytes(
        cropRes.croppedBytes,
        mode: cropRes.mode,
      );
      if (!mounted) return;
      setState(() => _scanning = false);

      final entries = await Navigator.of(context).push<List<MealLogEntry>>(
        MaterialPageRoute(
          builder: (_) => ScanResultScreen(
            imageBytes: cropRes.croppedBytes,
            classification: result,
            nutritionService: _nutrition,
            strings: s,
            targetDate: _selectedDate,
            initialMealType: presetMealType,
            userAllergens: _userAllergens,
          ),
        ),
      );
      if (entries != null && entries.isNotEmpty) {
        await _addEntries(entries);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${s.isAr ? "تعذّر تحليل الصورة" : "Failed to analyze"}: $e')),
      );
    }
  }

  Future<void> _addEntries(List<MealLogEntry> entries) async {
    double sumKcal = 0;
    final targetKey = MealLogEntry.formatDateKey(_selectedDate);
    for (final e in entries) {
      final fixed = e.copyWith(dateKey: targetKey);
      await _logService.addEntry(fixed);
      sumKcal += fixed.calories;
    }
    await _refreshLogs();
    if (!mounted) return;
    final s = AppStrings(widget.settings.isArabic);
    final label = entries.length == 1
        ? (s.isAr ? entries.first.nameAr : entries.first.nameEn)
        : (s.isAr ? '${entries.length} أصناف' : '${entries.length} items');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          s.isAr
              ? 'تمت إضافة $label (${sumKcal.round()} سعرة)'
              : 'Logged $label (${sumKcal.round()} kcal)',
        ),
      ),
    );
  }

  Future<void> _editLoggedMeal(MealLogEntry entry) async {
    final p = SahniPalette.of(context);
    final isAr = widget.settings.isArabic;
    final s = AppStrings(isAr);
    double grams = entry.grams;
    MealType mealType = entry.mealType;
    final ctrl = TextEditingController(text: grams.round().toString());

    final updated = await showModalBottomSheet<MealLogEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final preview = entry.rescaledToGrams(grams, newMealType: mealType);
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${isAr ? "تعديل:" : "Edit:"} ${isAr ? entry.nameAr : entry.nameEn}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: MealType.values.map((mt) {
                      final active = mealType == mt;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () => setModalState(() => mealType = mt),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: active ? p.primary.withValues(alpha: 0.16) : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: active ? p.primary : Colors.transparent),
                            ),
                            child: Text(
                              mt.label(isAr),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: active ? p.primary : p.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      IconButton.filledTonal(
                        onPressed: () {
                          final next = (grams - 25).clamp(10.0, 2000.0);
                          setModalState(() {
                            grams = next;
                            ctrl.text = next.round().toString();
                          });
                        },
                        icon: const Icon(Icons.remove_rounded),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: ctrl,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          decoration: InputDecoration(
                            suffixText: s.gramShort,
                            filled: true,
                            fillColor: p.surfaceElevated,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onChanged: (v) {
                            final parsed = double.tryParse(v);
                            if (parsed != null && parsed >= 5 && parsed <= 2500) {
                              setModalState(() => grams = parsed);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        onPressed: () {
                          final next = (grams + 25).clamp(10.0, 2000.0);
                          setModalState(() {
                            grams = next;
                            ctrl.text = next.round().toString();
                          });
                        },
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        Text('${preview.calories.round()} ${s.kcal}', style: TextStyle(fontWeight: FontWeight.w900, color: p.primary)),
                        Text('${s.protein} ${preview.protein.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12)),
                        Text('${s.carbs} ${preview.carbs.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12)),
                        Text('${s.fat} ${preview.fat.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => Navigator.pop(ctx, preview),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: p.primary,
                        foregroundColor: p.isDark ? p.bg : Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(s.save, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    ctrl.dispose();

    if (updated != null) {
      await _logService.updateEntry(updated);
      await _refreshLogs();
    }
  }

  Future<void> _deleteEntry(String id) async {
    await _logService.removeEntry(id);
    await _refreshLogs();
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = AppStrings(widget.settings.isArabic);

    final totalKcal = _entries.fold<double>(0, (sum, e) => sum + e.calories);
    final totalProt = _entries.fold<double>(0, (sum, e) => sum + e.protein);
    final totalCarbs = _entries.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalFat = _entries.fold<double>(0, (sum, e) => sum + e.fat);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.primary, p.accentCyan],
                ),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                Icons.eco_rounded,
                color: p.isDark ? p.bg : Colors.white,
                size: 21,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.appName,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, height: 1.1),
                  ),
                  Text(
                    s.offlineBadge,
                    style: TextStyle(fontSize: 11, color: p.primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: widget.settings.isDarkMode ? s.lightMode : s.darkMode,
            onPressed: () => widget.settings.setDarkMode(!widget.settings.isDarkMode),
            icon: Icon(
              widget.settings.isDarkMode
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: p.primary))
          : Stack(
              children: [
                IndexedStack(
                  index: _tabIndex,
                  children: [
                    _buildDashboard(p, s, totalKcal, totalProt, totalCarbs, totalFat),
                    StatsScreen(
                      logService: _logService,
                      trackingService: _trackingService,
                      nutritionService: _nutrition,
                      calorieGoal: widget.settings.calorieGoal,
                      proteinGoal: widget.settings.proteinGoal,
                      waterGoal: widget.settings.waterGoal,
                      strings: s,
                      onDataChanged: _refreshLogs,
                    ),
                    FoodCatalogScreen(
                      nutritionService: _nutrition,
                      logService: _logService,
                      targetDate: _selectedDate,
                      strings: s,
                      userAllergens: _userAllergens,
                      onAddEntries: _addEntries,
                      onRefreshAll: _refreshLogs,
                    ),
                    SettingsScreen(
                      settings: widget.settings,
                      logService: _logService,
                      onDataChanged: _refreshLogs,
                    ),
                  ],
                ),
                if (_scanning)
                  Container(
                    color: p.bg.withValues(alpha: 0.82),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: p.primary),
                            const SizedBox(height: 16),
                            Text(
                              s.analyzing,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Balanced 2027 Floating Glass Navigation Bar
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Container(
                    height: 68,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: p.surface.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: p.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: p.isDark ? 0.48 : 0.12),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(child: _dockTab(p, 0, Icons.dashboard_rounded, s.tabToday)),
                        Expanded(child: _dockTab(p, 1, Icons.bar_chart_rounded, s.tabStats)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: GestureDetector(
                            onTap: () => _openScanSheet(),
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [p.primary, p.accentCyan],
                                ),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: p.primary.withValues(alpha: 0.42),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.center_focus_strong_rounded,
                                size: 26,
                                color: p.isDark ? p.bg : Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Expanded(child: _dockTab(p, 2, Icons.restaurant_menu_rounded, s.tabCatalog)),
                        Expanded(child: _dockTab(p, 3, Icons.settings_rounded, s.tabSettings)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _dockTab(SahniPalette p, int idx, IconData icon, String label) {
    final active = _tabIndex == idx;
    return InkWell(
      onTap: () => setState(() => _tabIndex = idx),
      borderRadius: BorderRadius.circular(18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 21, color: active ? p.primary : p.textSecondary),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? p.primary : p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(
    SahniPalette p,
    AppStrings s,
    double totalKcal,
    double totalProt,
    double totalCarbs,
    double totalFat,
  ) {
    final waterGoal = widget.settings.waterGoal;
    final dateLabel = _isSelectedToday
        ? (s.isAr ? 'اليوم' : 'Today')
        : DateFormat('yyyy-MM-dd').format(_selectedDate);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 125),
      children: [
        // Calendar Date Navigation Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () => _selectDate(_selectedDate.subtract(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_left_rounded),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _pickCalendarDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.calendar_month_rounded, size: 17, color: p.primary),
                        const SizedBox(width: 8),
                        Text(
                          dateLabel,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!_isSelectedToday)
                TextButton(
                  onPressed: () => _selectDate(DateTime.now()),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: Text(s.tabToday, style: TextStyle(color: p.primary, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              IconButton(
                onPressed: _isSelectedToday
                    ? null
                    : () => _selectDate(_selectedDate.add(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_right_rounded),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),

        // 2027 Ambient Aura Hero Summary Card
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.45),
              radius: 1.25,
              colors: [
                p.primary.withValues(alpha: p.isDark ? 0.13 : 0.08),
                p.surface,
              ],
            ),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: p.accentAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.local_fire_department_rounded, size: 15, color: p.accentAmber),
                        const SizedBox(width: 4),
                        Text(
                          s.isAr ? 'سلسلة $_streak يوم' : '$_streak-day streak',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.accentAmber),
                        ),
                      ],
                    ),
                  ),
                  if (_selectedBurnedKcal > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.accentCyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        s.isAr
                            ? 'نشاط -${_selectedBurnedKcal.round()} سعرة'
                            : 'Active -${_selectedBurnedKcal.round()} kcal',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: p.accentCyan),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              CalorieRing(
                consumed: totalKcal,
                goal: widget.settings.calorieGoal + _selectedBurnedKcal,
                strings: s,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  _macroBar(p, s, s.protein, totalProt, widget.settings.proteinGoal, p.accentCyan),
                  const SizedBox(width: 12),
                  _macroBar(p, s, s.carbs, totalCarbs, widget.settings.carbsGoal, p.accentAmber),
                  const SizedBox(width: 12),
                  _macroBar(p, s, s.fat, totalFat, widget.settings.fatGoal, p.accentCoral),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Interactive Glowing Water Drops Card (per selected date in SQLite)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.water_drop_rounded, color: p.accentCyan, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.waterTitle,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                  Text(
                    '$_selectedDateWater / $waterGoal ${s.waterCups}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.accentCyan),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: List.generate(waterGoal.clamp(1, 10), (idx) {
                        final filled = idx < _selectedDateWater;
                        return GestureDetector(
                          onTap: () {
                            final delta = filled ? (idx - _selectedDateWater) : (idx + 1 - _selectedDateWater);
                            _adjustSelectedWater(delta);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: filled ? p.accentCyan.withValues(alpha: 0.20) : p.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: filled ? p.accentCyan : p.border),
                            ),
                            child: Icon(
                              Icons.water_drop_rounded,
                              size: 16,
                              color: filled ? p.accentCyan : p.textSecondary.withValues(alpha: 0.4),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: () => _adjustSelectedWater(1),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Smart Food Suggestions matching remaining calories & protein
        if ((widget.settings.calorieGoal + _selectedBurnedKcal - totalKcal) > 60) ...[
          _buildSuggestionsCard(
            p,
            s,
            remainingKcal: widget.settings.calorieGoal + _selectedBurnedKcal - totalKcal,
            remainingProtein: widget.settings.proteinGoal - totalProt,
          ),
          const SizedBox(height: 12),
        ],

        // Disclaimer Note
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: p.accentAmber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.disclaimer,
                  style: TextStyle(fontSize: 11, color: p.textSecondary, height: 1.35),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Meal Sections: Breakfast / Lunch / Dinner / Snack
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '${s.todayLog} (${_entries.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (_entries.isNotEmpty)
              TextButton(
                onPressed: () async {
                  final ok = await AllergenGuard.confirmDelete(
                    context,
                    isAr: s.isAr,
                    titleAr: 'مسح جميع وجبات اليوم؟',
                    titleEn: 'Clear All Meals for This Day?',
                    messageAr:
                        'سيتم حذف ${_entries.length} وجبة مسجلة لهذا اليوم نهائياً. لا يمكن التراجع عن هذا الإجراء.',
                    messageEn:
                        'This will permanently delete all ${_entries.length} logged meals for this date. This cannot be undone.',
                    confirmLabelAr: 'نعم، امسح الكل',
                    confirmLabelEn: 'Yes, Clear All',
                  );
                  if (!ok) return;
                  await _logService.clearDate(_selectedDate);
                  await _refreshLogs();
                },
                child: Text(
                  s.clearAll,
                  style: TextStyle(color: p.accentCoral, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        ...MealType.values.map((mt) => _buildMealSection(p, s, mt)),
      ],
    );
  }

  Widget _buildSuggestionsCard(
    SahniPalette p,
    AppStrings s, {
    required double remainingKcal,
    required double remainingProtein,
  }) {
    final ideas = _nutrition.suggestForRemaining(
      remainingKcal: remainingKcal,
      remainingProtein: remainingProtein,
      excludedAllergens: _userAllergens,
      limit: 5,
    );
    if (ideas.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tips_and_updates_rounded, size: 18, color: p.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.isAr
                      ? 'اقتراحات تناسب المتبقي (${remainingKcal.round()} سعرة)'
                      : 'Fits your remaining ${remainingKcal.round()} kcal',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 62,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ideas.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = ideas[i];
                final m = f.per100g.scale(f.mediumGrams.toDouble());
                return ActionChip(
                  backgroundColor: p.surfaceElevated,
                  side: BorderSide(color: p.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.isAr ? f.nameAr : f.nameEn,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                      ),
                      Text(
                        '${m.calories.round()} ${s.kcal} • ${s.protein} ${m.protein.toStringAsFixed(0)}${s.gramShort}',
                        style: TextStyle(fontSize: 10, color: p.primary, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  onPressed: () async {
                    final ok = await AllergenGuard.confirmBeforeSelecting(
                      context,
                      food: f,
                      userAllergens: _userAllergens,
                      isAr: s.isAr,
                    );
                    if (!ok || !mounted) return;
                    final entries = await Navigator.of(context).push<List<MealLogEntry>>(
                      MaterialPageRoute(
                        builder: (_) => ScanResultScreen(
                          initialFood: f,
                          nutritionService: _nutrition,
                          strings: s,
                          targetDate: _selectedDate,
                          userAllergens: _userAllergens,
                        ),
                      ),
                    );
                    if (entries != null && entries.isNotEmpty) {
                      await _addEntries(entries);
                    }
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  IconData _mealIcon(MealType mt) {
    switch (mt) {
      case MealType.breakfast:
        return Icons.wb_sunny_rounded;
      case MealType.lunch:
        return Icons.lunch_dining_rounded;
      case MealType.dinner:
        return Icons.nights_stay_rounded;
      case MealType.snack:
        return Icons.cookie_rounded;
    }
  }

  Widget _buildMealSection(SahniPalette p, AppStrings s, MealType mt) {
    final items = _entries.where((e) => e.mealType == mt).toList();
    final secKcal = items.fold<double>(0, (sum, e) => sum + e.calories);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(_mealIcon(mt), size: 18, color: p.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mt.label(s.isAr), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                    Text(
                      '${secKcal.round()} ${s.kcal}',
                      style: TextStyle(fontSize: 11, color: p.textSecondary, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => _openScanSheet(presetMealType: mt),
                icon: const Icon(Icons.add_rounded, size: 18),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...items.map((e) => Dismissible(
                  key: ValueKey(e.entryId),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => AllergenGuard.confirmDelete(
                    context,
                    isAr: s.isAr,
                    titleAr: 'حذف الوجبة؟',
                    titleEn: 'Delete Meal?',
                    messageAr: 'هل أنت متأكد من حذف "${e.nameAr}" من سجل اليوم؟',
                    messageEn: 'Are you sure you want to delete "${e.nameEn}" from the log?',
                  ),
                  onDismissed: (_) => _deleteEntry(e.entryId),
                  background: Container(
                    margin: const EdgeInsets.only(top: 6),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 16),
                    decoration: BoxDecoration(
                      color: p.accentCoral.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.delete_outline_rounded, color: p.accentCoral),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _editLoggedMeal(e),
                    child: Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${s.isAr ? e.nameAr : e.nameEn} • ${e.grams.round()} ${s.gramShort}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${s.protein} ${e.protein.toStringAsFixed(1)} • ${s.carbs} ${e.carbs.toStringAsFixed(1)} • ${s.fat} ${e.fat.toStringAsFixed(1)}',
                                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${e.calories.round()} ${s.kcal}',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: p.primary),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.edit_outlined, size: 15, color: p.textSecondary),
                        ],
                      ),
                    ),
                  ),
                )),
          ],
        ],
      ),
    );
  }

  Widget _macroBar(
    SahniPalette p,
    AppStrings s,
    String label,
    double val,
    double target,
    Color color,
  ) {
    final pct = target > 0 ? (val / target).clamp(0.0, 1.0) : 0.0;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.textSecondary),
              ),
              Text(
                '${val.toStringAsFixed(0)}${s.gramShort}',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 7,
              backgroundColor: p.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}
