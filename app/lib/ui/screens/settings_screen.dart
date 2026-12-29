import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_strings.dart';
import '../../services/app_settings_service.dart';
import '../../services/backup_service.dart';
import '../../services/daily_log_service.dart';
import '../../services/native_bridge_service.dart';
import '../../services/pin_lock_service.dart';
import '../../services/sahni_database.dart';
import '../theme/sahni_theme.dart';
import '../widgets/allergen_guard.dart';
import 'pin_lock_screen.dart';
import 'profile_calculator_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettingsService settings;
  final DailyLogService logService;
  final Future<void> Function()? onDataChanged;

  const SettingsScreen({
    super.key,
    required this.settings,
    required this.logService,
    this.onDataChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _kcalCtrl;
  late TextEditingController _protCtrl;
  late TextEditingController _carbsCtrl;
  late TextEditingController _fatCtrl;
  late TextEditingController _waterCtrl;
  bool _remMeals = false;
  bool _remWater = false;
  bool _pinEnabled = false;

  @override
  void initState() {
    super.initState();
    _kcalCtrl = TextEditingController(text: widget.settings.calorieGoal.round().toString());
    _protCtrl = TextEditingController(text: widget.settings.proteinGoal.round().toString());
    _carbsCtrl = TextEditingController(text: widget.settings.carbsGoal.round().toString());
    _fatCtrl = TextEditingController(text: widget.settings.fatGoal.round().toString());
    _waterCtrl = TextEditingController(text: widget.settings.waterGoal.toString());
    _loadReminderFlags();
  }

  Future<void> _loadReminderFlags() async {
    final prefs = await SharedPreferences.getInstance();
    final pinOn = await PinLockService.isPinEnabled();
    if (!mounted) return;
    setState(() {
      _remMeals = prefs.getBool('sahni_rem_meals') ?? false;
      _remWater = prefs.getBool('sahni_rem_water') ?? false;
      _pinEnabled = pinOn;
    });
  }

  Future<void> _togglePin(bool enable, bool isAr) async {
    if (enable) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PinLockScreen(
            isArabic: isAr,
            isSetupMode: true,
            onSuccess: () => Navigator.of(context).pop(),
          ),
        ),
      );
      final nowOn = await PinLockService.isPinEnabled();
      if (mounted) setState(() => _pinEnabled = nowOn);
    } else {
      await PinLockService.clearPin();
      if (mounted) setState(() => _pinEnabled = false);
    }
  }

  Future<void> _toggleMealReminders(bool enabled, bool isAr) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sahni_rem_meals', enabled);
    if (enabled) {
      await NativeBridgeService.scheduleDailyReminder(
        id: 201,
        hour: 9,
        minute: 0,
        title: isAr ? 'وجبتي • وقت الفطور' : 'Wajbati • Breakfast Time',
        body: isAr ? 'لا تنسَ تسجيل وجبة فطورك!' : 'Don\'t forget to log breakfast!',
      );
      await NativeBridgeService.scheduleDailyReminder(
        id: 202,
        hour: 13,
        minute: 30,
        title: isAr ? 'وجبتي • وقت الغداء' : 'Wajbati • Lunch Time',
        body: isAr ? 'صوّر غداءك لحساب السعرات بثانية!' : 'Snap your lunch to track calories!',
      );
      await NativeBridgeService.scheduleDailyReminder(
        id: 203,
        hour: 19,
        minute: 30,
        title: isAr ? 'وجبتي • وقت العشاء' : 'Wajbati • Dinner Time',
        body: isAr ? 'سجّل وجبة العشاء وتابع هدفك اليومي.' : 'Log dinner to complete today\'s goal.',
      );
    } else {
      await NativeBridgeService.cancelReminder(201);
      await NativeBridgeService.cancelReminder(202);
      await NativeBridgeService.cancelReminder(203);
    }
    if (mounted) setState(() => _remMeals = enabled);
  }

  Future<void> _toggleWaterReminders(bool enabled, bool isAr) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sahni_rem_water', enabled);
    if (enabled) {
      for (final h in [10, 13, 16, 19]) {
        await NativeBridgeService.scheduleDailyReminder(
          id: 300 + h,
          hour: h,
          minute: 0,
          title: isAr ? 'وجبتي • اشرب كوب ماء' : 'Wajbati • Hydration Reminder',
          body: isAr ? 'كوب ماء الآن يقربك من هدفك اليومي!' : 'Drink a glass of water now!',
        );
      }
    } else {
      for (final h in [10, 13, 16, 19]) {
        await NativeBridgeService.cancelReminder(300 + h);
      }
    }
    if (mounted) setState(() => _remWater = enabled);
  }

  Future<void> _exportJson(bool isAr) async {
    final path = await BackupService().exportJsonToFileAndShare();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(isAr ? 'تم حفظ ومشاركة النسخة الاحتياطية: $path' : 'Saved & shared JSON: $path')),
    );
  }

  Future<void> _importJsonDialog(bool isAr) async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'استيراد نسخة احتياطية JSON' : 'Import JSON Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) ctrl.text = data!.text!;
              },
              icon: const Icon(Icons.paste_rounded, size: 18),
              label: Text(isAr ? 'لصق من الحافظة' : 'Paste from Clipboard'),
            ),
            TextField(
              controller: ctrl,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: '{"app": "sahni", "tables": ...}',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(isAr ? 'إلغاء' : 'Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(isAr ? 'استيراد' : 'Import')),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final count = await BackupService().importFromJsonString(raw);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'تمت استعادة $count سجل بنجاح!' : 'Restored $count records!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(isAr ? 'ملف JSON غير صالح: $e' : 'Invalid JSON backup: $e')),
      );
    }
  }

  Future<void> _exportCsv(bool isAr) async {
    final path = await BackupService().exportCsvToFileAndShare();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(isAr ? 'تم تصدير CSV: $path' : 'Exported CSV: $path')),
    );
  }

  Future<void> _wipeAllData(bool isAr) async {
    final confirmed = await AllergenGuard.confirmDelete(
      context,
      isAr: isAr,
      titleAr: 'تحذير: حذف جميع البيانات؟',
      titleEn: 'Warning: Wipe All Data?',
      messageAr:
          'سيتم حذف سجل الوجبات، الوزن، قياسات الجسم، التمارين، الأطعمة المخصصة، والملف الشخصي نهائياً من هذا الجهاز. لا يمكن التراجع عن هذا الإجراء!',
      messageEn:
          'This permanently deletes all meal logs, weight history, body measurements, exercises, custom foods, and profile data on this device. This cannot be undone!',
      confirmLabelAr: 'نعم، احذف جميع البيانات',
      confirmLabelEn: 'Yes, Wipe Everything',
    );
    if (!confirmed) return;
    await SahniDatabase.instance.wipeAllUserData();
    await widget.onDataChanged?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(isAr ? 'تم مسح جميع البيانات المحلية بنجاح' : 'All local user data cleared')),
    );
  }

  @override
  void dispose() {
    _kcalCtrl.dispose();
    _protCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    _waterCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveGoals(AppStrings s) async {
    final kcal = double.tryParse(_kcalCtrl.text) ?? widget.settings.calorieGoal;
    final prot = double.tryParse(_protCtrl.text) ?? widget.settings.proteinGoal;
    final carbs = double.tryParse(_carbsCtrl.text) ?? widget.settings.carbsGoal;
    final fat = double.tryParse(_fatCtrl.text) ?? widget.settings.fatGoal;
    final water = int.tryParse(_waterCtrl.text) ?? widget.settings.waterGoal;

    await widget.settings.updateGoals(
      calories: kcal.clamp(800, 6000),
      protein: prot.clamp(20, 400),
      carbs: carbs.clamp(20, 600),
      fat: fat.clamp(15, 250),
      water: water.clamp(2, 20),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.isAr ? 'تم حفظ الأهداف بنجاح' : 'Goals saved successfully')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = AppStrings(widget.settings.isArabic);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 125),
      children: [
        // Profile & BMI / BMR / TDEE Calculator Card
        InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () async {
            final updated = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => ProfileCalculatorScreen(
                  settings: widget.settings,
                  logService: widget.logService,
                ),
              ),
            );
            if (updated == true && mounted) {
              setState(() {
                _kcalCtrl.text = widget.settings.calorieGoal.round().toString();
                _protCtrl.text = widget.settings.proteinGoal.round().toString();
                _carbsCtrl.text = widget.settings.carbsGoal.round().toString();
                _fatCtrl.text = widget.settings.fatGoal.round().toString();
              });
              await widget.onDataChanged?.call();
            }
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  p.primary.withValues(alpha: p.isDark ? 0.18 : 0.12),
                  p.surface,
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.primary.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(Icons.person_rounded, color: p.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.isAr ? 'الملف الشخصي وحاسبة BMI / BMR / TDEE' : 'Profile & BMI / BMR / TDEE',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.isAr
                            ? 'حساب تلقائي لأهدافك بمعادلة Mifflin-St Jeor مع حدود أمان'
                            : 'Auto-calculate safe targets via Mifflin-St Jeor',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios_rounded, size: 16, color: p.primary),
              ],
            ),
          ),
        ),
        Text(
          s.appearanceSection,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              SwitchListTile(
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                secondary: Icon(
                  widget.settings.isDarkMode
                      ? Icons.dark_mode_rounded
                      : Icons.light_mode_rounded,
                  color: p.primary,
                ),
                title: Text(
                  widget.settings.isDarkMode ? s.darkMode : s.lightMode,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  s.themeSubtitle,
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
                value: widget.settings.isDarkMode,
                activeThumbColor: p.primary,
                onChanged: (v) => widget.settings.setDarkMode(v),
              ),
              Divider(height: 1, color: p.border),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.translate_rounded, color: p.accentCyan),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.language,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          Text(
                            s.languageSubtitle,
                            style: TextStyle(fontSize: 12, color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'ar', label: Text('العربية')),
                        ButtonSegment(value: 'en', label: Text('EN')),
                      ],
                      selected: {widget.settings.languageCode},
                      onSelectionChanged: (set) => widget.settings.setLanguage(set.first),
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        shape: WidgetStatePropertyAll(
                          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.goalsSection,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: p.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              _goalField(p, s.dailyCalorieGoal, _kcalCtrl, s.kcal),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: _goalField(p, s.protein, _protCtrl, s.gramShort)),
                  const SizedBox(width: 8),
                  Expanded(child: _goalField(p, s.carbs, _carbsCtrl, s.gramShort)),
                  const SizedBox(width: 8),
                  Expanded(child: _goalField(p, s.fat, _fatCtrl, s.gramShort)),
                ],
              ),
              const SizedBox(height: 10),
              _goalField(p, s.dailyWaterGoal, _waterCtrl, s.waterCups),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _saveGoals(s),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.primary,
                    foregroundColor: p.isDark ? p.bg : Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(s.save, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.isAr ? 'التنبيهات والتذكير (محلي بدون إنترنت)' : 'Local Reminders (Offline)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.textSecondary),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(Icons.notifications_active_rounded, color: p.accentAmber),
                title: Text(
                  s.isAr ? 'تذكير الوجبات (9:00، 13:30، 19:30)' : 'Meal Reminders (9:00, 13:30, 19:30)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                value: _remMeals,
                activeThumbColor: p.primary,
                onChanged: (v) => _toggleMealReminders(v, s.isAr),
              ),
              Divider(height: 1, color: p.border),
              SwitchListTile(
                secondary: Icon(Icons.water_drop_rounded, color: p.accentCyan),
                title: Text(
                  s.isAr ? 'تذكير شرب الماء (4 مرات يومياً)' : 'Water Reminders (4x daily)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                value: _remWater,
                activeThumbColor: p.primary,
                onChanged: (v) => _toggleWaterReminders(v, s.isAr),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          s.isAr ? 'البيانات والخصوصية' : 'Data & Privacy',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.textSecondary),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(Icons.lock_rounded, color: p.primary),
                title: Text(
                  s.isAr ? 'قفل التطبيق برمز PIN (4 أرقام)' : '4-Digit PIN App Lock',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                value: _pinEnabled,
                activeThumbColor: p.primary,
                onChanged: (v) => _togglePin(v, s.isAr),
              ),
              Divider(height: 1, color: p.border),
              ListTile(
                leading: Icon(Icons.backup_rounded, color: p.primary),
                title: Text(s.isAr ? 'تصدير نسخة احتياطية (JSON)' : 'Export JSON Backup', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                onTap: () => _exportJson(s.isAr),
              ),
              Divider(height: 1, color: p.border),
              ListTile(
                leading: Icon(Icons.restore_rounded, color: p.accentCyan),
                title: Text(s.isAr ? 'استيراد نسخة احتياطية (JSON)' : 'Import JSON Backup', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                onTap: () => _importJsonDialog(s.isAr),
              ),
              Divider(height: 1, color: p.border),
              ListTile(
                leading: Icon(Icons.table_chart_rounded, color: p.accentAmber),
                title: Text(s.isAr ? 'تصدير سجل الوجبات (CSV)' : 'Export Meals CSV', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                onTap: () => _exportCsv(s.isAr),
              ),
              Divider(height: 1, color: p.border),
              ListTile(
                leading: Icon(Icons.delete_forever_rounded, color: p.accentCoral),
                title: Text(
                  s.isAr ? 'حذف جميع البيانات المحلية' : 'Wipe All Local Data',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: p.accentCoral),
                ),
                onTap: () => _wipeAllData(s.isAr),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.memory_rounded, color: p.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.aboutModel,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      s.aboutModelDesc,
                      style: TextStyle(fontSize: 12, color: p.textSecondary, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _goalField(SahniPalette p, String label, TextEditingController ctrl, String suffix) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        isDense: true,
        filled: true,
        fillColor: p.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
