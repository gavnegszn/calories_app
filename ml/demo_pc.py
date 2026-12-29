"""
Sahni (صحني) - PC Inference Demo (Phase 4)
Runs the exported TFLite model locally on any food image, shows Top-3 predictions
with confidence scores, and calculates calories/protein/carbs/fat for a given weight.

Usage:
  python ml/demo_pc.py --image path/to/photo.jpg --grams 200
"""

import argparse
import json
from pathlib import Path

import numpy as np
import tensorflow as tf
from PIL import Image, ImageOps


def preprocess_image(path: Path, img_size: int = 224) -> np.ndarray:
    img = Image.open(path)
    img = ImageOps.exif_transpose(img).convert("RGB")
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    img = img.crop((left, top, left + side, top + side))
    img = img.resize((img_size, img_size), Image.Resampling.BILINEAR)
    return np.asarray(img, dtype=np.float32)


def predict_image(image_path: Path, models_dir: Path):
    with open(models_dir / "labels.json", "r", encoding="utf-8") as f:
        labels_data = json.load(f)
    with open(models_dir / "nutrition.json", "r", encoding="utf-8") as f:
        nutrition_db = json.load(f)

    classes = labels_data["classes"]
    threshold = float(labels_data.get("confidence_threshold", 0.55))
    img_size = int(labels_data.get("input_size", 224))

    interpreter = tf.lite.Interpreter(model_path=str(models_dir / "model.tflite"))
    interpreter.allocate_tensors()
    in_det = interpreter.get_input_details()[0]
    out_det = interpreter.get_output_details()[0]

    arr = preprocess_image(image_path, img_size)
    arr_flip = arr[:, ::-1, :]

    inp1 = np.expand_dims(arr, axis=0).astype(in_det["dtype"])
    interpreter.set_tensor(in_det["index"], inp1)
    interpreter.invoke()
    p1 = interpreter.get_tensor(out_det["index"])[0]

    inp2 = np.expand_dims(arr_flip, axis=0).astype(in_det["dtype"])
    interpreter.set_tensor(in_det["index"], inp2)
    interpreter.invoke()
    p2 = interpreter.get_tensor(out_det["index"])[0]

    probs = 0.5 * (p1 + p2)

    top3_idx = np.argsort(probs)[::-1][:3]
    top3 = []
    for idx in top3_idx:
        c = classes[int(idx)]
        top3.append({
            "id": c["id"],
            "name_ar": c["name_ar"],
            "name_en": c["name_en"],
            "confidence": float(probs[int(idx)]),
        })

    is_unknown = (top3[0]["id"] == "not_food") or (top3[0]["confidence"] < threshold)
    return top3, is_unknown, threshold, nutrition_db


def main():
    parser = argparse.ArgumentParser(description="Sahni PC Food Classifier Demo")
    parser.add_argument("--image", type=str, required=True, help="Path to food image")
    parser.add_argument("--grams", type=float, default=None, help="Weight in grams (defaults to medium portion)")
    args = parser.parse_args()

    models_dir = Path(__file__).parent / "models"
    img_path = Path(args.image)
    if not img_path.exists():
        raise FileNotFoundError(f"Image not found: {img_path}")

    top3, is_unknown, threshold, nutrition_db = predict_image(img_path, models_dir)

    print("=" * 55)
    print(f"Sahni PC Demo | Image: {img_path.name}")
    print("=" * 55)
    print("Top-3 Predictions:")
    for rank, item in enumerate(top3, 1):
        print(f"  {rank}. {item['name_en']:18s} ({item['name_ar']}) -> {item['confidence']*100:5.1f}%")

    if is_unknown:
        print(f"\nResult: غير معروف (Unknown / Not Food | threshold={threshold*100:.0f}%)")
        return

    best = top3[0]
    info = nutrition_db.get(best["id"])
    if not info:
        print(f"\nNo nutrition entry found for {best['id']}")
        return

    grams = args.grams if args.grams is not None else float(info["portions_g"]["medium"])
    factor = grams / 100.0
    p100 = info["per_100g"]

    print(f"\nSelected Food : {info['name_en']} ({info['name_ar']})")
    print(f"Portion Weight: {grams:.0f} g (S:{info['portions_g']['small']}g / M:{info['portions_g']['medium']}g / L:{info['portions_g']['large']}g)")
    print(f"  Calories : {p100['calories'] * factor:.1f} kcal")
    print(f"  Protein  : {p100['protein'] * factor:.1f} g")
    print(f"  Carbs    : {p100['carbs'] * factor:.1f} g")
    print(f"  Fat      : {p100['fat'] * factor:.1f} g")
    print(f"Source: {info['source']} (FDC ID: {info['usda_fdc_id']})")
    if info.get("is_estimated"):
        print(f"Note: {info.get('note_ar', 'Estimated recipe values')}")
    print("تنبيه: القيم الغذائية تقديرية وليست نصيحة طبية.")


if __name__ == "__main__":
    main()
