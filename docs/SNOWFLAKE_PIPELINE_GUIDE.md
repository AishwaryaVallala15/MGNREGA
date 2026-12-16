# Snowflake pipeline: complete guide (fresh build, v3)

**Project:** Explainable Early-Warning Detection of Unusual Rural Employment Demand
(MGNREGA + Rainfall + Groundwater + Agriculture, Telangana, 32 districts, Apr 2020 – Mar 2026)

This folder is a **complete, fresh pipeline**. It starts from the 4 original files only and
creates a new database, `MGNREGA_EWS_FINAL`. It does not use or change anything from earlier
Snowflake work.

---

## 0. The whole project in one picture

```
 4 ORIGINAL FILES ──► SNOWFLAKE (this folder) ──► COLAB (machine learning) ──► DASHBOARD
 government data      clean + build clues          train ONE model, test it      shows next-month
                      → ML.TRAINING_SET (CSV)      on 2025-26, explain (SHAP)    alerts on a map
```

| Part | Tool | What it does | Output |
|---|---|---|---|
| 1. Data pipeline | Snowflake (SQL) | Loads, cleans and joins the 4 files; makes the clues and the answer | `ML.TRAINING_SET` (2,262 rows) |
| 2. Model | Google Colab (Python) | Learns patterns from past years, predicts next month, explains why | predictions + SHAP reasons |
| 3. Dashboard | Streamlit (Python) | Map + table of districts at risk next month | interactive web page |

---

## 1. The 4 original files (what we took)

