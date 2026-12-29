import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/app_settings_service.dart';
import 'services/pin_lock_service.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/onboarding_screen.dart';
import 'ui/screens/pin_lock_screen.dart';
import 'ui/theme/sahni_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = AppSettingsService();
  await settings.load();
  final prefs = await SharedPreferences.getInstance();
  final onboardingDone = prefs.getBool('sahni_onboarding_done') ?? false;
  final pinEnabled = await PinLockService.isPinEnabled();
  runApp(SahniApp(
    settings: settings,
    onboardingDone: onboardingDone,
    pinLockedInitially: pinEnabled,
  ));
}

class SahniApp extends StatefulWidget {
  final AppSettingsService settings;
  final bool onboardingDone;
  final bool pinLockedInitially;

  const SahniApp({
    super.key,
    required this.settings,
    required this.onboardingDone,
    required this.pinLockedInitially,
  });

  @override
  State<SahniApp> createState() => _SahniAppState();
}

class _SahniAppState extends State<SahniApp> {
  late bool _showOnboarding;
  late bool _locked;

  @override
  void initState() {
    super.initState();
    _showOnboarding = !widget.onboardingDone;
    _locked = widget.pinLockedInitially;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        Widget screen;
        if (_locked) {
          screen = PinLockScreen(
            isArabic: widget.settings.isArabic,
            onSuccess: () => setState(() => _locked = false),
          );
        } else if (_showOnboarding) {
          screen = OnboardingScreen(
            settings: widget.settings,
            onFinished: () => setState(() => _showOnboarding = false),
          );
        } else {
          screen = HomeScreen(settings: widget.settings);
        }

        return MaterialApp(
          title: widget.settings.isArabic ? 'وجبتي' : 'Wajbati',
          debugShowCheckedModeBanner: false,
          theme: SahniTheme.build(false),
          darkTheme: SahniTheme.build(true),
          themeMode:
              widget.settings.isDarkMode ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            return Directionality(
              textDirection: widget.settings.isArabic
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: screen,
        );
      },
    );
  }
}
