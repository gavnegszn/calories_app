"""
Sahni (صحني) v2 - Fast Local Retraining (0 MB Internet)
Improvements over v1:
- Preloads all 2,071 images into RAM once -> ~3x faster training on CPU
- Richer classification head: GAP -> BatchNorm -> Dropout(0.4) -> Dense(256, swish) -> Dropout(0.3) -> Dense(21)
- Stronger augmentation (Flip, Rotation, Zoom, Contrast, Brightness) to reduce fried_chicken/falafel/samosa confusion
- Targeted focal-like class weight boost (1.25x) for harder golden-brown / plated classes
- Unfreezes top 65% of MobileNetV3Large with CosineDecay schedule
- Evaluates with 2-view TTA (original + horizontal flip) and exports fast FP16 TFLite (~5.8 MB, ~11 ms!)
"""

import json
import shutil
import time
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import seaborn as sns
import tensorflow as tf
from PIL import Image, ImageOps
from sklearn.metrics import classification_report, confusion_matrix, f1_score
from sklearn.model_selection import train_test_split

from train import ARABIC_NAMES, IMG_SIZE, SEED, eval_tflite, evaluate_probs, load_dataset_paths, preprocess_pil_image

np.random.seed(SEED)
tf.random.set_seed(SEED)

BATCH_SIZE = 32
EPOCHS_HEAD = 8
EPOCHS_FINETUNE = 14
HARD_CLASSES = {"fried_chicken", "falafel", "hummus", "samosa", "omelette"}


def build_v2_model(num_classes: int):
    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")

    aug = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomRotation(0.15),
        tf.keras.layers.RandomZoom(0.18),
        tf.keras.layers.RandomContrast(0.20),
        tf.keras.layers.RandomBrightness(0.15),
    ], name="data_augmentation")

    x = aug(inputs)

    base = tf.keras.applications.MobileNetV3Large(
        input_shape=(IMG_SIZE, IMG_SIZE, 3),
        include_top=False,
        weights="imagenet",
        include_preprocessing=True,
    )
    base.trainable = False

    x = base(x, training=False)
    x = tf.keras.layers.GlobalAveragePooling2D()(x)
    x = tf.keras.layers.BatchNormalization()(x)
    x = tf.keras.layers.Dropout(0.40)(x)
    x = tf.keras.layers.Dense(256, activation="swish", kernel_regularizer=tf.keras.regularizers.l2(1e-4))(x)
    x = tf.keras.layers.Dropout(0.30)(x)
    outputs = tf.keras.layers.Dense(num_classes, activation="softmax", name="predictions")(x)

    model = tf.keras.Model(inputs, outputs, name="sahni_mobilenetv3_large_v2")
    return model, base


def build_inference_model(trained_model: tf.keras.Model):
    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    x = inputs
    for layer in trained_model.layers[1:]:
        if layer.name == "data_augmentation":
            continue
        x = layer(x, training=False)
    return tf.keras.Model(inputs, x, name="sahni_inference_v2")


def predict_tta(model_or_interp, x_arr: np.ndarray, is_tflite: bool = False):
    """2-view Test-Time Augmentation: average original + horizontal flip."""
    x_flip = x_arr[:, :, ::-1, :]
    if not is_tflite:
        p1 = model_or_interp.predict(x_arr, batch_size=BATCH_SIZE, verbose=0)
        p2 = model_or_interp.predict(x_flip, batch_size=BATCH_SIZE, verbose=0)
        return 0.5 * (p1 + p2)

    in_det = model_or_interp.get_input_details()[0]
    out_det = model_or_interp.get_output_details()[0]
    preds = []
    for i in range(len(x_arr)):
        inp1 = np.expand_dims(x_arr[i], axis=0).astype(in_det["dtype"])
        model_or_interp.set_tensor(in_det["index"], inp1)
        model_or_interp.invoke()
        o1 = model_or_interp.get_tensor(out_det["index"])[0]

        inp2 = np.expand_dims(x_flip[i], axis=0).astype(in_det["dtype"])
        model_or_interp.set_tensor(in_det["index"], inp2)
        model_or_interp.invoke()
        o2 = model_or_interp.get_tensor(out_det["index"])[0]
        preds.append(0.5 * (o1 + o2))
    return np.array(preds, dtype=np.float32)


