import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/app_strings.dart';
import '../../models/food_models.dart';
import '../../services/native_bridge_service.dart';
import '../../services/nutrition_scoring_service.dart';
import '../../services/nutrition_service.dart';
import '../../services/sahni_database.dart';
import '../theme/sahni_theme.dart';
import '../widgets/allergen_guard.dart';

class _PlateItem {
  final FoodNutrition food;
  double grams;
  final double? confidence;

  _PlateItem({
    required this.food,
    required this.grams,
    this.confidence,
  });

  MacroNutrients get macros => food.per100g.scale(grams);
}

class ScanResultScreen extends StatefulWidget {
  final Uint8List? imageBytes;
  final ClassificationResult? classification;
  final FoodNutrition? initialFood;
  final NutritionService nutritionService;
  final AppStrings strings;
  final DateTime? targetDate;
  final MealType? initialMealType;
  final List<String> userAllergens;

  const ScanResultScreen({
    super.key,
    this.imageBytes,
    this.classification,
    this.initialFood,
    required this.nutritionService,
    required this.strings,
    this.targetDate,
    this.initialMealType,
    this.userAllergens = const [],
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  final List<_PlateItem> _plateItems = [];
  final _shareCardKey = GlobalKey();
  late MealType _mealType;

  @override
  void initState() {
    super.initState();
    _mealType = widget.initialMealType ?? MealType.defaultForHour(DateTime.now().hour);
    if (widget.initialFood != null) {
      _plateItems.add(_PlateItem(
        food: widget.initialFood!,
        grams: widget.initialFood!.mediumGrams.toDouble(),
      ));
    } else if (widget.classification != null &&
        !widget.classification!.isUnknown) {
      for (final pred in widget.classification!.detectedItems) {
        final match = widget.nutritionService.getById(pred.id);
        if (match != null && !_plateItems.any((e) => e.food.id == match.id)) {
          _plateItems.add(_PlateItem(
            food: match,
            grams: match.mediumGrams.toDouble(),
            confidence: pred.confidence,
          ));
        }
      }
      // If camera scan detected a food matching user's declared allergens, warn immediately!
      if (widget.userAllergens.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          for (final item in List<_PlateItem>.from(_plateItems)) {
            final hits = AllergenGuard.matchesFor(item.food, widget.userAllergens);
            if (hits.isNotEmpty) {
              final keep = await AllergenGuard.confirmBeforeSelecting(
                context,
                food: item.food,
                userAllergens: widget.userAllergens,
                isAr: widget.strings.isAr,
              );
              if (!keep && mounted) {
                setState(() => _plateItems.removeWhere((e) => e.food.id == item.food.id));
              }
            }
          }
        });
      }
    }
  }

  Future<void> _addOrToggleFood(FoodNutrition food, {double? confidence}) async {
    final idx = _plateItems.indexWhere((e) => e.food.id == food.id);
    if (idx >= 0) {
      if (_plateItems.length > 1) {
        setState(() => _plateItems.removeAt(idx));
      }
      return;
    }
    final ok = await AllergenGuard.confirmBeforeSelecting(
      context,
      food: food,
      userAllergens: widget.userAllergens,
      isAr: widget.strings.isAr,
    );
    if (!ok || !mounted) return;
    setState(() {
      _plateItems.add(_PlateItem(
        food: food,
        grams: food.mediumGrams.toDouble(),
        confidence: confidence,
      ));
    });
  }

  void _removeAt(int index) {
    setState(() => _plateItems.removeAt(index));
  }

  void _setItemGrams(int index, double grams) {
    setState(() {
      _plateItems[index].grams = grams.clamp(15.0, 1500.0);
    });
  }

