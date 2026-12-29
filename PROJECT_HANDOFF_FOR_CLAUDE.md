# Sahni (صحني) — Complete Project Handoff & Architecture Brief

> **Purpose of this file:** Complete technical context of the **"Sahni / صحني"** offline AI food recognition & nutrition Flutter + Python ML project, ready to share with another AI assistant (e.g., Claude) for further improvements, refactoring, or feature additions.

---

## 1. Project Goal & Constraints

- **App Name:** **صحني (Sahni)** — Offline Android food recognition & daily nutrition tracker.
- **Core Workflow:** User takes a photo (camera) or picks from gallery → On-device TFLite model identifies single or multi-item meals → User adjusts portions (Small / Medium / Large or exact grams) → App computes Calories, Protein, Carbs, Fat (from verified USDA FoodData Central records) and logs them to a local daily diary.
- **Hard Constraints Followed:**
  - **100% Offline Inference & Storage** (zero cloud APIs at runtime).
  - **Low Bandwidth Environment:** Entire project stayed under the 2 GB total internet cap; **do not** download multi-GB datasets or unnecessary packages.
  - **Local Windows Machine:** Windows 10 Pro 64-bit, **7.86 GB RAM**, CPU-only TensorFlow (`tensorflow-cpu==2.22.1`), Python `3.13.0`, Flutter `3.44.7` (Dart `3.12.2`), Java `21.0.1 LTS`, Android SDK installed locally.
  - **Honesty Policy:** No fake metrics, no synthetic placeholder nutrition numbers.

---

## 2. Directory Structure (`e:\year 4\second term\sahni\`)

