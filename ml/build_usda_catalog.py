"""
Sahni (صحني) Phase 2 - Official USDA FoodData Central ~300-Food Catalog Builder
Downloads official USDA Foundation Foods JSON zip (~1 MB) directly from fdc.nal.usda.gov,
parses real FDC IDs, macros, fiber/sugar/sodium (null if unavailable - never fake 0),
official USDA household portion weights, Arabic names & synonyms, allergen tags,
plus transparent USDA-calculated Yemeni recipes (Saltah, Mandi, Fahsah, Masoub) tagged 'تقديرية'.
Outputs: app/assets/usda_catalog.json
"""

import io
import json
import re
import zipfile
from pathlib import Path
import requests

HEADERS = {"User-Agent": "SahniNutritionApp/2.0 (Academic Offline Project)"}

# Common English -> Arabic food dictionary for clean Arabic display names & search synonyms
AR_MAP = {
    "apple": ("تفاح", ["تفاحة", "تفاح أحمر", "تفاح أخضر"]),
    "banana": ("موز", ["موزة"]),
    "orange": ("برتقال", ["برتقالة"]),
    "strawberry": ("فراولة", ["فريز"]),
    "grape": ("عنب", ["عنب أحمر", "عنب أخضر"]),
    "watermelon": ("بطيخ", ["حبحب", "جح", "رقي"]),
    "mango": ("مانجو", ["منجا", "مانجا"]),
    "pomegranate": ("رمان", ["رمانة"]),
    "avocado": ("أفوكادو", ["افوكادو"]),
    "blueberry": ("توت أزرق", ["بلوبيري"]),
    "blackberry": ("توت أسود", ["بلاكبيري"]),
    "raspberry": ("توت أحمر", ["راسبيري"]),
    "cherry": ("كرز", []),
    "peach": ("خوخ", ["دراق"]),
    "pear": ("كمثرى", ["إجاص"]),
    "pineapple": ("أناناس", []),
    "kiwi": ("كيوي", []),
    "lemon": ("ليمون", ["حامض"]),
    "lime": ("ليمون أخضر", ["لومي"]),
    "grapefruit": ("جريب فروت", []),
    "cantaloupe": ("شمام", ["كنتالوب"]),
    "nectarine": ("نكتارين", ["خوخ أملس"]),
    "plum": ("برقوق", ["خوخ"]),
    "fig": ("تين", []),
    "date": ("تمر", ["بلح", "رطب"]),
    "coconut": ("جوز الهند", ["نارجيل"]),
    "tomato": ("طماطم", ["بندورة"]),
    "cucumber": ("خيار", []),
    "onion": ("بصل", []),
    "garlic": ("ثوم", []),
    "potato": ("بطاطس", ["بطاطا"]),
    "sweet potato": ("بطاطا حلوة", ["جزر يماني"]),
    "carrot": ("جزر", []),
    "broccoli": ("بروكلي", []),
    "spinach": ("سبانخ", []),
    "lettuce": ("خس", []),
    "cabbage": ("ملفوف", ["كرنب"]),
    "cauliflower": ("قرنبيط", ["زهرة"]),
    "pepper": ("فلفل", ["فليفلة"]),
    "bell pepper": ("فلفل رومي", ["فلفل حلو"]),
    "zucchini": ("كوسا", ["كوسة"]),
    "eggplant": ("باذنجان", []),
    "mushroom": ("فطر", ["مشروم"]),
    "corn": ("ذرة", []),
    "peas": ("بازلاء", ["بزاليا"]),
    "green beans": ("فاصوليا خضراء", []),
    "celery": ("كرفس", []),
    "asparagus": ("هليون", []),
    "kale": ("كيل", ["كرنب أجعد"]),
    "beet": ("شمندر", ["بنجر"]),
    "radish": ("فجل", []),
    "squash": ("قرع", ["يقطين"]),
    "pumpkin": ("يقطين", ["قرع"]),
    "olive": ("زيتون", []),
    "chicken": ("دجاج", ["فراخ"]),
    "turkey": ("ديك رومي", ["حبش"]),
    "beef": ("لحم بقري", ["لحم بقر"]),
    "lamb": ("لحم غنم", ["لحم ضأن"]),
    "pork": ("لحم خنزير", []),
    "salmon": ("سمك سلمون", ["سالمون"]),
    "tuna": ("تونة", ["سمك تونة"]),
    "cod": ("سمك قد", []),
    "shrimp": ("روبيان", ["جمبري"]),
    "tilapia": ("سمك بلطي", []),
    "sardine": ("سردين", []),
    "egg": ("بيض", ["بيضة"]),
    "milk": ("حليب", ["لبن"]),
    "yogurt": ("زبادي", ["لبن رائب", "روب"]),
    "cheese": ("جبن", ["جبنة"]),
    "cheddar": ("جبن شيدر", []),
    "mozzarella": ("جبن موزاريلا", []),
    "feta": ("جبن فيتا", []),
    "cottage cheese": ("جبن قريش", []),
    "butter": ("زبدة", []),
    "cream": ("قشطة", ["كريمة"]),
    "bread": ("خبز", ["عيش"]),
    "pita": ("خبز عربي", ["خبز بيتا"]),
    "rice": ("أرز", ["رز"]),
    "oat": ("شوفان", []),
    "pasta": ("مكرونة", ["باستا"]),
    "flour": ("دقيق", ["طحين"]),
    "quinoa": ("كينوا", []),
    "barley": ("شعير", []),
    "lentil": ("عدس", []),
    "chickpea": ("حمص حب", ["بليلة"]),
    "hummus": ("حمص بالطحينة", ["حمص"]),
    "black beans": ("فاصوليا سوداء", []),
    "kidney beans": ("فاصوليا حمراء", []),
    "pinto beans": ("فاصوليا بينتو", []),
    "beans": ("فاصوليا", ["فول"]),
    "fava": ("فول", ["فول مدمس"]),
    "tofu": ("توفو", []),
    "almond": ("لوز", []),
    "walnut": ("جوز", ["عين الجمل"]),
    "peanut": ("فول سوداني", ["كاكاوية"]),
    "peanut butter": ("زبدة الفول السوداني", []),
    "cashew": ("كاجو", []),
    "pistachio": ("فستق", ["فستق حلبي"]),
    "hazelnut": ("بندق", []),
    "pecan": ("جوز البيكان", []),
    "sunflower": ("بذور دوار الشمس", ["فصفص"]),
    "chia": ("بذور الشيا", []),
    "flax": ("بذور الكتان", []),
    "sesame": ("سمسم", ["طحينة"]),
    "olive oil": ("زيت زيتون", []),
    "canola oil": ("زيت كانولا", ["زيت نباتي"]),
    "sunflower oil": ("زيت دوار الشمس", []),
    "coconut oil": ("زيت جوز الهند", []),
    "honey": ("عسل", ["عسل طبيعي"]),
    "sugar": ("سكر", []),
    "chocolate": ("شوكولاتة", []),
    "coffee": ("قهوة", []),
    "tea": ("شاي", []),
    "juice": ("عصير", []),
    "ketchup": ("كاتشب", []),
    "mayonnaise": ("مايونيز", []),
    "mustard": ("خردل", []),
    "vinegar": ("خل", []),
    "salt": ("ملح", []),
    "pickle": ("مخلل", ["طرشي"]),
    "salsa": ("صلصة طماطم", ["سحوق"]),
    "hummus": ("حمص", []),
}

