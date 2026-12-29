import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../models/food_models.dart';
import '../../services/daily_log_service.dart';
import '../../services/nutrition_service.dart';
import '../theme/sahni_theme.dart';
import '../widgets/allergen_guard.dart';
import 'custom_food_recipe_screen.dart';
import 'scan_result_screen.dart';

class FoodCatalogScreen extends StatefulWidget {
  final NutritionService nutritionService;
  final DailyLogService logService;
  final DateTime targetDate;
  final AppStrings strings;
  final List<String> userAllergens;
  final Future<void> Function(List<MealLogEntry>) onAddEntries;
  final Future<void> Function() onRefreshAll;

  const FoodCatalogScreen({
    super.key,
    required this.nutritionService,
    required this.logService,
    required this.targetDate,
    required this.strings,
    this.userAllergens = const [],
    required this.onAddEntries,
    required this.onRefreshAll,
  });

  @override
  State<FoodCatalogScreen> createState() => _FoodCatalogScreenState();
}

class _FoodCatalogScreenState extends State<FoodCatalogScreen> {
  String _query = '';
  String _category = 'all';
  List<FoodNutrition> _recentFoods = [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    final rec = await widget.nutritionService.getRecentFoods();
    if (mounted) setState(() => _recentFoods = rec);
  }

  IconData _iconForCategory(String cat) {
    switch (cat) {
      case 'fruit':
        return Icons.eco_rounded;
      case 'vegetable':
        return Icons.spa_rounded;
      case 'protein':
        return Icons.set_meal_rounded;
      case 'dairy':
        return Icons.local_drink_rounded;
      case 'grain':
        return Icons.bakery_dining_rounded;
      case 'arabic':
        return Icons.local_fire_department_rounded;
      case 'custom':
        return Icons.menu_book_rounded;
      default:
        return Icons.lunch_dining_rounded;
    }
  }

  Color _colorForCategory(SahniPalette p, String cat) {
    switch (cat) {
      case 'fruit':
      case 'vegetable':
        return p.primary;
      case 'arabic':
      case 'grain':
        return p.accentAmber;
      case 'protein':
        return p.accentCoral;
      default:
        return p.accentCyan;
    }
  }

