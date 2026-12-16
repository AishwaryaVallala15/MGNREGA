# Google Colab notebook walkthrough

Notebook: `notebooks/Main_MGNERGA.ipynb`

This document follows the current notebook's 45 cells. It describes the work in the notebook, not future work.

| Notebook cells | Work performed | Why it is performed |
|---|---|---|
| 1–4 | Import libraries, upload CSV, inspect dataset shape/columns/types, inspect split and target distribution | Establish the data structure and understand the prediction label |
| 5 | Target-method comparison / exploratory target investigation | Inspect unusual-demand threshold behaviour; the comparison table requires reconciliation with the final dataset counts |
| 6–8 | Dataset verification and missing-value analysis, including split-wise checks | Identify data-quality issues and whether missingness differs by split |
| 9–11 | Agricultural feature availability, variation and crop-share temporal checks | Understand agricultural data coverage and whether crop-share variables are static |
| 12–13 | Rainfall and groundwater feature variation; inspect groundwater dry-share values | Understand environmental feature distributions and whether some features have limited variation |
| 14–17 | Environmental missingness by year and groundwater missingness/availability by district and year | Identify periods and districts with limited groundwater coverage |
| 18–21 | Groundwater descriptive statistics, IQR outlier investigation, month-wise changes and district examples | Investigate extreme values and seasonal patterns |
| 22 | Independently recalculate 12-month groundwater change and compare with existing column | Verify the lag-based feature calculation |
| 23 | Check monthly continuity within each district | Confirm lag operations refer to consecutive months |
| 24–26 | Agricultural availability by year/district, correlation analysis and report-age investigation | Understand agricultural coverage, relationships and freshness |
| 27–33 | Inspect older agriculture reports, repeated values, age groups and freshness versus target | Investigate reporting delays and possible data limitations |
| 34 | Identify excluded columns and provisional feature candidates | Avoid target leakage and inappropriate identifiers |
| 35 | Refine provisional feature list | Separate primary inputs from optional/static/derived fields |
| 36 | Missing-value analysis for selected features | Decide which candidate features have adequate coverage |
| 37 | Finalise 26 primary features and optional crop-specific features | Establish the primary feature set |
| 38 | Separate X and y for train, validation and test | Prepare modelling inputs and target labels |
| 39 | Build and apply preprocessing pipeline | Impute missing values, scale numerical variables and encode season |
| 40 | Verify chronological order of splits | Ensure historical data precedes future evaluation data |
| 41–43 | Explore rolling time-based validation windows and monthly unusual-case distribution | Understand how rare positive cases affect validation |
| 44 | Investigate potentially leakage-sensitive features | Check that inputs are available at prediction time |
| 45 | Blank / no substantive code | No completed modelling step in this cell |

## Important notebook findings

- Dataset shape: 2,262 × 46.
- Target: `TARGET_UNUSUAL_NEXT`.
- Target labels: 2,149 zeros and 113 ones overall.
- Split counts: TRAIN 1,504; VALID 384; TEST 374.
- Split positive labels: TRAIN 67; VALID 5; TEST 41.
- Crop-specific sowing ratios have high missingness (approximately 65–73% across the full dataset depending on crop).
- `GW_CHANGE_12M` was independently recalculated; maximum absolute difference was approximately 1.78e-15.
- Monthly continuity check found 2,230 consecutive one-month transitions and 32 first observations without a previous record; no non-consecutive transitions were reported.
- Crop-share features are static within each district because they are based on a three-year average.
- Some rolling validation windows have zero positive examples, so recall/PR-AUC cannot be meaningfully calculated for those windows.

## What remains to be done in Colab

1. Reconcile the target-method comparison table in cell 5: it reports 72 unusual events in a separate comparison population, while the final dataset has 113 positive target labels. Do not treat these as the same count until the population and method are checked.
2. Verify the preprocessing pipeline is fitted only on training data and then applied to validation/test data.
3. Complete a feature-by-feature prediction-time availability/leakage review.
4. Train candidate classifiers.
5. Compare models using metrics appropriate for class imbalance, including precision, recall, F1 and PR-AUC.
6. Evaluate once on the held-out test period.
7. Apply SHAP after selecting a model.
8. Develop the Streamlit dashboard after reliable predictions are available.