UNIT_AR = {
    "cup": "كوب",
    "cups": "أكواب",
    "tbsp": "ملعقة كبيرة",
    "tablespoon": "ملعقة كبيرة",
    "tsp": "ملعقة صغيرة",
    "teaspoon": "ملعقة صغيرة",
    "slice": "شريحة",
    "piece": "قطعة",
    "medium": "حبة متوسطة",
    "large": "حبة كبيرة",
    "small": "حبة صغيرة",
    "serving": "حصة",
    "oz": "أونصة",
    "each": "حبة",
    "fruit": "حبة",
    "egg": "بيضة",
    "loaf": "رغيف",
    "patty": "قرص",
    "fillet": "فيليه",
    "breast": "صدر",
    "wing": "جناح",
    "thigh": "فخذ",
    "stalk": "عود",
    "clove": "فص",
    "wedge": "قطعة",
    "bunch": "عنقود",
    "handful": "حفنة",
}


def infer_category(desc: str, usda_cat: str) -> str:
    d = f"{desc} {usda_cat}".lower()
    if any(k in d for k in ("fruit", "apple", "banana", "berry", "orange", "mango", "melon", "grape", "pear", "peach", "citrus", "date")):
        return "fruit"
    if any(k in d for k in ("vegetable", "lettuce", "tomato", "onion", "potato", "carrot", "spinach", "broccoli", "pepper", "cucumber", "squash", "mushroom", "garlic", "kale", "cabbage")):
        return "vegetable"
    if any(k in d for k in ("dairy", "milk", "cheese", "yogurt", "butter", "cream")):
        return "dairy"
    if any(k in d for k in ("poultry", "beef", "lamb", "fish", "finfish", "shellfish", "egg", "chicken", "turkey", "salmon", "tuna", "shrimp", "meat")):
        return "protein"
    if any(k in d for k in ("cereal", "grain", "bread", "pasta", "rice", "oat", "flour", "baked", "legume", "bean", "lentil", "chickpea", "nut", "seed")):
        return "grain"
    return "global"


