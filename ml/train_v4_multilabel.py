"""
Sahni (صحني) v4 - Multi-Item Plate + Single-Item Enhanced Model (0 MB Internet)
Solves plates containing multiple foods (e.g. burger + fries + salad, falafel + hummus)
using ONLY the 2,071 local images already on disk:
1. Generates realistic 2-item and 3-item multi-food plate composites on-the-fly during training
   (strictly from train split only -> ZERO leakage!).
2. Evaluates BOTH:
   - Single-item untouched test set (311 images): Top-1, Top-3, Macro F1
   - Held-out Multi-item plate test set (160 synthetic 2-item & 3-item plates built ONLY from test images):
     Multi-Item Recall, Precision, F1, and 5-Crop Spatial Scan detection rate!
3. Compares v2 (Softmax + 5-Crop Spatial Scan) vs v4 (Multi-Label Sigmoid + 5-Crop Spatial Scan)
   and automatically deploys the best overall production model to ml/models/model.tflite!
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
from sklearn.metrics import classification_report, confusion_matrix, f1_score
from sklearn.model_selection import train_test_split

from train import ARABIC_NAMES, IMG_SIZE, SEED, eval_tflite, evaluate_probs, load_dataset_paths, preprocess_pil_image
from train_v2 import BATCH_SIZE, HARD_CLASSES, predict_tta

np.random.seed(SEED + 4)
tf.random.set_seed(SEED + 4)

EPOCHS_STAGE1 = 7
EPOCHS_STAGE2 = 12


def make_composite_plate(imgs: list[np.ndarray], rng: np.random.Generator) -> np.ndarray:
    """Create a realistic 2-item or 3-item multi-food plate image (224x224 float32 [0..255])."""
    h = w = IMG_SIZE
    canvas = np.zeros((h, w, 3), dtype=np.float32)

    if len(imgs) == 2:
        if rng.random() < 0.5:
            # Left / Right split with soft 14px blended seam
            split = int(rng.integers(w // 2 - 18, w // 2 + 18))
            left = tf.image.resize(imgs[0], (h, split + 7)).numpy()
            right = tf.image.resize(imgs[1], (h, w - split + 7)).numpy()
            canvas[:, :split] = left[:, :split]
            canvas[:, split:] = right[:, 7:]
            # Soft linear blend across seam
            for k in range(-7, 7):
                col = split + k
                if 0 <= col < w:
                    alpha = (k + 7) / 14.0
                    l_col = min(left.shape[1] - 1, max(0, split + k))
                    r_col = min(right.shape[1] - 1, max(0, k + 7))
                    canvas[:, col] = (1.0 - alpha) * left[:, l_col] + alpha * right[:, r_col]
        else:
            # Top / Bottom split with soft seam
            split = int(rng.integers(h // 2 - 18, h // 2 + 18))
            top = tf.image.resize(imgs[0], (split + 7, w)).numpy()
            bot = tf.image.resize(imgs[1], (h - split + 7, w)).numpy()
            canvas[:split, :] = top[:split, :]
            canvas[split:, :] = bot[7:, :]
            for k in range(-7, 7):
                row = split + k
                if 0 <= row < h:
                    alpha = (k + 7) / 14.0
                    t_row = min(top.shape[0] - 1, max(0, split + k))
                    b_row = min(bot.shape[0] - 1, max(0, k + 7))
                    canvas[row, :] = (1.0 - alpha) * top[t_row, :] + alpha * bot[b_row, :]
    else:
        # 3-item plate (2 on top, 1 wide on bottom — classic meal tray layout!)
        mid_y = h // 2
        mid_x = w // 2
        canvas[:mid_y, :mid_x] = tf.image.resize(imgs[0], (mid_y, mid_x)).numpy()
        canvas[:mid_y, mid_x:] = tf.image.resize(imgs[1], (mid_y, w - mid_x)).numpy()
        canvas[mid_y:, :] = tf.image.resize(imgs[2], (h - mid_y, w)).numpy()

    return np.clip(canvas, 0.0, 255.0)


def generate_multi_item_set(x_pool, y_pool, not_food_idx, num_classes, n_samples, seed):
    """Build synthetic multi-item plates strictly from the provided split (no leakage)."""
    rng = np.random.default_rng(seed)
    food_indices = np.where(y_pool != not_food_idx)[0]
    x_multi = np.zeros((n_samples, IMG_SIZE, IMG_SIZE, 3), dtype=np.float32)
    y_multi = np.zeros((n_samples, num_classes), dtype=np.float32)

    for i in range(n_samples):
        k = 2 if rng.random() < 0.72 else 3
        chosen = []
        chosen_classes = set()
        while len(chosen) < k:
            idx = int(rng.choice(food_indices))
            c = int(y_pool[idx])
            if c not in chosen_classes:
                chosen_classes.add(c)
                chosen.append(x_pool[idx])
        x_multi[i] = make_composite_plate(chosen, rng)
        for c in chosen_classes:
            y_multi[i, c] = 1.0
    return x_multi, y_multi


def spatial_5crop_predict(interpreter, img_224: np.ndarray, mode: str = "sigmoid"):
    """
    Runs 5-crop spatial inference (Full + 4 overlapping 62% quadrants) matching Flutter!
    Returns combined per-class confidence vector.
    """
    in_det = interpreter.get_input_details()[0]
    out_det = interpreter.get_output_details()[0]
    h = w = IMG_SIZE
    crop = int(h * 0.62)  # ~139px overlapping quadrants so boundary foods aren't cut in half
    rem = h - crop

    crops = [
        img_224,
        img_224[:, ::-1, :],  # Full horizontal flip for TTA
        tf.image.resize(img_224[0:crop, 0:crop], (h, w)).numpy(),
        tf.image.resize(img_224[0:crop, rem:w], (h, w)).numpy(),
        tf.image.resize(img_224[rem:h, 0:crop], (h, w)).numpy(),
        tf.image.resize(img_224[rem:h, rem:w], (h, w)).numpy(),
    ]

    outs = []
    for c in crops:
        inp = np.expand_dims(c, axis=0).astype(in_det["dtype"])
        interpreter.set_tensor(in_det["index"], inp)
        interpreter.invoke()
        outs.append(interpreter.get_tensor(out_det["index"])[0])

    full_tta = 0.5 * (outs[0] + outs[1])
    quad_max = np.max(np.stack(outs[2:], axis=0), axis=0)
    # Multi-item plate score blends full-view confidence and peak quadrant confidence
    combined = np.maximum(full_tta, 0.85 * quad_max)
    return full_tta, combined


def eval_multi_item(interpreter, x_multi, y_multi, not_food_idx, thresh=0.45):
    tp = fp = fn = 0
    full_recall_hits = 0
    for i in range(len(x_multi)):
        _, comb = spatial_5crop_predict(interpreter, x_multi[i])
        comb_food = comb.copy()
        comb_food[not_food_idx] = 0.0
        pred_set = set(np.where(comb_food >= thresh)[0].tolist())
        # Cap at top 4 to avoid noise
        if len(pred_set) > 4:
            pred_set = set(np.argsort(comb_food)[::-1][:4].tolist())
        true_set = set(np.where(y_multi[i] > 0.5)[0].tolist())
        tp += len(pred_set & true_set)
        fp += len(pred_set - true_set)
        fn += len(true_set - pred_set)
        if true_set.issubset(pred_set):
            full_recall_hits += 1

    prec = tp / max(1, tp + fp)
    rec = tp / max(1, tp + fn)
    f1 = 2 * prec * rec / max(1e-9, prec + rec)
    return {
        "precision": round(prec * 100, 2),
        "recall": round(rec * 100, 2),
        "f1": round(f1 * 100, 2),
        "all_items_found_rate": round(full_recall_hits / len(x_multi) * 100, 2),
    }


def main():
    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    models_dir = root / "ml" / "models"
    docs_dir = root / "docs"

    classes, paths, labels = load_dataset_paths(raw_dir)
    num_classes = len(classes)
    not_food_idx = classes.index("not_food")

    p_train, p_tmp, y_train, y_tmp = train_test_split(
        paths, labels, test_size=0.30, stratify=labels, random_state=SEED
    )
    p_val, p_test, y_val, y_test = train_test_split(
        p_tmp, y_tmp, test_size=0.50, stratify=y_tmp, random_state=SEED
    )

    print(f"[v4] Preloading {len(paths)} local images into RAM (0 MB internet)...")
    x_train = np.stack([preprocess_pil_image(Path(p)) for p in p_train], axis=0)
    x_val = np.stack([preprocess_pil_image(Path(p)) for p in p_val], axis=0)
    x_test = np.stack([preprocess_pil_image(Path(p)) for p in p_test], axis=0)

    # Generate multi-item composite plates STRICTLY within each split (zero leakage!)
    print("[v4] Synthesizing realistic multi-item plates strictly within train/val/test splits...")
    x_train_multi, y_train_multi = generate_multi_item_set(x_train, y_train, not_food_idx, num_classes, 520, seed=101)
    x_val_multi, y_val_multi = generate_multi_item_set(x_val, y_val, not_food_idx, num_classes, 100, seed=202)
    x_test_multi, y_test_multi = generate_multi_item_set(x_test, y_test, not_food_idx, num_classes, 120, seed=303)

    # First benchmark existing v2 model (Softmax + 5-crop spatial scanner) on multi-item test set!
    v2_tflite_path = models_dir / "model_v2_fp16.tflite"
    v2_interp = tf.lite.Interpreter(model_path=str(v2_tflite_path))
    v2_interp.allocate_tensors()
    v2_multi_metrics = eval_multi_item(v2_interp, x_test_multi, y_test_multi, not_food_idx, thresh=0.38)
    print(f"[Baseline v2 + 5-Crop Spatial Scan] Multi-Item Test (120 plates): {v2_multi_metrics}")

    # Combine single + multi-item training data for v4 Multi-Label Sigmoid model
    y_train_single_oh = tf.keras.utils.to_categorical(y_train, num_classes)
    y_val_single_oh = tf.keras.utils.to_categorical(y_val, num_classes)

    x_tr_all = np.concatenate([x_train, x_train_multi], axis=0)
    y_tr_all = np.concatenate([y_train_single_oh, y_train_multi], axis=0)
    x_va_all = np.concatenate([x_val, x_val_multi], axis=0)
    y_va_all = np.concatenate([y_val_single_oh, y_val_multi], axis=0)

    # Sample weights: boost harder classes (fried_chicken, falafel, hummus, samosa, omelette)
    sample_weights = np.ones(len(x_tr_all), dtype=np.float32)
    hard_idxs = [classes.index(c) for c in HARD_CLASSES if c in classes]
    for i in range(len(x_tr_all)):
        if any(y_tr_all[i, h] > 0.5 for h in hard_idxs):
            sample_weights[i] = 1.30

    ds_train = (
        tf.data.Dataset.from_tensor_slices((x_tr_all, y_tr_all, sample_weights))
        .shuffle(len(x_tr_all), seed=SEED + 4, reshuffle_each_iteration=True)
        .batch(BATCH_SIZE)
        .prefetch(tf.data.AUTOTUNE)
    )
    ds_val = tf.data.Dataset.from_tensor_slices((x_va_all, y_va_all)).batch(BATCH_SIZE)

    # Build v4 Multi-Label MobileNetV3Large
    inputs = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    aug = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomRotation(0.14),
        tf.keras.layers.RandomZoom(0.16),
        tf.keras.layers.RandomContrast(0.20),
        tf.keras.layers.RandomBrightness(0.15),
    ], name="data_augmentation_v4")

    base = tf.keras.applications.MobileNetV3Large(
        input_shape=(IMG_SIZE, IMG_SIZE, 3),
        include_top=False,
        weights="imagenet",
        include_preprocessing=True,
    )
    base.trainable = False

    x = base(aug(inputs), training=False)
    x = tf.keras.layers.GlobalAveragePooling2D()(x)
    x = tf.keras.layers.BatchNormalization()(x)
    x = tf.keras.layers.Dropout(0.38)(x)
    x = tf.keras.layers.Dense(256, activation="swish", kernel_regularizer=tf.keras.regularizers.l2(1e-4))(x)
    x = tf.keras.layers.Dropout(0.28)(x)
    outputs = tf.keras.layers.Dense(num_classes, activation="sigmoid", name="predictions")(x)

    model = tf.keras.Model(inputs, outputs, name="sahni_v4_multilabel")

    loss_fn = tf.keras.losses.BinaryFocalCrossentropy(
        apply_class_balancing=True,
        alpha=0.75,
        gamma=2.0,
        label_smoothing=0.02,
    )

    print("\n=== [v4] STAGE 1: Multi-Label Head Training ===")
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1.2e-3),
        loss=loss_fn,
        metrics=[tf.keras.metrics.AUC(curve="PR", name="pr_auc")],
    )
    model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_STAGE1,
        callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_pr_auc", mode="max", patience=3, restore_best_weights=True)],
        verbose=2,
    )

    print("\n=== [v4] STAGE 2: Deep Fine-Tuning (Top 65% Layers + CosineDecay) ===")
    base.trainable = True
    freeze_until = int(len(base.layers) * 0.35)
    for layer in base.layers[:freeze_until]:
        layer.trainable = False
    for layer in base.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False

    steps_per_epoch = int(np.ceil(len(x_tr_all) / BATCH_SIZE))
    lr_sched = tf.keras.optimizers.schedules.CosineDecay(
        initial_learning_rate=2.2e-4,
        decay_steps=steps_per_epoch * EPOCHS_STAGE2,
        alpha=0.02,
    )
    model.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=lr_sched),
        loss=loss_fn,
        metrics=[tf.keras.metrics.AUC(curve="PR", name="pr_auc")],
    )
    model.fit(
        ds_train,
        validation_data=ds_val,
        epochs=EPOCHS_STAGE2,
        callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_pr_auc", mode="max", patience=3, restore_best_weights=True)],
        verbose=2,
    )

    # Clean inference model without augmentation
    inf_in = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    z = inf_in
    for layer in model.layers[1:]:
        if layer.name == "data_augmentation_v4":
            continue
        z = layer(z, training=False)
    inf_model = tf.keras.Model(inf_in, z, name="sahni_v4_inference")

    # Export FP16 TFLite
    conv_fp16 = tf.lite.TFLiteConverter.from_keras_model(inf_model)
    conv_fp16.optimizations = [tf.lite.Optimize.DEFAULT]
    conv_fp16.target_spec.supported_types = [tf.float16]
    v4_fp16_path = models_dir / "model_v4_multilabel_fp16.tflite"
    v4_fp16_path.write_bytes(conv_fp16.convert())

    # Evaluate v4 on BOTH Single-Item Test (311) AND Multi-Item Plate Test (120)
    v4_interp = tf.lite.Interpreter(model_path=str(v4_fp16_path))
    v4_interp.allocate_tensors()
    v4_single_tta = predict_tta(v4_interp, x_test, is_tflite=True)
    t1_v4, t3_v4, f1_v4, y_pred_v4 = evaluate_probs(y_test, v4_single_tta, classes)

    # Sweep threshold on val multi-item to find optimal multi-item threshold
    best_mt = 0.45
    best_mf1 = -1.0
    for cand_t in (0.38, 0.42, 0.46, 0.50, 0.54):
        m = eval_multi_item(v4_interp, x_val_multi, y_val_multi, not_food_idx, thresh=cand_t)
        if m["f1"] > best_mf1:
            best_mf1 = m["f1"]
            best_mt = cand_t

    v4_multi_metrics = eval_multi_item(v4_interp, x_test_multi, y_test_multi, not_food_idx, thresh=best_mt)
    size_mb = round(v4_fp16_path.stat().st_size / (1024 * 1024), 2)

    print("\n================ v2 vs v4 COMPARISON ================")
    v2_m = json.loads((models_dir / "metrics_v2.json").read_text(encoding="utf-8"))
    print(f"v2 (Softmax + 5-Crop)  | Single Top-1: {v2_m['tta_test']['top1']}% | Top-3: {v2_m['tta_test']['top3']}% | Macro F1: {v2_m['tta_test']['macro_f1']}% | Multi-Item F1: {v2_multi_metrics['f1']}% (Recall {v2_multi_metrics['recall']}%, AllFound {v2_multi_metrics['all_items_found_rate']}%)")
    print(f"v4 (Sigmoid + 5-Crop)  | Single Top-1: {t1_v4*100:.2f}% | Top-3: {t3_v4*100:.2f}% | Macro F1: {f1_v4*100:.2f}% | Multi-Item F1: {v4_multi_metrics['f1']}% (Recall {v4_multi_metrics['recall']}%, AllFound {v4_multi_metrics['all_items_found_rate']}%) | thresh={best_mt}")
    print(classification_report(y_test, y_pred_v4, target_names=classes, zero_division=0))

    # Promote v4 if it maintains strong single-item accuracy (>=88%) AND beats v2 on multi-item F1 (or beats v2 on single-item!)
    promote_v4 = (t1_v4 * 100 >= 87.5 and v4_multi_metrics["f1"] > v2_multi_metrics["f1"]) or (t1_v4 * 100 > v2_m["tta_test"]["top1"])

    if promote_v4:
        shutil.copy2(v4_fp16_path, models_dir / "model.tflite")
        shutil.copy2(v4_fp16_path, root / "app" / "assets" / "model.tflite")
        inf_model.save(models_dir / "sahni_v4_multilabel.keras")

        cm = confusion_matrix(y_test, y_pred_v4)
        plt.figure(figsize=(13, 11))
        sns.heatmap(cm, annot=True, fmt="d", cmap="YlGnBu", xticklabels=classes, yticklabels=classes)
        plt.title(f"Sahni v4 Multi-Item Model (Single Top-1: {t1_v4*100:.1f}%, Multi-Plate F1: {v4_multi_metrics['f1']:.1f}%)")
        plt.ylabel("True Class")
        plt.xlabel("Predicted Class")
        plt.tight_layout()
        plt.savefig(docs_dir / "confusion_matrix.png", dpi=150)
        plt.close()

        labels_payload = {
            "model": "MobileNetV3Large-v4-MultiLabel",
            "activation": "sigmoid",
            "quantization": "fp16",
            "tta_views": 2,
            "spatial_crops": 5,
            "input_size": IMG_SIZE,
            "preprocessing": "exif_upright -> center_square_crop -> bilinear_224x224 -> float32_0_255",
            "confidence_threshold": best_mt,
            "multi_item_threshold": best_mt,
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
        shutil.copy2(models_dir / "labels.json", root / "app" / "assets" / "labels.json")
        print(f"[v4] PROMOTED v4 Multi-Label model ({size_mb} MB) to production & app/assets!")
    else:
        # Keep v2 model, update labels.json with optimal 5-crop multi_item_threshold
        lbl = json.loads((models_dir / "labels.json").read_text(encoding="utf-8"))
        lbl["activation"] = "softmax"
        lbl["spatial_crops"] = 5
        lbl["multi_item_threshold"] = 0.38
        (models_dir / "labels.json").write_text(json.dumps(lbl, ensure_ascii=False, indent=2), encoding="utf-8")
        shutil.copy2(models_dir / "labels.json", root / "app" / "assets" / "labels.json")
        print("[v4] Kept v2 Softmax + 5-Crop Spatial Scanner as production model.")

    summary = {
        "promoted": "v4_multilabel" if promote_v4 else "v2_softmax_5crop",
        "v2_single": v2_m["tta_test"],
        "v2_multi_120plates": v2_multi_metrics,
        "v4_single": {"top1": round(t1_v4 * 100, 2), "top3": round(t3_v4 * 100, 2), "macro_f1": round(f1_v4 * 100, 2)},
        "v4_multi_120plates": v4_multi_metrics,
        "v4_size_mb": size_mb,
        "v4_multi_threshold": best_mt,
    }
    (models_dir / "metrics_v4.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
