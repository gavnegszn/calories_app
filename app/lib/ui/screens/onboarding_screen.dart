import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/app_settings_service.dart';
import '../theme/sahni_theme.dart';

class OnboardingScreen extends StatefulWidget {
  final AppSettingsService settings;
  final VoidCallback onFinished;

  const OnboardingScreen({
    super.key,
    required this.settings,
    required this.onFinished,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('sahni_onboarding_done', true);
    widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final isAr = widget.settings.isArabic;

    final slides = [
      (
        Icons.center_focus_strong_rounded,
        p.primary,
        isAr ? 'مرحباً بك في وجبتي' : 'Welcome to Wajbati',
        isAr
            ? 'صوّر وجبتك أو طبقك متعدد الأصناف ليتعرف عليها الذكاء الاصطناعي فوراً بالكامل بدون إنترنت.'
            : 'Snap a single dish or multi-item plate for instant on-device AI recognition — 100% offline.',
      ),
      (
        Icons.restaurant_menu_rounded,
        p.accentCyan,
        isAr ? 'أكثر من 320 طعاماً موثقاً' : '320+ Verified USDA Foods',
        isAr
            ? 'ابحث في قاعدة USDA الرسمية، أنشئ وصفاتك الخاصة وأكلاتك اليمنية، وتابع سعراتك وبروتينك والماء بسهولة.'
            : 'Search verified USDA data, build custom recipes & Yemeni dishes, and track calories, macros & water.',
      ),
      (
        Icons.verified_user_rounded,
        p.accentAmber,
        isAr ? 'خصوصية كاملة وتنبيه طبي' : 'Total Privacy & Safety',
        isAr
            ? 'جميع بياناتك وصورك محفوظة على هاتفك فقط مع إمكانية النسخ الاحتياطي أو الحذف في أي وقت. القيم الغذائية تقديرية وليست نصيحة طبية.'
            : 'All data stays locally on your phone with full JSON/CSV backup and wipe control. Nutritional figures are estimates, not medical advice.',
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => widget.settings.setLanguage(isAr ? 'en' : 'ar'),
                    child: Text(isAr ? 'English' : 'العربية'),
                  ),
                  TextButton(
                    onPressed: _complete,
                    child: Text(isAr ? 'تخطي' : 'Skip'),
                  ),
                ],
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: slides.length,
                  onPageChanged: (idx) => setState(() => _page = idx),
                  itemBuilder: (_, i) {
                    final (icon, color, title, desc) = slides[i];
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 112,
                          height: 112,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                            border: Border.all(color: color.withValues(alpha: 0.4), width: 2),
                          ),
                          child: Icon(icon, size: 54, color: color),
                        ),
                        const SizedBox(height: 30),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          desc,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: p.textSecondary, height: 1.55),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  slides.length,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: _page == i ? 26 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _page == i ? p.primary : p.border,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    if (_page < slides.length - 1) {
                      _pageCtrl.nextPage(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                      );
                    } else {
                      _complete();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.primary,
                    foregroundColor: p.isDark ? p.bg : Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  child: Text(
                    _page == slides.length - 1
                        ? (isAr ? 'ابدأ الآن' : 'Get Started')
                        : (isAr ? 'التالي' : 'Next'),
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
