class AppStrings {
  final bool isAr;
  const AppStrings(this.isAr);

  String get appName => isAr ? 'وجبتي' : 'Wajbati';
  String get appTagline => isAr ? 'محلل وجباتك الذكي' : 'Smart Meal Analyzer';
  String get offlineBadge => isAr ? 'يعمل بدون إنترنت' : '100% Offline';

  String get tabToday => isAr ? 'اليوم' : 'Today';
  String get tabStats => isAr ? 'الإحصائيات' : 'Stats';
  String get tabCatalog => isAr ? 'الأصناف' : 'Foods';
  String get tabSettings => isAr ? 'الإعدادات' : 'Settings';

  String get scanMeal => isAr ? 'مسح الوجبة' : 'Scan Meal';
  String get takePhoto => isAr ? 'التقاط صورة بالكاميرا' : 'Take a Photo';
  String get takePhotoSub => isAr ? 'يدعم صنف واحد أو طبق متعدد الأصناف تلقائياً' : 'Auto-detects single or multi-item plates';
  String get pickGallery => isAr ? 'اختيار من المعرض' : 'Choose from Gallery';
  String get pickGallerySub => isAr ? 'تحليل فوري لصور الوجبات المحفوظة' : 'Instant analysis for saved meal photos';
  String get addManual => isAr ? 'إضافة صنف يدوياً' : 'Log Food Manually';

  String get analyzing => isAr ? 'جاري مسح الطبق وتحليل الأصناف...' : 'Scanning plate & detecting items...';
  String get caloriesToday => isAr ? 'سعرة اليوم' : 'kcal today';
  String goalOf(int g) => isAr ? 'من هدف $g سعرة' : 'of $g kcal goal';
  String get remaining => isAr ? 'المتبقي' : 'Left';
  String get kcal => isAr ? 'سعرة' : 'kcal';
  String get gramShort => isAr ? 'جم' : 'g';

  String get protein => isAr ? 'بروتين' : 'Protein';
  String get carbs => isAr ? 'كارب' : 'Carbs';
  String get fat => isAr ? 'دهون' : 'Fat';

  String get waterTitle => isAr ? 'شرب الماء اليوم' : 'Daily Hydration';
  String get waterCups => isAr ? 'أكواب' : 'cups';
  String get disclaimer => isAr
      ? 'القيم الغذائية تقديرية من USDA FoodData Central وليست نصيحة طبية.'
      : 'Nutritional values are USDA estimates, not medical advice.';

  String get todayLog => isAr ? 'وجبات اليوم' : "Today's Meals";
  String get clearAll => isAr ? 'مسح الكل' : 'Clear All';
  String get noMealsYet => isAr ? 'لم تسجّل أي وجبة بعد' : 'No meals logged today';
  String get noMealsHint => isAr
      ? 'اضغط زر المسح بالأسفل لتصوير وجبة واحدة أو طبق فيه عدة أصناف.'
      : 'Tap Scan below to capture a single dish or a multi-item plate.';

  // Scan Result & Multi-Item Plate Builder
  String get mealAnalysis => isAr ? 'تحليل الطبق' : 'Plate Analysis';
  String get multiItemDetectedTitle => isAr ? 'تم اكتشاف وجبة متعددة الأصناف!' : 'Multi-Item Plate Detected!';
  String detectedCountBadge(int n) => isAr
      ? (n == 1 ? 'صنف واحد مكتشف' : '$n أصناف مكتشفة في الطبق')
      : (n == 1 ? '1 item detected' : '$n items detected on plate');
  String get plateItemsTitle => isAr ? 'مكونات الطبق المختارة' : 'Selected Plate Items';
  String get addAnotherItem => isAr ? 'إضافة صنف آخر للطبق' : 'Add Another Item';
  String get top3Title => isAr ? 'اقتراحات النموذج (أعلى 3)' : 'Model Suggestions (Top-3)';
  String get manualSearch => isAr ? 'بحث يدوي' : 'Manual Search';
  String get unknownFood => isAr ? 'غير معروف' : 'Unknown';
  String unknownBanner(int pct) => isAr
      ? 'لم يتأكد النموذج من نوع الطعام (العتبة $pct%). يمكنك اختيار الصنف من الاقتراحات أو البحث يدوياً.'
      : 'Confidence below $pct%. Pick a suggestion below or search manually.';

