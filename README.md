# Explainable Early-Warning Detection of Unusual Rural Employment Demand

**Dissertation project | Telangana, India | MGNREGA + rainfall + groundwater + agriculture**

## Project objective

Build an explainable early-warning system that uses district-level historical MGNREGA demand and environmental/agricultural indicators to predict whether **the following month** will show unusually high demand for work.

This repository documents the current work in two main stages:

1. **Snowflake (SQL):** load, clean, integrate and engineer features from four source datasets.
2. **Google Colab (Python):** inspect and validate the final dataset, investigate missingness and feature quality, select primary features, prepare chronological train/validation/test data, and build preprocessing.

> **Current status:** The uploaded Colab notebook is a data investigation and modelling-preparation notebook. It does not yet contain completed model training, model comparison, final evaluation metrics, SHAP explanations or a Streamlit dashboard. These are planned next stages and are not presented as completed results.

## Start here

For a quick review, read these in order:

1. [`docs/PROJECT_OVERVIEW.md`](docs/PROJECT_OVERVIEW.md) – project goal, data flow and current status.
2. [`docs/SNOWFLAKE_PIPELINE_GUIDE.md`](docs/SNOWFLAKE_PIPELINE_GUIDE.md) – detailed Snowflake workflow.
3. [`sql/`](sql/) – the actual SQL scripts, in execution order.
4. [`notebooks/Main_MGNERGA.ipynb`](notebooks/Main_MGNERGA.ipynb) – Colab notebook with saved cell outputs.
5. [`docs/COLAB_WALKTHROUGH.md`](docs/COLAB_WALKTHROUGH.md) – explanation of notebook sections.
6. [`docs/FEATURE_DICTIONARY.md`](docs/FEATURE_DICTIONARY.md) – definitions and purpose of the final dataset columns.
7. [`docs/PROJECT_STATUS_AND_LIMITATIONS.md`](docs/PROJECT_STATUS_AND_LIMITATIONS.md) – completed work, pending work and points requiring verification.

## Repository structure

```text
.
├── README.md
├── sql/
│   ├── 00_setup.sql
│   ├── 01_load_raw.sql
│   ├── 02_reference_tables.sql
│   ├── 03_clean.sql
│   ├── 04_features.sql
│   ├── 05_training_set.sql
│   └── 06_quality_checks.sql
├── notebooks/
│   └── Main_MGNERGA.ipynb
├── data/
│   ├── raw/
│   │   ├── MGNREGA_Integrated_FINAL_2020_2026.csv
│   │   ├── Telangana_Rainfall_Merged_2020_Apr_to_2026_Sep.csv
│   │   ├── Ground_Water_Level_Telangana_2021_2026_ALL_Combined.csv
│   │   └── Telangana_Agriculture_ORIGINAL_2020_2026.csv
│   └── processed/
│       └── MGNREGA_Dataset_Readable_Column_Names.csv
└── docs/
    ├── PROJECT_OVERVIEW.md
    ├── SNOWFLAKE_PIPELINE_GUIDE.md
    ├── COLAB_WALKTHROUGH.md
    ├── FEATURE_DICTIONARY.md
    └── PROJECT_STATUS_AND_LIMITATIONS.md
```

## Dataset overview

The final modelling dataset currently documented in this project contains:

- 2,262 district-month records
- 46 columns
- 32 Telangana districts
- Feature/information months from April 2020 to February 2026
- Prediction/target months through March 2026

Each row represents one district and one information month. The model target is whether the next month is classified as unusually high demand.

The target is `TARGET_UNUSUAL_NEXT`:
- `0` = next month is not classified as unusually high demand
- `1` = next month is classified as unusually high demand

The readable processed CSV changes column headers to descriptive names; it does not change the underlying data values or row order.

## Snowflake execution order

Run the scripts in this order in the project database, after reviewing the SQL and ensuring the correct Snowflake account/role:

1. `00_setup.sql`
2. Upload the four source CSVs to the Snowflake stage created by setup.
3. `01_load_raw.sql`
4. `02_reference_tables.sql`
5. `03_clean.sql`
6. `04_features.sql`
7. `05_training_set.sql`
8. `06_quality_checks.sql`

The SQL creates the database `MGNREGA_EWS_FINAL`, warehouse `EWS_FINAL_WH`, and schemas `RAW`, `CORE`, `STAGING`, `FEATURES`, and `ML`.

**Caution:** SQL scripts include `CREATE OR REPLACE` statements and may replace project tables. Do not run them against a database containing important unrelated work. Confirm the target database and backups first.

## Colab

Open `notebooks/Main_MGNERGA.ipynb` in Google Colab. The notebook currently focuses on dataset loading, quality checks, missing-value analysis, feature investigation, feature selection, X/y preparation, preprocessing, chronological split checks and exploratory rolling validation.

The notebook's initial upload cell expects the final Snowflake-exported CSV to be uploaded interactively.

## Data and responsible sharing

The `data/raw/` folder contains the four source CSV files used in this project package. Check source terms and attribution before redistributing the repository publicly. If the repository is public, anyone can download its data files. If the data should only be visible to your guide, create a **private** GitHub repository and invite your guide as a collaborator.

Do not upload Snowflake passwords, account identifiers, access tokens, `.env` files, private keys or other credentials. This repository does not contain Snowflake credentials.

## Current modelling status

No trained model results are claimed in this repository. Model training, fair comparison, final evaluation, SHAP and dashboard implementation remain future work, as detailed in the status document.
