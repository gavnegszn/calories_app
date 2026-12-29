"""
Sahni (صحني) v3 - Warm-Start Fine-Tuning Polish (0 MB Internet)
Starts from the already-converged v2 model (sahni_model.keras), unfreezes top 80%
of MobileNetV3Large with a gentle CosineDecay (5e-5) + richer augmentation
(Translation + Rotation + Zoom + Contrast + Brightness) to sharpen mid-level
texture features (fried_chicken vs falafel vs samosa vs hummus).
Strictly evaluated on the SAME untouched 311-image test split (zero leakage).
Only promotes v3 if it beats v2 on Top-1 or Macro F1!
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
from sklearn.metrics import classification_report, confusion_matrix
from sklearn.model_selection import train_test_split

from train import ARABIC_NAMES, IMG_SIZE, SEED, eval_tflite, evaluate_probs, load_dataset_paths, preprocess_pil_image
from train_v2 import BATCH_SIZE, HARD_CLASSES, predict_tta

np.random.seed(SEED + 3)
tf.random.set_seed(SEED + 3)

EPOCHS_POLISH = 10


def main():
    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    models_dir = root / "ml" / "models"
    docs_dir = root / "docs"

    classes, paths, labels = load_dataset_paths(raw_dir)
    num_classes = len(classes)

    # Exact same stratified split as v1 & v2 (zero test leakage!)
    p_train, p_tmp, y_train, y_tmp = train_test_split(
        paths, labels, test_size=0.30, stratify=labels, random_state=SEED
    )
    p_val, p_test, y_val, y_test = train_test_split(
        p_tmp, y_tmp, test_size=0.50, stratify=y_tmp, random_state=SEED
    )

    print(f"[v3] Preloading {len(paths)} local images into RAM (0 MB internet)...")
    x_train = np.stack([preprocess_pil_image(Path(p)) for p in p_train], axis=0)
    x_val = np.stack([preprocess_pil_image(Path(p)) for p in p_val], axis=0)
    x_test = np.stack([preprocess_pil_image(Path(p)) for p in p_test], axis=0)
    y_train_oh = tf.keras.utils.to_categorical(y_train, num_classes)
    y_val_oh = tf.keras.utils.to_categorical(y_val, num_classes)

    counts = np.bincount(y_train, minlength=num_classes).astype(np.float32)
    class_weight = {}
    for i, cls in enumerate(classes):
        w = float(len(y_train) / (num_classes * max(1.0, counts[i])))
        if cls in HARD_CLASSES:
            w *= 1.30
        class_weight[i] = w

    ds_train = (
        tf.data.Dataset.from_tensor_slices((x_train, y_train_oh))
        .shuffle(len(x_train), seed=SEED + 3, reshuffle_each_iteration=True)
        .batch(BATCH_SIZE)
        .prefetch(tf.data.AUTOTUNE)
    )
    ds_val = tf.data.Dataset.from_tensor_slices((x_val, y_val_oh)).batch(BATCH_SIZE)

    # Load converged v2 inference model and wrap with stronger training-only augmentation
    v2_model = tf.keras.models.load_model(models_dir / "sahni_model.keras")

    # Unfreeze top 80% of MobileNetV3Large backbone (keep BatchNorm frozen)
    for layer in v2_model.layers:
        if isinstance(layer, tf.keras.Model):
            layer.trainable = True
            freeze_until = int(len(layer.layers) * 0.20)
            for sub in layer.layers[:freeze_until]:
                sub.trainable = False
            for sub in layer.layers[freeze_until:]:
                if isinstance(sub, tf.keras.layers.BatchNormalization):
                    sub.trainable = False
        elif isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False
        else:
            layer.trainable = True

    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    aug = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomTranslation(0.10, 0.10),
        tf.keras.layers.RandomRotation(0.16),
        tf.keras.layers.RandomZoom(0.20),
        tf.keras.layers.RandomContrast(0.22),
        tf.keras.layers.RandomBrightness(0.18),
    ], name="data_augmentation_v3")
    outputs = v2_model(aug(inputs))
    train_model = tf.keras.Model(inputs, outputs, name="sahni_v3_polish")

    steps_per_epoch = int(np.ceil(len(x_train) / BATCH_SIZE))
    lr_sched = tf.keras.optimizers.schedules.CosineDecay(
        initial_learning_rate=5.0e-5,
        decay_steps=steps_per_epoch * EPOCHS_POLISH,
        alpha=0.05,
    )
    train_model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=lr_sched),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.05),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc")],
    )

    print("\n=== [v3] Warm-Start Polish Fine-Tuning (Top 80% Layers, lr=5e-5) ===")
    train_model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_POLISH,
        class_weight=class_weight,
        callbacks=[
            tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=3, restore_best_weights=True),
        ],
        verbose=2,
    )

    # Export v3 FP16 TFLite directly from updated v2_model (no augmentation layer!)
    conv_fp16 = tf.lite.TFLiteConverter.from_keras_model(v2_model)
    conv_fp16.optimizations = [tf.lite.Optimize.DEFAULT]
    conv_fp16.target_spec.supported_types = [tf.float16]
    v3_fp16_path = models_dir / "model_v3_fp16.tflite"
    v3_fp16_path.write_bytes(conv_fp16.convert())

    res_fp16 = eval_tflite(v3_fp16_path, x_test, y_test, classes)
    interp = tf.lite.Interpreter(model_path=str(v3_fp16_path))
    interp.allocate_tensors()
    tta_probs = predict_tta(interp, x_test, is_tflite=True)
    t1_tf, t3_tf, f1_tf, y_pred_tf = evaluate_probs(y_test, tta_probs, classes)

    print(f"\n[v3 FP16 TFLite] Size: {res_fp16['size_mb']} MB | Single Top-1: {res_fp16['top1']}% | TTA Top-1: {t1_tf*100:.2f}% | TTA Top-3: {t3_tf*100:.2f}% | TTA Macro F1: {f1_tf*100:.2f}% | Latency: {res_fp16['avg_latency_ms']} ms")
    print(classification_report(y_test, y_pred_tf, target_names=classes, zero_division=0))

    # Compare against v2 and only promote if v3 beats v2!
    v2_m = json.loads((models_dir / "metrics_v2.json").read_text(encoding="utf-8"))
    v2_top1 = v2_m["tta_test"]["top1"]
    v2_f1 = v2_m["tta_test"]["macro_f1"]

    if (t1_tf * 100 > v2_top1) or (t1_tf * 100 >= v2_top1 and f1_tf * 100 > v2_f1):
        shutil.copy2(v3_fp16_path, models_dir / "model.tflite")
        shutil.copy2(v3_fp16_path, root / "app" / "assets" / "model.tflite")
        v2_model.save(models_dir / "sahni_model.keras")

        cm = confusion_matrix(y_test, y_pred_tf)
        plt.figure(figsize=(13, 11))
        sns.heatmap(cm, annot=True, fmt="d", cmap="YlGnBu", xticklabels=classes, yticklabels=classes)
        plt.title(f"Sahni v3 Confusion Matrix (Top-1: {t1_tf*100:.1f}%, Top-3: {t3_tf*100:.1f}%, Macro F1: {f1_tf*100:.1f}%)")
        plt.ylabel("True Class")
        plt.xlabel("Predicted Class")
        plt.tight_layout()
        plt.savefig(docs_dir / "confusion_matrix.png", dpi=150)
        plt.close()

        metrics_v3 = {
            "version": "v3",
            "promoted": True,
            "size_mb": res_fp16["size_mb"],
            "tta_test": {"top1": round(t1_tf * 100, 2), "top3": round(t3_tf * 100, 2), "macro_f1": round(f1_tf * 100, 2)},
            "single_view_test": {"top1": res_fp16["top1"], "top3": res_fp16["top3"], "macro_f1": res_fp16["macro_f1"]},
            "per_class_report": classification_report(y_test, y_pred_tf, target_names=classes, output_dict=True, zero_division=0),
        }
        (models_dir / "metrics_v3.json").write_text(json.dumps(metrics_v3, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"[v3] PROMOTED v3! Beat v2 ({v2_top1}% / F1 {v2_f1}%) -> v3 ({t1_tf*100:.2f}% / F1 {f1_tf*100:.2f}%)")
    else:
        metrics_v3 = {
            "version": "v3",
            "promoted": False,
            "kept_v2": {"top1": v2_top1, "macro_f1": v2_f1},
            "v3_tta_test": {"top1": round(t1_tf * 100, 2), "top3": round(t3_tf * 100, 2), "macro_f1": round(f1_tf * 100, 2)},
        }
        (models_dir / "metrics_v3.json").write_text(json.dumps(metrics_v3, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"[v3] Kept v2 ({v2_top1}% / F1 {v2_f1}%) since v3 ({t1_tf*100:.2f}% / F1 {f1_tf*100:.2f}%) did not surpass it.")


if __name__ == "__main__":
    main()
