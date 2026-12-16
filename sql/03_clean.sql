-- =====================================================================
-- STEP 3 : CLEAN EACH FILE  (RAW -> STAGING)
-- =====================================================================
-- WHAT: make one clean table per source: official district names,
--       real dates, real numbers, problems fixed.
-- WHY : a model learns from whatever it is given. Wrong dates, wrong
--       names or fake zeros would teach it wrong patterns.
--       Every fix below has a number (FIX-1, FIX-2 ...) so it can be
--       quoted in the dissertation.
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

-- =====================================================================
-- 3.1 MGNREGA  ->  STAGING.STG_MGNREGA   (32 districts x 72 months)
-- ---------------------------------------------------------------------
-- FIX-1  The "month_num" column changes meaning in the file:
--          2020-21 .. 2024-25 : 1 = April, 10 = January (financial-year order)
--          2025-26            : 1 = January              (calendar order)
--        Using month_num would shift every month by 3 (April would
--        become January). This was the bug in the other pipeline.
--        -> month_num is IGNORED. The month comes from the month NAME,
--           and the year from the financial year:
--           Apr-Dec belong to the first year of "2023-24", Jan-Mar to the second.
-- FIX-2  Medchal reports 0 for demand, work AND person-days from June
--        2025 on (10 months). Zero demand in a whole district is not
--        believable: it means "not reported". -> set to NULL (missing).
-- FIX-3  District names go through the alias list (all already match).
-- Only households_demanding_work is used: it is the one column whose
-- meaning stays the same in all 6 years.
-- =====================================================================
CREATE OR REPLACE TABLE STAGING.STG_MGNREGA AS
WITH src AS (
  SELECT
    a.district_name,
    TRIM(r.financial_year)                                AS financial_year,
    TRY_TO_NUMBER(LEFT(TRIM(r.financial_year), 4))        AS fy_first_year,
    TRY_TO_NUMBER(r.calendar_year)                        AS calendar_year_in_file,
    -- FIX-1: month number from the month NAME
    CASE UPPER(TRIM(r.month_name))
      WHEN 'JANUARY' THEN 1  WHEN 'FEBRUARY' THEN 2  WHEN 'MARCH' THEN 3
      WHEN 'APRIL' THEN 4    WHEN 'MAY' THEN 5       WHEN 'JUNE' THEN 6
      WHEN 'JULY' THEN 7     WHEN 'AUGUST' THEN 8    WHEN 'SEPTEMBER' THEN 9
      WHEN 'OCTOBER' THEN 10 WHEN 'NOVEMBER' THEN 11 WHEN 'DECEMBER' THEN 12
    END                                                   AS cal_month,
    TRY_TO_NUMBER(r.households_demanding_work)            AS hh_demand,
    TRY_TO_NUMBER(r.households_worked)                    AS hh_worked,
    TRY_TO_NUMBER(r.persondays_generated)                 AS persondays,
    TRIM(r.district_name)                                 AS district_name_in_file
  FROM RAW.RAW_MGNREGA r
  LEFT JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district_name))
)
SELECT
  district_name,
  -- FIX-1: Jan-Mar are in the second year of the financial year
  DATE_FROM_PARTS(IFF(cal_month <= 3, fy_first_year + 1, fy_first_year), cal_month, 1) AS month_date,
  cal_month,
  financial_year,
  calendar_year_in_file,
  -- FIX-2: an all-zero month = not reported
  IFF(hh_demand = 0 AND hh_worked = 0 AND persondays = 0, TRUE, FALSE)  AS is_reporting_gap,
  IFF(hh_demand = 0 AND hh_worked = 0 AND persondays = 0, NULL, hh_demand) AS households_demanding_work,
  district_name_in_file
FROM src;