All 4 files are the originals in `Dissertation\DATASETS\MGNREGA DATASETS\`. The copies in
`Snowflake_FRESH_RUN\upload_these_4_files\` are byte-for-byte identical, so either folder can be used.

| # | File | Rows | Source | What one row is |
|---|---|---|---|---|
| 1 | `MGNREGA_Integrated_FINAL_2020_2026.csv` | 2,304 | MoRD MGNREGA MIS | one district, one month: households demanding work |
| 2 | `Telangana_Rainfall_Merged_2020_Apr_to_2026_Sep.csv` | 2,574 | IMD / gridded rainfall | one district, one month: rainfall mm + normal mm |
| 3 | `Ground_Water_Level_Telangana_2021_2026_ALL_Combined.csv` | 105,581 | State Groundwater Dept | one well, one month: depth to water (m) |
| 4 | `Telangana_Agriculture_ORIGINAL_2020_2026.csv` (in subfolder `AGRICULTURE_ORIGINAL`) | 329,246 | Telangana Agri Dept weekly reports + DES (Ministry of Agriculture) | one published number (area sown, normal, …) |

The agriculture file is the **original** file, not the corrected CSV. Its 10 faulty reports are
corrected **inside Snowflake** (table `CORE.AGRI_REPORT_FIXES`), so every correction is visible.

---

## 2. How to run it (about 15 minutes)

1. Log in to Snowflake (Snowsight). Create a **new SQL worksheet**.
2. Paste and run `00_setup.sql` (**Run All**: Ctrl+Shift+Enter).
3. Left menu **Data → Databases → MGNREGA_EWS_FINAL → RAW → Stages → UPLOAD_STAGE** → **+ Files**.
   Upload the 4 files.
4. Run, in order, each in its own worksheet or one after another:
   `01_load_raw.sql` → `02_reference_tables.sql` → `03_clean.sql` → `04_features.sql`
   → `05_training_set.sql` → `06_quality_checks.sql`
5. Check that the numbers match the **"What you should see"** sections below.
6. In `05_training_set.sql`, run the last line (`SELECT * FROM ML.TRAINING_SET …`). Then use
   **Download → CSV** on the result. This CSV goes to Colab.

This pipeline was already run on this PC with the real files (folder `local_test`, using
DuckDB, a small local SQL engine). **All 38 checks passed**, so Snowflake should show the same numbers.

---

## 3. Step by step: what, why, and what you should see

### STEP 0: Setup (`00_setup.sql`)
- **What:** creates a warehouse (the computer that runs the SQL), the database, and 5 schemas
  (folders), plus a CSV reading rule and an upload folder (stage).
- **Why 5 schemas?** It follows the data's journey: `RAW` (as received) → `STAGING` (cleaned) →
  `FEATURES` (clues) → `ML` (final table). `CORE` holds small tables we type ourselves.
  Anyone can see at which stage something happened.
- **Why `AUTO_SUSPEND = 60`?** The warehouse switches off after 1 minute idle, which saves credits.

### STEP 1: Load raw (`01_load_raw.sql`)
- **What:** copies each file into a table, **all columns as text**.
- **Why text?** Nothing gets lost or silently converted on load. If a value is broken
  (e.g. "Dry" in a number column), we still have it and decide in STEP 3 what it means.
- **Why `ON_ERROR = ABORT_STATEMENT`?** If one row can't be read, the load stops. No row is ever
  silently skipped.
- **You should see:** 2,304 / 2,574 / 105,581 / 329,246 rows.

### STEP 2: Reference tables (`02_reference_tables.sql`)
- **DIM_DISTRICT:** the 32 rural districts. Hyderabad is marked "no MGNREGA" because it is fully urban.
- **DISTRICT_ALIAS:** 48 spellings → official name. Example: "JANGOAN", "Jangaon" →
  Jangaon; "WARANGAL URBAN" → Hanumakonda (renamed in 2021).
- **PIPELINE_CONFIG:** every date and threshold in **one row** (baseline years, split dates,
  z > 2, rain cap 300 %, report age ≤ 100 days).
- **AGRI_REPORT_FIXES:** the 10 faulty weekly agriculture reports and how each is fixed.
- **You should see:** 33 districts, 48 spellings, 1 settings row, 10 fixes.

### STEP 3: Clean (`03_clean.sql`)
| Fix | Problem found in the original data | What we do |
|---|---|---|
| FIX-1 | MGNREGA `month_num` changes meaning: 1 = April until 2024-25, 1 = January in 2025-26 | Ignore month_num; date = month **name** + financial year |
| FIX-2 | Medchal shows 0 demand, 0 work, 0 person-days from June 2025 (10 months) | "Not reported" → empty (NULL), not real zero |
| FIX-3/4/7 | District spelled 38 different ways across files | Alias table |
| FIX-5 | Hyderabad has no MGNREGA, and its rainfall is blank in 2025 | Removed |
| FIX-6 | Rainfall file's own % / lag columns are partly blank | Recalculated in STEP 4 |
| FIX-8 | Latitude and longitude swapped in 26,957 groundwater rows | Swapped back |
| FIX-9 | Some coordinates still outside Telangana | Set empty (only used for maps) |
| FIX-10 | Groundwater value "Dry" (well dried up) | Kept as flag `is_dry`, not 0 |
| FIX-11 | DES area in hectares, weekly reports in acres | ×2.47105 → acres |
| FIX-12 | 10 weekly agriculture reports: 3 blank dates, 4 year typos, 1 month typo, 1 blank season, 1 duplicate | Fixed from `AGRI_REPORT_FIXES` |
| FIX-13 | Unnamed "SUBTOTAL" columns read from the PDFs | Removed |
| FIX-14 | Agriculture file is "long" (one number per row) | Turned wide: one row per report × district × crop |

- **You should see:** STG_MGNREGA 2,304 · STG_RAINFALL 2,496 · STG_GW_READING 103,745 ·
  STG_AGRI_DES 1,881 · STG_AGRI_WEEKLY 65,865.

### STEP 4: Clues (`04_features.sql`)
**The most important idea: what counts as "unusual"?**

1. **Log scale:** `log(1 + households)`. A jump from 10,000 to 20,000 counts the same as 1,000 to
   2,000 (both doubled), so big and small districts are treated fairly.
2. **Normal level:** the **median** of that district in that calendar month (e.g. Nalgonda in May)
   over the training years Apr 2020 – Mar 2024. We use the median because one extreme year
   (COVID 2020) cannot pull it up.
3. **Normal wobble:** how much the district usually moves away from normal. This is the robust MAD
   = 1.4826 × median distance, using all ~48 training months of the district. It has a minimum of
   0.05, so it can never be almost zero.
4. **Robust z-score** = (actual − normal) ÷ wobble. **z > 2 → "unusually high".**

*Small example:* a district's normal for May is log 10.0 (≈ 22,000 households) and its wobble is 0.2.
This May the actual value is log 10.5 (≈ 36,300 households) → z = 0.5 ÷ 0.2 = **2.5 → unusual**.

**The other clues:**
- **Demand:** last 1, 2 and 12 months, change since last month and last year, how unusual this
  month and last month were, how many of the last 3 months were unusual.
- **Rainfall:** mm above or below normal, % of normal (capped), last-3-months ratio.
- **Groundwater:** district median depth, depth vs normal, change in 1 and 12 months, share of dry wells.
  July 2021 is missing for every well, so it is filled with the average of June and August.
- **Agriculture:** each district's crop mix (DES, 3-year average), and sowing progress vs normal
  from the **latest weekly report on or before the month end** (at most 100 days old).
  Using only earlier reports means there is no peeking into the future.

### STEP 5: Final table (`05_training_set.sql`)
- One row = district + month. The **answer** = will NEXT month be unusual (1/0)?
- **Split by time**, not random:

| Split | Predicted months | Rows | Unusual |
|---|---|---|---|
| TRAIN | Apr 2020 – Mar 2024 | 1,504 | 67 (4.5 %) |
| VALID | Apr 2024 – Mar 2025 | 384 | 5 (1.3 %) |
| TEST | Apr 2025 – Mar 2026 | 374 | 41 (11 %) |
| **Total** | | **2,262** | **113 (5 %)** |

Unusual months per year: 2020-21: 13 · 2021-22: 31 · 2022-23: 0 · 2023-24: 23 · 2024-25: 5 · 2025-26: 41.

- **Why 2,262 and not 2,304?** These rows are dropped:
  - March 2026 (32 rows): its next month isn't in the data.
  - Medchal's 10 unreported months: no answer exists.
- **New clue:** `demand_gap_to_next_normal`, today's demand compared with next month's normal.
  - Rows where next month **was** unusual: median +0.60.
  - Rows where it **was not**: median −0.43.
  - So it separates the two groups well.

### STEP 6: Quality report (`06_quality_checks.sql`)
- **38 PASS · 8 INFO · 0 FAIL** (local test).
- **Checks** cover:
  - every row loaded and every name matched
  - correct dates (built date = the file's calendar_year)
  - no duplicates
  - no rainfall gaps
  - groundwater coordinates inside Telangana
  - agriculture fixes applied
  - **2 leak checks** (no report from after the month, and the answer is exactly the next month)
  - the unusual share is a sensible 3–8 %
- Take a screenshot of the result for the "Data quality" chapter.

---

## 4. What this fresh build does better (mistakes overcome)

| Problem in earlier attempts | This build |
|---|---|
| Month taken from `month_num` → every month shifted by 3 (the other pipeline) | Month from the month **name**; check C5 proves every date |
| "Normal" from only 2–5 earlier values → z up to 92, 14 % flagged | Pooled 48-month wobble with a minimum → 5 % flagged, real spikes |
| Raw counts | Log scale (fair across district sizes) |
| Agriculture fixed in a separate CSV outside the pipeline, only 3 of 10 reports | All 10 corrections inside Snowflake, in a visible table, from the **original** file |
| Crop mix from one year (2020-21) | Average of 3 DES years |
| Agriculture could carry an old report across seasons | At most 100 days old (checked: F10) |
| No proof of quality | 38 automatic checks, including leak checks |
| Several databases, revised files and versions | **One** database, one folder, one run order |

**Result check:** this fresh build arrives at exactly **113 unusual months** and the same split
sizes as before (2,262 rows). That is good news: two independent builds agree on the answer.
The clues are improved (fixed agriculture, a new demand clue, 3-year crop mix).

---

## 5. Viva questions you can now answer

- **Why Snowflake?** It's a cloud data warehouse, so every step is SQL and can be re-run. The raw
  data is never changed, and the quality checks prove the result.
- **What is your target?** Next month's demand being unusually high: robust z > 2 compared with
  that district's normal for that calendar month.
- **Why robust (median/MAD) and not mean/standard deviation?** COVID 2020 and other spikes would
  inflate the mean and SD. The median and MAD ignore a few extreme values.
- **Why not "25 % above normal"?** Districts swing very differently. A fixed 25 % flags about 20 % of
  all months (too many). The z-score adapts to each district's own wobble.
- **Why a time split?** In real life we only know the past. A random split lets the model see 2026
  while being tested on 2023 ("data leakage").
- **How do you prevent leakage?**
  - Clues use only data up to the month end.
  - Agriculture uses only reports already published.
  - "Normal" is learned from training years only.
  - The checks are F9 and H4.
- **Why are some groundwater values empty?** No groundwater data exists for Apr–Dec 2020. Tree
  models handle empty values; for others, Colab fills them with the training median.
- **Why is 2022-23 zero unusual?** It was a normal year: demand stayed inside every district's usual range.

---

## 6. Next parts (after Snowflake)
1. **Colab:** load the new CSV, compare several single models (Logistic Regression, Random Forest,
   XGBoost, LightGBM) and pick the **one best** by PR-AUC on the validation year. Then do the final
   test on 2025-26 and explain it with SHAP.
2. **Dashboard:** point it at the new predictions.
3. **Compare** this build with the old one and keep the better one.