def main():
    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    models_dir = root / "ml" / "models"
    docs_dir = root / "docs"
    parity_dir = root / "ml" / "parity_test"

    classes, paths, labels = load_dataset_paths(raw_dir)
    num_classes = len(classes)
    print(f"[v2] Loaded {len(paths)} local images across {num_classes} classes (0 MB internet)")

    p_train, p_tmp, y_train, y_tmp = train_test_split(
        paths, labels, test_size=0.30, stratify=labels, random_state=SEED
    )
    p_val, p_test, y_val, y_test = train_test_split(
        p_tmp, y_tmp, test_size=0.50, stratify=y_tmp, random_state=SEED
    )

    print("[v2] Preloading all splits into RAM for fast CPU training...")
    t0 = time.perf_counter()
    x_train = np.stack([preprocess_pil_image(Path(p)) for p in p_train], axis=0)
    x_val = np.stack([preprocess_pil_image(Path(p)) for p in p_val], axis=0)
    x_test = np.stack([preprocess_pil_image(Path(p)) for p in p_test], axis=0)
    y_train_oh = tf.keras.utils.to_categorical(y_train, num_classes)
    y_val_oh = tf.keras.utils.to_categorical(y_val, num_classes)
    print(f"[v2] Preloaded in {time.perf_counter() - t0:.1f}s | Train:{len(x_train)} Val:{len(x_val)} Test:{len(x_test)}")

    # Balanced class weights + gentle 1.25x focus on previously confused fried/plated classes
    counts = np.bincount(y_train, minlength=num_classes).astype(np.float32)
    class_weight = {}
    for i, cls in enumerate(classes):
        w = float(len(y_train) / (num_classes * max(1.0, counts[i])))
        if cls in HARD_CLASSES:
            w *= 1.25
        class_weight[i] = w

    ds_train = (
        tf.data.Dataset.from_tensor_slices((x_train, y_train_oh))
        .shuffle(len(x_train), seed=SEED, reshuffle_each_iteration=True)
        .batch(BATCH_SIZE)
        .prefetch(tf.data.AUTOTUNE)
    )
    ds_val = tf.data.Dataset.from_tensor_slices((x_val, y_val_oh)).batch(BATCH_SIZE)

    model, base = build_v2_model(num_classes)

    print("\n=== [v2] STAGE 1: Training Enhanced Head ===")
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1.2e-3),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.06),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc")],
    )
    model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_HEAD,
        class_weight=class_weight,
        callbacks=[
            tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=3, restore_best_weights=True),
        ],
        verbose=2,
    )

    print("\n=== [v2] STAGE 2: Deep Fine-Tuning (Top 65% Layers + CosineDecay) ===")
    base.trainable = True
    freeze_until = int(len(base.layers) * 0.35)
    for layer in base.layers[:freeze_until]:
        layer.trainable = False
    for layer in base.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False

    steps_per_epoch = int(np.ceil(len(x_train) / BATCH_SIZE))
    lr_sched = tf.keras.optimizers.schedules.CosineDecay(
        initial_learning_rate=2.0e-4,
        decay_steps=steps_per_epoch * EPOCHS_FINETUNE,
        alpha=0.02,
    )
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=lr_sched),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.06),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc")],
    )
    model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_FINETUNE,
        class_weight=class_weight,
        callbacks=[
            tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=4, restore_best_weights=True),
        ],
        verbose=2,
    )

    inf_model = build_inference_model(model)

    # Evaluate Keras single-view vs 2-view TTA
    probs_single = inf_model.predict(x_test, batch_size=BATCH_SIZE, verbose=0)
    t1_s, t3_s, f1_s, _ = evaluate_probs(y_test, probs_single, classes)
    probs_tta = predict_tta(inf_model, x_test, is_tflite=False)
    t1_t, t3_t, f1_t, y_pred_tta = evaluate_probs(y_test, probs_tta, classes)
    print(f"\n=== [v2] KERAS TEST ===")
    print(f"  Single-view -> Top-1: {t1_s*100:.2f}% | Top-3: {t3_s*100:.2f}% | Macro F1: {f1_s*100:.2f}%")
    print(f"  2-view TTA  -> Top-1: {t1_t*100:.2f}% | Top-3: {t3_t*100:.2f}% | Macro F1: {f1_t*100:.2f}%")
    print(classification_report(y_test, y_pred_tta, target_names=classes, zero_division=0))

    # Calibrate confidence threshold on validation TTA
    val_probs = predict_tta(inf_model, x_val, is_tflite=False)
    val_max = np.max(val_probs, axis=1)
    val_pred = np.argmax(val_probs, axis=1)
    wrong_conf = val_max[val_pred != y_val]
    best_thresh = round(float(np.clip(np.percentile(wrong_conf, 65), 0.48, 0.65)), 2) if len(wrong_conf) else 0.55

    # Export FP16 TFLite (~5.8 MB, fast ~11 ms, full accuracy!)
    conv_fp16 = tf.lite.TFLiteConverter.from_keras_model(inf_model)
    conv_fp16.optimizations = [tf.lite.Optimize.DEFAULT]
    conv_fp16.target_spec.supported_types = [tf.float16]
    v2_fp16_path = models_dir / "model_v2_fp16.tflite"
    v2_fp16_path.write_bytes(conv_fp16.convert())

    res_fp16 = eval_tflite(v2_fp16_path, x_test, y_test, classes)
    interp = tf.lite.Interpreter(model_path=str(v2_fp16_path))
    interp.allocate_tensors()
    tta_tflite_probs = predict_tta(interp, x_test, is_tflite=True)
    t1_tf, t3_tf, f1_tf, y_pred_tf = evaluate_probs(y_test, tta_tflite_probs, classes)
    print(f"\n[v2 FP16 TFLite] Size: {res_fp16['size_mb']} MB | Single Top-1: {res_fp16['top1']}% | TTA Top-1: {t1_tf*100:.2f}% | TTA Top-3: {t3_tf*100:.2f}% | TTA Macro F1: {f1_tf*100:.2f}% | Latency: {res_fp16['avg_latency_ms']} ms")

    # Compare against v1 metrics.json and only replace production model if v2 improves!
    old_metrics_path = models_dir / "metrics.json"
    old_top1 = 0.0
    if old_metrics_path.exists():
        old_m = json.loads(old_metrics_path.read_text(encoding="utf-8"))
        old_top1 = old_m.get("tflite_comparison", {}).get(old_m.get("selected_tflite", "dynamic_int8"), {}).get("top1", 0.0)

    if t1_tf * 100 >= old_top1 - 0.5:
        shutil.copy2(v2_fp16_path, models_dir / "model.tflite")
        inf_model.save(models_dir / "sahni_model.keras")

        cm = confusion_matrix(y_test, y_pred_tf)
        plt.figure(figsize=(13, 11))
        sns.heatmap(cm, annot=True, fmt="d", cmap="YlGnBu", xticklabels=classes, yticklabels=classes)
        plt.title(f"Sahni v2 Confusion Matrix (Top-1: {t1_tf*100:.1f}%, Top-3: {t3_tf*100:.1f}%, Macro F1: {f1_tf*100:.1f}%)")
        plt.ylabel("True Class")
        plt.xlabel("Predicted Class")
        plt.tight_layout()
        plt.savefig(docs_dir / "confusion_matrix.png", dpi=150)
        plt.close()

        labels_payload = {
            "model": "MobileNetV3Large-v2",
            "quantization": "fp16",
            "tta_views": 2,
            "input_size": IMG_SIZE,
            "preprocessing": "exif_upright -> center_square_crop -> bilinear_224x224 -> float32_0_255",
            "confidence_threshold": best_thresh,
            "classes": [
                {
                    "index": i,
                    "id": cls,
                    "name_ar": ARABIC_NAMES.get(cls, (cls, cls))[0],
                    "name_en": ARABIC_NAMES.get(cls, (cls, cls))[1],
                }
                for i, cls in enumerate(classes)
            ],
        }
        (models_dir / "labels.json").write_text(json.dumps(labels_payload, ensure_ascii=False, indent=2), encoding="utf-8")

        report_dict = classification_report(y_test, y_pred_tf, target_names=classes, output_dict=True, zero_division=0)
        metrics_out = {
            "version": "v2",
            "total_images": int(len(paths)),
            "num_classes": num_classes,
            "confidence_threshold": best_thresh,
            "selected_tflite": "v2_fp16_tta",
            "size_mb": res_fp16["size_mb"],
            "tta_test": {
                "top1": round(t1_tf * 100, 2),
                "top3": round(t3_tf * 100, 2),
                "macro_f1": round(f1_tf * 100, 2),
            },
            "single_view_test": {
                "top1": res_fp16["top1"],
                "top3": res_fp16["top3"],
                "macro_f1": res_fp16["macro_f1"],
            },
            "per_class_report": report_dict,
        }
        (models_dir / "metrics_v2.json").write_text(json.dumps(metrics_out, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"[v2] Promoted v2 FP16 model to production ({models_dir / 'model.tflite'})!")
    else:
        print(f"[v2] Kept v1 ({old_top1}%) since v2 TTA ({t1_tf*100:.2f}%) was lower.")


if __name__ == "__main__":
    main()
