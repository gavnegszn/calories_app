import 'package:flutter/material.dart';

import '../../services/pin_lock_service.dart';
import '../theme/sahni_theme.dart';

class PinLockScreen extends StatefulWidget {
  final bool isArabic;
  final bool isSetupMode;
  final VoidCallback onSuccess;

  const PinLockScreen({
    super.key,
    required this.isArabic,
    this.isSetupMode = false,
    required this.onSuccess,
  });

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  String _pin = '';
  String? _error;

  Future<void> _onDigit(String d) async {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == 4) {
      if (widget.isSetupMode) {
        await PinLockService.setPin(_pin);
        widget.onSuccess();
      } else {
        final ok = await PinLockService.verifyPin(_pin);
        if (ok) {
          widget.onSuccess();
        } else {
          setState(() {
            _pin = '';
            _error = widget.isArabic ? 'الرمز غير صحيح' : 'Incorrect PIN';
          });
        }
      }
    }
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final isAr = widget.isArabic;

    return Scaffold(
      appBar: widget.isSetupMode
          ? AppBar(title: Text(isAr ? 'تعيين رمز القفل (PIN)' : 'Set 4-Digit PIN'))
          : null,
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_rounded, size: 48, color: p.primary),
            const SizedBox(height: 16),
            Text(
              widget.isSetupMode
                  ? (isAr ? 'أدخل رمزاً جديداً من 4 أرقام' : 'Enter a new 4-digit PIN')
                  : (isAr ? 'أدخل رمز قفل صحني' : 'Enter Sahni PIN'),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(4, (i) {
                final filled = i < _pin.length;
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: filled ? p.primary : Colors.transparent,
                    border: Border.all(color: p.primary, width: 2),
                  ),
                );
              }),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: p.accentCoral, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 36),
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
              ['', '0', 'del'],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: row.map((key) {
                    if (key.isEmpty) return const SizedBox(width: 82, height: 64);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: SizedBox(
                        width: 66,
                        height: 64,
                        child: ElevatedButton(
                          onPressed: key == 'del' ? _onBackspace : () => _onDigit(key),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: p.surface,
                            foregroundColor: p.textPrimary,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(color: p.border),
                            ),
                          ),
                          child: key == 'del'
                              ? const Icon(Icons.backspace_outlined, size: 22)
                              : Text(key, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
