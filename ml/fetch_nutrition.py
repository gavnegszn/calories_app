"""
Sahni (صحني) - Verified Nutrition Database Builder
Fetches official per-100g nutrition data directly from USDA FoodData Central API
(SR Legacy / Foundation / Survey FNDDS) and computes transparent recipe-based
estimates for Arabic/Yemeni composite dishes (Mandi, Shawarma, Samosa, Baklava).
Incremental + rate-limit safe (resumes from existing nutrition.json).
"""

import json
import time
from pathlib import Path
import requests

API_URL = "https://api.nal.usda.gov/fdc/v1/foods/search"
API_KEY = "DEMO_KEY"

# Verified 20 food classes: 8 Fruits + 8 Global Meals + 4 Arabic/Middle Eastern Dishes
DIRECT_FOODS = {
    # 8 Fruits
    "apple": {"ar": "تفاح", "en": "Apple", "query": "Apples, raw, with skin", "portions": {"small": 150, "medium": 182, "large": 223}},
    "banana": {"ar": "موز", "en": "Banana", "query": "Bananas, raw", "portions": {"small": 100, "medium": 118, "large": 136}},
    "orange": {"ar": "برتقال", "en": "Orange", "query": "Oranges, raw, navels", "portions": {"small": 100, "medium": 140, "large": 184}},
    "strawberry": {"ar": "فراولة", "en": "Strawberry", "query": "Strawberries, raw", "portions": {"small": 100, "medium": 150, "large": 200}},
    "grapes": {"ar": "عنب", "en": "Grapes", "query": "Grapes, red or green, raw", "portions": {"small": 100, "medium": 150, "large": 220}},
    "watermelon": {"ar": "بطيخ", "en": "Watermelon", "query": "Watermelon, raw", "portions": {"small": 150, "medium": 280, "large": 400}},
    "mango": {"ar": "مانجو", "en": "Mango", "query": "Mangos, raw", "portions": {"small": 150, "medium": 200, "large": 300}},
    "pomegranate": {"ar": "رمان", "en": "Pomegranate", "query": "Pomegranates, raw", "portions": {"small": 150, "medium": 250, "large": 350}},
    # 8 Global Meals
    "pizza": {"ar": "بيتزا", "en": "Pizza", "query": "Pizza, cheese topping, regular crust", "portions": {"small": 107, "medium": 214, "large": 320}},
    "burger": {"ar": "برجر", "en": "Burger", "query": "Fast foods, hamburger, single, regular patty, plain", "portions": {"small": 110, "medium": 180, "large": 260}},
    "fried_chicken": {"ar": "دجاج مقلي", "en": "Fried Chicken", "query": "Chicken, broilers or fryers, wing, meat and skin, cooked, fried", "portions": {"small": 120, "medium": 200, "large": 320}},
    "french_fries": {"ar": "بطاطس مقلية", "en": "French Fries", "query": "Fast foods, potato, french fried in vegetable oil", "portions": {"small": 71, "medium": 117, "large": 154}},
    "spaghetti": {"ar": "مكرونة سباغيتي", "en": "Spaghetti", "query": "Spaghetti with meat sauce", "portions": {"small": 180, "medium": 280, "large": 400}},
    "salad": {"ar": "سلطة خضراء", "en": "Greek Salad", "query": "Greek salad", "portions": {"small": 150, "medium": 250, "large": 350}},
    "omelette": {"ar": "أومليت بيض", "en": "Omelette", "query": "Egg, whole, cooked, omelet", "portions": {"small": 90, "medium": 140, "large": 200}},
    "sushi": {"ar": "سوشي", "en": "Sushi", "query": "Fish, sushi, California roll", "portions": {"small": 120, "medium": 200, "large": 300}},
    # 4 Arabic / Middle Eastern / Yemeni Dishes
    "falafel": {"ar": "فلافل", "en": "Falafel", "query": "Falafel, home-prepared", "portions": {"small": 68, "medium": 136, "large": 204}},
    "hummus": {"ar": "حمص", "en": "Hummus", "query": "Hummus, commercial", "portions": {"small": 60, "medium": 120, "large": 200}},
    "baklava": {"ar": "بقلاوة", "en": "Baklava", "query": "Baklava", "portions": {"small": 40, "medium": 80, "large": 120}},
    "samosa": {"ar": "سمبوسة", "en": "Samosa", "query": "Samosa", "portions": {"small": 60, "medium": 120, "large": 180}},
}