```text
sahni/
├── PROJECT_HANDOFF_FOR_CLAUDE.md   # This handoff document
├── README.md                       # Setup & usage guide (Arabic)
├── requirements.txt                # Pinned Python ML dependencies
├── ml/
│   ├── venv/                       # Python 3.13 venv (--system-site-packages)
│   ├── collect.py                  # HuggingFace Datasets Server curated collector (21 classes)
│   ├── topup_fruits.py             # Real-world background fruit top-up (VinayHajare/Fruits-30)
│   ├── fetch_nutrition.py          # USDA FoodData Central fetcher script
│   ├── train.py                    # v1 MobileNetV3Large training & TFLite quantization benchmark
│   ├── train_v2.py                 # v2 RAM-cached enhanced head + 65% fine-tune + 2-view TTA (PRODUCTION)
│   ├── train_v3_polish.py          # v3 warm-start 80% fine-tune experiment (not promoted)
│   ├── train_v4_multilabel.py      # v4 multi-label sigmoid + synthetic 2/3-item plates benchmark
│   ├── demo_pc.py                  # Local PC CLI inference tester (matches Flutter TTA)
│   ├── data/
│   │   ├── raw/<21 classes>/       # 2,071 deduplicated 320px RGB JPEGs
│   │   ├── metadata.csv            # Source dataset, URL, license, pHash, bytes downloaded
│   │   ├── collection_summary.json
│   │   └── splits.json             # Stratified 70/15/15 manifest (1449 / 311 / 311)
│   ├── models/
│   │   ├── model.tflite            # Production FP16 model (v2, 6.26 MB)
│   │   ├── model_fp32.tflite       # v1 FP32 (11.45 MB)
│   │   ├── model_fp16.tflite       # v1 FP16 (5.82 MB)
│   │   ├── model_dynamic_int8.tflite # v1 Dynamic INT8 (3.18 MB)
│   │   ├── model_v2_fp16.tflite    # v2 FP16 (6.26 MB — production copy)
│   │   ├── model_v3_fp16.tflite    # v3 FP16 (6.26 MB)
│   │   ├── model_v4_multilabel_fp16.tflite # v4 Sigmoid Multi-Label FP16 (6.26 MB)
│   │   ├── sahni_model.keras       # Saved Keras inference model (v2)
│   │   ├── labels.json             # Class index, Arabic/English names, thresholds, preprocessing
│   │   ├── nutrition.json          # Verified USDA per-100g macros + S/M/L gram portions
│   │   ├── metrics.json            # v1 full evaluation report
│   │   ├── metrics_v2.json         # v2 full evaluation report (production)
│   │   ├── metrics_v3.json         # v3 comparison log
│   │   ├── metrics_v4.json         # v2 vs v4 single + 120-plate multi-item benchmark
│   │   └── parity_reference.json   # 20 test images Python TFLite reference outputs
│   ├── parity_test/                # 20 test JPEGs for Python <-> Dart preprocessing verification
│   └── phone_test/                 # Empty folder reserved for user's own phone photos
├── app/                            # Flutter Android App (2027 Pro Edition)
│   ├── pubspec.yaml                # Minimal deps: tflite_flutter, image_picker, image, shared_preferences
│   ├── assets/
│   │   ├── model.tflite            # Production v2 FP16 (6.26 MB)
│   │   ├── labels.json             # Production metadata & spatial thresholds
│   │   └── nutrition.json          # Production USDA nutrition DB
│   ├── android/
│   │   ├── build.gradle.kts        # Critical NDK 30.0.15729638 + tflite_flutter JVM 11 overrides
│   │   ├── gradle.properties       # Critical -Xmx2560M + kotlin.incremental=false (cross-drive fix)
│   │   └── app/build.gradle.kts    # minSdk >= 24, noCompress += "tflite", ndkVersion = 30.0.15729638
│   ├── lib/
│   │   ├── main.dart               # App entry with ListenableBuilder (Dark/Light + AR RTL / EN LTR)
│   │   ├── l10n/
│   │   │   └── app_strings.dart    # Full Arabic + English UI localization
│   │   ├── models/
│   │   │   └── food_models.dart    # MacroNutrients, FoodNutrition, PredictionItem, ClassificationResult, MealLogEntry
│   │   ├── services/
│   │   │   ├── app_settings_service.dart    # Persisted theme, language, macro/water goals, daily water
│   │   │   ├── daily_log_service.dart       # Local SharedPreferences daily log + 7-day history summary
│   │   │   ├── nutrition_service.dart       # Loads nutrition.json + Arabic/English search
│   │   │   └── food_classifier_service.dart # TFLite Isolate + 6-view Spatial Multi-Item + 2-View TTA scanner
│   │   └── ui/
│   │       ├── theme/sahni_theme.dart          # 2027 Obsidian Dark & Porcelain Light palettes + Material 3 themes
│   │       ├── widgets/calorie_ring.dart       # CustomPainter precision-dial glowing calorie ring
│   │       └── screens/
│   │           ├── home_screen.dart            # Daily dashboard, ambient glow ring, water drops, floating glass dock + scan sheet
│   │           ├── scan_result_screen.dart     # Multi-Item Plate Builder (edit weights per item, add items, combined macros, health insight)
│   │           ├── food_catalog_screen.dart    # Searchable catalog with category pills (All / Fruits / Global / Arabic)
│   │           ├── stats_screen.dart           # 7-day bar chart, daily avg, active days, today's macro split
│   │           └── settings_screen.dart        # Dark/Light toggle, AR/EN switch, editable calorie/macro/water goals, AI info
│   ├── test/
│   │   ├── widget_test.dart        # MacroNutrients scaling unit test
│   │   └── parity_test.dart        # 20-image Dart preprocessing tensor sanity test
│   └── build/app/outputs/flutter-apk/app-release.apk  # Built Release APK (78.2 MB)
└── docs/
    ├── report_ar.md                # Concise Arabic academic report
    ├── confusion_matrix.png        # Test-set confusion matrix plot
    └── samples_grid.jpg            # Visual verification grid of all 21 classes
```

---

## 3. Dataset Summary (2,071 Deduplicated Images, 21 Classes)

Collected via HuggingFace Datasets Server (`datasets-server.huggingface.co/filter`) to avoid downloading multi-GB archives. Deduplicated across all classes using `imagehash.phash` (Hamming distance ≤ 5) **before** splitting (`seed=42`, stratified **70% train = 1,449 / 15% val = 311 / 15% test = 311**).

- **8 Fruits** (`Schram03/fruits` + real-world background top-up from `VinayHajare/Fruits-30`):
  - `apple` (48), `banana` (82), `grapes` (61), `mango` (44), `orange` (64), `pomegranate` (59), `strawberry` (73), `watermelon` (80)
- **8 Global Meals** (`ethz/food101`, 120 each):
  - `pizza`, `burger`, `fried_chicken` (`chicken_wings`), `french_fries`, `spaghetti` (`spaghetti_bolognese`), `salad` (`greek_salad`), `omelette`, `sushi`
- **4 Arabic / Middle Eastern Dishes** (`ethz/food101`, 120 each):
  - `falafel`, `hummus`, `baklava`, `samosa`
- **1 Negative Class (`not_food`, 120 images):** `zh-plus/tiny-imagenet` diverse non-food objects/scenes.

