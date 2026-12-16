-- =====================================================================
-- STEP 6 : AUTOMATIC QUALITY CHECKS -> ML.DQ_REPORT
-- =====================================================================
-- WHAT: about 40 yes/no tests on every stage of the pipeline.
--   PASS = the number is exactly what it must be
--   FAIL = something is wrong; the check name says what
--   INFO = just a count we report (no right/wrong value)
-- WHY : proves the data is correct instead of just saying so. A
--       screenshot of this table goes into the dissertation's
--       "Data quality" section.
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

CREATE OR REPLACE TABLE ML.DQ_REPORT AS
WITH checks AS (
  -- ---------- A. every row of every file was loaded ----------
            SELECT 'A1 raw MGNREGA rows'     AS check_name, (SELECT COUNT(*) FROM RAW.RAW_MGNREGA)     AS actual_value, 2304   AS expected_value
  UNION ALL SELECT 'A2 raw rainfall rows',     (SELECT COUNT(*) FROM RAW.RAW_RAINFALL),    2574
  UNION ALL SELECT 'A3 raw groundwater rows',  (SELECT COUNT(*) FROM RAW.RAW_GROUNDWATER), 105581
  UNION ALL SELECT 'A4 raw agriculture rows',  (SELECT COUNT(*) FROM RAW.RAW_AGRI),        329246

  -- ---------- B. every district name was matched ----------
  UNION ALL SELECT 'B1 MGNREGA names not matched',
    (SELECT COUNT(*) FROM RAW.RAW_MGNREGA r LEFT JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district_name)) WHERE a.district_name IS NULL), 0
  UNION ALL SELECT 'B2 rainfall names not matched',
    (SELECT COUNT(*) FROM RAW.RAW_RAINFALL r LEFT JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district)) WHERE a.district_name IS NULL), 0
  UNION ALL SELECT 'B3 groundwater names not matched',
    (SELECT COUNT(*) FROM RAW.RAW_GROUNDWATER r LEFT JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district)) WHERE a.district_name IS NULL), 0
  UNION ALL SELECT 'B4 agriculture names not matched',
    (SELECT COUNT(*) FROM RAW.RAW_AGRI r LEFT JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district_name)) WHERE a.district_name IS NULL), 0

  -- ---------- C. MGNREGA dates are right (FIX-1) ----------
  UNION ALL SELECT 'C1 MGNREGA districts',            (SELECT COUNT(DISTINCT district_name) FROM STAGING.STG_MGNREGA), 32
  UNION ALL SELECT 'C2 MGNREGA months (Apr 2020-Mar 2026)', (SELECT COUNT(DISTINCT month_date) FROM STAGING.STG_MGNREGA), 72
  UNION ALL SELECT 'C3 MGNREGA rows with no date',    (SELECT COUNT(*) FROM STAGING.STG_MGNREGA WHERE month_date IS NULL), 0
  UNION ALL SELECT 'C4 MGNREGA duplicate district-months',
    (SELECT COUNT(*) FROM (SELECT district_name, month_date FROM STAGING.STG_MGNREGA GROUP BY 1, 2 HAVING COUNT(*) > 1) x), 0
  UNION ALL SELECT 'C5 built date disagrees with calendar_year column',
    (SELECT COUNT(*) FROM STAGING.STG_MGNREGA WHERE YEAR(month_date) <> calendar_year_in_file), 0
  UNION ALL SELECT 'C6 first month is April 2020',
    (SELECT IFF(MIN(month_date) = '2020-04-01'::DATE, 1, 0) FROM STAGING.STG_MGNREGA), 1
  UNION ALL SELECT 'C7 not-reported months set to empty (Medchal Jun 2025+)',
    (SELECT COUNT(*) FROM STAGING.STG_MGNREGA WHERE is_reporting_gap), 10

  -- ---------- D. rainfall ----------
  UNION ALL SELECT 'D1 MGNREGA months without rainfall',
    (SELECT COUNT(*) FROM STAGING.STG_MGNREGA m LEFT JOIN STAGING.STG_RAINFALL r
       ON r.district_name = m.district_name AND r.month_date = m.month_date WHERE r.rainfall_mm IS NULL), 0
  UNION ALL SELECT 'D2 rainfall duplicate district-months',
    (SELECT COUNT(*) FROM (SELECT district_name, month_date FROM STAGING.STG_RAINFALL GROUP BY 1, 2 HAVING COUNT(*) > 1) x), 0
  UNION ALL SELECT 'D3 Hyderabad removed from rainfall',
    (SELECT COUNT(*) FROM STAGING.STG_RAINFALL WHERE district_name = 'Hyderabad'), 0

  -- ---------- E. groundwater ----------
  UNION ALL SELECT 'E1 groundwater rows with no date', (SELECT COUNT(*) FROM STAGING.STG_GW_READING WHERE month_date IS NULL), 0
  UNION ALL SELECT 'E2 groundwater coordinates swapped back (info)', (SELECT COUNT(*) FROM STAGING.STG_GW_READING WHERE coords_were_swapped), -1
  UNION ALL SELECT 'E3 groundwater dry wells flagged (info)',        (SELECT COUNT(*) FROM STAGING.STG_GW_READING WHERE is_dry), -1
  UNION ALL SELECT 'E4 latitude outside Telangana after fix',
    (SELECT COUNT(*) FROM STAGING.STG_GW_READING WHERE latitude < 15.5 OR latitude > 20.0), 0
  UNION ALL SELECT 'E5 July 2021 filled (one per district)', (SELECT COUNT(*) FROM FEATURES.GW_FEATURES WHERE gw_is_filled = 1), 32

  -- ---------- F. agriculture ----------
  UNION ALL SELECT 'F1 DES crop-mix districts',         (SELECT COUNT(*) FROM FEATURES.AGRI_CROP_MIX WHERE agri_share_paddy IS NOT NULL), 32
  UNION ALL SELECT 'F2 weekly-report districts',        (SELECT COUNT(DISTINCT district_name) FROM STAGING.STG_AGRI_WEEKLY), 32
  UNION ALL SELECT 'F3 weekly reports with no date / season / year',
    (SELECT COUNT(*) FROM STAGING.STG_AGRI_WEEKLY WHERE report_date IS NULL OR season IS NULL OR agri_year IS NULL), 0
  UNION ALL SELECT 'F4 weekly report date outside its agri year',
    -- agri year "2021-22" runs Jun 2021 - May 2022 (Kharif start to Rabi end); allow Jan-May of first year for early Rabi files
    (SELECT COUNT(*) FROM STAGING.STG_AGRI_WEEKLY
      WHERE report_date < DATE_FROM_PARTS(TRY_TO_NUMBER(LEFT(agri_year, 4)), 1, 1)
         OR report_date > DATE_FROM_PARTS(TRY_TO_NUMBER(LEFT(agri_year, 4)) + 1, 6, 30)), 0
  UNION ALL SELECT 'F5 weekly duplicate report rows',
    (SELECT COUNT(*) FROM (SELECT district_name, report_date, season, crop FROM STAGING.STG_AGRI_WEEKLY GROUP BY 1, 2, 3, 4 HAVING COUNT(*) > 1) x), 0
  UNION ALL SELECT 'F6 report corrections applied (reports)',
    (SELECT COUNT(DISTINCT file_number) FROM STAGING.STG_AGRI_WEEKLY WHERE fix_applied IS NOT NULL), 9
  UNION ALL SELECT 'F7 dropped duplicate report 1093 is gone',
    (SELECT COUNT(*) FROM STAGING.STG_AGRI_WEEKLY WHERE file_number = 1093), 0
  UNION ALL SELECT 'F8 weekly reports used (info)', (SELECT COUNT(DISTINCT report_date) FROM STAGING.STG_AGRI_WEEKLY), -1
  UNION ALL SELECT 'F9 LEAK CHECK: sowing report dated after its month',
    (SELECT COUNT(*) FROM FEATURES.AGRI_SOWING WHERE agri_report_date > LAST_DAY(month_date)), 0
  UNION ALL SELECT 'F10 sowing report older than 100 days',
    (SELECT COUNT(*) FROM FEATURES.AGRI_SOWING WHERE agri_report_age_days >= 100), 0

  -- ---------- G. target (what "unusual" means) ----------
  UNION ALL SELECT 'G1 unusual district-months in all data (info)',
    (SELECT SUM(is_unusual_high) FROM FEATURES.MGNREGA_BASELINE), -1
  UNION ALL SELECT 'G2 unusual share is between 3 % and 8 % (1 = yes)',
    (SELECT IFF(AVG(is_unusual_high) BETWEEN 0.03 AND 0.08, 1, 0) FROM FEATURES.MGNREGA_BASELINE), 1
  UNION ALL SELECT 'G3 districts with a normal wobble',
    (SELECT COUNT(DISTINCT district_name) FROM FEATURES.MGNREGA_BASELINE WHERE normal_spread > 0), 32
  UNION ALL SELECT 'G4 months with demand but no z-score',
    (SELECT COUNT(*) FROM FEATURES.MGNREGA_BASELINE WHERE log_demand IS NOT NULL AND robust_z IS NULL), 0

  -- ---------- H. final table ----------
  UNION ALL SELECT 'H1 final rows (info)', (SELECT COUNT(*) FROM ML.TRAINING_SET), -1
  UNION ALL SELECT 'H2 duplicate district-months in final table',
    (SELECT COUNT(*) FROM (SELECT district_name, feature_month FROM ML.TRAINING_SET GROUP BY 1, 2 HAVING COUNT(*) > 1) x), 0
  UNION ALL SELECT 'H3 rows without an answer (target)', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE target_unusual_next IS NULL), 0
  UNION ALL SELECT 'H4 LEAK CHECK: target is not exactly the next month',
    (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE target_month <> ADD_MONTHS(feature_month, 1)), 0
  UNION ALL SELECT 'H5 rows missing rainfall', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE rainfall_mm IS NULL), 0
  UNION ALL SELECT 'H6 rows missing crop mix', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE agri_share_paddy IS NULL), 0
  UNION ALL SELECT 'H7 test rows (FY 2025-26)', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE split = 'TEST'), -1
  UNION ALL SELECT 'H8 rows with no groundwater (Apr-Dec 2020, info)', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE gw_depth_m IS NULL), -1
  UNION ALL SELECT 'H9 rows with no sowing report (info)', (SELECT COUNT(*) FROM ML.TRAINING_SET WHERE agri_report_age_days IS NULL), -1
)
SELECT
  check_name,
  actual_value,
  IFF(expected_value = -1, NULL, expected_value) AS expected_value,
  CASE WHEN expected_value = -1 THEN 'INFO'
       WHEN actual_value = expected_value THEN 'PASS'
       ELSE 'FAIL' END AS status
FROM checks;

-- Show the report, failures first
SELECT * FROM ML.DQ_REPORT ORDER BY IFF(status = 'FAIL', 0, 1), check_name;

-- One-line summary
SELECT status, COUNT(*) AS checks FROM ML.DQ_REPORT GROUP BY status;
