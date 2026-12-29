"""
Sahni (صحني) v5 - Curated 21-Class Expansion Collector (21 -> 42 Total Visual Classes)
Adds Yemeni dishes (Fahsah, Saltah, Mandi, Masoub), everyday Arabic/home foods
(Eggs, Cheese, Bread, Rice, Yogurt, Dates, Oats, Shakshuka, Foul, Shawarma),
and core proteins/veggies (Grilled Chicken, Beef Steak, Grilled Fish, Soup,
Sandwich, Tomato, Cucumber).

Features:
- Uses DDGS image search with multi-query Arabic + English keywords
- Prefers pre-sized thumbnails (~20-35 KB, >=180px) to save bandwidth & speed up collection
- Strict cross-class perceptual hash (pHash) deduplication (prevents Fahsah/Saltah overlap!)
- Resumable & budget-capped (--max-mb)
- Generates docs/samples_grid_v5.jpg for visual inspection before training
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
from ddgs import DDGS
from PIL import Image, ImageDraw, ImageOps

USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"

NEW_CLASSES = {
    "yemeni_fahsah": {
        "ar": "فحسة يمنية",
        "en": "Yemeni Fahsah",
        "queries": [
            "فحسة يمنية",
            "فحسة لحم يمنية",
            "طبق فحسة يمني حرضة",
            "yemeni fahsah dish",
            "fahsah yemeni meat stew",
        ],
    },
    "yemeni_saltah": {
        "ar": "سلتة يمنية",
        "en": "Yemeni Saltah",
        "queries": [
            "سلتة يمنية",
            "سلتة حلبة يمنية",
            "طبق سلتة يمني",
            "yemeni saltah dish",
            "saltah yemeni stew fenugreek",
        ],
    },
    "yemeni_mandi": {
        "ar": "مندي دجاج يمني",
        "en": "Yemeni Mandi",
        "queries": [
            "مندي دجاج يمني",
            "طبق مندي رز ودجاج",
            "مندي لحم يمني",
            "yemeni chicken mandi rice",
        ],
    },
    "yemeni_masoub": {
        "ar": "معصوب يمني",
        "en": "Yemeni Masoub",
        "queries": [
            "معصوب يمني قشطة وعسل",
            "معصوب ملكي يمني",
            "طبق معصوب موز وخبز",
            "yemeni masoub dessert",
        ],
    },
    "shakshuka": {
        "ar": "شكشوكة",
        "en": "Shakshuka",
        "queries": [
            "شكشوكة بيض وطماطم",
            "طبق شكشوكة عربي",
            "shakshuka eggs tomato pan",
        ],
    },
    "foul_medames": {
        "ar": "فول مدمس",
        "en": "Foul Medames",
        "queries": [
            "فول مدمس عربي",
            "طبق فول بالزيت والطحينة",
            "foul medames egyptian yemeni beans",
        ],
    },
    "shawarma": {
        "ar": "شاورما",
        "en": "Shawarma",
        "queries": [
            "شاورما دجاج عربي",
            "ساندويتش شاورما",
            "chicken shawarma wrap plate",
        ],
    },
    "eggs": {
        "ar": "بيض مسلوق / مقلي",
        "en": "Boiled & Fried Eggs",
        "queries": [
            "بيض مسلوق مقشر طبق",
            "بيض مقلي عيون طبق",
            "boiled eggs halved plate",
            "fried sunny side up eggs plate",
        ],
    },
    "cheese": {
        "ar": "جبن",
        "en": "Cheese",
        "queries": [
            "جبن ابيض فيتا طبق",
            "شرائح جبن شيدر",
            "white feta cheese plate",
            "sliced cheddar mozzarella cheese plate",
        ],
    },
    "bread": {
        "ar": "خبز",
        "en": "Bread",
        "queries": [
            "خبز عربي بلدي",
            "خبز ملوج يمني",
            "شرائح خبز توست",
            "arabic pita flatbread stack",
        ],
    },
    "rice": {
        "ar": "أرز مطبوخ",
        "en": "Cooked Rice",
        "queries": [
            "طبق رز ابيض مطبوخ",
            "أرز بسمتي أبيض",
            "bowl of steamed white rice",
            "cooked basmati rice plate",
        ],
    },
    "yogurt": {
        "ar": "زبادي",
        "en": "Yogurt",
        "queries": [
            "وعاء زبادي ابيض",
            "لبن زبادي يوناني",
            "bowl of plain white yogurt",
        ],
    },
    "dates": {
        "ar": "تمر",
        "en": "Dates",
        "queries": [
            "طبق تمر عربي",
            "تمر مجدول عجوة",
            "medjool dates fruit plate",
        ],
    },
    "oats": {
        "ar": "شوفان",
        "en": "Oatmeal",
        "queries": [
            "وعاء شوفان بالحليب والفواكه",
            "عصيدة شوفان فطور",
            "oatmeal porridge bowl breakfast",
        ],
    },
    "grilled_chicken": {
        "ar": "دجاج مشوي",
        "en": "Grilled Chicken",
        "queries": [
            "دجاج مشوي على الفحم طبق",
            "صدر دجاج مشوي دايت",
            "grilled chicken breast plate",
            "roasted chicken dish",
        ],
    },
    "beef_steak": {
        "ar": "لحم مشوي / ستيك",
        "en": "Beef Steak",
        "queries": [
            "ستيك لحم مشوي طبق",
            "شرائح لحم بقري مشوي",
            "grilled beef steak plate",
        ],
    },
    "grilled_fish": {
        "ar": "سمك مشوي",
        "en": "Grilled Fish",
        "queries": [
            "سمك مشوي طبق عربي",
            "فيليه سمك سلمون مشوي",
            "grilled fish fillet plate",
        ],
    },
    "soup": {
        "ar": "شوربة",
        "en": "Soup",
        "queries": [
            "شوربة عدس عربي وعاء",
            "شوربة خضار ودجاج",
            "lentil soup bowl",
            "chicken vegetable soup bowl",
        ],
    },
    "sandwich": {
        "ar": "ساندويتش",
        "en": "Sandwich",
        "queries": [
            "كلوب ساندويتش طبق",
            "ساندويتش جبن وخضار توست",
            "club sandwich plate cut in half",
        ],
    },
    "tomato": {
        "ar": "طماطم",
        "en": "Tomato",
        "queries": [
            "حبات طماطم حمراء طازجة",
            "شرائح طماطم طازجة",
            "fresh red tomatoes whole sliced",
        ],
    },
    "cucumber": {
        "ar": "خيار",
        "en": "Cucumber",
        "queries": [
            "خيار اخضر طازج مقطع",
            "حبات خيار طازج",
            "fresh green cucumber whole sliced",
        ],
    },
}


def search_ddgs_urls(queries: list[str], max_per_query: int = 45) -> list[tuple[str, str]]:
    """Returns list of (preferred_url, fallback_url) pairs."""
    pairs = []
    seen = set()
    for q in queries:
        for attempt in range(3):
            try:
                res = list(DDGS().images(q, max_results=max_per_query))
                for item in res:
                    thumb = (item.get("thumbnail") or "").strip()
                    full = (item.get("image") or "").strip()
                    key = full or thumb
                    if not key or key in seen:
                        continue
                    seen.add(key)
                    # Prefer thumbnail first (small ~20-40 KB, fast, no hotlink blocks)
                    pairs.append((thumb or full, full or thumb))
                break
            except Exception as e:
                print(f"    [retry {attempt+1}] query '{q}': {str(e)[:80]}")
                time.sleep(2.5 * (attempt + 1))
        time.sleep(0.8)
    return pairs


def fetch_and_validate(pair: tuple[str, str], max_dim: int = 320, min_side: int = 128):
    headers = {"User-Agent": USER_AGENT, "Accept": "image/*,*/*;q=0.8"}
    total_bytes = 0
    for url in (pair[0], pair[1]):
        if not url:
            continue
        try:
            r = requests.get(url, headers=headers, timeout=12)
            if r.status_code != 200:
                continue
            content = r.content
            nbytes = len(content)
            total_bytes += nbytes
            if nbytes < 2500 or nbytes > 2_500_000:
                continue
            im = Image.open(io.BytesIO(content))
            im = ImageOps.exif_transpose(im)
            if im.mode != "RGB":
                im = im.convert("RGB")
            w, h = im.size
            if min(w, h) < min_side:
                continue
            # Reject extreme banner/text aspect ratios
            aspect = max(w, h) / max(1, min(w, h))
            if aspect > 2.4:
                continue
            if max(w, h) > max_dim:
                im.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
            ph = imagehash.phash(im)
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=88, optimize=True)
            return {
                "jpeg_bytes": buf.getvalue(),
                "phash": ph,
                "url": url,
                "bytes_downloaded": nbytes,
            }, total_bytes
        except Exception:
            continue
    return None, total_bytes


def build_grid(raw_dir: Path, class_names: list[str], out_path: Path, samples: int = 5, thumb: int = 84):
    label_w = 155
    pad = 3
    w = label_w + samples * (thumb + pad) + pad
    h = len(class_names) * (thumb + pad) + pad
    canvas = Image.new("RGB", (w, h), (245, 245, 248))
    draw = ImageDraw.Draw(canvas)
    for r, cls in enumerate(class_names):
        y = pad + r * (thumb + pad)
        imgs = sorted((raw_dir / cls).glob("*.jpg")) if (raw_dir / cls).exists() else []
        draw.text((6, y + thumb // 2 - 7), f"{cls} ({len(imgs)})", fill=(20, 20, 30))
        step = max(1, len(imgs) // max(1, samples))
        for c, p in enumerate(imgs[::step][:samples]):
            try:
                im = Image.open(p).convert("RGB")
                im = ImageOps.fit(im, (thumb, thumb), Image.Resampling.LANCZOS)
                canvas.paste(im, (label_w + pad + c * (thumb + pad), y))
            except Exception:
                pass
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_path, format="JPEG", quality=88)
    print(f"Saved sample grid: {out_path}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--target", type=int, default=85, help="Target clean images per new class")
    parser.add_argument("--max-mb", type=float, default=120.0, help="Max extra download budget in MB")
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--dedup-dist", type=int, default=6)
    args = parser.parse_args()

    root = Path(__file__).parent.parent
    raw_dir = root / "ml" / "data" / "raw"
    meta_path = root / "ml" / "data" / "metadata_v5.csv"

    # Load ALL existing pHashes across existing 21 classes + any previously collected v5 classes
    existing_phashes = []
    for cls_dir in raw_dir.iterdir():
        if not cls_dir.is_dir():
            continue
        for fp in cls_dir.glob("*.jpg"):
            try:
                with Image.open(fp) as im:
                    existing_phashes.append(imagehash.phash(im))
            except Exception:
                pass
    print(f"Loaded {len(existing_phashes)} existing pHashes across all local folders.")

    max_bytes = int(args.max_mb * 1024 * 1024)
    total_downloaded = 0
    write_header = not meta_path.exists()
    meta_f = open(meta_path, "a", encoding="utf-8", newline="")
    writer = csv.DictWriter(
        meta_f,
        fieldnames=["class", "filename", "source", "download_url", "phash", "bytes_downloaded"],
    )
    if write_header:
        writer.writeheader()

    counts = {}
    budget_hit = False

    try:
        for cls, cfg in NEW_CLASSES.items():
            cls_dir = raw_dir / cls
            cls_dir.mkdir(parents=True, exist_ok=True)
            cur = len(list(cls_dir.glob("*.jpg")))
            counts[cls] = cur
            if cur >= args.target:
                print(f"[SKIP] {cls}: already {cur} images")
                continue
            if budget_hit:
                break

            print(f"\n[{cls}] ({cfg['ar']}) existing={cur} | searching {len(cfg['queries'])} queries...")
            pairs = search_ddgs_urls(cfg["queries"], max_per_query=45)
            print(f"  candidates={len(pairs)} | downloading (budget used={total_downloaded/1048576:.1f}/{args.max_mb:.0f} MB)...")

            idx = 0
            batch_sz = args.workers * 3
            while cur < args.target and idx < len(pairs):
                if total_downloaded >= max_bytes:
                    budget_hit = True
                    print("!!! Bandwidth cap reached.")
                    break
                batch = pairs[idx : idx + batch_sz]
                idx += batch_sz
                with ThreadPoolExecutor(max_workers=args.workers) as ex:
                    futs = [ex.submit(fetch_and_validate, pair) for pair in batch]
                    for fut in as_completed(futs):
                        res, nbytes = fut.result()
                        total_downloaded += nbytes
                        if total_downloaded >= max_bytes:
                            budget_hit = True
                        if res is None or cur >= args.target:
                            continue
                        ph = res["phash"]
                        if any((ph - old) <= args.dedup_dist for old in existing_phashes):
                            continue
                        fname = hashlib.md5(res["url"].encode("utf-8")).hexdigest()[:14] + ".jpg"
                        (cls_dir / fname).write_bytes(res["jpeg_bytes"])
                        existing_phashes.append(ph)
                        cur += 1
                        writer.writerow({
                            "class": cls,
                            "filename": fname,
                            "source": "ddgs_curated",
                            "download_url": res["url"],
                            "phash": str(ph),
                            "bytes_downloaded": res["bytes_downloaded"],
                        })
                meta_f.flush()
            counts[cls] = cur
            print(f"  -> [{cls}] total={cur} | cum={total_downloaded/1048576:.2f} MB")
    finally:
        meta_f.close()

    build_grid(raw_dir, sorted(NEW_CLASSES.keys()), root / "docs" / "samples_grid_v5.jpg")
    summary = {
        "new_classes": len(NEW_CLASSES),
        "downloaded_mb": round(total_downloaded / 1048576, 2),
        "counts": counts,
        "budget_hit": budget_hit,
    }
    (root / "ml" / "data" / "collection_v5_summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print("\n=== V5 EXPANSION COLLECTION COMPLETE ===")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
