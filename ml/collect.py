"""
Sahni (صحني) - Curated Open-Dataset Food Image Collector (HuggingFace Datasets Server)
Fetches ONLY the exact 21 needed classes via datasets-server.huggingface.co/filter
WITHOUT downloading full multi-gigabyte datasets:
  - 8 Fruits: Schram03/fruits (Apple, Banana, Orange, Strawberry, Grape, Watermelon, Mango, Pomegranate)
  - 8 Global Meals: ethz/food101 (pizza, hamburger, chicken_wings, french_fries, spaghetti_bolognese, greek_salad, omelette, sushi)
  - 4 Arabic / Middle Eastern / Yemeni Dishes: ethz/food101 (falafel, hummus, baklava, samosa)
  - 1 Negative class (not_food): zh-plus/tiny-imagenet (diverse non-food objects/scenes)

Features:
- Strict bandwidth budget tracker (stops automatically at --max-mb)
- Resumable (skips already collected URLs and satisfied classes)
- Corrupt image rejection + perceptual hash deduplication across all classes
- Saves compact 320px RGB JPEGs + metadata.csv + visual sample grid (docs/samples_grid.jpg)
"""

import argparse
import csv
import hashlib
import io
import json
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import imagehash
import requests
from PIL import Image, ImageDraw, ImageOps

USER_AGENT = "SahniFoodApp/1.0 (Academic ML Project; Educational Use)"

