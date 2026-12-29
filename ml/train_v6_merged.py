"""
Sahni / Wajbati (وجبتي) v6 - 41-Class Merged Saltah/Fahsah Trainer
Merges visually similar stone-pot dishes (yemeni_fahsah + yemeni_saltah ->
yemeni_saltah_fahsah with 170 images) to boost recall & overall Top-1/Macro F1.

Key Accuracy & Speed Improvements over v5:
- Stage 1: Cached MobileNetV3Large embeddings (orig + flip) -> 18 epochs in ~12s
- Stage 2: Gentle top-35% fine-tuning (lr=8e-5, Dropout=0.42, 4 epochs max)
- Auto-selects best validation checkpoint between Stage 1 and Stage 2 (prevents overfitting!)
- Trains 41-class Multi-Item Sigmoid model on the winning backbone in <1 minute
- Deploys model.tflite, model_v4.tflite, labels.json to ml/models/ AND app/assets/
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

from train import ARABIC_NAMES, IMG_SIZE, SEED, evaluate_probs, load_dataset_paths, preprocess_pil_image
from train_v2 import predict_tta
from train_v4_multilabel import eval_multi_item, generate_multi_item_set

np.random.seed(SEED + 6)
tf.random.set_seed(SEED + 6)

BATCH_SIZE = 64

ALL_NAMES = dict(ARABIC_NAMES)
ALL_NAMES.update({
    "yemeni_saltah_fahsah": ("سلتة / فحسة يمنية", "Yemeni Saltah / Fahsah"),
    "yemeni_mandi": ("مندي دجاج يمني", "Yemeni Mandi"),
    "yemeni_masoub": ("معصوب يمني", "Yemeni Masoub"),
    "shakshuka": ("شكشوكة", "Shakshuka"),
    "foul_medames": ("فول مدمس", "Foul Medames"),
    "shawarma": ("شاورما", "Shawarma"),
    "eggs": ("بيض (مسلوق / مقلي)", "Eggs (Boiled / Fried)"),
    "cheese": ("جبن", "Cheese"),
    "bread": ("خبز", "Bread"),
    "rice": ("أرز مطبوخ", "Cooked Rice"),
    "yogurt": ("زبادي", "Yogurt"),
    "dates": ("تمر", "Dates"),
    "oats": ("شوفان", "Oatmeal"),
    "grilled_chicken": ("دجاج مشوي", "Grilled Chicken"),
    "beef_steak": ("لحم مشوي / ستيك", "Beef Steak"),
    "grilled_fish": ("سمك مشوي", "Grilled Fish"),
    "soup": ("شوربة", "Soup"),
    "sandwich": ("ساندويتش", "Sandwich"),
    "tomato": ("طماطم", "Tomato"),
    "cucumber": ("خيار", "Cucumber"),
})

HARD_BOOST_V6 = {
    "yemeni_saltah_fahsah",
    "yemeni_mandi",
    "yemeni_masoub",
    "eggs",
    "cheese",
    "fried_chicken",
    "falafel",
    "samosa",
    "omelette",
    "shakshuka",
}


def export_fp16_tflite(keras_model: tf.keras.Model, out_path: Path) -> float:
    conv = tf.lite.TFLiteConverter.from_keras_model(keras_model)
    conv.optimizations = [tf.lite.Optimize.DEFAULT]
    conv.target_spec.supported_types = [tf.float16]
    data = conv.convert()
    out_path.write_bytes(data)
    return round(len(data) / (1024 * 1024), 2)


def build_head(feat_dim: int, num_classes: int, activation: str, name: str) -> tf.keras.Model:
    inp = tf.keras.Input(shape=(feat_dim,), name="features")
    x = tf.keras.layers.BatchNormalization()(inp)
    x = tf.keras.layers.Dropout(0.42)(x)
    x = tf.keras.layers.Dense(256, activation="swish", kernel_regularizer=tf.keras.regularizers.l2(1.5e-4))(x)
    x = tf.keras.layers.Dropout(0.32)(x)
    out = tf.keras.layers.Dense(num_classes, activation=activation, name="predictions")(x)
    return tf.keras.Model(inp, out, name=name)


def prepare_merged_dataset(raw_dir: Path, merged_dir: Path):
    """Builds clean 41-class folder view merging yemeni_fahsah + yemeni_saltah."""
    if merged_dir.exists():
        shutil.rmtree(merged_dir)
    merged_dir.mkdir(parents=True, exist_ok=True)
    combined_dir = merged_dir / "yemeni_saltah_fahsah"
    combined_dir.mkdir(parents=True, exist_ok=True)

    for cls_dir in sorted(raw_dir.iterdir()):
        if not cls_dir.is_dir():
            continue
        if cls_dir.name in ("yemeni_fahsah", "yemeni_saltah"):
            prefix = "fah_" if cls_dir.name == "yemeni_fahsah" else "sal_"
            for fp in cls_dir.glob("*.jpg"):
                shutil.copy2(fp, combined_dir / (prefix + fp.name))
        else:
            dst = merged_dir / cls_dir.name
            shutil.copytree(cls_dir, dst)
    print(f"[v6] Prepared 41-class merged dataset at {merged_dir} (yemeni_saltah_fahsah={len(list(combined_dir.glob('*.jpg')))} imgs)")


def main():
    t_start = time.perf_counter()
    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    merged_dir = root / "ml" / "data" / "v6_merged"
    models_dir = root / "ml" / "models"
    assets_dir = root / "app" / "assets"
    docs_dir = root / "docs"

    prepare_merged_dataset(raw_dir, merged_dir)

    classes, paths, labels = load_dataset_paths(merged_dir)
    num_classes = len(classes)
    not_food_idx = classes.index("not_food")
    print(f"\n[v6] Loaded {len(paths)} local images across {num_classes} classes.")

    p_train, p_tmp, y_train, y_tmp = train_test_split(
        paths, labels, test_size=0.28, stratify=labels, random_state=SEED
    )
    p_val, p_test, y_val, y_test = train_test_split(
        p_tmp, y_tmp, test_size=0.50, stratify=y_tmp, random_state=SEED
    )

    t0 = time.perf_counter()
    x_train = np.stack([preprocess_pil_image(Path(p)) for p in p_train], axis=0)
    x_val = np.stack([preprocess_pil_image(Path(p)) for p in p_val], axis=0)
    x_test = np.stack([preprocess_pil_image(Path(p)) for p in p_test], axis=0)
    y_train_oh = tf.keras.utils.to_categorical(y_train, num_classes)
    y_val_oh = tf.keras.utils.to_categorical(y_val, num_classes)
    print(f"[v6] Preloaded Train:{len(x_train)} Val:{len(x_val)} Test:{len(x_test)} in {time.perf_counter()-t0:.1f}s")

    # =========================================================================
    # MODEL A: v6 Single-Dish Softmax (Stage 1 Cached + Gentle Stage 2 + Auto-Select)
    # =========================================================================
    base_s = tf.keras.applications.MobileNetV3Large(
        input_shape=(IMG_SIZE, IMG_SIZE, 3),
        include_top=False,
        weights="imagenet",
        include_preprocessing=True,
        pooling="avg",
    )
    base_s.trainable = False

    print("\n=== [v6 Single] STAGE 1: Extracting Cached Features (Orig + Flip) ===")
    t1 = time.perf_counter()
    f_tr_orig = base_s.predict(x_train, batch_size=64, verbose=0)
    f_tr_flip = base_s.predict(x_train[:, :, ::-1, :], batch_size=64, verbose=0)
    f_val_orig = base_s.predict(x_val, batch_size=64, verbose=0)
    f_val_flip = base_s.predict(x_val[:, :, ::-1, :], batch_size=64, verbose=0)
    f_tr_all = np.concatenate([f_tr_orig, f_tr_flip], axis=0)
    y_tr_all_oh = np.concatenate([y_train_oh, y_train_oh], axis=0)
    y_tr_all_idx = np.concatenate([y_train, y_train], axis=0)
    print(f"  Extracted {f_tr_all.shape} in {time.perf_counter()-t1:.1f}s")

    counts = np.bincount(y_tr_all_idx, minlength=num_classes).astype(np.float32)
    class_weight = {}
    for i, cls in enumerate(classes):
        w = float(len(y_tr_all_idx) / (num_classes * max(1.0, counts[i])))
        if cls in HARD_BOOST_V6:
            w *= 1.15
        class_weight[i] = w

    head_s = build_head(f_tr_all.shape[1], num_classes, "softmax", "head_single_v6")
    head_s.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1.5e-3),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.06),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc")],
    )
    head_s.fit(
        f_tr_all,
        y_tr_all_oh,
        validation_data=(f_val_orig, y_val_oh),
        epochs=18,
        batch_size=64,
        shuffle=True,
        class_weight=class_weight,
        callbacks=[
            tf.keras.callbacks.ReduceLROnPlateau(monitor="val_accuracy", factor=0.5, patience=2, min_lr=1e-4),
            tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=4, restore_best_weights=True),
        ],
        verbose=2,
    )

    # Save Stage 1 weights & measure Stage 1 validation TTA accuracy
    s1_base_weights = base_s.get_weights()
    s1_head_weights = head_s.get_weights()
    val_p1 = 0.5 * (head_s.predict(f_val_orig, batch_size=64, verbose=0) + head_s.predict(f_val_flip, batch_size=64, verbose=0))
    val_t1_s1, val_t3_s1, val_f1_s1, _ = evaluate_probs(y_val, val_p1, classes)
    print(f"[v6 Stage 1 Val TTA] Top-1: {val_t1_s1*100:.2f}% | Top-3: {val_t3_s1*100:.2f}% | Macro F1: {val_f1_s1*100:.2f}%")

    # Stage 2: Gentle Fine-Tuning Top 35% (lr=8e-5, 4 epochs max)
    print("\n=== [v6 Single] STAGE 2: Gentle Fine-Tuning Top 35% (lr=8e-5, 4 Epochs) ===")
    base_s.trainable = True
    freeze_until = int(len(base_s.layers) * 0.65)
    for layer in base_s.layers[:freeze_until]:
        layer.trainable = False
    for layer in base_s.layers[freeze_until:]:
        if isinstance(layer, tf.keras.layers.BatchNormalization):
            layer.trainable = False

    inp_ft = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    aug_ft = tf.keras.Sequential([
        tf.keras.layers.RandomFlip("horizontal"),
        tf.keras.layers.RandomContrast(0.15),
        tf.keras.layers.RandomBrightness(0.10),
    ], name="fast_aug_v6")
    out_ft = head_s(base_s(aug_ft(inp_ft), training=False))
    model_s = tf.keras.Model(inp_ft, out_ft, name="wajbati_v6_single")

    model_s.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=8e-5),
        loss=tf.keras.losses.CategoricalCrossentropy(label_smoothing=0.06),
        metrics=["accuracy", tf.keras.metrics.TopKCategoricalAccuracy(k=3, name="top3_acc")],
    )
    model_s.fit(
        x_train,
        y_train_oh,
        validation_data=(x_val, y_val_oh),
        epochs=4,
        batch_size=BATCH_SIZE,
        shuffle=True,
        class_weight=class_weight,
        callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_accuracy", patience=2, restore_best_weights=True)],
        verbose=2,
    )

    inf_in_s = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    inf_s = tf.keras.Model(inf_in_s, head_s(base_s(inf_in_s, training=False)), name="wajbati_v6_single_inf")
    val_p2 = predict_tta(inf_s, x_val, is_tflite=False)
    val_t1_s2, val_t3_s2, val_f1_s2, _ = evaluate_probs(y_val, val_p2, classes)
    print(f"[v6 Stage 2 Val TTA] Top-1: {val_t1_s2*100:.2f}% | Top-3: {val_t3_s2*100:.2f}% | Macro F1: {val_f1_s2*100:.2f}%")

    if val_t1_s2 >= val_t1_s1:
        print("-> Keeping Stage 2 fine-tuned weights (higher Val TTA)!")
        val_probs = val_p2
    else:
        print("-> Restoring Stage 1 weights (higher Val TTA, zero overfitting)!")
        base_s.set_weights(s1_base_weights)
        head_s.set_weights(s1_head_weights)
        val_probs = val_p1

    v6_single_path = models_dir / "model_v6_single_fp16.tflite"
    size_s = export_fp16_tflite(inf_s, v6_single_path)

    val_max = np.max(val_probs, axis=1)
    val_pred = np.argmax(val_probs, axis=1)
    wrong_conf = val_max[val_pred != y_val]
    best_thresh = round(float(np.clip(np.percentile(wrong_conf, 55), 0.36, 0.50)), 2) if len(wrong_conf) else 0.42

    interp_s = tf.lite.Interpreter(model_path=str(v6_single_path))
    interp_s.allocate_tensors()
    test_probs_s = predict_tta(interp_s, x_test, is_tflite=True)
    t1_s, t3_s, f1_s, y_pred_s = evaluate_probs(y_test, test_probs_s, classes)
    print(f"\n[v6 Single FP16] Size: {size_s} MB | Test ({len(x_test)} imgs) -> Top-1: {t1_s*100:.2f}% | Top-3: {t3_s*100:.2f}% | Macro F1: {f1_s*100:.2f}% | Thresh: {best_thresh}")
    report_s = classification_report(y_test, y_pred_s, target_names=classes, output_dict=True, zero_division=0)
    print(f"  -> yemeni_saltah_fahsah Recall: {report_s['yemeni_saltah_fahsah']['recall']*100:.1f}% | F1: {report_s['yemeni_saltah_fahsah']['f1-score']*100:.1f}%")

    # =========================================================================
    # MODEL B: v6 Multi-Item Sigmoid (41 classes on Winning Backbone)
    # =========================================================================
    print("\n=== [v6 Multi-Item] Extracting Features for Single + 900 Multi Plates ===")
    x_tr_m, y_tr_m = generate_multi_item_set(x_train, y_train, not_food_idx, num_classes, 900, seed=601)
    x_va_m, y_va_m = generate_multi_item_set(x_val, y_val, not_food_idx, num_classes, 140, seed=602)
    x_te_m, y_te_m = generate_multi_item_set(x_test, y_test, not_food_idx, num_classes, 160, seed=603)

    t2 = time.perf_counter()
    base_s.trainable = False
    f_tr_s_ft = base_s.predict(x_train, batch_size=64, verbose=0)
    f_tr_m_ft = base_s.predict(x_tr_m, batch_size=64, verbose=0)
    f_va_s_ft = base_s.predict(x_val, batch_size=64, verbose=0)
    f_va_m_ft = base_s.predict(x_va_m, batch_size=64, verbose=0)
    print(f"  Extracted multi-item features in {time.perf_counter()-t2:.1f}s")

    f_m_tr = np.concatenate([f_tr_s_ft, f_tr_m_ft], axis=0)
    y_m_tr = np.concatenate([y_train_oh, y_tr_m], axis=0)
    f_m_va = np.concatenate([f_va_s_ft, f_va_m_ft], axis=0)
    y_m_va = np.concatenate([y_val_oh, y_va_m], axis=0)

    head_m = build_head(f_m_tr.shape[1], num_classes, "sigmoid", "head_multi_v6")
    loss_m = tf.keras.losses.BinaryFocalCrossentropy(
        apply_class_balancing=True,
        alpha=0.75,
        gamma=2.0,
        label_smoothing=0.02,
    )
    head_m.compile(
        optimizer=tf.keras.optimizers.Adam(learning_rate=1.5e-3),
        loss=loss_m,
        metrics=[tf.keras.metrics.AUC(curve="PR", name="pr_auc")],
    )
    head_m.fit(
        f_m_tr,
        y_m_tr,
        validation_data=(f_m_va, y_m_va),
        epochs=20,
        batch_size=64,
        shuffle=True,
        callbacks=[
            tf.keras.callbacks.ReduceLROnPlateau(monitor="val_pr_auc", mode="max", factor=0.5, patience=2, min_lr=1e-4),
            tf.keras.callbacks.EarlyStopping(monitor="val_pr_auc", mode="max", patience=4, restore_best_weights=True),
        ],
        verbose=2,
    )

    inf_in_m = tf.keras.Input(shape=(IMG_SIZE, IMG_SIZE, 3), name="image_rgb_0_255")
    inf_m = tf.keras.Model(inf_in_m, head_m(base_s(inf_in_m, training=False)), name="wajbati_v6_multi_inf")

    v6_multi_path = models_dir / "model_v6_multi_fp16.tflite"
    size_m = export_fp16_tflite(inf_m, v6_multi_path)

    interp_m = tf.lite.Interpreter(model_path=str(v6_multi_path))
    interp_m.allocate_tensors()

    best_mt = 0.48
    best_mf1 = -1.0
    for cand_t in (0.40, 0.44, 0.48, 0.52, 0.56):
        mm = eval_multi_item(interp_m, x_va_m, y_va_m, not_food_idx, thresh=cand_t)
        if mm["f1"] > best_mf1:
            best_mf1 = mm["f1"]
            best_mt = cand_t
    multi_test_res = eval_multi_item(interp_m, x_te_m, y_te_m, not_food_idx, thresh=best_mt)
    m_single_probs = predict_tta(interp_m, x_test, is_tflite=True)
    t1_m, t3_m, f1_m, _ = evaluate_probs(y_test, m_single_probs, classes)
    print(f"[v6 Multi FP16] Size: {size_m} MB | Single Top-1: {t1_m*100:.2f}% | Multi-Plate (160) F1: {multi_test_res['f1']}% (Recall {multi_test_res['recall']}%, Thresh={best_mt})")

    # =========================================================================
    # DEPLOY BOTH v6 MODELS + LABELS TO ml/models AND app/assets!
    # =========================================================================
    shutil.copy2(v6_single_path, models_dir / "model.tflite")
    shutil.copy2(v6_single_path, assets_dir / "model.tflite")
    shutil.copy2(v6_multi_path, models_dir / "model_v4_multilabel_fp16.tflite")
    shutil.copy2(v6_multi_path, assets_dir / "model_v4.tflite")

    labels_payload = {
        "model": f"MobileNetV3Large-v6-{num_classes}Classes",
        "quantization": "fp16",
        "tta_views": 2,
        "input_size": IMG_SIZE,
        "preprocessing": "exif_upright -> center_square_crop -> bilinear_224x224 -> float32_0_255",
        "confidence_threshold": best_thresh,
        "multi_item_threshold": best_mt,
        "activation": "softmax",
        "spatial_crops": 5,
        "classes": [
            {
                "index": i,
                "id": cls,
                "name_ar": ALL_NAMES.get(cls, (cls, cls))[0],
                "name_en": ALL_NAMES.get(cls, (cls, cls))[1],
            }
            for i, cls in enumerate(classes)
        ],
    }
    lbl_text = json.dumps(labels_payload, ensure_ascii=False, indent=2)
    (models_dir / "labels.json").write_text(lbl_text, encoding="utf-8")
    (assets_dir / "labels.json").write_text(lbl_text, encoding="utf-8")

    # Confusion Matrix
    cm = confusion_matrix(y_test, y_pred_s)
    plt.figure(figsize=(18, 15))
    sns.heatmap(cm, annot=True, fmt="d", cmap="YlGnBu", xticklabels=classes, yticklabels=classes, annot_kws={"size": 7})
    plt.title(f"Wajbati v6 ({num_classes} Classes) — Top-1: {t1_s*100:.1f}%, Top-3: {t3_s*100:.1f}%, Macro F1: {f1_s*100:.1f}%")
    plt.ylabel("True")
    plt.xlabel("Predicted")
    plt.tight_layout()
    plt.savefig(docs_dir / "confusion_matrix.png", dpi=150)
    plt.close()

    metrics_v6 = {
        "version": "v6",
        "elapsed_min": round((time.perf_counter() - t_start) / 60.0, 2),
        "num_classes": num_classes,
        "total_images": int(len(paths)),
        "single_model_mb": size_s,
        "multi_model_mb": size_m,
        "confidence_threshold": best_thresh,
        "multi_item_threshold": best_mt,
        "single_test": {
            "top1": round(t1_s * 100, 2),
            "top3": round(t3_s * 100, 2),
            "macro_f1": round(f1_s * 100, 2),
        },
        "multi_test_160plates": multi_test_res,
        "multi_model_single_test": {
            "top1": round(t1_m * 100, 2),
            "top3": round(t3_m * 100, 2),
            "macro_f1": round(f1_m * 100, 2),
        },
        "yemeni_saltah_fahsah": {
            "recall_pct": round(report_s["yemeni_saltah_fahsah"]["recall"] * 100, 1),
            "precision_pct": round(report_s["yemeni_saltah_fahsah"]["precision"] * 100, 1),
            "f1_pct": round(report_s["yemeni_saltah_fahsah"]["f1-score"] * 100, 1),
        },
        "per_class_recall_pct": {
            cls: round(report_s[cls]["recall"] * 100, 1)
            for cls in classes
            if cls in report_s
        },
    }
    (models_dir / "metrics_v6.json").write_text(json.dumps(metrics_v6, ensure_ascii=False, indent=2), encoding="utf-8")
    print("\n=== WAJBATI v6 TRAINING & DEPLOYMENT COMPLETE ===")
    print(json.dumps(metrics_v6, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