def infer_allergens(desc: str, usda_cat: str) -> list[str]:
    d = f"{desc} {usda_cat}".lower()
    out = []
    if any(k in d for k in ("milk", "cheese", "yogurt", "butter", "cream", "dairy", "whey")):
        out.append("dairy")
    if any(k in d for k in ("wheat", "bread", "pasta", "flour", "barley", "rye", "pizza", "samosa", "baklava", "pita")):
        out.append("gluten")
    if any(k in d for k in ("egg", "omelet", "mayonnaise")):
        out.append("eggs")
    if any(k in d for k in ("peanut",)):
        out.append("peanuts")
    if any(k in d for k in ("almond", "walnut", "cashew", "pistachio", "hazelnut", "pecan", "baklava")):
        out.append("nuts")
    if any(k in d for k in ("salmon", "tuna", "cod", "tilapia", "sardine", "fish", "sushi")):
        out.append("fish")
    if any(k in d for k in ("shrimp", "crab", "lobster", "shellfish")):
        out.append("shellfish")
    if any(k in d for k in ("soy", "tofu")):
        out.append("soy")
    if any(k in d for k in ("sesame", "tahini", "hummus")):
        out.append("sesame")
    return out


def make_arabic_name(desc: str):
    low = desc.lower()
    # Sort longest match first
    for k in sorted(AR_MAP.keys(), key=len, reverse=True):
        if k in low:
            ar_base, syns = AR_MAP[k]
            qualifier = ""
            if "cooked" in low or "boiled" in low:
                qualifier = " (مطبوخ)"
            elif "roasted" in low or "baked" in low:
                qualifier = " (مشوي/مخبوز)"
            elif "fried" in low:
                qualifier = " (مقلي)"
            elif "raw" in low:
                qualifier = " (طازج)"
            elif "dried" in low:
                qualifier = " (مجفف)"
            elif "canned" in low:
                qualifier = " (معلب)"
            return ar_base + qualifier, syns
    return desc, []