  String get small => isAr ? 'صغير' : 'Small';
  String get medium => isAr ? 'وسط' : 'Medium';
  String get large => isAr ? 'كبير' : 'Large';
  String get totalPlateNutrition => isAr ? 'إجمالي القيم للطبق كامل' : 'Combined Plate Nutrition';
  String get estimatedBadge => isAr ? 'تقديرية' : 'Estimated';
  String addPlateToToday(int count) => isAr
      ? (count > 1 ? 'إضافة الطبق كامل ($count أصناف)' : 'إضافة إلى سجل اليوم')
      : (count > 1 ? 'Log Full Plate ($count items)' : 'Add to Today');
  String get chooseManually => isAr ? 'اختر صنفاً يدوياً' : 'Choose Food Manually';
  String get searchHint => isAr ? 'ابحث بالعربي أو الإنجليزي...' : 'Search in Arabic or English...';
  String get sourceLabel => isAr ? 'المصدر' : 'Source';

  // Catalog categories
  String get catAll => isAr ? 'الكل' : 'All';
  String get catFruits => isAr ? 'فواكه' : 'Fruits';
  String get catGlobal => isAr ? 'عالمية' : 'Global';
  String get catArabic => isAr ? 'عربية' : 'Arabic';

  // Settings
  String get settingsTitle => isAr ? 'الإعدادات' : 'Settings';
  String get appearanceSection => isAr ? 'المظهر واللغة' : 'Appearance & Language';
  String get darkMode => isAr ? 'الوضع الليلي' : 'Dark Mode';
  String get lightMode => isAr ? 'الوضع النهاري' : 'Light Mode';
  String get themeSubtitle => isAr ? 'تبديل فوري بين التصميم الليلي والنهاري' : 'Instant switch between Dark and Light';
  String get language => isAr ? 'لغة التطبيق' : 'App Language';
  String get languageSubtitle => isAr ? 'العربية (RTL) / English (LTR)' : 'Arabic (RTL) / English (LTR)';
  String get goalsSection => isAr ? 'الأهداف اليومية' : 'Daily Targets';
  String get dailyCalorieGoal => isAr ? 'هدف السعرات اليومي' : 'Daily Calorie Goal';
  String get dailyWaterGoal => isAr ? 'هدف الماء (أكواب)' : 'Daily Water Goal (cups)';
  String get save => isAr ? 'حفظ التغييرات' : 'Save Changes';
  String get aboutModel => isAr ? 'محرك الذكاء الاصطناعي المحلي' : 'On-Device AI Engine';
  String get aboutModelDesc => isAr
      ? 'MobileNetV3Large v6 + مسح مكاني ذكي لـ 5 مناطق (يدعم الأطباق المفردة والمتعددة) • 41 صنفاً (بما فيها السلتة/الفحسة والمندي والمعصوب والبيض والجبن) • بدون إنترنت.'
      : 'MobileNetV3Large v6 + 5-Region Spatial Multi-Item Scan • 41 classes (Yemeni & everyday foods) • 100% Offline.';

  // Stats
  String get statsTitle => isAr ? 'تطور السعرات — آخر 7 أيام' : '7-Day Calorie Trend';
  String get avgDailyKcal => isAr ? 'المتوسط اليومي' : 'Daily Average';
  String get activeDays => isAr ? 'أيام الالتزام' : 'Active Days';
  String get todayMacrosSplit => isAr ? 'توزيع المغذيات اليوم' : "Today's Macro Split";

  // Smart Health Insights
  String mealInsightTitle(double kcal, double protein, double fat) {
    if (protein >= 22 && kcal <= 550) {
      return isAr ? 'اختيار ممتاز: غني بالبروتين ومناسب للعضلات' : 'Great choice: High protein & lean';
    }
    if (kcal <= 170) {
      return isAr ? 'وجبة خفيفة ومنعشة ومنخفضة السعرات' : 'Light, refreshing & low-calorie';
    }
    if (fat >= 25 || kcal >= 650) {
      return isAr ? 'وجبة عالية السعرات — وازن باقي وجبات يومك' : 'Energy-dense plate — balance later meals';
    }
    return isAr ? 'وجبة متوازنة العناصر الغذائية' : 'Well-balanced meal choice';
  }
}
