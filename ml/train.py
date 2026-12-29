"""
Sahni (صحني) - Transfer Learning Training & TFLite Export Pipeline
Architecture: MobileNetV3Large (2-stage: head training -> fine-tuning)
Features:
- Strict anti-leakage stratified 70/15/15 split BEFORE augmentation
- Identical preprocessing for Python & Flutter: EXIF-upright -> center square crop -> 224x224 bilinear -> float32 [0..255]
- Evaluates Top-1, Top-3, Macro F1, per-class metrics, Confusion Matrix
- Calibrates confidence threshold using 'not_food' class
- Exports FP32, FP16, and Dynamic INT8 TFLite models, compares accuracy & size (<15MB)
- Generates 20-image parity reference for Flutter verification
"""

import json
import os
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

SEED = 42
IMG_SIZE = 224
BATCH_SIZE = 32
EPOCHS_HEAD = 10
EPOCHS_FINETUNE = 14

np.random.seed(SEED)
tf.random.set_seed(SEED)

ARABIC_NAMES = {
    # 8 Fruits
    "apple": ("تفاح", "Apple"),
    "banana": ("موز", "Banana"),
    "orange": ("برتقال", "Orange"),
    "strawberry": ("فراولة", "Strawberry"),
    "grapes": ("عنب", "Grapes"),
    "watermelon": ("بطيخ", "Watermelon"),
    "mango": ("مانجو", "Mango"),
    "pomegranate": ("رمان", "Pomegranate"),
    # 8 Global Meals
    "pizza": ("بيتزا", "Pizza"),
    "burger": ("برجر", "Burger"),
    "fried_chicken": ("دجاج مقلي", "Fried Chicken"),
    "french_fries": ("بطاطس مقلية", "French Fries"),
    "spaghetti": ("مكرونة سباغيتي", "Spaghetti"),
    "salad": ("سلطة خضراء", "Greek Salad"),
    "omelette": ("أومليت بيض", "Omelette"),
    "sushi": ("سوشي", "Sushi"),
    # 4 Arabic & Middle Eastern Dishes
    "falafel": ("فلافل", "Falafel"),
    "hummus": ("حمص", "Hummus"),
    "baklava": ("بقلاوة", "Baklava"),
    "samosa": ("سمبوسة", "Samosa"),
    # Negative class
    "not_food": ("ليس طعاماً", "Not Food"),
}


def preprocess_pil_image(path: Path, img_size: int = IMG_SIZE) -> np.ndarray:
    """
    EXACT preprocessing contract shared between Python and Flutter:
    1. EXIF orientation fix
    2. Convert to RGB
    3. Center crop to square min(w, h) x min(w, h)
    4. Resize to 224x224 bilinear
    5. float32 in [0.0, 255.0]
    """
    img = Image.open(path)
    img = ImageOps.exif_transpose(img).convert("RGB")
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    img = img.crop((left, top, left + side, top + side))
    img = img.resize((img_size, img_size), Image.Resampling.BILINEAR)
    return np.asarray(img, dtype=np.float32)


def load_dataset_paths(raw_dir: Path):
    classes = sorted([d.name for d in raw_dir.iterdir() if d.is_dir() and any(d.glob("*.jpg"))])
    paths, labels = [], []
    for idx, cls in enumerate(classes):
        cls_imgs = sorted((raw_dir / cls).glob("*.jpg"))
        for p in cls_imgs:
            paths.append(str(p))
            labels.append(idx)
    return classes, np.array(paths), np.array(labels, dtype=np.int32)


def make_tf_dataset(paths, labels, num_classes, training=False):
    def _load(path_str, label):
        def _py_load(p):
            return preprocess_pil_image(Path(p.numpy().decode("utf-8")))
        img = tf.py_function(_py_load, [path_str], tf.float32)
        img.set_shape((IMG_SIZE, IMG_SIZE, 3))
        return img, tf.one_hot(label, num_classes)

    ds = tf.data.Dataset.from_tensor_slices((paths, labels))
    if training:
        ds = ds.shuffle(len(paths), seed=SEED, reshuffle_each_iteration=True)
    ds = ds.map(_load, num_parallel_calls=tf.data.AUTOTUNE)
    ds = ds.batch(BATCH_SIZE).prefetch(tf.data.AUTOTUNE)
    return ds