---

## 4. ML Architecture, Preprocessing Contract & Benchmarks

### Exact Python ↔ Flutter Preprocessing Contract
Both Python (`ml/train.py`, `ml/demo_pc.py`) and Dart (`app/lib/services/food_classifier_service.dart`) perform the exact same pipeline:
1. Decode image & apply EXIF orientation (`PIL.ImageOps.exif_transpose` / `img.bakeOrientation`).
2. Center-crop to square `min(w, h) × min(w, h)`.
3. Bilinear resize to `224 × 224` (`Image.Resampling.BILINEAR` / `img.Interpolation.linear`).
4. `Float32` RGB values in `[0.0, 255.0]` (internal `MobileNetV3Large(include_preprocessing=True)` handles rescaling inside the TFLite graph).

### Multi-Item Plate Inference Engine (On-Device, ~60 ms)
`FoodClassifierService.classifyBytes()` generates **6 views** inside `Isolate.run`:
- View 0: Full square image
- View 1: Full horizontal flip (averaged with View 0 for **2-View TTA**)
- Views 2–5: **4 overlapping 62% quadrants** (Top-Left, Top-Right, Bottom-Left, Bottom-Right)
- Combines full-frame TTA with `0.85 * max(quadrants)` so side dishes on multi-item plates (e.g., burger + fries, falafel + hummus) are detected automatically (up to 4 items), while single-item dishes with dominant confidence (`>= 0.88`) apply a stricter secondary cutoff (`0.68`) to avoid false duplicates.

### Model Experiment History (Held-Out Test: 311 Single Images + 120 Multi-Item Plates)

| Version | Head / Training | Format & Size | Single Top-1 | Single Top-3 | Single Macro F1 | Multi-Plate F1 (120) | Latency (CPU) | Status |
|---|---|---|---:|---:|---:|---:|---:|---|
| **v1** | MobileNetV3Large + GAP/Drop(0.35)/Dense, 40% fine-tune | Dynamic INT8 (3.18 MB) | 87.46% | 95.50% | 88.87% | — | 85.2 ms | Replaced |
| **v2 (PROD)** | MobileNetV3Large + BN/Drop(0.4)/Dense(256,swish)/Drop(0.3), 65% fine-tune, CosineDecay, 1.25× hard-class weights, 2-View TTA | **FP16 (6.26 MB)** | **89.39%** | **95.82%** | **91.19%** | **79.52%** (Prec 86.2%, Rec 73.8%) | **10.6 ms** | **Active in APK** |
| **v3** | Warm-start from v2, 80% fine-tune (`lr=5e-5`) | FP16 (6.26 MB) | 89.07% | 95.82% | 90.62% | — | 12.7 ms | Not promoted |
| **v4** | Multi-Label Sigmoid (`BinaryFocalCrossentropy`) trained on single + 520 synthetic 2/3-item plates | FP16 (6.26 MB) | 86.82% | 95.50% | 88.48% | **81.97%** (Prec 80.9%, Rec 83.0%, AllFound 65.8%) | 10.6 ms | Saved in `ml/models/` |

**Key v2 Per-Class Highlights:**
- `100%` Recall on `fried_chicken` (18/18), `apple`, `banana`, `grapes`, `french_fries`, `not_food`, `orange`, `pomegranate`, `strawberry`, `watermelon`.
- Harder classes (main opportunities for improvement): `falafel` (F1 71%), `hummus` (F1 72%), `samosa`, `omelette`.

---

## 5. Flutter App Features Implemented (Sahni 2027 Pro Edition)

- **Dual 2027 Themes:** Obsidian Emerald Dark & Crisp Porcelain Light (`SahniPalette.of(context)`), instant switch from AppBar or Settings, persisted via `SharedPreferences`.
- **Full Bilingual Localization:** Arabic (`RTL`) & English (`LTR`) instant switch across all screens, macros, categories, and food names.
- **Home Dashboard (`home_screen.dart`):**
  - Radial ambient glow hero card + custom-painted precision-dial `CalorieRing` (percentage badge, consumed, goal, remaining).
  - Macro progress bars (Protein / Carbs / Fat) against customizable user targets.
  - Interactive visual **Water Drops Tracker** (tap any drop or `+`).
  - Today's meal log list with swipe-to-delete and full Arabic/English macro labels.
  - Floating glass bottom navigation bar (4 tabs + glowing center scan button opening Camera / Gallery / Manual bottom sheet).
