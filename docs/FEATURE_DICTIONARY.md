# Feature dictionary

The final CSV contains 46 columns. The names below describe the technical fields in the original training-set schema. The readable CSV in `data/processed/` uses friendlier column headers.

## Identifiers and target

| Technical field | Meaning | Role |
|---|---|---|
| `DISTRICT_NAME` | Telangana district | Identifier; not a primary input |
| `FEATURE_MONTH` | Information month available for prediction | Time identifier |
| `TARGET_MONTH` | Following month being predicted | Time identifier |
| `SPLIT` | TRAIN, VALID or TEST | Split label; not a model input |
| `TARGET_UNUSUAL_NEXT` | Whether the following month is unusually high (0/1) | Target Y |

## Calendar

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `TARGET_CAL_MONTH` | Calendar month number for target month | Extracted from target month |
| `TARGET_SEASON` | Summer/Lean, Kharif or Rabi | Rule-based target-month season category |

## MGNREGA demand

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `TARGET_MONTH_NORMAL_LOG_DEMAND` | Normal demand reference for target month | District/calendar-month baseline median; excluded from primary inputs |
| `LOG_DEMAND` | Current demand on log scale | `LN(1 + households demanding work)` |
| `LOG_DEMAND_LAG1` | Demand one month earlier | District-wise lag 1 |
| `LOG_DEMAND_LAG2` | Demand two months earlier | District-wise lag 2 |
| `LOG_DEMAND_LAG12` | Demand twelve months earlier | District-wise lag 12 |
| `LOG_CHANGE_1M` | Change from previous month | Current log demand minus lag 1 |
| `LOG_CHANGE_12M` | Change from same month previous year | Current log demand minus lag 12 |
| `DEMAND_ROBUST_Z` | Current demand unusualness score | Current log demand minus seasonal normal, divided by robust spread |
| `DEMAND_ROBUST_Z_LAG1` | Previous month's unusualness score | Lag 1 of robust score |
| `DEMAND_GAP_TO_NEXT_NORMAL` | Current demand relative to next month's normal reference | Derived using next-month normal; excluded from primary inputs pending leakage review |
| `UNUSUAL_THIS_MONTH` | Whether current month is unusual | 1 when robust score > 2, otherwise 0 |
| `UNUSUAL_COUNT_LAST3` | Number of unusual months in current and previous two months | Three-month rolling sum |

## Rainfall

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `RAINFALL_MM` | Actual monthly rainfall | Source rainfall |
| `RAIN_DEV_MM` | Rainfall deviation from normal | Actual minus normal rainfall |
| `RAIN_DEV_MM_LAG1` | Previous month's rainfall deviation | District-wise lag 1 |
| `RAIN_ANOM_PCT_CAP` | Percentage rainfall anomaly | `(actual-normal)/normal*100`, capped to reduce extreme ratios |
| `RAIN_3M_RATIO` | Three-month rainfall ratio | Three-month actual total divided by three-month normal total |

## Groundwater

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `GW_DEPTH_M` | District-month groundwater depth | Median of well readings |
| `GW_DEV_VS_NORMAL_M` | Difference from normal groundwater depth | Current depth minus district/calendar-month normal |
| `GW_CHANGE_1M` | Change from previous month | Current depth minus lag 1 |
| `GW_CHANGE_12M` | Change from same month previous year | Current depth minus lag 12 |
| `GW_SHARE_DRY` | Share of observations classified as dry | Dry observations divided by valid plus dry observations; optional feature |
| `GW_IS_FILLED` | Groundwater value filled flag | 1 when the documented missing month was interpolated; optional feature |

## Crop mix

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `AGRI_CROP6_AREA_ACRES` | Total area of six selected crops | Sum of three-year average crop areas |
| `AGRI_SHARE_PADDY` | Paddy share | Average paddy area / six-crop total |
| `AGRI_SHARE_COTTON` | Cotton share | Average cotton area / six-crop total |
| `AGRI_SHARE_MAIZE` | Maize share | Average maize area / six-crop total |
| `AGRI_SHARE_REDGRAM` | Redgram share | Average redgram area / six-crop total |
| `AGRI_SHARE_GROUNDNUT` | Groundnut share | Average groundnut area / six-crop total |
| `AGRI_SHARE_SOYABEAN` | Soyabean share | Average soyabean area / six-crop total |

These are static district-level features and are held for a separate experiment, not included in the current primary 26 inputs.

## Agricultural sowing progress

| Technical field | Meaning | Calculation / purpose |
|---|---|---|
| `AGRI_SOWN_VS_NORMAL_TO_DATE` | Total sowing compared with normal by report date | Actual sown / normal-to-date |
| `AGRI_SOWN_PCT_SEASON_NORMAL` | Sowing compared with full-season normal | Actual sown / season normal |
| `AGRI_SOWN_VS_LAST_YEAR` | Sowing compared with same time last year | Current sown / previous-year sown |
| `AGRI_PADDY_VS_NORMAL_TO_DATE` | Paddy sowing vs normal | Actual paddy / normal paddy |
| `AGRI_COTTON_VS_NORMAL_TO_DATE` | Cotton sowing vs normal | Actual cotton / normal cotton |
| `AGRI_MAIZE_VS_NORMAL_TO_DATE` | Maize sowing vs normal | Actual maize / normal maize |
| `AGRI_REDGRAM_VS_NORMAL_TO_DATE` | Redgram sowing vs normal | Actual redgram / normal redgram |
| `AGRI_IS_KHARIF_REPORT` | Whether selected report is Kharif | Binary indicator |
| `AGRI_REPORT_AGE_DAYS` | Age of selected report | Month-end date minus report date |

Agriculture features use the latest weekly report on or before month-end, no more than 100 days old, with denominator checks to avoid unreliable ratios.

## Primary model inputs

The current Colab plan selects 26 primary inputs:

- 2 calendar/season features.
- 10 demand features.
- 5 rainfall features.
- 4 groundwater features.
- 5 agriculture sowing/report features.

The target, identifiers, split label, target-month reference fields, selected optional groundwater features, crop-mix fields and four high-missingness crop-specific sowing ratios are not in the primary 26-feature list.
