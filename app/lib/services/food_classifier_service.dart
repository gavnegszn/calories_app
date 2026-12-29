import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../models/food_models.dart';

class _PreprocessArgs {
  final Uint8List bytes;
  final int inputSize;
  const _PreprocessArgs(this.bytes, this.inputSize);
}

Float32List _preprocessTask(_PreprocessArgs a) =>
    preprocessImageBytes(a.bytes, a.inputSize);

List<Float32List> _spatialViewsTask(_PreprocessArgs a) =>
    _buildSpatialViews(a.bytes, a.inputSize);

enum ClassificationMode {
  singleDish, // v2 FP16 Softmax (highest single-item Top-1: 89.39%)
  multiItem,  // v4 FP16 Sigmoid Multi-Label (highest multi-plate recall: 83.0%)
}

class _ClassMeta {
  final String id;
  final String nameAr;
  final String nameEn;

  const _ClassMeta({
    required this.id,
    required this.nameAr,
    required this.nameEn,
  });
}

Float32List _imageToFloat32(img.Image resized, int inputSize) {
  final buffer = Float32List(inputSize * inputSize * 3);
  int offset = 0;
  for (int y = 0; y < inputSize; y++) {
    for (int x = 0; x < inputSize; x++) {
      final p = resized.getPixel(x, y);
      buffer[offset++] = p.r.toDouble();
      buffer[offset++] = p.g.toDouble();
      buffer[offset++] = p.b.toDouble();
    }
  }
  return buffer;
}

/// Exact preprocessing shared with Python (ml/train.py & ml/train_v4_multilabel.py):
/// 1. Decode image
/// 2. Bake EXIF orientation (matches PIL ImageOps.exif_transpose)
/// 3. Center square crop min(w, h) x min(w, h)
/// 4. Bilinear resize to [inputSize] x [inputSize]
/// 5. Float32 RGB in [0.0, 255.0]
Float32List preprocessImageBytes(Uint8List bytes, int inputSize) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw StateError('Unable to decode image');
  }
  final upright = img.bakeOrientation(decoded);
  final side = math.min(upright.width, upright.height);
  final left = (upright.width - side) ~/ 2;
  final top = (upright.height - side) ~/ 2;
  final cropped = img.copyCrop(
    upright,
    x: left,
    y: top,
    width: side,
    height: side,
  );
  final resized = img.copyResize(
    cropped,
    width: inputSize,
    height: inputSize,
    interpolation: img.Interpolation.linear,
  );
  return _imageToFloat32(resized, inputSize);
}

List<Float32List> _buildSpatialViews(Uint8List bytes, int inputSize) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw StateError('Unable to decode image');
  }
  final upright = img.bakeOrientation(decoded);
  final side = math.min(upright.width, upright.height);
  final left = (upright.width - side) ~/ 2;
  final top = (upright.height - side) ~/ 2;
  final square = img.copyCrop(
    upright,
    x: left,
    y: top,
    width: side,
    height: side,
  );

  final fullResized = img.copyResize(
    square,
    width: inputSize,
    height: inputSize,
    interpolation: img.Interpolation.linear,
  );
  final fullTensor = _imageToFloat32(fullResized, inputSize);
  final flipTensor = _horizontalFlipTensor(fullTensor, inputSize);

  final qSize = (side * 0.62).round().clamp(1, side);
  final rem = side - qSize;
  final coords = [(0, 0), (rem, 0), (0, rem), (rem, rem)];

  final views = <Float32List>[fullTensor, flipTensor];
  for (final (qx, qy) in coords) {
    final qCrop = img.copyCrop(square, x: qx, y: qy, width: qSize, height: qSize);
    final qResized = img.copyResize(
      qCrop,
      width: inputSize,
      height: inputSize,
      interpolation: img.Interpolation.linear,
    );
    views.add(_imageToFloat32(qResized, inputSize));
  }
  return views;
}

Float32List _horizontalFlipTensor(Float32List src, int size) {
  final out = Float32List(src.length);
  for (int y = 0; y < size; y++) {
    for (int x = 0; x < size; x++) {
      final srcIdx = (y * size + (size - 1 - x)) * 3;
      final dstIdx = (y * size + x) * 3;
      out[dstIdx] = src[srcIdx];
      out[dstIdx + 1] = src[srcIdx + 1];
      out[dstIdx + 2] = src[srcIdx + 2];
    }
  }
  return out;
}

class FoodClassifierService {
  Interpreter? _interpreterV2;
  Interpreter? _interpreterV4;
  List<_ClassMeta> _classes = [];
  int _inputSize = 224;
  double _threshold = 0.45;
  double _multiThreshold = 0.50;

  bool get isReady => _interpreterV2 != null && _classes.isNotEmpty;

  Future<void> load() async {
    if (isReady) return;
    final labelsStr = await rootBundle.loadString('assets/labels.json');
    final Map<String, dynamic> labelsJson =
        jsonDecode(labelsStr) as Map<String, dynamic>;

    _inputSize = (labelsJson['input_size'] as num?)?.toInt() ?? 224;
    _threshold =
        (labelsJson['confidence_threshold'] as num?)?.toDouble() ?? 0.45;
    _multiThreshold =
        (labelsJson['multi_item_threshold'] as num?)?.toDouble() ?? 0.50;
    _classes = (labelsJson['classes'] as List<dynamic>)
        .map((c) => _ClassMeta(
              id: c['id'] as String,
              nameAr: c['name_ar'] as String,
              nameEn: c['name_en'] as String,
            ))
        .toList();

    final options = InterpreterOptions()..threads = 4;
    _interpreterV2 = await Interpreter.fromAsset(
      'assets/model.tflite',
      options: options,
    );
  }