def build_model(num_classes: int):
    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")

    # Augmentation active ONLY during training
    aug = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomRotation(0.12),
        tf.keras.layers.RandomZoom(0.15),
        tf.keras.layers.RandomContrast(0.15),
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
    x = tf.keras.layers.Dropout(0.35)(x)
    outputs = tf.keras.layers.Dense(num_classes, activation="softmax", name="predictions")(x)

    model = tf.keras.Model(inputs, outputs, name="sahni_mobilenetv3_large")
    return model, base


def build_inference_model(trained_model: tf.keras.Model, num_classes: int):
    """Strip data_augmentation layer so TFLite export is clean and fast."""
    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    x = inputs
    for layer in trained_model.layers[1:]:
        if layer.name == "data_augmentation":
            continue
        x = layer(x, training=False)
    return tf.keras.Model(inputs, x, name="sahni_inference")


def evaluate_probs(y_true, probs, classes):
    y_pred = np.argmax(probs, axis=1)
    top1 = float(np.mean(y_pred == y_true))
    top3_idx = np.argsort(probs, axis=1)[:, -3:]
    top3 = float(np.mean([y_true[i] in top3_idx[i] for i in range(len(y_true))]))
    macro_f1 = float(f1_score(y_true, y_pred, average="macro", zero_division=0))
    return top1, top3, macro_f1, y_pred


def eval_tflite(tflite_path: Path, x_test: np.ndarray, y_test: np.ndarray, classes):
    interpreter = tf.lite.Interpreter(model_path=str(tflite_path))
    interpreter.allocate_tensors()
    in_det = interpreter.get_input_details()[0]
    out_det = interpreter.get_output_details()[0]

    preds = []
    t0 = time.perf_counter()
    for i in range(len(x_test)):
        inp = np.expand_dims(x_test[i], axis=0).astype(in_det["dtype"])
        interpreter.set_tensor(in_det["index"], inp)
        interpreter.invoke()
        out = interpreter.get_tensor(out_det["index"])[0]
        preds.append(out)
    elapsed_ms = (time.perf_counter() - t0) * 1000.0 / max(1, len(x_test))
    probs = np.array(preds, dtype=np.float32)
    top1, top3, macro_f1, _ = evaluate_probs(y_test, probs, classes)
    size_mb = tflite_path.stat().st_size / (1024 * 1024)
    return {
        "file": tflite_path.name,
        "size_mb": round(size_mb, 2),
        "top1": round(top1 * 100, 2),
        "top3": round(top3 * 100, 2),
        "macro_f1": round(macro_f1 * 100, 2),
        "avg_latency_ms": round(elapsed_ms, 2),
        "probs": probs,
    }


