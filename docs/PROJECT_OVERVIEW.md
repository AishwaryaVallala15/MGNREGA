# Project overview

## Research problem

The project investigates whether unusual increases in district-level MGNREGA demand can be identified one month in advance using historical demand, rainfall, groundwater and agricultural indicators.

## Research question

Can district-month patterns in MGNREGA demand, rainfall, groundwater and sowing progress help predict whether the following month will show unusually high MGNREGA demand?

## Data sources included

| Source file | Unit represented | Role |
|---|---|---|
| MGNREGA monthly dataset | District-month | Households demanding work and employment-related measures |
| Rainfall dataset | District-month | Actual and normal rainfall |
| Groundwater dataset | Well observation | Groundwater depth readings, aggregated to district-month |
| Agriculture dataset | Published report/measure | Weekly sowing reports and DES crop-area information |

The Snowflake guide records the original source row counts as 2,304 MGNREGA, 2,574 rainfall, 105,581 groundwater and 329,246 agriculture rows. These are source-file counts documented in the pipeline guide, not a claim that every row survives cleaning.

## Pipeline overview

```text
Four original source files
        |
        v
Snowflake RAW tables
        |
        v
Reference tables + data cleaning
        |
        v
Feature engineering
        |
        v
ML.TRAINING_SET (district-month rows + next-month target)
        |
        v
CSV export
        |
        v
Google Colab: data verification and preparation
        |
        v
Future stage: model training -> evaluation -> SHAP -> dashboard
```

## Database organisation

| Schema | Purpose |
|---|---|
| RAW | Original uploaded source data |
| CORE | District list, aliases, configuration and report corrections |
| STAGING | Cleaned source tables |
| FEATURES | Engineered demand, rainfall, groundwater and agriculture features |
| ML | Final training set and quality-check outputs |

## Target construction

The unusual-demand label is generated from the next chronological month within each district. The SQL uses `LEAD()` to retrieve the next month's unusual flag and retains a row only when the next record is exactly the next calendar month.

The unusual-month classification is based on a robust score:

`robust_z = (log_demand - district_calendar_month_normal) / normal_spread`

`log_demand = LN(1 + households_demanding_work)`

The documented threshold is robust score greater than 2.0. The normal reference uses the district's calendar-month median over the baseline period, and the spread is MAD-based with a minimum spread floor.

## Current final dataset

- 2,262 rows and 46 columns.
- 32 districts.
- 113 positive next-month unusual-demand labels (about 5%).
- Time-based splits documented in the project files: TRAIN 1,504; VALID 384; TEST 374.
- The Colab notebook uses 26 primary input features and keeps the target separate.

## What this project does not claim yet

The current notebook has not completed model training or reported test metrics. It does not yet demonstrate that any particular ML model is best, nor that any predictor causes unusual demand. Those questions require model experiments and careful evaluation.
