import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../l10n/app_strings.dart';
import '../../services/food_classifier_service.dart';
import '../theme/sahni_theme.dart';

class CropBoxResult {
  final Uint8List croppedBytes;
  final ClassificationMode mode;

  const CropBoxResult({required this.croppedBytes, required this.mode});
}

class _CropRequest {
  final Uint8List rawBytes;
  final double leftFrac;
  final double topFrac;
  final double widthFrac;
  final double heightFrac;

  const _CropRequest({
    required this.rawBytes,
    required this.leftFrac,
    required this.topFrac,
    required this.widthFrac,
    required this.heightFrac,
  });
}

/// Top-level pure isolate entry point for Flutter `compute(...)`.
/// Never captures any State/BuildContext reference (safe in Android AOT release).
Uint8List _cropImageTask(_CropRequest req) {
  return cropNormalizedBytes(
    req.rawBytes,
    leftFrac: req.leftFrac,
    topFrac: req.topFrac,
    widthFrac: req.widthFrac,
    heightFrac: req.heightFrac,
  );
}

/// Safe pure cropping function usable directly in tests or isolates.
Uint8List cropNormalizedBytes(
  Uint8List rawBytes, {
  required double leftFrac,
  required double topFrac,
  required double widthFrac,
  required double heightFrac,
}) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return rawBytes;
  final upright = img.bakeOrientation(decoded);
  if (upright.width <= 4 || upright.height <= 4) return rawBytes;

  final x = (leftFrac.clamp(0.0, 0.99) * upright.width).round().clamp(0, upright.width - 1);
  final y = (topFrac.clamp(0.0, 0.99) * upright.height).round().clamp(0, upright.height - 1);
  final maxW = math.max(1, upright.width - x);
  final maxH = math.max(1, upright.height - y);
  final minW = math.min(16, maxW);
  final minH = math.min(16, maxH);
  final w = (widthFrac.clamp(0.01, 1.0) * upright.width).round().clamp(minW, maxW);
  final h = (heightFrac.clamp(0.01, 1.0) * upright.height).round().clamp(minH, maxH);

  final cropped = img.copyCrop(upright, x: x, y: y, width: w, height: h);
  return Uint8List.fromList(img.encodeJpg(cropped, quality: 90));
}

/// Interactive user crop box + Single Dish (v2) vs Multi-Item Plate (v4) selector
/// shown right before TFLite classification (0 external packages).
class CropBoxScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final AppStrings strings;
  final ClassificationMode initialMode;

  const CropBoxScreen({
    super.key,
    required this.imageBytes,
    required this.strings,
    this.initialMode = ClassificationMode.singleDish,
  });

  @override
  State<CropBoxScreen> createState() => _CropBoxScreenState();
}