  Future<void> _openManualSearch() async {
    final p = SahniPalette.of(context);
    final picked = await showModalBottomSheet<FoodNutrition>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _ManualFoodPickerSheet(
        nutritionService: widget.nutritionService,
        strings: widget.strings,
        userAllergens: widget.userAllergens,
      ),
    );
    if (picked != null) {
      if (!_plateItems.any((e) => e.food.id == picked.id)) {
        setState(() {
          _plateItems.add(_PlateItem(
            food: picked,
            grams: picked.mediumGrams.toDouble(),
          ));
        });
      }
    }
  }

  Future<void> _saveUserCorrection() async {
    final s = widget.strings;
    if (widget.imageBytes == null || widget.classification == null) return;

    final consent = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.isAr ? 'حفظ تصحيح محلي للنموذج' : 'Save Local Correction'),
        content: Text(
          s.isAr
              ? 'هل توافق على حفظ هذه الصورة مع التصنيف الصحيح محلياً على جهازك فقط لاستخدامها لاحقاً في إعادة تدريب النموذج؟'
              : 'Do you consent to saving this photo and the corrected label locally on your device for future retraining?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.isAr ? 'إلغاء' : 'Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.isAr ? 'أوافق' : 'I Consent')),
        ],
      ),
    );
    if (consent != true || !mounted) return;

    final p = SahniPalette.of(context);
    final picked = await showModalBottomSheet<FoodNutrition>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => _ManualFoodPickerSheet(
        nutritionService: widget.nutritionService,
        strings: s,
        userAllergens: const [],
      ),
    );
    if (picked == null) return;

    try {
      final dir = await getApplicationDocumentsDirectory();
      final corrDir = Directory('${dir.path}/corrections/${picked.id}');
      if (!corrDir.existsSync()) corrDir.createSync(recursive: true);
      final now = DateTime.now();
      final imgFile = File('${corrDir.path}/corr_${now.millisecondsSinceEpoch}.jpg');
      await imgFile.writeAsBytes(widget.imageBytes!);

      final db = await SahniDatabase.instance.database;
      await db.insert('correction_samples', {
        'image_path': imgFile.path,
        'predicted_id': widget.classification!.top3.first.id,
        'corrected_id': picked.id,
        'created_at': now.toIso8601String(),
      });

      // Also switch the selected plate item to the corrected food immediately
      setState(() {
        _plateItems
          ..clear()
          ..add(_PlateItem(food: picked, grams: picked.mediumGrams.toDouble()));
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.isAr
                ? 'تم حفظ التصحيح (${picked.nameAr}) محلياً بنجاح!'
                : 'Saved correction (${picked.nameEn}) locally!',
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _shareMealCard() async {
    try {
      final boundary = _shareCardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 2.2);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/sahni_meal_card.png');
      await f.writeAsBytes(bd.buffer.asUint8List());
      await NativeBridgeService.shareFile(
        filePath: f.path,
        mimeType: 'image/png',
        title: 'Sahni Meal Card',
      );
    } catch (_) {}
  }

  Future<void> _confirmAndLogPlate() async {
    if (_plateItems.isEmpty) return;
    // Check if any item on the plate triggers user's declared allergens before logging
    if (widget.userAllergens.isNotEmpty) {
      for (final item in _plateItems) {
        final hits = AllergenGuard.matchesFor(item.food, widget.userAllergens);
        if (hits.isNotEmpty) {
          final ok = await AllergenGuard.confirmBeforeSelecting(
            context,
            food: item.food,
            userAllergens: widget.userAllergens,
            isAr: widget.strings.isAr,
          );
          if (!ok || !mounted) return;
        }
      }
    }
    final now = DateTime.now();
    final dateKey = MealLogEntry.formatDateKey(widget.targetDate ?? now);

    // Save compact local thumbnail for Meal Photo Album if image was captured
    String? savedImgPath;
    if (widget.imageBytes != null) {
      try {
        final dir = await getApplicationDocumentsDirectory();
        final albumDir = Directory('${dir.path}/meal_album');
        if (!albumDir.existsSync()) albumDir.createSync(recursive: true);
        final outFile = File('${albumDir.path}/meal_${now.millisecondsSinceEpoch}.jpg');
        await outFile.writeAsBytes(widget.imageBytes!);
        savedImgPath = outFile.path;
      } catch (_) {}
    }

    final entries = <MealLogEntry>[];
    for (int i = 0; i < _plateItems.length; i++) {
      final item = _plateItems[i];
      final m = item.macros;
      entries.add(MealLogEntry(
        entryId: '${now.microsecondsSinceEpoch}_$i',
        dateKey: dateKey,
        mealType: _mealType,
        foodId: item.food.id,
        nameAr: item.food.nameAr,
        nameEn: item.food.nameEn,
        grams: item.grams,
        calories: m.calories,
        protein: m.protein,
        carbs: m.carbs,
        fat: m.fat,
        fiber: m.fiber,
        sugar: m.sugar,
        sodium: m.sodium,
        imagePath: i == 0 ? savedImgPath : null,
        timestamp: now,
      ));
    }
    if (!mounted) return;
    Navigator.of(context).pop(entries);
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    final cls = widget.classification;

    MacroNutrients totalMacros = MacroNutrients.zero;
    for (final item in _plateItems) {
      totalMacros = totalMacros + item.macros;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(s.mealAnalysis),
        actions: [
          if (_plateItems.isNotEmpty)
            IconButton(
              tooltip: s.isAr ? 'مشاركة بطاقة الوجبة' : 'Share Meal Card',
              onPressed: _shareMealCard,
              icon: const Icon(Icons.share_rounded),
            ),
          if (cls != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.primary.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '${cls.inferenceMs} ms • AI',
                    style: TextStyle(
                      fontSize: 11,
                      color: p.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
        children: [
          if (widget.imageBytes != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Image.memory(widget.imageBytes!, fit: BoxFit.cover),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.55),
                          ],
                          stops: const [0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: p.primary,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _plateItems.length > 1
                                    ? Icons.layers_rounded
                                    : Icons.check_circle_rounded,
                                size: 15,
                                color: p.isDark ? p.bg : Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _plateItems.isEmpty
                                    ? s.unknownFood
                                    : s.detectedCountBadge(_plateItems.length),
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: p.isDark ? p.bg : Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Multi-Item Plate Detected Banner
          if (cls != null && cls.isMultiItem)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    p.primary.withValues(alpha: 0.14),
                    p.accentCyan.withValues(alpha: 0.10),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.primary.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_mosaic_rounded, color: p.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.multiItemDetectedTitle,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Unknown Food Warning
          if (cls != null && cls.isUnknown)
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: p.accentAmber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.accentAmber.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  Icon(Icons.help_outline_rounded, color: p.accentAmber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.unknownBanner((cls.threshold * 100).round()),
                      style: const TextStyle(fontSize: 13, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),

          // Top-3 Model Suggestions (tap to include/add to plate!)
          if (cls != null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  s.top3Title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: p.textSecondary,
                  ),
                ),
                TextButton.icon(
                  onPressed: _openManualSearch,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: Text(s.addAnotherItem),
                ),
              ],
            ),
            if (widget.imageBytes != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _saveUserCorrection,
                  icon: Icon(Icons.fact_check_rounded, size: 17, color: p.accentAmber),
                  label: Text(
                    s.isAr ? 'التصنيف خاطئ؟ تصحيح وحفظ محلياً' : 'Wrong prediction? Correct & save locally',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.accentAmber),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: cls.top3.map((pred) {
                final isNotFood = pred.id == 'not_food';
                final match = widget.nutritionService.getById(pred.id);
                final isAdded = _plateItems.any((e) => e.food.id == pred.id);
                return FilterChip(
                  selected: isAdded,
                  showCheckmark: true,
                  selectedColor: p.primary.withValues(alpha: 0.18),
                  checkmarkColor: p.primary,
                  backgroundColor: p.surface,
                  side: BorderSide(color: isAdded ? p.primary : p.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  label: Text(
                    '${s.isAr ? pred.nameAr : pred.nameEn} • ${(pred.confidence * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: isAdded ? p.primary : p.textPrimary,
                    ),
                  ),
                  onSelected: (!isNotFood && match != null)
                      ? (_) => _addOrToggleFood(match, confidence: pred.confidence)
                      : null,
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
          ],

          // Selected Plate Items List (1 or multiple items!)
          if (_plateItems.isEmpty)
            ElevatedButton.icon(
              onPressed: _openManualSearch,
              style: ElevatedButton.styleFrom(
                backgroundColor: p.primary,
                foregroundColor: p.isDark ? p.bg : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.search_rounded),
              label: Text(
                s.chooseManually,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            )
          else ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${s.plateItemsTitle} (${_plateItems.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                if (cls == null)
                  TextButton.icon(
                    onPressed: _openManualSearch,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(s.addAnotherItem),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ...List.generate(_plateItems.length, (i) {
              final item = _plateItems[i];
              final m = item.macros;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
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
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: p.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Icon(Icons.restaurant_rounded, color: p.primary, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      s.isAr ? item.food.nameAr : item.food.nameEn,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (item.confidence != null) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: p.accentCyan.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${(item.confidence! * 100).round()}%',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: p.accentCyan,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${m.calories.round()} ${s.kcal} • ${s.protein} ${m.protein.toStringAsFixed(1)} • ${s.carbs} ${m.carbs.toStringAsFixed(1)} • ${s.fat} ${m.fat.toStringAsFixed(1)}',
                                style: TextStyle(fontSize: 11, color: p.textSecondary),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (_plateItems.length > 1)
                          IconButton(
                            onPressed: () => _removeAt(i),
                            icon: Icon(Icons.close_rounded, size: 20, color: p.accentCoral),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Quick Portion Chips + Household Measures + Fine +/- Stepper
                    Row(
                      children: [
                        _portionBtn(p, s, i, s.small, item.food.smallGrams),
                        const SizedBox(width: 6),
                        _portionBtn(p, s, i, s.medium, item.food.mediumGrams),
                        const SizedBox(width: 6),
                        _portionBtn(p, s, i, s.large, item.food.largeGrams),
                      ],
                    ),
                    if (item.food.householdMeasures.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: item.food.householdMeasures.map((hm) {
                          final active = (item.grams - hm.grams).abs() <= 2;
                          return ActionChip(
                            backgroundColor: active
                                ? p.accentCyan.withValues(alpha: 0.18)
                                : p.surfaceElevated,
                            side: BorderSide(color: active ? p.accentCyan : p.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            label: Text(
                              '${s.isAr ? hm.nameAr : hm.nameEn} (${hm.grams.round()}${s.gramShort})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: active ? p.accentCyan : p.textPrimary,
                              ),
                            ),
                            onPressed: () => _setItemGrams(i, hm.grams),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        IconButton.filledTonal(
                          onPressed: () => _setItemGrams(i, item.grams - 25),
                          icon: const Icon(Icons.remove_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: p.primary,
                              inactiveTrackColor: p.surfaceElevated,
                              thumbColor: p.primary,
                              trackHeight: 4,
                            ),
                            child: Slider(
                              value: item.grams.clamp(20.0, 800.0),
                              min: 20,
                              max: 800,
                              divisions: 78,
                              onChanged: (v) => _setItemGrams(i, v),
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () => _setItemGrams(i, item.grams + 25),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${item.grams.round()} ${s.gramShort}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),

            // Smart Health Insight Banner for the full plate
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: p.accentCyan.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.accentCyan.withValues(alpha: 0.30)),
              ),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: p.accentCyan, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.mealInsightTitle(
                        totalMacros.calories,
                        totalMacros.protein,
                        totalMacros.fat,
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Allergen Alert Banner (if any selected item overlaps user's allergens)
            if (widget.userAllergens.isNotEmpty) ...[
              Builder(builder: (_) {
                final hits = <String>{};
                for (final item in _plateItems) {
                  for (final a in item.food.allergens) {
                    if (widget.userAllergens.contains(a)) hits.add(a);
                  }
                }
                if (hits.isEmpty) return const SizedBox.shrink();
                return Container(
                  padding: const EdgeInsets.all(13),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: p.accentCoral.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.accentCoral.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: p.accentCoral),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s.isAr
                              ? 'تنبيه حساسية (${AllergenGuard.formatList(hits.toList(), true)}): قد يحتوي هذا الطعام على مسببات حساسية لديك. تنبيه: الصورة لا تكشف المكونات المخفية.'
                              : 'Allergen alert (${AllergenGuard.formatList(hits.toList(), false)}): This food may contain your allergens. Note: photos cannot reveal hidden ingredients.',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],

            // Transparent Meal Score Card (0-100 with explicit published rules)
            Builder(builder: (_) {
              final scoreRes = NutritionScoringService.scoreMeal(totalMacros);
              final reasons = s.isAr ? scoreRes.reasonsAr : scoreRes.reasonsEn;
              return Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${scoreRes.grade} • ${scoreRes.score}/100',
                            style: TextStyle(fontWeight: FontWeight.w900, color: p.primary, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            s.isAr ? 'تقييم الوجبة (قواعد معلنة)' : 'Transparent Meal Score',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    if (reasons.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: reasons
                            .map((r) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: p.surfaceElevated,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(r, style: TextStyle(fontSize: 11, color: p.textSecondary, fontWeight: FontWeight.w600)),
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),

            // Meal Type Selector (Breakfast / Lunch / Dinner / Snack)
            Container(
              padding: const EdgeInsets.all(10),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: MealType.values.map((mt) {
                  final active = _mealType == mt;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _mealType = mt),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: active ? p.primary.withValues(alpha: 0.16) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: active ? p.primary : Colors.transparent),
                        ),
                        child: Text(
                          mt.label(s.isAr),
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
            ),

            // Combined Plate Nutrition Summary Card (wrapped in RepaintBoundary for PNG Meal Share Card!)
            RepaintBoundary(
              key: _shareCardKey,
              child: Container(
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          s.totalPlateNutrition,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        Text(
                          s.appName,
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: p.primary),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _macroTile(p, s.kcal, totalMacros.calories.toStringAsFixed(0), 'kcal', p.primary),
                      const SizedBox(width: 8),
                      _macroTile(p, s.protein, totalMacros.protein.toStringAsFixed(1), s.gramShort, p.accentCyan),
                      const SizedBox(width: 8),
                      _macroTile(p, s.carbs, totalMacros.carbs.toStringAsFixed(1), s.gramShort, p.accentAmber),
                      const SizedBox(width: 8),
                      _macroTile(p, s.fat, totalMacros.fat.toStringAsFixed(1), s.gramShort, p.accentCoral),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Micro-nutrients: Fiber, Sugar, Sodium (explicitly shows "غير متوفر" / "N/A" if null!)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: p.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _microLabel(
                          p,
                          s.isAr ? 'ألياف' : 'Fiber',
                          totalMacros.fiber != null
                              ? '${totalMacros.fiber!.toStringAsFixed(1)} ${s.gramShort}'
                              : (s.isAr ? 'غير متوفر' : 'N/A'),
                        ),
                        _microLabel(
                          p,
                          s.isAr ? 'سكر' : 'Sugar',
                          totalMacros.sugar != null
                              ? '${totalMacros.sugar!.toStringAsFixed(1)} ${s.gramShort}'
                              : (s.isAr ? 'غير متوفر' : 'N/A'),
                        ),
                        _microLabel(
                          p,
                          s.isAr ? 'صوديوم' : 'Sodium',
                          totalMacros.sodium != null
                              ? '${totalMacros.sodium!.round()} ${s.isAr ? "ملجم" : "mg"}'
                              : (s.isAr ? 'غير متوفر' : 'N/A'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${s.sourceLabel}: USDA FoodData Central (${_plateItems.map((e) => e.food.usdaFdcId).join(" • ")})',
                    style: TextStyle(fontSize: 11, color: p.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(s.disclaimer, style: TextStyle(fontSize: 11, color: p.accentAmber)),
                ],
              ),
            ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _confirmAndLogPlate,
                style: ElevatedButton.styleFrom(
                  backgroundColor: p.primary,
                  foregroundColor: p.isDark ? p.bg : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                icon: const Icon(Icons.add_task_rounded),
                label: Text(
                  s.addPlateToToday(_plateItems.length),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _portionBtn(SahniPalette p, AppStrings s, int itemIdx, String label, int grams) {
    final active = (_plateItems[itemIdx].grams.round() - grams).abs() <= 4;
    return Expanded(
      child: GestureDetector(
        onTap: () => _setItemGrams(itemIdx, grams.toDouble()),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? p.primary.withValues(alpha: 0.16) : p.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? p.primary : Colors.transparent),
          ),
          child: Column(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: active ? p.primary : p.textPrimary,
                ),
              ),
              Text(
                '$grams ${s.gramShort}',
                style: TextStyle(fontSize: 10, color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _microLabel(SahniPalette p, String title, String value) {
    return Column(
      children: [
        Text(title, style: TextStyle(fontSize: 10, color: p.textSecondary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _macroTile(SahniPalette p, String title, String val, String unit, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.28)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            Text(unit, style: TextStyle(fontSize: 10, color: p.textSecondary)),
            const SizedBox(height: 2),
            Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class _ManualFoodPickerSheet extends StatefulWidget {
  final NutritionService nutritionService;
  final AppStrings strings;
  final List<String> userAllergens;

  const _ManualFoodPickerSheet({
    required this.nutritionService,
    required this.strings,
    this.userAllergens = const [],
  });

  @override
  State<_ManualFoodPickerSheet> createState() => _ManualFoodPickerSheetState();
}

class _ManualFoodPickerSheetState extends State<_ManualFoodPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;
    final items = widget.nutritionService.search(_query);

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollCtrl) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                autofocus: true,
                decoration: InputDecoration(
                  hintText: s.searchHint,
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: p.surfaceElevated,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  controller: scrollCtrl,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final f = items[i];
                    final hits = AllergenGuard.matchesFor(f, widget.userAllergens);
                    final hasAllergen = hits.isNotEmpty;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: hasAllergen
                            ? BorderSide(color: p.accentCoral.withValues(alpha: 0.7), width: 1.3)
                            : BorderSide.none,
                      ),
                      tileColor: hasAllergen
                          ? p.accentCoral.withValues(alpha: 0.10)
                          : p.surfaceElevated,
                      title: Text(
                        s.isAr ? f.nameAr : f.nameEn,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s.isAr ? f.nameEn : f.nameAr} • ${f.per100g.calories.round()} ${s.kcal} / 100 ${s.gramShort}',
                            style: TextStyle(fontSize: 12, color: p.textSecondary),
                          ),
                          if (hasAllergen)
                            Text(
                              s.isAr
                                  ? '⚠️ تحذير حساسية: ${AllergenGuard.formatList(hits, true)}'
                                  : '⚠️ Allergy warning: ${AllergenGuard.formatList(hits, false)}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: p.accentCoral,
                              ),
                            ),
                        ],
                      ),
                      trailing: Icon(
                        hasAllergen ? Icons.warning_amber_rounded : Icons.add_circle_rounded,
                        color: hasAllergen ? p.accentCoral : p.primary,
                      ),
                      onTap: () async {
                        if (hasAllergen) {
                          final ok = await AllergenGuard.confirmBeforeSelecting(
                            context,
                            food: f,
                            userAllergens: widget.userAllergens,
                            isAr: s.isAr,
                          );
                          if (!ok || !context.mounted) return;
                        }
                        if (!context.mounted) return;
                        Navigator.of(context).pop(f);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