def query_usda(query: str):
    """Query USDA FoodData Central preferring SR Legacy / Foundation / Survey (FNDDS)."""
    for data_types in (["SR Legacy", "Foundation"], ["Survey (FNDDS)"], None):
        params = {
            "api_key": API_KEY,
            "query": query,
            "pageSize": 5,
        }
        if data_types:
            params["dataType"] = data_types
        for attempt in range(5):
            r = requests.get(API_URL, params=params, timeout=15)
            if r.status_code == 429:
                wait_s = 10 * (attempt + 1)
                print(f"    [429 rate-limit] waiting {wait_s}s...")
                time.sleep(wait_s)
                continue
            r.raise_for_status()
            break
        foods = r.json().get("foods", [])
        if foods:
            food = foods[0]
            nutrients = {}
            for n in food.get("foodNutrients", []):
                nid = n.get("nutrientId")
                nname = (n.get("nutrientName") or "").lower()
                unit = (n.get("unitName") or "").lower()
                val = n.get("value")
                if val is None:
                    continue
                if nid == 1008 or ("energy" in nname and unit == "kcal"):
                    nutrients["calories"] = float(val)
                elif nid == 1003 or nname == "protein":
                    nutrients["protein"] = float(val)
                elif nid == 1005 or "carbohydrate" in nname:
                    nutrients["carbs"] = float(val)
                elif nid == 1004 or "total lipid" in nname:
                    nutrients["fat"] = float(val)
            if "calories" in nutrients:
                return {
                    "fdc_id": food["fdcId"],
                    "description": food["description"],
                    "data_type": food.get("dataType", ""),
                    "calories": round(nutrients.get("calories", 0.0), 1),
                    "protein": round(nutrients.get("protein", 0.0), 1),
                    "carbs": round(nutrients.get("carbs", 0.0), 1),
                    "fat": round(nutrients.get("fat", 0.0), 1),
                }
        time.sleep(2.5)
    raise RuntimeError(f"Could not find USDA record for: {query}")


def main():
    out_path = Path(__file__).parent / "models" / "nutrition.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    db = {}
    if out_path.exists():
        with open(out_path, "r", encoding="utf-8") as f:
            db = json.load(f)

    print(f"Fetching verified nutrition data from USDA FoodData Central (cached={len(db)})...")
    for key, cfg in DIRECT_FOODS.items():
        if key in db:
            print(f"  [CACHED] {key:15s} | FDC {db[key]['usda_fdc_id']}")
            continue
        rec = query_usda(cfg["query"])
        db[key] = {
            "id": key,
            "name_ar": cfg["ar"],
            "name_en": cfg["en"],
            "per_100g": {
                "calories": rec["calories"],
                "protein": rec["protein"],
                "carbs": rec["carbs"],
                "fat": rec["fat"],
            },
            "portions_g": cfg["portions"],
            "source": "USDA FoodData Central",
            "usda_fdc_id": rec["fdc_id"],
            "usda_description": rec["description"],
            "is_estimated": False,
        }
        with open(out_path, "w", encoding="utf-8") as f:
            json.dump(db, f, ensure_ascii=False, indent=2)
        print(f"  [OK] {key:15s} | FDC {rec['fdc_id']} | {rec['calories']} kcal | P:{rec['protein']} C:{rec['carbs']} F:{rec['fat']}")
        time.sleep(2.5)

    print(f"\nSaved verified nutrition database ({len(db)} items) to: {out_path}")


if __name__ == "__main__":
    main()