class _CropBoxScreenState extends State<CropBoxScreen> {
  // Normalized crop rectangle relative to the displayed image rect in [0..1]
  double _left = 0.08;
  double _top = 0.08;
  double _width = 0.84;
  double _height = 0.84;
  double _imageAspect = 1.0;
  late ClassificationMode _mode;
  bool _cropping = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _decodeAspectRatio();
  }

  Future<void> _decodeAspectRatio() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (mounted && w > 0 && h > 0) {
        setState(() => _imageAspect = w / h);
      }
    } catch (_) {}
  }

  Future<void> _confirm({required bool useFullImage}) async {
    if (_cropping) return;
    if (useFullImage) {
      Navigator.of(context).pop(CropBoxResult(
        croppedBytes: widget.imageBytes,
        mode: _mode,
      ));
      return;
    }
    setState(() => _cropping = true);
    Uint8List out = widget.imageBytes;
    try {
      final req = _CropRequest(
        rawBytes: widget.imageBytes,
        leftFrac: _left.clamp(0.0, 0.95),
        topFrac: _top.clamp(0.0, 0.95),
        widthFrac: _width.clamp(0.05, 1.0),
        heightFrac: _height.clamp(0.05, 1.0),
      );
      out = await compute(_cropImageTask, req).timeout(
        const Duration(seconds: 12),
        onTimeout: () => _cropImageTask(req),
      );
    } catch (_) {
      // Fallback safely on main isolate or original image so button NEVER hangs
      try {
        out = _cropImageTask(_CropRequest(
          rawBytes: widget.imageBytes,
          leftFrac: _left.clamp(0.0, 0.95),
          topFrac: _top.clamp(0.0, 0.95),
          widthFrac: _width.clamp(0.05, 1.0),
          heightFrac: _height.clamp(0.05, 1.0),
        ));
      } catch (_) {
        out = widget.imageBytes;
      }
    } finally {
      if (mounted) {
        setState(() => _cropping = false);
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(CropBoxResult(croppedBytes: out, mode: _mode));
  }

  @override
  Widget build(BuildContext context) {
    final p = SahniPalette.of(context);
    final s = widget.strings;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isAr ? 'تحديد الطبق قبل التحليل' : 'Crop & Select Mode'),
        actions: [
          TextButton(
            onPressed: _cropping ? null : () => _confirm(useFullImage: true),
            child: Text(
              s.isAr ? 'الصورة كاملة' : 'Full Image',
              style: TextStyle(color: p.primary, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Single Dish (v2) vs Multi-Item Plate (v4) Selector
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SegmentedButton<ClassificationMode>(
              segments: [
                ButtonSegment(
                  value: ClassificationMode.singleDish,
                  icon: const Icon(Icons.restaurant_rounded, size: 17),
                  label: Text(s.isAr ? 'طبق واحد (v6)' : 'Single Dish (v6)'),
                ),
                ButtonSegment(
                  value: ClassificationMode.multiItem,
                  icon: const Icon(Icons.layers_rounded, size: 17),
                  label: Text(s.isAr ? 'عدة أصناف (v6)' : 'Multi-Item (v6)'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (set) => setState(() => _mode = set.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              s.isAr
                  ? 'اسحب المربع لتحريكه، أو اسحب الزاوية السفلية لتغيير حجمه حول الطعام المطلوب.'
                  : 'Drag the box to move, or drag the corner handle to resize around the food.',
              style: TextStyle(fontSize: 12, color: p.textSecondary),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                child: AspectRatio(
                  aspectRatio: _imageAspect.clamp(0.4, 2.5),
                  child: LayoutBuilder(
                    builder: (ctx, box) {
                      final bw = math.max(1.0, box.maxWidth);
                      final bh = math.max(1.0, box.maxHeight);
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Image.memory(widget.imageBytes, fit: BoxFit.fill),
                          ),
                          GestureDetector(
                            onPanUpdate: (d) {
                              setState(() {
                                _left = (_left + d.delta.dx / bw).clamp(0.0, 1.0 - _width);
                                _top = (_top + d.delta.dy / bh).clamp(0.0, 1.0 - _height);
                              });
                            },
                            child: CustomPaint(
                              painter: _CropOverlayPainter(
                                rect: Rect.fromLTWH(
                                  _left * bw,
                                  _top * bh,
                                  _width * bw,
                                  _height * bh,
                                ),
                                color: p.primary,
                              ),
                            ),
                          ),
                          // Bottom-right resize handle
                          Positioned(
                            left: ((_left + _width) * bw - 18).clamp(0.0, math.max(0.0, bw - 36)),
                            top: ((_top + _height) * bh - 18).clamp(0.0, math.max(0.0, bh - 36)),
                            child: GestureDetector(
                              onPanUpdate: (d) {
                                setState(() {
                                  _width = math.max(0.22, (_width + d.delta.dx / bw)).clamp(0.22, 1.0 - _left);
                                  _height = math.max(0.22, (_height + d.delta.dy / bh)).clamp(0.22, 1.0 - _top);
                                });
                              },
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: p.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2.5),
                                ),
                                child: Icon(Icons.open_in_full_rounded, size: 16, color: p.isDark ? p.bg : Colors.white),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _cropping ? null : () => _confirm(useFullImage: false),
                style: ElevatedButton.styleFrom(
                  backgroundColor: p.primary,
                  foregroundColor: p.isDark ? p.bg : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
                icon: _cropping
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.crop_rounded),
                label: Text(
                  _cropping
                      ? (s.isAr ? 'جاري القص...' : 'Cropping...')
                      : (s.isAr ? 'قص وتحليل المحدد' : 'Crop & Analyze Selection'),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final Rect rect;
  final Color color;

  _CropOverlayPainter({required this.rect, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = Colors.black.withValues(alpha: 0.45);
    final outer = Path()..addRect(Offset.zero & size);
    final inner = Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(14)));
    final cutout = Path.combine(PathOperation.difference, outer, inner);
    canvas.drawPath(cutout, dim);

    final border = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(14)), border);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter old) => old.rect != rect;
}