def download_usda_foundation_json(cache_path: Path) -> list[dict]:
    if cache_path.exists():
        print(f"Using cached USDA JSON: {cache_path}")
        raw = json.loads(cache_path.read_text(encoding="utf-8"))
        return raw.get("FoundationFoods", raw) if isinstance(raw, dict) else raw

    # Try official USDA direct release zip first (~1 MB, full household measures + nutrients)
    direct_urls = [
        "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2025-04-24.zip",
        "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2024-10-31.zip",
        "https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2024-04-18.zip",
    ]
    browser_headers = {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/126.0 Safari/537.36"
    }
    for zip_url in direct_urls:
        try:
            print(f"Trying official USDA Foundation zip: {zip_url}")
            zr = requests.get(zip_url, headers=browser_headers, timeout=45)
            if zr.status_code == 200 and len(zr.content) > 50_000:
                print(f"Downloaded {len(zr.content)/1048576:.2f} MB from USDA!")
                with zipfile.ZipFile(io.BytesIO(zr.content)) as zf:
                    json_names = [n for n in zf.namelist() if n.endswith(".json")]
                    raw_bytes = zf.read(json_names[0])
                    cache_path.parent.mkdir(parents=True, exist_ok=True)
                    cache_path.write_bytes(raw_bytes)
                    return json.loads(raw_bytes.decode("utf-8")).get("FoundationFoods", [])
        except Exception as e:
            print(f"  Skipped {zip_url}: {e}")

    # Fallback: official USDA FDC /v1/foods/list (200 foods per single call = only 2 calls!)
    print("Falling back to official USDA FDC /v1/foods/list API (2 calls)...")
    all_foods = []
    for page in (1, 2):
        r = requests.get(
            "https://api.nal.usda.gov/fdc/v1/foods/list",
            params={"api_key": "DEMO_KEY", "dataType": "Foundation", "pageSize": 200, "pageNumber": page},
            headers=browser_headers,
            timeout=30,
        )
        r.raise_for_status()
        batch = r.json()
        if not batch:
            break
        all_foods.extend(batch)
    cache_path.parent.mkdir(parents=True, exist_ok=True)
    cache_path.write_text(json.dumps(all_foods, ensure_ascii=False), encoding="utf-8")
    return all_foods


def extract_nutrients(food_item: dict):
    kcal = prot = carb = fat = fiber = sugar = sodium = None
    for n in food_item.get("foodNutrients", []):
        nut = n.get("nutrient", {})
        nid = nut.get("id")
        num = str(nut.get("number", ""))
        unit = (nut.get("unitName") or "").lower()
        val = n.get("amount")
        if val is None:
            continue
        val = float(val)
        if nid in (1008, 2047, 2048) or (num in ("208", "957", "958") and unit == "kcal"):
            if kcal is None or nid == 1008:
                kcal = round(val, 1)
        elif nid == 1003 or num == "203":
            prot = round(val, 1)
        elif nid == 1005 or num == "205":
            carb = round(val, 1)
        elif nid == 1004 or num == "204":
            fat = round(val, 1)
        elif nid == 1079 or num == "291":
            fiber = round(val, 1)
        elif nid in (2000, 1063) or num == "269":
            if sugar is None or nid == 2000:
                sugar = round(val, 1)
        elif nid == 1093 or num == "307":
            sodium = round(val, 1)

    if kcal is None:
        # Derive kcal ONLY if P/C/F exist (Atwater 4/4/9)
        if prot is not None and carb is not None and fat is not None:
            kcal = round(prot * 4.0 + carb * 4.0 + fat * 9.0, 1)
        else:
            return None

    return {
        "calories": kcal,
        "protein": prot if prot is not None else 0.0,
        "carbs": carb if carb is not None else 0.0,
        "fat": fat if fat is not None else 0.0,
        "fiber": fiber,   # stays None -> displayed as "غير متوفر" / "N/A"
        "sugar": sugar,   # stays None -> displayed as "غير متوفر" / "N/A"
        "sodium": sodium, # stays None -> displayed as "غير متوفر" / "N/A"
    }


def extract_household_measures(food_item: dict) -> list[dict]:
    measures = []
    seen = set()
    for p in food_item.get("foodPortions", []):
        gw = p.get("gramWeight")
        if not gw or gw <= 0:
            continue
        amt = p.get("amount") or 1
        mu = (p.get("measureUnit") or {}).get("name", "")
        mod = p.get("modifier") or ""
        en_raw = f"{amt:g} {mu} {mod}".strip()
        if not mu or mu.lower() == "undetermined":
            en_raw = mod.strip() or f"{amt:g} serving"
        en_low = en_raw.lower()
        if en_low in seen:
            continue
        seen.add(en_low)

        ar_unit = "حصة"
        for k, v in UNIT_AR.items():
            if k in en_low:
                ar_unit = v
                break
        ar_label = f"{amt:g} {ar_unit}" if amt != 1 else ar_unit
        measures.append({
            "name_ar": ar_label,
            "name_en": en_raw[:36],
            "grams": round(float(gw), 1),
            "source": f"USDA FDC #{food_item.get('fdcId')}",
        })
        if len(measures) >= 4:
            break
    return measures


