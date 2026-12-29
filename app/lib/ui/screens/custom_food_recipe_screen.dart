import 'dart:convert';
import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../models/food_models.dart';
import '../../services/nutrition_service.dart';
import '../theme/sahni_theme.dart';

class _RecipeIngredient {
  final FoodNutrition food;
  double grams;
  _RecipeIngredient({required this.food, required this.grams});
}

class CustomFoodRecipeScreen extends StatefulWidget {
  final NutritionService nutritionService;
  final AppStrings strings;

  const CustomFoodRecipeScreen({
    super.key,
    required this.nutritionService,
    required this.strings,
  });

  @override
  State<CustomFoodRecipeScreen> createState() => _CustomFoodRecipeScreenState();
}

class _CustomFoodRecipeScreenState extends State<CustomFoodRecipeScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  // Custom food fields
  final _cfNameAr = TextEditingController();
  final _cfNameEn = TextEditingController();
  final _cfKcal = TextEditingController();
  final _cfProt = TextEditingController();
  final _cfCarbs = TextEditingController();
  final _cfFat = TextEditingController();
  final _cfFiber = TextEditingController();
  final _cfSugar = TextEditingController();
  final _cfSodium = TextEditingController();
  final _cfServingG = TextEditingController(text: '100');

  // Recipe builder fields
  final _recNameAr = TextEditingController();
  final _recNameEn = TextEditingController();
  final _recServings = TextEditingController(text: '2');
  final List<_RecipeIngredient> _ingredients = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _cfNameAr.dispose();
    _cfNameEn.dispose();
    _cfKcal.dispose();
    _cfProt.dispose();
    _cfCarbs.dispose();
    _cfFat.dispose();
    _cfFiber.dispose();
    _cfSugar.dispose();
    _cfSodium.dispose();
    _cfServingG.dispose();
    _recNameAr.dispose();
    _recNameEn.dispose();
    _recServings.dispose();
    super.dispose();
  }

  Future<void> _saveCustomFood() async {
    final s = widget.strings;
    final nameAr = _cfNameAr.text.trim();
    final nameEn = _cfNameEn.text.trim().isEmpty ? nameAr : _cfNameEn.text.trim();
    final kcal = double.tryParse(_cfKcal.text);
    final prot = double.tryParse(_cfProt.text) ?? 0;
    final carbs = double.tryParse(_cfCarbs.text) ?? 0;
    final fat = double.tryParse(_cfFat.text) ?? 0;
    if (nameAr.isEmpty || kcal == null || kcal < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.isAr ? 'أدخل اسم الطعام والسعرات لكل 100 جم' : 'Enter food name and calories per 100g'),
        ),
      );
      return;
    }
    final medG = (int.tryParse(_cfServingG.text) ?? 100).clamp(10, 1000);
    final food = FoodNutrition(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      nameAr: nameAr,
      nameEn: nameEn,
      category: 'custom',
      per100g: MacroNutrients(
        calories: kcal,
        protein: prot,
        carbs: carbs,
        fat: fat,
        fiber: double.tryParse(_cfFiber.text),
        sugar: double.tryParse(_cfSugar.text),
        sodium: double.tryParse(_cfSodium.text),
      ),
      smallGrams: (medG * 0.65).round().clamp(10, 1000),
      mediumGrams: medG,
      largeGrams: (medG * 1.45).round().clamp(15, 1500),
      source: s.isAr ? 'إدخال المستخدم' : 'User Custom Entry',
      usdaFdcId: 'User',
      isEstimated: false,
      isCustom: true,
    );
    await widget.nutritionService.saveCustomFood(food);
    if (!mounted) return;
    Navigator.of(context).pop(food);
  }

  Future<void> _pickIngredient() async {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    String q = '';
    final picked = await showModalBottomSheet<FoodNutrition>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final items = widget.nutritionService.search(q).take(40).toList();
          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scroll) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: s.searchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: p.surfaceElevated,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (v) => setModal(() => q = v),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.separated(
                      controller: scroll,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final f = items[i];
                        return ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          tileColor: p.surfaceElevated,
                          title: Text(s.isAr ? f.nameAr : f.nameEn, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${f.per100g.calories.round()} ${s.kcal} / 100${s.gramShort}', style: TextStyle(fontSize: 12, color: p.textSecondary)),
                          trailing: Icon(Icons.add_circle_rounded, color: p.primary),
                          onTap: () => Navigator.pop(ctx, f),
                        );
                      },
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
        _ingredients.add(_RecipeIngredient(food: picked, grams: 100));
      });
    }
  }

  Future<void> _saveRecipe() async {
    final s = widget.strings;
    final nameAr = _recNameAr.text.trim();
    final nameEn = _recNameEn.text.trim().isEmpty ? nameAr : _recNameEn.text.trim();
    if (nameAr.isEmpty || _ingredients.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.isAr ? 'أدخل اسم الوصفة وأضف مكوناً واحداً على الأقل' : 'Enter recipe name and add at least one ingredient'),
        ),
      );
      return;
    }

    double totalG = 0;
    MacroNutrients totalM = MacroNutrients.zero;
    for (final ing in _ingredients) {
      totalG += ing.grams;
      totalM = totalM + ing.food.per100g.scale(ing.grams);
    }
    if (totalG <= 0) return;

    final servings = (int.tryParse(_recServings.text) ?? 1).clamp(1, 30);
    final perServingG = (totalG / servings).round().clamp(20, 1200);
    final per100Factor = 100.0 / totalG;

    final per100 = MacroNutrients(
      calories: double.parse((totalM.calories * per100Factor).toStringAsFixed(1)),
      protein: double.parse((totalM.protein * per100Factor).toStringAsFixed(1)),
      carbs: double.parse((totalM.carbs * per100Factor).toStringAsFixed(1)),
      fat: double.parse((totalM.fat * per100Factor).toStringAsFixed(1)),
      fiber: totalM.fiber != null ? double.parse((totalM.fiber! * per100Factor).toStringAsFixed(1)) : null,
      sugar: totalM.sugar != null ? double.parse((totalM.sugar! * per100Factor).toStringAsFixed(1)) : null,
      sodium: totalM.sodium != null ? double.parse((totalM.sodium! * per100Factor).toStringAsFixed(1)) : null,
    );

    final recipeJson = jsonEncode({
      'servings': servings,
      'total_grams': totalG,
      'ingredients': _ingredients
          .map((i) => {'food_id': i.food.id, 'name_ar': i.food.nameAr, 'grams': i.grams})
          .toList(),
    });

    final food = FoodNutrition(
      id: 'recipe_${DateTime.now().microsecondsSinceEpoch}',
      nameAr: nameAr,
      nameEn: nameEn,
      category: 'custom',
      per100g: per100,
      smallGrams: (perServingG * 0.7).round().clamp(20, 1000),
      mediumGrams: perServingG,
      largeGrams: (perServingG * 1.4).round().clamp(30, 1500),
      source: s.isAr ? 'وصفة المستخدم (تقديرية)' : 'User Recipe (Estimated)',
      usdaFdcId: 'Recipe',
      isEstimated: true,
      isCustom: true,
      isRecipe: true,
    );

    await widget.nutritionService.saveCustomFood(food, recipeJson: recipeJson);
    if (!mounted) return;
    Navigator.of(context).pop(food);
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAr ? 'طعام مخصص أو وصفة' : 'Custom Food / Recipe'),
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: p.primary,
          labelColor: p.primary,
          unselectedLabelColor: p.textSecondary,
          tabs: [
            Tab(text: s.isAr ? 'طعام مخصص' : 'Custom Food'),
            Tab(text: s.isAr ? 'منشئ الوصفات' : 'Recipe Builder'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _buildCustomFoodTab(p, s),
          _buildRecipeTab(p, s),
        ],
      ),
    );
  }

  Widget _buildCustomFoodTab(SahniPalette p, AppStrings s) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _field(p, s.isAr ? 'الاسم بالعربية *' : 'Arabic / Display Name *', _cfNameAr),
        const SizedBox(height: 10),
        _field(p, s.isAr ? 'الاسم بالإنجليزية (اختياري)' : 'English Name (optional)', _cfNameEn),
        const SizedBox(height: 14),
        Text(
          s.isAr ? 'القيم لكل 100 جرام' : 'Values per 100g',
          style: TextStyle(fontWeight: FontWeight.w800, color: p.textSecondary),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _field(p, '${s.kcal} *', _cfKcal, numOnly: true)),
            const SizedBox(width: 8),
            Expanded(child: _field(p, '${s.protein} (${s.gramShort})', _cfProt, numOnly: true)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _field(p, '${s.carbs} (${s.gramShort})', _cfCarbs, numOnly: true)),
            const SizedBox(width: 8),
            Expanded(child: _field(p, '${s.fat} (${s.gramShort})', _cfFat, numOnly: true)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _field(p, s.isAr ? 'ألياف (اختياري)' : 'Fiber (opt)', _cfFiber, numOnly: true)),
            const SizedBox(width: 8),
            Expanded(child: _field(p, s.isAr ? 'سكر (اختياري)' : 'Sugar (opt)', _cfSugar, numOnly: true)),
            const SizedBox(width: 8),
            Expanded(child: _field(p, s.isAr ? 'صوديوم ملجم' : 'Sodium mg', _cfSodium, numOnly: true)),
          ],
        ),
        const SizedBox(height: 10),
        _field(p, s.isAr ? 'وزن الحصة الافتراضية (جم)' : 'Default serving (g)', _cfServingG, numOnly: true),
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed: _saveCustomFood,
          style: ElevatedButton.styleFrom(
            backgroundColor: p.primary,
            foregroundColor: p.isDark ? p.bg : Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          icon: const Icon(Icons.save_rounded),
          label: Text(s.save, style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }

  Widget _buildRecipeTab(SahniPalette p, AppStrings s) {
    double totalG = 0;
    MacroNutrients totalM = MacroNutrients.zero;
    for (final ing in _ingredients) {
      totalG += ing.grams;
      totalM = totalM + ing.food.per100g.scale(ing.grams);
    }
    final servings = (int.tryParse(_recServings.text) ?? 1).clamp(1, 30);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _field(p, s.isAr ? 'اسم الوصفة (مثلاً: سلتة منزلية) *' : 'Recipe Name *', _recNameAr),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(flex: 2, child: _field(p, s.isAr ? 'الاسم بالإنجليزية' : 'English Name', _recNameEn)),
            const SizedBox(width: 8),
            Expanded(child: _field(p, s.isAr ? 'عدد الحصص' : 'Servings', _recServings, numOnly: true)),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              s.isAr ? 'المكونات (${_ingredients.length})' : 'Ingredients (${_ingredients.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            TextButton.icon(
              onPressed: _pickIngredient,
              icon: const Icon(Icons.add_circle_rounded),
              label: Text(s.isAr ? 'إضافة مكون' : 'Add Ingredient'),
            ),
          ],
        ),
        ...List.generate(_ingredients.length, (i) {
          final ing = _ingredients[i];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.isAr ? ing.food.nameAr : ing.food.nameEn, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                      Text(
                        '${ing.food.per100g.scale(ing.grams).calories.round()} ${s.kcal}',
                        style: TextStyle(fontSize: 11, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => ing.grams = (ing.grams - 25).clamp(10, 2000)),
                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
                Text('${ing.grams.round()}${s.gramShort}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                IconButton(
                  onPressed: () => setState(() => ing.grams = (ing.grams + 25).clamp(10, 2000)),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  onPressed: () => setState(() => _ingredients.removeAt(i)),
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: p.accentCoral),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          );
        }),
        if (_ingredients.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.isAr
                      ? 'الحصة الواحدة (~${(totalG / servings).round()} جم): ${(totalM.calories / servings).round()} سعرة'
                      : 'Per serving (~${(totalG / servings).round()}g): ${(totalM.calories / servings).round()} kcal',
                  style: TextStyle(fontWeight: FontWeight.w900, color: p.primary),
                ),
                const SizedBox(height: 4),
                Text(
                  '${s.protein} ${(totalM.protein / servings).toStringAsFixed(1)} • ${s.carbs} ${(totalM.carbs / servings).toStringAsFixed(1)} • ${s.fat} ${(totalM.fat / servings).toStringAsFixed(1)}',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        ElevatedButton.icon(
          onPressed: _saveRecipe,
          style: ElevatedButton.styleFrom(
            backgroundColor: p.primary,
            foregroundColor: p.isDark ? p.bg : Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
          icon: const Icon(Icons.restaurant_menu_rounded),
          label: Text(s.isAr ? 'حفظ الوصفة (تقديرية)' : 'Save Recipe (Estimated)', style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }

  Widget _field(SahniPalette p, String label, TextEditingController ctrl, {bool numOnly = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: numOnly ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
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
