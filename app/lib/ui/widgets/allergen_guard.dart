import 'package:flutter/material.dart';

import '../../models/food_models.dart';
import '../theme/sahni_theme.dart';

class AllergenGuard {
  static const Map<String, ({String ar, String en})> labels = {
    'dairy': (ar: 'ألبان', en: 'Dairy'),
    'gluten': (ar: 'جلوتين', en: 'Gluten'),
    'eggs': (ar: 'بيض', en: 'Eggs'),
    'nuts': (ar: 'مكسرات', en: 'Nuts'),
    'peanuts': (ar: 'فول سوداني', en: 'Peanuts'),
    'fish': (ar: 'سمك', en: 'Fish'),
    'shellfish': (ar: 'محار', en: 'Shellfish'),
    'soy': (ar: 'صويا', en: 'Soy'),
    'sesame': (ar: 'سمسم', en: 'Sesame'),
  };

  static String labelFor(String key, bool isAr) {
    final entry = labels[key];
    if (entry == null) return key;
    return isAr ? entry.ar : entry.en;
  }

  /// Returns the subset of [food.allergens] that overlap [userAllergens].
  static List<String> matchesFor(FoodNutrition food, List<String> userAllergens) {
    if (userAllergens.isEmpty || food.allergens.isEmpty) return const [];
    return food.allergens.where((a) => userAllergens.contains(a)).toList();
  }

  static String formatList(List<String> keys, bool isAr) {
    return keys.map((k) => labelFor(k, isAr)).join(isAr ? '، ' : ', ');
  }

  /// Shows a clear warning dialog BEFORE the user selects or adds a food
  /// that contains one or more of their declared allergens.
  /// Returns true only if the user explicitly chooses to proceed anyway.
  static Future<bool> confirmBeforeSelecting(
    BuildContext context, {
    required FoodNutrition food,
    required List<String> userAllergens,
    required bool isAr,
  }) async {
    final hits = matchesFor(food, userAllergens);
    if (hits.isEmpty) return true;

    final p = SahniPalette.of(context);
    final foodName = isAr ? food.nameAr : food.nameEn;
    final allergenText = formatList(hits, isAr);

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: p.accentCoral.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.warning_amber_rounded, color: p.accentCoral, size: 30),
        ),
        title: Text(
          isAr ? 'تحذير حساسية الطعام!' : 'Food Allergy Warning!',
          style: TextStyle(fontWeight: FontWeight.w900, color: p.accentCoral),
          textAlign: TextAlign.center,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isAr
                  ? 'الطعام "$foodName" قد يحتوي على ($allergenText)، وهو ضمن قائمة الحساسية المسجلة في ملفك الشخصي.'
                  : '"$foodName" may contain ($allergenText), which is listed in your allergy profile.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.45),
            ),
            const SizedBox(height: 10),
            Text(
              isAr
                  ? 'هل أنت متأكد أنك تريد اختيار هذا الطعام؟'
                  : 'Are you sure you want to select this food?',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textSecondary),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.primary,
              foregroundColor: p.isDark ? p.bg : Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'تراجع (آمن)' : 'Cancel (Safe)'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: p.accentCoral),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isAr ? 'متابعة على مسؤوليتي' : 'Proceed Anyway'),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  /// Shows a clear warning dialog BEFORE any destructive delete action.
  static Future<bool> confirmDelete(
    BuildContext context, {
    required bool isAr,
    required String titleAr,
    required String titleEn,
    required String messageAr,
    required String messageEn,
    String? confirmLabelAr,
    String? confirmLabelEn,
  }) async {
    final p = SahniPalette.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        icon: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: p.accentCoral.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.delete_forever_rounded, color: p.accentCoral, size: 30),
        ),
        title: Text(
          isAr ? titleAr : titleEn,
          style: TextStyle(fontWeight: FontWeight.w900, color: p.accentCoral),
          textAlign: TextAlign.center,
        ),
        content: Text(
          isAr ? messageAr : messageEn,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isAr ? 'إلغاء' : 'Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              isAr ? (confirmLabelAr ?? 'نعم، احذف') : (confirmLabelEn ?? 'Yes, Delete'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    return confirmed == true;
  }
}