-- =====================================================================
-- 3.2 RAINFALL  ->  STAGING.STG_RAINFALL
-- ---------------------------------------------------------------------
-- FIX-4  District spellings ("Jangoan", "Warangal Urban" ...) -> official names.
-- FIX-5  Hyderabad removed (no MGNREGA, and its rainfall is blank in 2025).
-- FIX-6  The file's own lag / % / rolling columns are NOT used: some are
--        blank (e.g. % anomaly for Jan 2026). We recalculate them in
--        STEP 4 from the clean mm values, so they are always consistent.
-- =====================================================================
CREATE OR REPLACE TABLE STAGING.STG_RAINFALL AS
SELECT
  a.district_name,
  TRY_TO_DATE(r.obs_date, 'YYYY-MM-DD')  AS month_date,
  TRY_TO_DOUBLE(r.rainfall_mm)           AS rainfall_mm,
  TRY_TO_DOUBLE(r.rainfall_normal_mm)    AS rainfall_normal_mm,
  TRIM(r.source_type)                    AS rain_source_type,
  TRIM(r.district)                       AS district_name_in_file
FROM RAW.RAW_RAINFALL r
JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district))
JOIN CORE.DIM_DISTRICT d   ON d.district_name = a.district_name
WHERE d.has_mgnrega = TRUE;


-- =====================================================================
-- 3.3 GROUNDWATER  ->  STAGING.STG_GW_READING   (one row per well per month)
-- ---------------------------------------------------------------------
-- Value = depth to water in metres below ground.
--         BIGGER number = water is deeper = drier.
-- FIX-7  38 different district spellings (capitals, short names) -> official.
-- FIX-8  Latitude and longitude are swapped in about 27,000 rows.
--        Telangana is at latitude 15.8-19.9 and longitude 77.2-81.3,
--        so if "latitude" > 40 and "longitude" < 40, they are swapped back.
-- FIX-9  Coordinates still outside Telangana after that -> NULL
--        (they are only used for maps, never for the model).
-- FIX-10 Value "Dry" = the well has dried up. It is not 0 and not a
--        normal missing value -> kept as a separate flag is_dry.
-- Dates in this file are written day-month-year (01-07-2021).
-- =====================================================================
CREATE OR REPLACE TABLE STAGING.STG_GW_READING AS
WITH src AS (
  SELECT
    a.district_name,
    TRIM(r.mandal)                             AS mandal,
    TRIM(r.village)                            AS village,
    TRY_TO_DOUBLE(r.latitude_raw)              AS lat_in,
    TRY_TO_DOUBLE(r.longitude_raw)             AS lon_in,
    TRY_TO_DATE(r.reading_date, 'DD-MM-YYYY')  AS month_date,
    TRY_TO_DOUBLE(r.reading_value)             AS depth_m,
    COALESCE(UPPER(TRIM(r.reading_value)) = 'DRY', FALSE) AS is_dry
  FROM RAW.RAW_GROUNDWATER r
  JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district))
  JOIN CORE.DIM_DISTRICT d   ON d.district_name = a.district_name
  WHERE d.has_mgnrega = TRUE
),
fixed AS (
  SELECT *,
    COALESCE(lat_in > 40 AND lon_in < 40, FALSE)                    AS coords_were_swapped,
    IFF(lat_in > 40 AND lon_in < 40, lon_in, lat_in)                AS lat_fix,
    IFF(lat_in > 40 AND lon_in < 40, lat_in, lon_in)                AS lon_fix
  FROM src
)
SELECT
  district_name, mandal, village, month_date, depth_m, is_dry, coords_were_swapped,
  IFF(lat_fix BETWEEN 15.5 AND 20.0 AND lon_fix BETWEEN 77.0 AND 81.5, lat_fix, NULL) AS latitude,
  IFF(lat_fix BETWEEN 15.5 AND 20.0 AND lon_fix BETWEEN 77.0 AND 81.5, lon_fix, NULL) AS longitude
FROM fixed;


-- =====================================================================
-- 3.4 AGRICULTURE (DES yearly)  ->  STAGING.STG_AGRI_DES
-- ---------------------------------------------------------------------
-- DES = Directorate of Economics & Statistics, Ministry of Agriculture.
-- Official crop AREA per district, crop and year (2020-21 .. 2022-23).
-- FIX-11 DES area is in HECTARES, the weekly reports use ACRES
--        -> converted (1 hectare = 2.47105 acres) so both use one unit.
-- Only "area" is used (production / yield units differ per crop).
-- =====================================================================
CREATE OR REPLACE TABLE STAGING.STG_AGRI_DES AS
SELECT
  a.district_name,
  TRIM(r.agri_year)                  AS agri_year,
  TRIM(r.season)                     AS season,
  TRIM(r.crop)                       AS crop,
  TRY_TO_DOUBLE(r.value) * 2.47105   AS area_acres