# Exact verified HuggingFace dataset mappings
SOURCES = {
    # 8 Fruits from Schram03/fruits
    "apple": {"ar": "تفاح", "dataset": "Schram03/fruits", "split": "train", "label_id": 0, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "banana": {"ar": "موز", "dataset": "Schram03/fruits", "split": "train", "label_id": 3, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "grapes": {"ar": "عنب", "dataset": "Schram03/fruits", "split": "train", "label_id": 10, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "mango": {"ar": "مانجو", "dataset": "Schram03/fruits", "split": "train", "label_id": 19, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "orange": {"ar": "برتقال", "dataset": "Schram03/fruits", "split": "train", "label_id": 22, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "pomegranate": {"ar": "رمان", "dataset": "Schram03/fruits", "split": "train", "label_id": 29, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "strawberry": {"ar": "فراولة", "dataset": "Schram03/fruits", "split": "train", "label_id": 31, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    "watermelon": {"ar": "بطيخ", "dataset": "Schram03/fruits", "split": "train", "label_id": 32, "license": "HuggingFace Open Dataset (Schram03/fruits)"},
    # 8 Global Meals from ethz/food101
    "pizza": {"ar": "بيتزا", "dataset": "ethz/food101", "split": "train", "label_id": 76, "license": "ETHZ Food-101 Academic License"},
    "burger": {"ar": "برجر", "dataset": "ethz/food101", "split": "train", "label_id": 53, "license": "ETHZ Food-101 Academic License"},
    "fried_chicken": {"ar": "دجاج مقلي", "dataset": "ethz/food101", "split": "train", "label_id": 20, "license": "ETHZ Food-101 Academic License"},
    "french_fries": {"ar": "بطاطس مقلية", "dataset": "ethz/food101", "split": "train", "label_id": 40, "license": "ETHZ Food-101 Academic License"},
    "spaghetti": {"ar": "مكرونة سباغيتي", "dataset": "ethz/food101", "split": "train", "label_id": 90, "license": "ETHZ Food-101 Academic License"},
    "salad": {"ar": "سلطة خضراء", "dataset": "ethz/food101", "split": "train", "label_id": 48, "license": "ETHZ Food-101 Academic License"},
    "omelette": {"ar": "أومليت بيض", "dataset": "ethz/food101", "split": "train", "label_id": 67, "license": "ETHZ Food-101 Academic License"},
    "sushi": {"ar": "سوشي", "dataset": "ethz/food101", "split": "train", "label_id": 95, "license": "ETHZ Food-101 Academic License"},
    # 4 Arabic / Middle Eastern / Yemeni Dishes from ethz/food101
    "falafel": {"ar": "فلافل", "dataset": "ethz/food101", "split": "train", "label_id": 36, "license": "ETHZ Food-101 Academic License"},
    "hummus": {"ar": "حمص", "dataset": "ethz/food101", "split": "train", "label_id": 57, "license": "ETHZ Food-101 Academic License"},
    "baklava": {"ar": "بقلاوة", "dataset": "ethz/food101", "split": "train", "label_id": 2, "license": "ETHZ Food-101 Academic License"},
    "samosa": {"ar": "سمبوسة", "dataset": "ethz/food101", "split": "train", "label_id": 85, "license": "ETHZ Food-101 Academic License"},
    # Negative class (non-food objects/scenes) from zh-plus/tiny-imagenet
    "not_food": {"ar": "ليس طعاماً", "dataset": "zh-plus/tiny-imagenet", "split": "valid", "label_id": None, "license": "Tiny-ImageNet Research Dataset"},
}


def fetch_hf_rows(dataset: str, split: str, label_id, offset: int, length: int = 100):
    headers = {"User-Agent": USER_AGENT}
    if label_id is not None:
        url = "https://datasets-server.huggingface.co/filter"
        params = {
            "dataset": dataset,
            "config": "default",
            "split": split,
            "where": f'"label"={label_id}',
            "offset": offset,
            "length": min(length, 100),
        }
    else:
        url = "https://datasets-server.huggingface.co/rows"
        params = {
            "dataset": dataset,
            "config": "default",
            "split": split,
            "offset": offset,
            "length": min(length, 100),
        }

    for attempt in range(4):
        try:
            r = requests.get(url, params=params, headers=headers, timeout=45)
            if r.status_code == 429:
                time.sleep(3 * (attempt + 1))
                continue
            r.raise_for_status()
            rows = r.json().get("rows", [])
            out = []
            for item in rows:
                img_obj = item.get("row", {}).get("image")
                if isinstance(img_obj, dict) and img_obj.get("src"):
                    out.append(img_obj["src"])
            return out
        except Exception:
            time.sleep(2)
    return []


def download_and_validate(url: str, max_dim: int = 320, min_side: int = 64):
    headers = {"User-Agent": USER_AGENT}
    try:
        r = requests.get(url, headers=headers, timeout=20)
        r.raise_for_status()
        content = r.content
        nbytes = len(content)
        if nbytes < 1000 or nbytes > 2_000_000:
            return None, nbytes

        img = Image.open(io.BytesIO(content))
        img = ImageOps.exif_transpose(img)
        if img.mode != "RGB":
            img = img.convert("RGB")
        w, h = img.size
        if min(w, h) < min_side:
            return None, nbytes

        if max(w, h) > max_dim:
            img.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
        phash = imagehash.phash(img)

        out_buf = io.BytesIO()
        img.save(out_buf, format="JPEG", quality=88, optimize=True)
        return {
            "jpeg_bytes": out_buf.getvalue(),
            "phash": phash,
            "bytes_downloaded": nbytes,
            "url": url,
        }, nbytes
    except Exception:
        return None, 0


def build_sample_grid(data_dir: Path, out_path: Path, samples_per_class: int = 5, thumb_size: int = 96):
    class_names = sorted(SOURCES.keys())
    label_w = 155
    pad = 4
    cols = samples_per_class
    rows = len(class_names)
    grid_w = label_w + cols * (thumb_size + pad) + pad
    grid_h = rows * (thumb_size + pad) + pad
    canvas = Image.new("RGB", (grid_w, grid_h), (245, 245, 248))
    draw = ImageDraw.Draw(canvas)

    for r_idx, cls in enumerate(class_names):
        y = pad + r_idx * (thumb_size + pad)
        cls_dir = data_dir / cls
        imgs = sorted(cls_dir.glob("*.jpg")) if cls_dir.exists() else []
        draw.text((8, y + thumb_size // 2 - 8), f"{cls} ({len(imgs)})", fill=(20, 20, 30))
        step = max(1, len(imgs) // max(1, samples_per_class))
        picked = imgs[::step][:samples_per_class]
        for c_idx, p in enumerate(picked):
            try:
                im = Image.open(p).convert("RGB")
                im = ImageOps.fit(im, (thumb_size, thumb_size), Image.Resampling.LANCZOS)
                x = label_w + pad + c_idx * (thumb_size + pad)
                canvas.paste(im, (x, y))
            except Exception:
                pass

    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="JPEG", quality=88)
    print(f"Saved sample grid to: {out_path}")


def main():
    parser = argparse.ArgumentParser(description="Collect curated open-dataset food images for Sahni")
    parser.add_argument("--out-dir", type=str, default=str(Path(__file__).parent / "data" / "raw"))
    parser.add_argument("--target", type=int, default=140, help="Target images per class")
    parser.add_argument("--max-mb", type=float, default=250.0, help="Max total download budget in MB")
    parser.add_argument("--workers", type=int, default=6, help="Parallel download threads")
    parser.add_argument("--dedup-dist", type=int, default=5, help="pHash Hamming distance threshold")
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    meta_path = out_dir.parent / "metadata.csv"

    seen_urls = set()
    existing_phashes = []
    class_counts = {c: 0 for c in SOURCES}
    total_downloaded_bytes = 0

    if meta_path.exists():
        with open(meta_path, "r", encoding="utf-8", newline="") as f:
            reader = csv.DictReader(f)
            for row in reader:
                cls = row["class"]
                fp = out_dir / cls / row["filename"]
                if fp.exists() and cls in class_counts:
                    class_counts[cls] += 1
                    seen_urls.add(row["download_url"])
                    try:
                        existing_phashes.append(imagehash.hex_to_hash(row["phash"]))
                    except Exception:
                        pass
                try:
                    total_downloaded_bytes += int(row.get("bytes_downloaded", 0))
                except Exception:
                    pass

    max_bytes = int(args.max_mb * 1024 * 1024)
    print(f"Starting HuggingFace curated collection | Target/class={args.target} | Budget={args.max_mb:.1f} MB | Used={total_downloaded_bytes/1048576:.2f} MB")

    write_header = not meta_path.exists()
    meta_file = open(meta_path, "a", encoding="utf-8", newline="")
    writer = csv.DictWriter(
        meta_file,
        fieldnames=["class", "filename", "source", "download_url", "license", "phash", "bytes_downloaded"],
    )
    if write_header:
        writer.writeheader()

    budget_hit = False

    try:
        for cls, cfg in SOURCES.items():
            if budget_hit:
                break
            cls_dir = out_dir / cls
            cls_dir.mkdir(parents=True, exist_ok=True)

            if class_counts[cls] >= args.target:
                print(f"[SKIP] {cls}: already has {class_counts[cls]} images")
                continue

            # Fetch candidate image URLs from HuggingFace datasets-server
            candidates = []
            # For not_food, sample strided offsets across valid split for rich diversity
            if cls == "not_food":
                for off in range(0, 4000, 200):
                    urls = fetch_hf_rows(cfg["dataset"], cfg["split"], None, offset=off, length=25)
                    for u in urls:
                        if u not in seen_urls:
                            candidates.append(u)
                    if len(candidates) >= args.target * 2:
                        break
            else:
                for off in (0, 100, 200):
                    urls = fetch_hf_rows(cfg["dataset"], cfg["split"], cfg["label_id"], offset=off, length=100)
                    for u in urls:
                        if u not in seen_urls:
                            candidates.append(u)
                    if len(candidates) >= (args.target - class_counts[cls]) + 60:
                        break

            print(f"\n[{cls}] ({cfg['ar']}) from {cfg['dataset']} | existing={class_counts[cls]} | candidates={len(candidates)} | used={total_downloaded_bytes/1048576:.1f} MB")

            idx = 0
            batch_size = args.workers * 4
            min_side = 60 if cls == "not_food" else 96

            while class_counts[cls] < args.target and idx < len(candidates):
                if total_downloaded_bytes >= max_bytes:
                    print(f"!!! Bandwidth budget reached ({total_downloaded_bytes/1048576:.1f} MB / {args.max_mb:.1f} MB). Stopping.")
                    budget_hit = True
                    break

                batch = candidates[idx : idx + batch_size]
                idx += batch_size

                with ThreadPoolExecutor(max_workers=args.workers) as ex:
                    futs = [ex.submit(download_and_validate, u, 320, min_side) for u in batch]
                    for fut in as_completed(futs):
                        res, nbytes = fut.result()
                        total_downloaded_bytes += nbytes
                        if total_downloaded_bytes >= max_bytes:
                            budget_hit = True
                        if res is None or class_counts[cls] >= args.target:
                            continue

                        ph = res["phash"]
                        if any((ph - old) <= args.dedup_dist for old in existing_phashes):
                            continue

                        fname = hashlib.md5(res["url"].encode("utf-8")).hexdigest()[:14] + ".jpg"
                        fpath = cls_dir / fname
                        with open(fpath, "wb") as img_f:
                            img_f.write(res["jpeg_bytes"])

                        existing_phashes.append(ph)
                        seen_urls.add(res["url"])
                        class_counts[cls] += 1
                        writer.writerow({
                            "class": cls,
                            "filename": fname,
                            "source": cfg["dataset"],
                            "download_url": res["url"],
                            "license": cfg["license"],
                            "phash": str(ph),
                            "bytes_downloaded": res["bytes_downloaded"],
                        })
                meta_file.flush()

            print(f"  -> [{cls}] collected total: {class_counts[cls]} | cumulative download: {total_downloaded_bytes/1048576:.1f} MB")
    finally:
        meta_file.close()

    summary = {
        "total_downloaded_mb": round(total_downloaded_bytes / 1048576, 2),
        "total_images": sum(class_counts.values()),
        "class_counts": class_counts,
        "budget_hit": budget_hit,
    }
    summary_path = out_dir.parent / "collection_summary.json"
    with open(summary_path, "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)

    grid_path = Path(__file__).parent.parent / "docs" / "samples_grid.jpg"
    build_sample_grid(out_dir, grid_path)

    print("\n=== COLLECTION COMPLETE ===")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