def main():
    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    models_dir = root / "ml" / "models"
    docs_dir = root / "docs"
    parity_dir = root / "ml" / "parity_test"
    models_dir.mkdir(parents=True, exist_ok=True)
    docs_dir.mkdir(parents=True, exist_ok=True)
    parity_dir.mkdir(parents=True, exist_ok=True)

    classes, paths, labels = load_dataset_paths(raw_dir)
    num_classes = len(classes)
    print(f"Loaded {len(paths)} images across {num_classes} classes: {classes}")

    # Stratified 70 / 15 / 15 split
    p_train, p_tmp, y_train, y_tmp = train_test_split(
        paths, labels, test_size=0.30, stratify=labels, random_state=SEED
    )
    p_val, p_test, y_val, y_test = train_test_split(
        p_tmp, y_tmp, test_size=0.50, stratify=y_tmp, random_state=SEED
    )
    print(f"Split sizes -> Train: {len(p_train)} | Val: {len(p_val)} | Test: {len(p_test)}")

    # Save splits manifest
    with open(root / "ml" / "data" / "splits.json", "w", encoding="utf-8") as f:
        json.dump({
            "classes": classes,
            "train_count": len(p_train),
            "val_count": len(p_val),
            "test_count": len(p_test),
        }, f, indent=2)

    # Class weights for balanced training
    counts = np.bincount(y_train, minlength=num_classes).astype(np.float32)
    class_weight = {i: float(len(y_train) / (num_classes * max(1.0, counts[i]))) for i in range(num_classes)}

    ds_train = make_tf_dataset(p_train, y_train, num_classes, training=True)
    ds_val = make_tf_dataset(p_val, y_val, num_classes, training=False)

    # Preload test images in RAM (fast evaluation for Keras & TFLite)
    print("Preloading validation and test arrays...")
    x_val = np.stack([preprocess_pil_image(Path(p)) for p in p_val], axis=0)
    x_test = np.stack([preprocess_pil_image(Path(p)) for p in p_test], axis=0)

    model, base = build_model(num_classes)

    # Stage 1: Train classification head
    print("\n=== STAGE 1: Training Classification Head ===")
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1e-3),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.05),
        metrics=[
            "accuracy",
            tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc"),
        ],
    )
    cb1 = [
        tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=3, restore_best_weights=True),
        tf.keras.callbacks.ReduceLROnPlateau(monitor="val_loss", factor=0.5, patience=2, min_lr=1e-5),
    ]
    h1 = model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_HEAD,
        class_weight=class_weight,
        callbacks=cb1,
        verbose=2,
    )

    # Stage 2: Fine-tune top 40% of MobileNetV3Large (keeping BatchNorm frozen)
    print("\n=== STAGE 2: Fine-Tuning Top Layers ===")
    base.trainable = True
    freeze_until = int(len(base.layers) * 0.60)
    for layer in base.layers[:freeze_until]:
        layer.trainable = False
    for layer in base.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False

    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1.5e-4),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.05),
        metrics=[
            "accuracy",
            tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc"),
        ],
    )
    cb2 = [
        tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=4, restore_best_weights=True),
        tf.keras.callbacks.ReduceLROnPlateau(monitor="val_loss", factor=0.4, patience=2, min_lr=1e-6),
    ]
    h2 = model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_FINETUNE,
        class_weight=class_weight,
        callbacks=cb2,
        verbose=2,
    )

    # Build clean inference model (without augmentation layer)
    inf_model = build_inference_model(model, num_classes)
    keras_path = models_dir / "sahni_model.keras"
    inf_model.save(keras_path)

    # Calibrate confidence threshold on validation set
    val_probs = inf_model.predict(x_val, batch_size=BATCH_SIZE, verbose=0)
    val_max = np.max(val_probs, axis=1)
    val_pred = np.argmax(val_probs, axis=1)
    correct_conf = val_max[val_pred == y_val]
    wrong_conf = val_max[val_pred != y_val]
    # Choose balanced threshold between 0.45 and 0.65
    best_thresh = 0.55
    if len(wrong_conf) > 0 and len(correct_conf) > 0:
        cand_t = float(np.clip(np.percentile(wrong_conf, 65), 0.45, 0.65))
        best_thresh = round(cand_t, 2)

    # Evaluate Keras on test set
    test_probs = inf_model.predict(x_test, batch_size=BATCH_SIZE, verbose=0)
    top1, top3, macro_f1, y_pred = evaluate_probs(y_test, test_probs, classes)
    print(f"\n=== KERAS TEST RESULTS ===")
    print(f"Top-1 Accuracy: {top1*100:.2f}% | Top-3 Accuracy: {top3*100:.2f}% | Macro F1: {macro_f1*100:.2f}%")
    print(f"Calibrated confidence threshold: {best_thresh}")

    report_dict = classification_report(y_test, y_pred, target_names=classes, output_dict=True, zero_division=0)
    print(classification_report(y_test, y_pred, target_names=classes, zero_division=0))

    # Plot Confusion Matrix
    cm = confusion_matrix(y_test, y_pred)
    plt.figure(figsize=(13, 11))
    sns.heatmap(cm, annot=True, fmt="d", cmap="YlGnBu", xticklabels=classes, yticklabels=classes)
    plt.title(f"Sahni Confusion Matrix (Top-1: {top1*100:.1f}%, Top-3: {top3*100:.1f}%, Macro F1: {macro_f1*100:.1f}%)")
    plt.ylabel("True Class")
    plt.xlabel("Predicted Class")
    plt.tight_layout()
    plt.savefig(docs_dir / "confusion_matrix.png", dpi=150)
    plt.close()

    # Export TFLite variants and compare
    print("\n=== EXPORTING & COMPARING TFLITE MODELS ===")
    tflite_results = {}

    # 1. FP32
    conv_fp32 = tf.lite.TFLiteConverter.from_keras_model(inf_model)
    fp32_path = models_dir / "model_fp32.tflite"
    fp32_path.write_bytes(conv_fp32.convert())
    tflite_results["fp32"] = eval_tflite(fp32_path, x_test, y_test, classes)

    # 2. FP16 (best accuracy/size tradeoff for MobileNetV3, ~8-9 MB)
    conv_fp16 = tf.lite.TFLiteConverter.from_keras_model(inf_model)
    conv_fp16.optimizations = [tf.lite.Optimize.DEFAULT]
    conv_fp16.target_spec.supported_types = [tf.float16]
    fp16_path = models_dir / "model_fp16.tflite"
    fp16_path.write_bytes(conv_fp16.convert())
    tflite_results["fp16"] = eval_tflite(fp16_path, x_test, y_test, classes)

    # 3. Dynamic Range INT8 (~4-5 MB)
    conv_int8 = tf.lite.TFLiteConverter.from_keras_model(inf_model)
    conv_int8.optimizations = [tf.lite.Optimize.DEFAULT]
    int8_path = models_dir / "model_dynamic_int8.tflite"
    int8_path.write_bytes(conv_int8.convert())
    tflite_results["dynamic_int8"] = eval_tflite(int8_path, x_test, y_test, classes)

    for k, res in tflite_results.items():
        print(f"  [{k:12s}] Size: {res['size_mb']:5.2f} MB | Top-1: {res['top1']:5.2f}% | Top-3: {res['top3']:5.2f}% | Macro F1: {res['macro_f1']:5.2f}% | Latency: {res['avg_latency_ms']:.1f} ms")

    # Select best model under 15 MB (prefer FP16 if <=15MB and higher accuracy, else dynamic_int8)
    chosen_key = "fp16" if tflite_results["fp16"]["size_mb"] < 15.0 else "dynamic_int8"
    if tflite_results["dynamic_int8"]["top1"] >= tflite_results["fp16"]["top1"] - 0.3:
        chosen_key = "dynamic_int8"
    chosen_path = models_dir / tflite_results[chosen_key]["file"]
    final_tflite = models_dir / "model.tflite"
    shutil.copy2(chosen_path, final_tflite)
    print(f"\nSelected production TFLite model: {chosen_key} -> {final_tflite} ({tflite_results[chosen_key]['size_mb']} MB)")

    # Save labels.json
    labels_payload = {
        "model": "MobileNetV3Large",
        "quantization": chosen_key,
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
    with open(models_dir / "labels.json", "w", encoding="utf-8") as f:
        json.dump(labels_payload, f, ensure_ascii=False, indent=2)

    # Export 20 parity test images + Python TFLite reference predictions
    chosen_probs = tflite_results[chosen_key]["probs"]
    parity_refs = []
    # Pick up to 1 test image per class (20 total)
    picked_indices = []
    for cls_idx in range(num_classes):
        idxs = np.where(y_test == cls_idx)[0]
        if len(idxs) > 0:
            picked_indices.append(int(idxs[0]))
        if len(picked_indices) == 20:
            break

    for seq, tidx in enumerate(picked_indices):
        src = Path(p_test[tidx])
        dst_name = f"parity_{seq:02d}_{classes[y_test[tidx]]}.jpg"
        shutil.copy2(src, parity_dir / dst_name)
        pr = chosen_probs[tidx]
        top3_i = np.argsort(pr)[::-1][:3]
        parity_refs.append({
            "file": dst_name,
            "true_class": classes[y_test[tidx]],
            "top3": [
                {"id": classes[int(i)], "prob": round(float(pr[int(i)]), 5)}
                for i in top3_i
            ],
        })

    with open(models_dir / "parity_reference.json", "w", encoding="utf-8") as f:
        json.dump(parity_refs, f, ensure_ascii=False, indent=2)

    # Save full metrics JSON
    metrics_out = {
        "total_images": int(len(paths)),
        "num_classes": num_classes,
        "split": {"train": int(len(p_train)), "val": int(len(p_val)), "test": int(len(p_test))},
        "confidence_threshold": best_thresh,
        "keras_test": {"top1": round(top1 * 100, 2), "top3": round(top3 * 100, 2), "macro_f1": round(macro_f1 * 100, 2)},
        "tflite_comparison": {
            k: {kk: vv for kk, vv in v.items() if kk != "probs"}
            for k, v in tflite_results.items()
        },
        "selected_tflite": chosen_key,
        "per_class_report": report_dict,
    }
    with open(models_dir / "metrics.json", "w", encoding="utf-8") as f:
        json.dump(metrics_out, f, ensure_ascii=False, indent=2)

    print("Training, evaluation, TFLite export, and parity reference completed successfully!")


if __name__ == "__main__":
    main()