FROM RAW.RAW_AGRI r
JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(r.district_name))
WHERE r.source = 'DES_MoAFW_APY_official_estimate'
  AND r.measure = 'area';


-- =====================================================================
-- 3.5 AGRICULTURE (weekly reports)  ->  STAGING.STG_AGRI_WEEKLY
-- ---------------------------------------------------------------------
-- Telangana Agriculture Dept "Season & Crop Coverage" report, every week
-- of each sowing season: how many acres are sown so far, compared with
-- the normal for this date and with last year.
-- FIX-12 Apply the 10 report corrections from CORE.AGRI_REPORT_FIXES
--        (wrong/blank dates, a blank season, one duplicate report).
-- FIX-13 Rows named 'SUBTOTAL_GROUP_COL...' are unnamed group totals
--        printed in the PDF, not crops -> removed.
-- FIX-14 The file is "long" (one number per row). We turn it "wide":
--        one row per report x district x crop with 4 number columns.
-- =====================================================================
CREATE OR REPLACE TABLE STAGING.STG_AGRI_WEEKLY AS
WITH src AS (
  SELECT r.*,
    -- report number = the digits at the start of the PDF file name
    TRY_TO_NUMBER(REGEXP_SUBSTR(r.source_file, 'weekly_reports/([0-9]+)_', 1, 1, 'e', 1)) AS file_number
  FROM RAW.RAW_AGRI r
  WHERE r.source = 'Telangana_Agri_Dept_weekly_Season_Crop_Coverage_Report'
    AND r.crop NOT LIKE 'SUBTOTAL_GROUP%'                      -- FIX-13
),
corrected AS (                                                 -- FIX-12
  SELECT
    s.*,
    COALESCE(f.new_report_date, TRY_TO_DATE(s.report_date, 'YYYY-MM-DD')) AS report_date_fixed,
    COALESCE(f.new_agri_year, NULLIF(TRIM(s.agri_year), ''))               AS agri_year_fixed,
    COALESCE(f.new_season,    NULLIF(TRIM(s.season), ''))                  AS season_fixed,
    f.action                                                               AS fix_applied
  FROM src s
  LEFT JOIN CORE.AGRI_REPORT_FIXES f ON f.file_number = s.file_number
  WHERE COALESCE(f.action, '') <> 'DROP'
)
SELECT
  a.district_name,
  c.report_date_fixed   AS report_date,
  c.season_fixed        AS season,
  c.agri_year_fixed     AS agri_year,
  UPPER(TRIM(c.crop))   AS crop,
  MAX(IFF(c.measure = 'current_year_area_sown',         TRY_TO_DOUBLE(c.value), NULL)) AS sown_acres,
  MAX(IFF(c.measure = 'normal_area_as_on_date',         TRY_TO_DOUBLE(c.value), NULL)) AS normal_to_date_acres,
  MAX(IFF(c.measure = 'season_normal_area',             TRY_TO_DOUBLE(c.value), NULL)) AS season_normal_acres,
  MAX(IFF(c.measure = 'last_year_area_sown_as_on_date', TRY_TO_DOUBLE(c.value), NULL)) AS last_year_sown_acres,
  MAX(c.file_number)    AS file_number,
  MAX(c.fix_applied)    AS fix_applied
FROM corrected c
JOIN CORE.DISTRICT_ALIAS a ON a.alias_upper = UPPER(TRIM(c.district_name))
GROUP BY a.district_name, c.report_date_fixed, c.season_fixed, c.agri_year_fixed, UPPER(TRIM(c.crop));


-- Check: rows in each clean table
SELECT 'STG_MGNREGA' AS table_name, COUNT(*) AS rows_ FROM STAGING.STG_MGNREGA
UNION ALL SELECT 'STG_RAINFALL',    COUNT(*) FROM STAGING.STG_RAINFALL
UNION ALL SELECT 'STG_GW_READING',  COUNT(*) FROM STAGING.STG_GW_READING
UNION ALL SELECT 'STG_AGRI_DES',    COUNT(*) FROM STAGING.STG_AGRI_DES
UNION ALL SELECT 'STG_AGRI_WEEKLY', COUNT(*) FROM STAGING.STG_AGRI_WEEKLY;
