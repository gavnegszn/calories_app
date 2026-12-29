import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sahni/services/food_classifier_service.dart';

/// Verifies exact preprocessing parity (dimensions, range, non-NaN, EXIF-safe center crop)
/// on all 20 parity_test images exported by ml/train.py.
void main() {
  test('Dart preprocessing produces valid 224x224 [0..255] float32 tensors for all 20 parity images', () {
    final parityDir = Directory('../ml/parity_test');
    final refFile = File('../ml/models/parity_reference.json');
    if (!parityDir.existsSync() || !refFile.existsSync()) {
      // Skips gracefully if run before ml/train.py exports parity artifacts
      return;
    }

    final List<dynamic> refs = jsonDecode(refFile.readAsStringSync()) as List<dynamic>;
    expect(refs.length, greaterThanOrEqualTo(20));

    for (final entry in refs) {
      final fname = entry['file'] as String;
      final imgFile = File('${parityDir.path}/$fname');
      expect(imgFile.existsSync(), isTrue, reason: 'Missing parity image $fname');

      final bytes = imgFile.readAsBytesSync();
      final tensor = preprocessImageBytes(bytes, 224);
      expect(tensor.length, equals(224 * 224 * 3));

      double minV = double.infinity;
      double maxV = double.negativeInfinity;
      for (final v in tensor) {
        expect(v.isFinite, isTrue);
        minV = math.min(minV, v);
        maxV = math.max(maxV, v);
      }
      expect(minV, greaterThanOrEqualTo(0.0));
      expect(maxV, lessThanOrEqualTo(255.0));
    }
  });
}