- **Multi-Item Plate Builder (`scan_result_screen.dart`):**
  - Displays all detected items on the plate (or Unknown fallback with manual search).
  - Top-3 suggestion `FilterChip`s to toggle/add items rapidly.
  - Individual per-item portion controls (`Small / Medium / Large`, `−/+` 25g stepper, smooth slider).
  - **"+ Add Another Item"** manual picker to compose any custom meal.
  - Live **Combined Plate Nutrition** totals + USDA FDC ID attribution + **Smart Health Insight Banner**.
- **Food Catalog (`food_catalog_screen.dart`):** Searchable in AR/EN with category filter chips (`All / Fruits / Global / Arabic`) and color-coded category icons.
- **7-Day Stats (`stats_screen.dart`):** Custom-painted 7-day calorie bar chart, active days count, daily average calories, and today's macro percentage breakdown.
- **Settings (`settings_screen.dart`):** Theme switch, AR/EN segmented control, editable daily Calorie / Protein / Carbs / Fat / Water goals, and on-device AI info card.

---

## 6. Critical Local Build Quirks Already Solved (Do Not Break!)

1. **Android NDK Mismatch:** System has NDK `30.0.15729638` installed (`C:\Users\gabr\AppData\Local\Android\Sdk\ndk\30.0.15729638`) while Flutter 3.44.7 defaults to `28.2.13676358` (corrupted download).
   - Fixed in `app/android/app/build.gradle.kts` (`ndkVersion = "30.0.15729638"`) AND in `app/android/build.gradle.kts` via `afterEvaluate` across all subprojects (`:jni`, etc.).
2. **Kotlin JVM Target Mismatch in `:tflite_flutter`:** `tflite_flutter 0.12.1` compiles Java at target 11 while Kotlin defaults to 21.
   - Fixed in `app/android/build.gradle.kts` specifically scoped to `if (project.name == "tflite_flutter")` → JVM target `"11"`.
3. **Windows Cross-Drive Kotlin Cache Crash:** Pub Cache is on `C:` while project is on `E:`.
   - Fixed in `app/android/gradle.properties` with `kotlin.incremental=false`.
4. **8 GB RAM Gradle OOM/Swapping:** Default `-Xmx8G` caused heavy paging.
   - Tuned in `app/android/gradle.properties` to `org.gradle.jvmargs=-Xmx2560M -XX:MaxMetaspaceSize=1G`.
5. **Uncompressed TFLite Asset:** `androidResources { noCompress += "tflite" }` in `app/android/app/build.gradle.kts`.

---

## 7. Known Limitations & High-Impact Ideas for Next Improvements (for Claude)

1. **Model Ensemble / Specialized Multi-Item Option:**
   - Both `model_v2_fp16.tflite` (best single-item: **89.39%**) and `model_v4_multilabel_fp16.tflite` (best multi-item recall: **83.0% / AllFound 65.8%**) already exist in `ml/models/`. A user toggle ("Single Dish Mode" vs "Multi-Item Plate Mode") or lightweight ensemble could combine the best of both!
2. **Harder Fried/Middle Eastern Classes (`fried_chicken` vs `falafel` vs `samosa` vs `hummus`):**
   - `fried_chicken` was trained on Food-101 `chicken_wings` (many buffalo-sauced wings), so crispy KFC-style fried chicken drumsticks can sometimes resemble golden-brown falafel/samosa. Adding 30–50 user-captured phone photos into `ml/data/raw/fried_chicken/` (or a quick active-learning feedback loop) would boost real-world phone accuracy dramatically.
3. **APK Size Optimization:**
   - Current universal `app-release.apk` is **78.2 MB** (bundles `arm64-v8a`, `armeabi-v7a`, `x86_64` LiteRT native libs). Running `flutter build apk --release --split-per-abi` will shrink the phone APK to **~28–32 MB**!
4. **Extra App Features Ideas (Zero Internet):**
   - **Meal Time Grouping** (فطور / غداء / عشاء / سناك) in Today's Log.
   - **Quick Favorites / Recent Meals** one-tap re-logging on the Home screen.
   - **BMI & TDEE Smart Goal Calculator** inside Settings (auto-calculates recommended daily calories & macros from age/weight/height/activity/goal).
   - **Export/Backup Local Diary** as JSON/CSV or shareable daily summary card.
   - **Visual Overlay Bounding Regions** on the scanned photo showing which quadrant triggered each detected item in a multi-item plate.
   - **Interactive Crop Box** before classification so users can manually box each food item on a complex plate for 95%+ precision!
