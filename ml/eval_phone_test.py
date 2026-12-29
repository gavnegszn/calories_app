"""
Sahni (صحني) Phase 6 - Independent Real-World Unseen Test Set Collector & v2 vs v4 Benchmark
Collects 5 strictly unseen images per class (105 total, ~2.5 MB) into ml/phone_test/<class>/
using ethz/food101 VALIDATION split (never touched during training!) + high-offset unseen fruit samples,
verifying ZERO perceptual-hash overlap with ml/data/raw/.
Then evaluates both v2 (Single Dish) and v4 (Multi-Item) TFLite models per class honestly!
"""

import csv
import hashlib
import io
import json
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import imagehash
import numpy as np
import tensorflow as tf
from PIL import Image, ImageOps
from sklearn.metrics import classification_report

from collect import download_and_validate, fetch_hf_rows
from train import IMG_SIZE, preprocess_pil_image
from train_v2 import predict_tta

# Strictly UNSEEN splits/offsets (never used in ml/data/raw/)
UNSEEN_SOURCES = {
    # Food-101 VALIDATION split (training only used 'train' split!)
    "pizza": ("ethz/food101", "validation", 76),
    "burger": ("ethz/food101", "validation", 53),
    "fried_chicken": ("ethz/food101", "validation", 20),
    "french_fries": ("ethz/food101", "validation", 40),
    "spaghetti": ("ethz/food101", "validation", 90),
    "salad": ("ethz/food101", "validation", 48),
    "omelette": ("ethz/food101", "validation", 67),
    "sushi": ("ethz/food101", "validation", 95),
    "falafel": ("ethz/food101", "validation", 36),
    "hummus": ("ethz/food101", "validation", 57),
    "baklava": ("ethz/food101", "validation", 2),
    "samosa": ("ethz/food101", "validation", 85),
    # Unseen offsets (>250) from Schram03/fruits + Tiny-ImageNet (>5000)
    "apple": ("Schram03/fruits", "train", 0),
    "banana": ("Schram03/fruits", "train", 3),
    "grapes": ("Schram03/fruits", "train", 10),
    "mango": ("Schram03/fruits", "train", 19),
    "orange": ("Schram03/fruits", "train", 22),
    "pomegranate": ("Schram03/fruits", "train", 29),
    "strawberry": ("Schram03/fruits", "train", 31),
    "watermelon": ("Schram03/fruits", "train", 32),
    "not_food": ("zh-plus/tiny-imagenet", "valid", None),
}


def collect_unseen_phone_test(root: Path, per_class: int = 5):
    phone_dir = root / "ml" / "phone_test"
    phone_dir.mkdir(parents=True, exist_ok=True)
    meta_path = root / "ml" / "data" / "metadata.csv"

    train_phashes = []
    if meta_path.exists():
        with open(meta_path, "r", encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                try:
                    if row.get("phash"):
                        train_phashes.append(imagehash.hex_to_hash(row["phash"]))
                except Exception:
                    pass

    total_bytes = 0
    total_saved = 0
    for cls, (ds, split, lbl) in UNSEEN_SOURCES.items():
        cdir = phone_dir / cls
        cdir.mkdir(parents=True, exist_ok=True)
        existing = list(cdir.glob("*.jpg"))
        if len(existing) >= per_class:
            total_saved += len(existing)
            continue

        offset = 5500 if cls == "not_food" else (350 if ds == "Schram03/fruits" else 0)
        urls = fetch_hf_rows(ds, split, lbl, offset=offset, length=25)
        kept = len(existing)
        with ThreadPoolExecutor(max_workers=5) as ex:
            futs = [ex.submit(download_and_validate, u, 320, 64) for u in urls]
            for fut in as_completed(futs):
                res, nb = fut.result()
                total_bytes += nb
                if res is None or kept >= per_class:
                    continue
                ph = res["phash"]
                # Strict anti-leakage check against all training/val/test images
                if any((ph - old) <= 5 for old in train_phashes):
                    continue
                fname = "unseen_" + hashlib.md5(res["url"].encode("utf-8")).hexdigest()[:12] + ".jpg"
                (cdir / fname).write_bytes(res["jpeg_bytes"])
                train_phashes.append(ph)
                kept += 1
        total_saved += kept
        print(f"  [phone_test] {cls:14s}: {kept} unseen images")

    print(f"Collected {total_saved} strictly unseen test images ({total_bytes/1048576:.2f} MB)")
    return phone_dir


def eval_model_on_dir(tflite_path: Path, phone_dir: Path, classes: list[str]):
    paths, y_true = [], []
    for idx, cls in enumerate(classes):
        cdir = phone_dir / cls
        if not cdir.exists():
            continue
        for p in sorted(cdir.glob("*.jpg")):
            paths.append(p)
            y_true.append(idx)

    x_arr = np.stack([preprocess_pil_image(p, IMG_SIZE) for p in paths], axis=0)
    y_arr = np.array(y_true, dtype=np.int32)

    interp = tf.lite.Interpreter(model_path=str(tflite_path))
    interp.allocate_tensors()
    probs = predict_tta(interp, x_arr, is_tflite=True)

    y_pred = np.argmax(probs, axis=1)
    top1 = float(np.mean(y_pred == y_arr)) * 100.0
    top3_idx = np.argsort(probs, axis=1)[:, -3:]
    top3 = float(np.mean([y_arr[i] in top3_idx[i] for i in range(len(y_arr))])) * 100.0
    present_labels = sorted(set(y_true))
    present_names = [classes[i] for i in present_labels]
    rep = classification_report(
        y_arr, y_pred, labels=present_labels, target_names=present_names, output_dict=True, zero_division=0
    )
    return {
        "model": tflite_path.name,
        "num_images": len(paths),
        "top1": round(top1, 2),
        "top3": round(top3, 2),
        "macro_f1": round(rep["macro avg"]["f1-score"] * 100.0, 2),
        "per_class_recall": {
            name: round(rep[name]["recall"] * 100.0, 1)
            for name in present_names
        },
    }


def main():
    root = Path(__file__).parent.parent
    models_dir = root / "ml" / "models"
    labels = json.loads((models_dir / "labels.json").read_text(encoding="utf-8"))
    classes = [c["id"] for c in labels["classes"]]

    phone_dir = collect_unseen_phone_test(root, per_class=5)

    v2_res = eval_model_on_dir(models_dir / "model_v2_fp16.tflite", phone_dir, classes)
    v4_res = eval_model_on_dir(models_dir / "model_v4_multilabel_fp16.tflite", phone_dir, classes)

    out = {"v2_single_dish": v2_res, "v4_multi_item": v4_res}
    out_path = root / "docs" / "phone_test_benchmark.json"
    out_path.write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")

    print("\n=== INDEPENDENT UNSEEN PHONE_TEST BENCHMARK ===")
    print(f"v2 (Single Dish FP16): Top-1={v2_res['top1']}% | Top-3={v2_res['top3']}% | Macro F1={v2_res['macro_f1']}% ({v2_res['num_images']} imgs)")
    print(f"v4 (Multi-Item FP16) : Top-1={v4_res['top1']}% | Top-3={v4_res['top3']}% | Macro F1={v4_res['macro_f1']}% ({v4_res['num_images']} imgs)")
    print("Per-class Recall (v2):", v2_res["per_class_recall"])


if __name__ == "__main__":
    main()