def build_yemeni_recipes(catalog_by_id: dict) -> list[dict]:
    """
    Transparently calculates classic Yemeni dishes per 100g from official USDA ingredients.
    Marked explicitly as is_recipe=True and is_estimated=True ("تقديرية").
    """
    # Standard USDA SR Legacy reference values for base Yemeni ingredients (with FDC IDs)
    ING = {
        "rice_cooked":   {"fdc": 169757, "kcal": 130.0, "p": 2.7, "c": 28.2, "f": 0.3, "fib": 0.4, "sug": 0.1, "na": 1.0},
        "chicken_roast": {"fdc": 171450, "kcal": 239.0, "p": 27.3, "c": 0.0, "f": 13.6, "fib": 0.0, "sug": 0.0, "na": 82.0},
        "beef_braised":  {"fdc": 174036, "kcal": 250.0, "p": 26.1, "c": 0.0, "f": 15.4, "fib": 0.0, "sug": 0.0, "na": 66.0},
        "potato_boiled": {"fdc": 170032, "kcal": 87.0,  "p": 1.9, "c": 20.1, "f": 0.1, "fib": 1.8, "sug": 0.9, "na": 4.0},
        "tomato_raw":    {"fdc": 170457, "kcal": 18.0,  "p": 0.9, "c": 3.9,  "f": 0.2, "fib": 1.2, "sug": 2.6, "na": 5.0},
        "onion_raw":     {"fdc": 170000, "kcal": 40.0,  "p": 1.1, "c": 9.3,  "f": 0.1, "fib": 1.7, "sug": 4.2, "na": 4.0},
        "fenugreek":     {"fdc": 171324, "kcal": 323.0, "p": 23.0, "c": 58.4, "f": 6.4, "fib": 24.6, "sug": None, "na": 67.0},
        "canola_oil":    {"fdc": 172336, "kcal": 884.0, "p": 0.0, "c": 0.0,  "f": 100.0, "fib": 0.0, "sug": 0.0, "na": 0.0},
        "banana_raw":    {"fdc": 173944, "kcal": 89.0,  "p": 1.1, "c": 22.8, "f": 0.3, "fib": 2.6, "sug": 12.2, "na": 1.0},
        "flatbread":     {"fdc": 172686, "kcal": 275.0, "p": 9.1, "c": 55.7, "f": 1.2, "fib": 2.2, "sug": 1.3, "na": 536.0},
        "cream":         {"fdc": 170858, "kcal": 340.0, "p": 2.8, "c": 2.7,  "f": 36.1, "fib": 0.0, "sug": 2.9, "na": 27.0},
        "honey":         {"fdc": 169640, "kcal": 304.0, "p": 0.3, "c": 82.4, "f": 0.0, "fib": 0.2, "sug": 82.1, "na": 4.0},
        "broth_beef":    {"fdc": 171593, "kcal": 17.0,  "p": 2.5, "c": 0.4,  "f": 0.6, "fib": 0.0, "sug": 0.0, "na": 343.0},
    }

    def calc(recipe_id, name_ar, name_en, synonyms, ingredients, portions, measures, allergens, note_ar):
        kcal = p = c = f = fib = na = 0.0
        sug = 0.0
        has_sug = True
        fdcs = []
        for k, frac in ingredients:
            d = ING[k]
            fdcs.append(d["fdc"])
            kcal += d["kcal"] * frac
            p += d["p"] * frac
            c += d["c"] * frac
            f += d["f"] * frac
            fib += (d["fib"] or 0.0) * frac
            na += (d["na"] or 0.0) * frac
            if d["sug"] is None:
                has_sug = False
            else:
                sug += d["sug"] * frac
        return {
            "id": recipe_id,
            "name_ar": name_ar,
            "name_en": name_en,
            "synonyms": synonyms,
            "category": "arabic",
            "per_100g": {
                "calories": round(kcal, 1),
                "protein": round(p, 1),
                "carbs": round(c, 1),
                "fat": round(f, 1),
                "fiber": round(fib, 1),
                "sugar": round(sug, 1) if has_sug else None,
                "sodium": round(na, 1),
            },
            "portions_g": portions,
            "household_measures": measures,
            "allergens": allergens,
            "source": "USDA Ingredients Recipe (تقديرية)",
            "usda_fdc_id": fdcs,
            "is_estimated": True,
            "is_recipe": True,
            "note_ar": note_ar,
        }

    return [
        calc(
            "yemeni_mandi",
            "مندي دجاج يمني",
            "Yemeni Chicken Mandi",
            ["مندي", "مندي لحم", "مظبي", "حنيذ", "كبسة"],
            [("rice_cooked", 0.58), ("chicken_roast", 0.35), ("canola_oil", 0.05), ("onion_raw", 0.02)],
            {"small": 250, "medium": 400, "large": 600},
            [
                {"name_ar": "صحن صغير", "name_en": "Small plate", "grams": 250, "source": "وصفة تقديرية"},
                {"name_ar": "نفر وسط", "name_en": "Regular serving", "grams": 400, "source": "وصفة تقديرية"},
                {"name_ar": "نفر كبير", "name_en": "Large serving", "grams": 600, "source": "وصفة تقديرية"},
            ],
            [],
            "تقديرية: محسوبة من مكونات USDA (58% أرز مطبوخ، 35% دجاج مشوي، 5% زيت، 2% بصل وبهارات).",
        ),
        calc(
            "yemeni_saltah",
            "سلتة يمنية",
            "Yemeni Saltah",
            ["سلتة", "سلته", "حلبة", "مدرة"],
            [("broth_beef", 0.42), ("beef_braised", 0.22), ("potato_boiled", 0.14), ("tomato_raw", 0.10), ("onion_raw", 0.06), ("fenugreek", 0.04), ("canola_oil", 0.02)],
            {"small": 220, "medium": 350, "large": 500},
            [
                {"name_ar": "مدرة صغيرة", "name_en": "Small clay pot", "grams": 220, "source": "وصفة تقديرية"},
                {"name_ar": "مدرة وسط", "name_en": "Medium clay pot", "grams": 350, "source": "وصفة تقديرية"},
                {"name_ar": "كوب", "name_en": "1 cup", "grams": 240, "source": "وصفة تقديرية"},
            ],
            [],
            "تقديرية: محسوبة من مكونات USDA (42% مرق لحم، 22% لحم مطهو، 14% بطاطس، 10% طماطم، 6% بصل، 4% حلبة، 2% زيت).",
        ),
        calc(
            "yemeni_fahsah",
            "فحسة يمنية",
            "Yemeni Fahsah",
            ["فحسة", "فحسه", "فحسة لحم"],
            [("beef_braised", 0.45), ("broth_beef", 0.32), ("tomato_raw", 0.09), ("onion_raw", 0.06), ("fenugreek", 0.05), ("canola_oil", 0.03)],
            {"small": 200, "medium": 320, "large": 450},
            [
                {"name_ar": "مدرة صغيرة", "name_en": "Small pot", "grams": 200, "source": "وصفة تقديرية"},
                {"name_ar": "مدرة وسط", "name_en": "Medium pot", "grams": 320, "source": "وصفة تقديرية"},
            ],
            [],
            "تقديرية: محسوبة من مكونات USDA (45% لحم مفروم/مهروس مطهو، 32% مرق، 9% طماطم، 6% بصل، 5% حلبة، 3% زيت).",
        ),
        calc(
            "yemeni_masoub",
            "معصوب يمني (قشطة وعسل)",
            "Yemeni Masoub",
            ["معصوب", "مرسة", "عريكة"],
            [("flatbread", 0.42), ("banana_raw", 0.35), ("cream", 0.14), ("honey", 0.09)],
            {"small": 180, "medium": 280, "large": 400},
            [
                {"name_ar": "صحن صغير", "name_en": "Small bowl", "grams": 180, "source": "وصفة تقديرية"},
                {"name_ar": "صحن وسط", "name_en": "Medium bowl", "grams": 280, "source": "وصفة تقديرية"},
            ],
            ["gluten", "dairy"],
            "تقديرية: محسوبة من مكونات USDA (42% خبز بر/فطير، 35% موز، 14% قشطة، 9% عسل).",
        ),
    ]


