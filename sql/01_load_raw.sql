-- =====================================================================
-- STEP 1 : LOAD THE 4 ORIGINAL FILES INTO RAW TABLES
-- =====================================================================
-- WHAT: copy each uploaded CSV into its own table, exactly as it is.
-- WHY : we never edit original data. Every column is loaded as TEXT
--       (VARCHAR), so nothing is lost or silently converted. Cleaning
--       happens later in STEP 3, where every change is visible.
--
-- The 4 original sources:
--   1. MGNREGA   : households demanding work, per district per month
--                  (Ministry of Rural Development MIS), Apr 2020 - Mar 2026
--   2. Rainfall  : monthly rainfall + IMD normal, per district
--   3. Groundwater: depth to water in each observation well (State
--                  Groundwater Dept), one row per well per reading
--   4. Agriculture: (a) weekly "Season & Crop Coverage" reports of the
--                  Telangana Agriculture Dept = area sown vs normal,
--                  (b) DES (Ministry of Agriculture) yearly crop areas
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

-- ---------------------------------------------------------------------
-- 1.1 Empty RAW tables, one column per CSV column (all text)
-- ---------------------------------------------------------------------

-- MGNREGA file (18 columns)
CREATE OR REPLACE TABLE RAW.RAW_MGNREGA (
  state_name VARCHAR, financial_year VARCHAR, calendar_year VARCHAR,
  month_num VARCHAR, month_name VARCHAR, district_name VARCHAR,
  households_demanding_work VARCHAR, persons_demanding_work VARCHAR,
  households_worked VARCHAR, persondays_generated VARCHAR,
  works_completed VARCHAR, notified_wage_rate VARCHAR,
  average_wage_paid VARCHAR, avg_employment_days VARCHAR,
  unmet_demand VARCHAR, employment_fulfilment_rate VARCHAR,
  demand_employment_ratio VARCHAR, wage_data_available VARCHAR
);

-- Rainfall file (18 columns)
CREATE OR REPLACE TABLE RAW.RAW_RAINFALL (
  obs_date VARCHAR, obs_year VARCHAR, month_num VARCHAR, month_name VARCHAR,
  district VARCHAR, rainfall_mm VARCHAR, rainfall_normal_mm VARCHAR,
  rainfall_anomaly_pct VARCHAR, rainfall_lag_1 VARCHAR, rainfall_lag_2 VARCHAR,
  rainfall_rolling_3 VARCHAR, rainy_days_gt_2_5mm VARCHAR,
  valid_daily_observations VARCHAR, days_in_month VARCHAR,
  is_complete_month VARCHAR, source_type VARCHAR, spatial_method VARCHAR,
  grid_cells_used VARCHAR
);

-- Groundwater file: only the first 8 real columns. The 9 empty "Unnamed"
-- columns at the end of the file are simply not loaded.
CREATE OR REPLACE TABLE RAW.RAW_GROUNDWATER (
  district VARCHAR, mandal VARCHAR, village VARCHAR,
  latitude_raw VARCHAR, longitude_raw VARCHAR,
  reading_date VARCHAR, reading_value VARCHAR, source_file VARCHAR
);

-- Agriculture file (12 columns, "long" format: one published number per row)
CREATE OR REPLACE TABLE RAW.RAW_AGRI (
  state_name VARCHAR, source VARCHAR, agri_year VARCHAR, season VARCHAR,
  report_date VARCHAR, district_name VARCHAR, district_name_in_source VARCHAR,
  crop VARCHAR, measure VARCHAR, value VARCHAR, unit VARCHAR, source_file VARCHAR
);

-- ---------------------------------------------------------------------
-- 1.2 Copy the uploaded files into the tables
--   PATTERN picks a file by a word in its name.
--   ON_ERROR = 'ABORT_STATEMENT' : stop if any row cannot be read
--                                  (so no row is ever silently skipped)
--   FORCE = TRUE : allows re-running this file safely (tables were just
--                  recreated empty, so data is never loaded twice)
-- ---------------------------------------------------------------------
COPY INTO RAW.RAW_MGNREGA FROM @RAW.UPLOAD_STAGE
  PATTERN = '.*MGNREGA_Integrated.*[.]csv([.]gz)?'
  FILE_FORMAT = (FORMAT_NAME = 'RAW.CSV_FMT') ON_ERROR = 'ABORT_STATEMENT' FORCE = TRUE;

COPY INTO RAW.RAW_RAINFALL FROM @RAW.UPLOAD_STAGE
  PATTERN = '.*Rainfall.*[.]csv([.]gz)?'
  FILE_FORMAT = (FORMAT_NAME = 'RAW.CSV_FMT') ON_ERROR = 'ABORT_STATEMENT' FORCE = TRUE;

COPY INTO RAW.RAW_GROUNDWATER FROM @RAW.UPLOAD_STAGE
  PATTERN = '.*Ground_Water.*[.]csv([.]gz)?'
  FILE_FORMAT = (FORMAT_NAME = 'RAW.CSV_FMT') ON_ERROR = 'ABORT_STATEMENT' FORCE = TRUE;

COPY INTO RAW.RAW_AGRI FROM @RAW.UPLOAD_STAGE
  PATTERN = '.*Agriculture_ORIGINAL.*[.]csv([.]gz)?'
  FILE_FORMAT = (FORMAT_NAME = 'RAW.CSV_FMT') ON_ERROR = 'ABORT_STATEMENT' FORCE = TRUE;

-- ---------------------------------------------------------------------
-- 1.3 Check: did every row arrive?
--   Expected: MGNREGA 2,304 | Rainfall 2,574 | Groundwater 105,581 | Agriculture 329,246
--   (2,304 = 32 districts x 72 months)
-- ---------------------------------------------------------------------
SELECT 'RAW_MGNREGA' AS table_name, COUNT(*) AS rows_loaded, 2304 AS rows_expected FROM RAW.RAW_MGNREGA
UNION ALL SELECT 'RAW_RAINFALL',    COUNT(*), 2574   FROM RAW.RAW_RAINFALL
UNION ALL SELECT 'RAW_GROUNDWATER', COUNT(*), 105581 FROM RAW.RAW_GROUNDWATER
UNION ALL SELECT 'RAW_AGRI',        COUNT(*), 329246 FROM RAW.RAW_AGRI;
