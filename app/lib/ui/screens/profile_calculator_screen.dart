import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../models/user_profile.dart';
import '../../services/app_settings_service.dart';
import '../../services/daily_log_service.dart';
import '../theme/sahni_theme.dart';

class ProfileCalculatorScreen extends StatefulWidget {
  final AppSettingsService settings;
  final DailyLogService logService;

  const ProfileCalculatorScreen({
    super.key,
    required this.settings,
    required this.logService,
  });

  @override
  State<ProfileCalculatorScreen> createState() => _ProfileCalculatorScreenState();
}

class _ProfileCalculatorScreenState extends State<ProfileCalculatorScreen> {
  UserProfile _profile = const UserProfile();
  bool _loading = true;

  late TextEditingController _nameCtrl;
  late TextEditingController _ageCtrl;
  late TextEditingController _heightCtrl;
  late TextEditingController _weightCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _ageCtrl = TextEditingController(text: '24');
    _heightCtrl = TextEditingController(text: '172');
    _weightCtrl = TextEditingController(text: '70');
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final p = await widget.logService.getProfile();
    if (!mounted) return;
    setState(() {
      _profile = p;
      _nameCtrl.text = p.name;
      _ageCtrl.text = p.age.toString();
      _heightCtrl.text = p.heightCm.toStringAsFixed(0);
      _weightCtrl.text = p.weightKg.toStringAsFixed(1);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  void _syncFromFields() {
    final age = (int.tryParse(_ageCtrl.text) ?? _profile.age).clamp(10, 100);
    final h = (double.tryParse(_heightCtrl.text) ?? _profile.heightCm).clamp(100.0, 230.0);
    final w = (double.tryParse(_weightCtrl.text) ?? _profile.weightKg).clamp(25.0, 250.0);
    setState(() {
      _profile = _profile.copyWith(
        name: _nameCtrl.text.trim(),
        age: age,
        heightCm: h,
        weightKg: w,
      );
    });
  }

  Future<void> _saveAndApply() async {
    _syncFromFields();
    final plan = _profile.calculatePlan();
    await widget.logService.saveProfile(_profile);
    await widget.settings.updateGoals(
      calories: plan.targetCalories,
      protein: plan.targetProteinG,
      carbs: plan.targetCarbsG,
      fat: plan.targetFatG,
      water: widget.settings.waterGoal,
    );
    if (!mounted) return;
    final isAr = widget.settings.isArabic;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isAr
              ? 'تم حفظ الملف وتحديث الهدف إلى ${plan.targetCalories.round()} سعرة/يوم'
              : 'Profile saved! Target updated to ${plan.targetCalories.round()} kcal/day',
        ),
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final isAr = widget.settings.isArabic;
    final s = AppStrings(isAr);
    final plan = _profile.calculatePlan();

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الملف الشخصي وحاسبة السعرات' : 'Profile & TDEE Calculator'),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: p.primary))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                // Live Calculated Results Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        p.primary.withValues(alpha: p.isDark ? 0.16 : 0.10),
                        p.surface,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: p.primary.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            isAr ? 'خطتك المحسوبة (Mifflin-St Jeor)' : 'Calculated Plan (Mifflin-St Jeor)',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.accentCyan.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'BMI ${plan.bmi} • ${isAr ? plan.bmiCategoryAr : plan.bmiCategoryEn}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: p.accentCyan,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _metricBox(p, 'BMR', '${plan.bmr.round()}', s.kcal, p.textSecondary),
                          const SizedBox(width: 8),
                          _metricBox(p, 'TDEE', '${plan.tdee.round()}', s.kcal, p.accentCyan),
                          const SizedBox(width: 8),
                          _metricBox(
                            p,
                            isAr ? 'الهدف' : 'Target',
                            '${plan.targetCalories.round()}',
                            s.kcal,
                            p.primary,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isAr
                            ? 'المغذيات المقترحة: بروتين ${plan.targetProteinG.round()} جم • كارب ${plan.targetCarbsG.round()} جم • دهون ${plan.targetFatG.round()} جم'
                            : 'Suggested Macros: Protein ${plan.targetProteinG.round()}g • Carbs ${plan.targetCarbsG.round()}g • Fat ${plan.targetFatG.round()}g',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Safety warning for minors (<18) or pregnant/lactating
                if (plan.weightLossRestricted)
                  Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: p.accentAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: p.accentAmber.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.health_and_safety_rounded, color: p.accentAmber),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'تنبيه أمان: لا يُقترح إنقاص الوزن أو الصيام المتقطع لمن هم دون 18 عاماً أو أثناء الحمل والرضاعة. تم ضبط الهدف تلقائياً على الثبات.'
                                : 'Safety notice: Weight loss & fasting are disabled for users under 18 or during pregnancy/lactation. Goal is set to maintenance.',
                            style: const TextStyle(fontSize: 12, height: 1.4, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Input Form Card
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
                      TextField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          labelText: isAr ? 'الاسم (اختياري)' : 'Name (optional)',
                          filled: true,
                          fillColor: p.surfaceElevated,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: SegmentedButton<String>(
                              segments: [
                                ButtonSegment(value: 'male', label: Text(isAr ? 'ذكر' : 'Male')),
                                ButtonSegment(value: 'female', label: Text(isAr ? 'أنثى' : 'Female')),
                              ],
                              selected: {_profile.sex},
                              onSelectionChanged: (set) {
                                final newSex = set.first;
                                setState(() {
                                  _profile = _profile.copyWith(
                                    sex: newSex,
                                    isPregnantOrLactating:
                                        newSex == 'male' ? false : _profile.isPregnantOrLactating,
                                  );
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _numField(p, isAr ? 'العمر' : 'Age', _ageCtrl, isAr ? 'سنة' : 'yr'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _numField(p, isAr ? 'الطول' : 'Height', _heightCtrl, isAr ? 'سم' : 'cm'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _numField(p, isAr ? 'الوزن' : 'Weight', _weightCtrl, isAr ? 'كجم' : 'kg'),
                          ),
                        ],
                      ),
                      if (_profile.sex == 'female') ...[
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            isAr ? 'حامل أو مرضع' : 'Pregnant or Lactating',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                          value: _profile.isPregnantOrLactating,
                          activeThumbColor: p.primary,
                          onChanged: (v) {
                            setState(() {
                              _profile = _profile.copyWith(isPregnantOrLactating: v);
                            });
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        isAr ? 'مستوى النشاط' : 'Activity Level',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<ActivityLevel>(
                        initialValue: _profile.activityLevel,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: p.surfaceElevated,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        items: ActivityLevel.values
                            .map((a) => DropdownMenuItem(value: a, child: Text(a.label(isAr))))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _profile = _profile.copyWith(activityLevel: v));
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      Text(
                        isAr ? 'الهدف' : 'Weight Goal',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: WeightGoal.values.map((g) {
                          final disabled = g == WeightGoal.lose && _profile.isRestrictedGroup;
                          final active = _profile.safeGoal == g;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: GestureDetector(
                                onTap: disabled
                                    ? null
                                    : () => setState(() => _profile = _profile.copyWith(goal: g)),
                                child: Opacity(
                                  opacity: disabled ? 0.38 : 1.0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                    decoration: BoxDecoration(
                                      color: active ? p.primary.withValues(alpha: 0.16) : p.surfaceElevated,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: active ? p.primary : Colors.transparent,
                                      ),
                                    ),
                                    child: Text(
                                      g.label(isAr),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: active ? p.primary : p.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        isAr ? 'حساسية الطعام (اختياري)' : 'Food Allergies (optional)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: const [
                          ('dairy', 'ألبان', 'Dairy'),
                          ('gluten', 'جلوتين', 'Gluten'),
                          ('eggs', 'بيض', 'Eggs'),
                          ('nuts', 'مكسرات', 'Nuts'),
                          ('peanuts', 'فول سوداني', 'Peanuts'),
                          ('fish', 'سمك', 'Fish'),
                          ('shellfish', 'محار', 'Shellfish'),
                          ('soy', 'صويا', 'Soy'),
                          ('sesame', 'سمسم', 'Sesame'),
                        ].map((item) {
                          final (key, arL, enL) = item;
                          final selected = _profile.allergens.contains(key);
                          return FilterChip(
                            selected: selected,
                            selectedColor: p.accentCoral.withValues(alpha: 0.18),
                            checkmarkColor: p.accentCoral,
                            label: Text(isAr ? arL : enL, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            onSelected: (v) {
                              final next = List<String>.from(_profile.allergens);
                              if (v) {
                                next.add(key);
                              } else {
                                next.remove(key);
                              }
                              setState(() => _profile = _profile.copyWith(allergens: next));
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isAr
                      ? 'تنبيه طبي: هذه الحسابات تقديرية لأغراض التوعية العامة وليست نصيحة طبية أو تشخيصاً.'
                      : 'Disclaimer: Calculations are general estimates and do not constitute medical advice.',
                  style: TextStyle(fontSize: 11, color: p.accentAmber, height: 1.4),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _saveAndApply,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: p.primary,
                      foregroundColor: p.isDark ? p.bg : Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    icon: const Icon(Icons.auto_fix_high_rounded),
                    label: Text(
                      isAr ? 'حفظ وتطبيق الأهداف تلقائياً' : 'Save & Apply Targets',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _numField(SahniPalette p, String label, TextEditingController ctrl, String suffix) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => _syncFromFields(),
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

  Widget _metricBox(SahniPalette p, String title, String value, String unit, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: p.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(title, style: TextStyle(fontSize: 11, color: p.textSecondary, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            Text(unit, style: TextStyle(fontSize: 10, color: p.textSecondary)),
          ],
        ),
      ),
    );
  }
}