  Future<Interpreter> _getInterpreter(ClassificationMode mode) async {
    if (!isReady) await load();
    if (mode == ClassificationMode.multiItem) {
      _interpreterV4 ??= await Interpreter.fromAsset(
        'assets/model_v4.tflite',
        options: InterpreterOptions()..threads = 4,
      );
      return _interpreterV4!;
    }
    return _interpreterV2!;
  }

  Future<ClassificationResult> classifyBytes(
    Uint8List imageBytes, {
    ClassificationMode mode = ClassificationMode.singleDish,
  }) async {
    final interp = await _getInterpreter(mode);
    final sw = Stopwatch()..start();
    final inputSize = _inputSize;
    final numClasses = _classes.length;
    final notFoodIdx = _classes.indexWhere((c) => c.id == 'not_food');

    if (mode == ClassificationMode.singleDish) {
      // Fast 2-View TTA with v5 Single-Dish Softmax FP16
      final origFlat = await compute(
        _preprocessTask,
        _PreprocessArgs(imageBytes, inputSize),
      );
      final flipFlat = _horizontalFlipTensor(origFlat, inputSize);
      final out1 = List.generate(1, (_) => List<double>.filled(numClasses, 0.0));
      final out2 = List.generate(1, (_) => List<double>.filled(numClasses, 0.0));
      interp.run(origFlat.reshape([1, inputSize, inputSize, 3]), out1);
      interp.run(flipFlat.reshape([1, inputSize, inputSize, 3]), out2);
      sw.stop();

      final probs = List<double>.generate(numClasses, (i) => 0.5 * (out1[0][i] + out2[0][i]));
      final ranked = List.generate(numClasses, (i) => MapEntry(i, probs[i]))
        ..sort((a, b) => b.value.compareTo(a.value));
      final top3 = ranked.take(3).map((e) {
        final meta = _classes[e.key];
        return PredictionItem(id: meta.id, nameAr: meta.nameAr, nameEn: meta.nameEn, confidence: e.value);
      }).toList();

      final best = top3.first;
      final isUnknown = best.id == 'not_food' || best.confidence < _threshold;
      return ClassificationResult(
        top3: top3,
        detectedItems: isUnknown ? [] : [best],
        isUnknown: isUnknown,
        threshold: _threshold,
        inferenceMs: sw.elapsedMilliseconds,
      );
    }

    // Multi-Item Plate Mode: v5 Sigmoid Multi-Label + 5-Region Spatial Scan
    final views = await compute(
      _spatialViewsTask,
      _PreprocessArgs(imageBytes, inputSize),
    );
    final List<List<double>> viewProbs = [];
    for (final v in views) {
      final outBuf = List.generate(1, (_) => List<double>.filled(numClasses, 0.0));
      interp.run(v.reshape([1, inputSize, inputSize, 3]), outBuf);
      viewProbs.add(outBuf[0]);
    }
    sw.stop();

    final fullTta = List<double>.generate(numClasses, (i) => 0.5 * (viewProbs[0][i] + viewProbs[1][i]));
    final quadMax = List<double>.filled(numClasses, 0.0);
    for (int v = 2; v < viewProbs.length; v++) {
      for (int i = 0; i < numClasses; i++) {
        if (viewProbs[v][i] > quadMax[i]) quadMax[i] = viewProbs[v][i];
      }
    }
    final combined = List<double>.generate(numClasses, (i) => math.max(fullTta[i], 0.85 * quadMax[i]));

    final fullRanked = List.generate(numClasses, (i) => MapEntry(i, fullTta[i]))
      ..sort((a, b) => b.value.compareTo(a.value));
    final top3 = fullRanked.take(3).map((e) {
      final meta = _classes[e.key];
      return PredictionItem(id: meta.id, nameAr: meta.nameAr, nameEn: meta.nameEn, confidence: e.value);
    }).toList();

    final notFoodScore = notFoodIdx >= 0 ? fullTta[notFoodIdx] : 0.0;
    final bestFoodScore = List.generate(numClasses, (i) => i == notFoodIdx ? 0.0 : combined[i]).reduce(math.max);
    final v4Thresh = _multiThreshold;
    final isUnknown = (top3.first.id == 'not_food' && notFoodScore >= v4Thresh) || bestFoodScore < v4Thresh;

    final List<PredictionItem> detected = [];
    if (!isUnknown) {
      final foodRanked = List.generate(numClasses, (i) => MapEntry(i, combined[i]))
          .where((e) => e.key != notFoodIdx)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (int rank = 0; rank < foodRanked.length && detected.length < 4; rank++) {
        final e = foodRanked[rank];
        if (e.value >= v4Thresh) {
          final meta = _classes[e.key];
          detected.add(PredictionItem(id: meta.id, nameAr: meta.nameAr, nameEn: meta.nameEn, confidence: e.value));
        }
      }
    }

    return ClassificationResult(
      top3: top3,
      detectedItems: detected,
      isUnknown: isUnknown,
      threshold: v4Thresh,
      inferenceMs: sw.elapsedMilliseconds,
    );
  }

  void dispose() {
    _interpreterV2?.close();
    _interpreterV4?.close();
    _interpreterV2 = null;
    _interpreterV4 = null;
  }
}