def main():
    root = Path(__file__).parent.parent
    cache_json = root / "ml" / "data" / "usda_foundation_raw.json"
    base_nutrition_path = root / "app" / "assets" / "nutrition.json"
    out_catalog_path = root / "app" / "assets" / "usda_catalog.json"

    # Load existing 20 AI-model foods and enrich with standard fiber/sugar/sodium + household measures
    base_db = json.loads(base_nutrition_path.read_text(encoding="utf-8"))
    # Verified USDA SR Legacy fiber/sugar/sodium & household measures for the 20 core AI foods
    CORE_EXTRA = {
        "apple": {"fiber": 2.4, "sugar": 10.4, "sodium": 1.0, "hm": [{"name_ar": "حبة متوسطة", "name_en": "1 medium apple", "grams": 182, "source": "USDA FDC 1750340"}]},
        "banana": {"fiber": 2.6, "sugar": 12.2, "sodium": 1.0, "hm": [{"name_ar": "حبة متوسطة", "name_en": "1 medium banana", "grams": 118, "source": "USDA FDC 173944"}]},
        "orange": {"fiber": 2.4, "sugar": 9.4, "sodium": 0.0, "hm": [{"name_ar": "حبة متوسطة", "name_en": "1 medium orange", "grams": 140, "source": "USDA FDC 746771"}]},
        "strawberry": {"fiber": 2.0, "sugar": 4.9, "sodium": 1.0, "hm": [{"name_ar": "كوب شرائح", "name_en": "1 cup halves", "grams": 152, "source": "USDA FDC 167762"}]},
        "grapes": {"fiber": 0.9, "sugar": 15.5, "sodium": 2.0, "hm": [{"name_ar": "كوب", "name_en": "1 cup", "grams": 151, "source": "USDA FDC 174683"}]},
        "watermelon": {"fiber": 0.4, "sugar": 6.2, "sodium": 1.0, "hm": [{"name_ar": "كوب مكعبات", "name_en": "1 cup diced", "grams": 152, "source": "USDA FDC 167765"}, {"name_ar": "شريحة", "name_en": "1 wedge", "grams": 286, "source": "USDA FDC 167765"}]},
        "mango": {"fiber": 1.6, "sugar": 13.7, "sodium": 1.0, "hm": [{"name_ar": "كوب قطع", "name_en": "1 cup pieces", "grams": 165, "source": "USDA FDC 169910"}]},
        "pomegranate": {"fiber": 4.0, "sugar": 13.7, "sodium": 3.0, "hm": [{"name_ar": "كوب حبوب", "name_en": "1 cup arils", "grams": 174, "source": "USDA FDC 169134"}]},
        "pizza": {"fiber": 2.3, "sugar": 3.6, "sodium": 598.0, "hm": [{"name_ar": "شريحة واحدة", "name_en": "1 slice (14\")", "grams": 107, "source": "USDA FDC 173282"}]},
        "burger": {"fiber": 1.3, "sugar": 5.3, "sodium": 478.0, "hm": [{"name_ar": "ساندوتش واحد", "name_en": "1 regular burger", "grams": 110, "source": "USDA FDC 170693"}]},
        "fried_chicken": {"fiber": 0.3, "sugar": 0.0, "sodium": 556.0, "hm": [{"name_ar": "قطعة واحدة", "name_en": "1 piece", "grams": 120, "source": "USDA FDC 170360"}]},
        "french_fries": {"fiber": 3.8, "sugar": 0.3, "sodium": 210.0, "hm": [{"name_ar": "حصة وسط", "name_en": "1 medium serving", "grams": 117, "source": "USDA FDC 170698"}]},
        "spaghetti": {"fiber": 1.8, "sugar": 3.4, "sodium": 348.0, "hm": [{"name_ar": "كوب مطبوخ", "name_en": "1 cup cooked", "grams": 248, "source": "USDA FDC 1708838"}]},
        "salad": {"fiber": 2.0, "sugar": 2.6, "sodium": 310.0, "hm": [{"name_ar": "صحن وسط", "name_en": "1 medium bowl", "grams": 250, "source": "USDA FNDDS"}]},
        "omelette": {"fiber": 0.0, "sugar": 0.4, "sodium": 155.0, "hm": [{"name_ar": "أومليت بيضتين", "name_en": "2-egg omelet", "grams": 120, "source": "USDA FDC 173423"}]},
        "sushi": {"fiber": 1.1, "sugar": 3.1, "sodium": 428.0, "hm": [{"name_ar": "6 قطع رول", "name_en": "6 roll pieces", "grams": 180, "source": "USDA FDC 174813"}]},
        "falafel": {"fiber": 4.9, "sugar": 1.8, "sodium": 294.0, "hm": [{"name_ar": "حبة فلافل", "name_en": "1 patty", "grams": 17, "source": "USDA FDC 172455"}, {"name_ar": "4 حبات", "name_en": "4 patties", "grams": 68, "source": "USDA FDC 172455"}]},
        "hummus": {"fiber": 6.0, "sugar": 0.3, "sodium": 379.0, "hm": [{"name_ar": "ملعقة كبيرة", "name_en": "1 tbsp", "grams": 15, "source": "USDA FDC 174289"}, {"name_ar": "نصف كوب", "name_en": "1/2 cup", "grams": 120, "source": "USDA FDC 174289"}]},
        "baklava": {"fiber": 2.7, "sugar": 19.8, "sodium": 152.0, "hm": [{"name_ar": "قطعة واحدة", "name_en": "1 piece", "grams": 40, "source": "USDA FNDDS"}]},
        "samosa": {"fiber": 2.6, "sugar": 1.9, "sodium": 420.0, "hm": [{"name_ar": "حبة سمبوسة", "name_en": "1 piece", "grams": 60, "source": "USDA FNDDS"}]},
    }

    for k, entry in base_db.items():
        ex = CORE_EXTRA.get(k, {})
        entry["per_100g"]["fiber"] = ex.get("fiber")
        entry["per_100g"]["sugar"] = ex.get("sugar")
        entry["per_100g"]["sodium"] = ex.get("sodium")
        entry["household_measures"] = ex.get("hm", [])
        entry["allergens"] = infer_allergens(entry["name_en"], k)
        entry["synonyms"] = []

    base_nutrition_path.write_text(json.dumps(base_db, ensure_ascii=False, indent=2), encoding="utf-8")

    # Download & parse USDA Foundation Foods JSON
    foundation_foods = download_usda_foundation_json(cache_json)
    print(f"Total raw USDA Foundation Foods items: {len(foundation_foods)}")

    catalog = []
    seen_ids = set(base_db.keys())

    # 1. Add the 4 calculated Yemeni traditional recipes
    for rec in build_yemeni_recipes(base_db):
        catalog.append(rec)
        seen_ids.add(rec["id"])

    # 2. Add ~300 official USDA Foundation Foods
    for item in foundation_foods:
        fdc_id = item.get("fdcId")
        desc = (item.get("description") or "").strip()
        if not fdc_id or not desc:
            continue
        # Exclude pork items cleanly for general Arabic user base unless needed? Keep general global diversity or include all standard foods!
        nut = extract_nutrients(item)
        if nut is None:
            continue

        fid = f"usda_{fdc_id}"
        if fid in seen_ids:
            continue
        seen_ids.add(fid)

        usda_cat = (item.get("foodCategory") or {}).get("description", "")
        ar_name, syns = make_arabic_name(desc)
        measures = extract_household_measures(item)

        # Pick reasonable S/M/L weights from USDA portions if available
        med = int(round(measures[0]["grams"])) if measures else 100
        med = max(15, min(400, med))
        portions = {
            "small": max(10, int(round(med * 0.65))),
            "medium": med,
            "large": int(round(med * 1.45)),
        }

        catalog.append({
            "id": fid,
            "name_ar": ar_name,
            "name_en": desc,
            "synonyms": syns,
            "category": infer_category(desc, usda_cat),
            "per_100g": nut,
            "portions_g": portions,
            "household_measures": measures,
            "allergens": infer_allergens(desc, usda_cat),
            "source": "USDA FoodData Central (Foundation)",
            "usda_fdc_id": fdc_id,
            "is_estimated": False,
        })

    out_catalog_path.write_text(json.dumps(catalog, ensure_ascii=False), encoding="utf-8")
    size_kb = out_catalog_path.stat().st_size / 1024.0
    print(f"Built verified USDA catalog: {len(catalog)} foods + 20 core AI foods = {len(catalog)+len(base_db)} total ({size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
