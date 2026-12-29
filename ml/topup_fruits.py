"""
Top-up real-world fruit photos from VinayHajare/Fruits-30 (HuggingFace)
so fruit classes generalize to real backgrounds (not only white studio backgrounds).
"""

import csv
import hashlib
import io
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import imagehash
import requests
from PIL import Image, ImageOps

from collect import build_sample_grid, download_and_validate, fetch_hf_rows

FRUITS_30 = {
    "apple": 1,
    "banana": 4,
    "grapes": 12,
    "mango": 17,
    "orange": 19,
    "pomegranate": 25,
    "strawberry": 27,
    "watermelon": 29,
}


def main():
    raw_dir = Path(__file__).parent / "data" / "raw"
    meta_path = Path(__file__).parent / "data" / "metadata.csv"

    seen_urls = set()
    existing_phashes = []
    with open(meta_path, "r", encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            u = row.get("download_url") or row.get("source_url") or ""
            if u:
                seen_urls.add(u)
            try:
                if row.get("phash"):
                    existing_phashes.append(imagehash.hex_to_hash(row["phash"]))
            except Exception:
                pass

    added_total = 0
    bytes_total = 0

    with open(meta_path, "a", encoding="utf-8", newline="") as mf:
        writer = csv.DictWriter(
            mf,
            fieldnames=["class", "filename", "source", "download_url", "license", "phash", "bytes_downloaded"],
        )
        for cls, lbl_id in FRUITS_30.items():
            cls_dir = raw_dir / cls
            urls = fetch_hf_rows("VinayHajare/Fruits-30", "train", lbl_id, offset=0, length=100)
            urls = [u for u in urls if u not in seen_urls]
            added = 0
            with ThreadPoolExecutor(max_workers=6) as ex:
                futs = [ex.submit(download_and_validate, u, 320, 96) for u in urls]
                for fut in as_completed(futs):
                    res, nbytes = fut.result()
                    bytes_total += nbytes
                    if res is None:
                        continue
                    ph = res["phash"]
                    if any((ph - old) <= 5 for old in existing_phashes):
                        continue
                    fname = "f30_" + hashlib.md5(res["url"].encode("utf-8")).hexdigest()[:12] + ".jpg"
                    (cls_dir / fname).write_bytes(res["jpeg_bytes"])
                    existing_phashes.append(ph)
                    seen_urls.add(res["url"])
                    added += 1
                    added_total += 1
                    writer.writerow({
                        "class": cls,
                        "filename": fname,
                        "source": "VinayHajare/Fruits-30",
                        "download_url": res["url"],
                        "license": "HuggingFace Open Dataset (VinayHajare/Fruits-30)",
                        "phash": str(ph),
                        "bytes_downloaded": res["bytes_downloaded"],
                    })
            mf.flush()
            total_cls = len(list(cls_dir.glob("*.jpg")))
            print(f"[{cls:12s}] +{added:2d} real-world images -> total={total_cls}")

    print(f"\nTop-up complete: +{added_total} real-world fruit images ({bytes_total/1048576:.2f} MB)")
    build_sample_grid(raw_dir, Path(__file__).parent.parent / "docs" / "samples_grid.jpg")


if __name__ == "__main__":
    main()