  Future<void> _copyFromPastDay() async {
    final s = widget.strings;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: widget.targetDate.subtract(const Duration(days: 1)),
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      helpText: s.isAr ? 'اختر اليوم للنسخ منه' : 'Pick day to copy meals from',
    );
    if (picked == null) return;
    final copied = await widget.logService.copyMealsFromDate(picked, widget.targetDate);
    await widget.onRefreshAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          copied > 0
              ? (s.isAr ? 'تم نسخ $copied وجبة بنجاح' : 'Copied $copied meals')
              : (s.isAr ? 'لا توجد وجبات مسجلة في ذلك اليوم' : 'No meals logged on that date'),
        ),
      ),
    );
  }

  Future<void> _openCreateCustom() async {
    final created = await Navigator.of(context).push<FoodNutrition>(
      MaterialPageRoute(
        builder: (_) => CustomFoodRecipeScreen(
          nutritionService: widget.nutritionService,
          strings: widget.strings,
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() => _category = 'custom');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;

    List<FoodNutrition> foods;
    if (_category == 'favorites') {
      foods = widget.nutritionService.favoriteFoods;
    } else if (_category == 'recent') {
      foods = _recentFoods;
    } else {
      foods = widget.nutritionService.search(_query).where((f) {
        if (_category == 'all') return true;
        if (_category == 'custom') return f.isCustom || f.isRecipe;
        return f.category == _category;
      }).toList();
    }

    if (_query.trim().isNotEmpty && (_category == 'favorites' || _category == 'recent')) {
      final q = _query.trim().toLowerCase();
      foods = foods
          .where((f) => f.nameAr.toLowerCase().contains(q) || f.nameEn.toLowerCase().contains(q))
          .toList();
    }

    final cats = [
      ('all', '${s.catAll} (${widget.nutritionService.totalFoodsCount})'),
      ('favorites', s.isAr ? 'المفضلة' : 'Favorites'),
      ('recent', s.isAr ? 'الأخيرة' : 'Recent'),
      ('arabic', s.isAr ? 'عربية ويمنية' : 'Arabic & Yemeni'),
      ('fruit', s.catFruits),
      ('vegetable', s.isAr ? 'خضار' : 'Veggies'),
      ('protein', s.protein),
      ('grain', s.isAr ? 'حبوب وبقول' : 'Grains'),
      ('dairy', s.isAr ? 'ألبان' : 'Dairy'),
      ('global', s.catGlobal),
      ('custom', s.isAr ? 'مخصصة ووصفات' : 'Custom & Recipes'),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: s.searchHint,
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                    filled: true,
                    fillColor: p.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide(color: p.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide(color: p.border),
                    ),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: s.isAr ? 'طعام مخصص / وصفة' : 'Custom Food / Recipe',
                onPressed: _openCreateCustom,
                icon: const Icon(Icons.add_rounded),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: s.isAr ? 'نسخ وجبات يوم سابق' : 'Copy Past Day',
                onPressed: _copyFromPastDay,
                icon: const Icon(Icons.copy_all_rounded),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: cats.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final (key, label) = cats[i];
              final active = _category == key;
              return ChoiceChip(
                selected: active,
                showCheckmark: false,
                selectedColor: p.primary.withValues(alpha: 0.18),
                backgroundColor: p.surface,
                side: BorderSide(color: active ? p.primary : p.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                label: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: active ? p.primary : p.textSecondary,
                  ),
                ),
                onSelected: (_) {
                  setState(() => _category = key);
                  if (key == 'recent') _loadRecent();
                },
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: foods.isEmpty
              ? Center(
                  child: Text(
                    s.isAr ? 'لا توجد نتائج مطابقة' : 'No matching foods',
                    style: TextStyle(color: p.textSecondary, fontWeight: FontWeight.w700),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 125),
                  itemCount: foods.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 9),
                  itemBuilder: (ctx, i) {
                    final f = foods[i];
                    final accent = _colorForCategory(p, f.category);
                    final isFav = widget.nutritionService.isFavorite(f.id);
                    final primaryName = s.isAr ? f.nameAr : f.nameEn;
                    final secondaryName = s.isAr ? f.nameEn : f.nameAr;
                    final allergenHits = AllergenGuard.matchesFor(f, widget.userAllergens);
                    final hasAllergen = allergenHits.isNotEmpty;

                    return GestureDetector(
                      onTap: () async {
                        if (hasAllergen) {
                          final ok = await AllergenGuard.confirmBeforeSelecting(
                            ctx,
                            food: f,
                            userAllergens: widget.userAllergens,
                            isAr: s.isAr,
                          );
                          if (!ok || !ctx.mounted) return;
                        }
                        if (!ctx.mounted) return;
                        final entries = await Navigator.of(ctx).push<List<MealLogEntry>>(
                          MaterialPageRoute(
                            builder: (_) => ScanResultScreen(
                              initialFood: f,
                              nutritionService: widget.nutritionService,
                              strings: s,
                              targetDate: widget.targetDate,
                              userAllergens: widget.userAllergens,
                            ),
                          ),
                        );
                        if (entries != null && entries.isNotEmpty) {
                          await widget.onAddEntries(entries);
                          await _loadRecent();
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: hasAllergen
                              ? p.accentCoral.withValues(alpha: p.isDark ? 0.12 : 0.06)
                              : p.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: hasAllergen ? p.accentCoral.withValues(alpha: 0.65) : p.border,
                            width: hasAllergen ? 1.4 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(_iconForCategory(f.category), color: accent, size: 21),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          primaryName,
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (f.isEstimated) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: p.accentAmber.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            s.estimatedBadge,
                                            style: TextStyle(fontSize: 9, color: p.accentAmber, fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    secondaryName,
                                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${f.per100g.calories.round()} ${s.kcal} • ${s.protein} ${f.per100g.protein} • ${s.carbs} ${f.per100g.carbs} • ${s.fat} ${f.per100g.fat}',
                                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (hasAllergen) ...[
                                    const SizedBox(height: 5),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: p.accentCoral.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.warning_amber_rounded, size: 13, color: p.accentCoral),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              s.isAr
                                                  ? 'تحذير حساسية: ${AllergenGuard.formatList(allergenHits, true)}'
                                                  : 'Allergy warning: ${AllergenGuard.formatList(allergenHits, false)}',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: p.accentCoral,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () async {
                                await widget.nutritionService.toggleFavorite(f.id);
                                if (mounted) setState(() {});
                              },
                              icon: Icon(
                                isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                                color: isFav ? p.accentAmber : p.textSecondary,
                                size: 22,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
