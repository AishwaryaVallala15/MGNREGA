-- =====================================================================
-- STEP 2 : REFERENCE TABLES (small tables we type in ourselves)
-- =====================================================================
-- WHAT: 4 small "look-up" tables that the cleaning steps use:
--   2.1 DIM_DISTRICT       the official list of 32 rural districts
--   2.2 DISTRICT_ALIAS     every spelling found in the files -> official name
--   2.3 PIPELINE_CONFIG    all dates and thresholds in ONE place
--   2.4 AGRI_REPORT_FIXES  errors we found in individual agriculture reports
-- WHY : the 4 government files were made by different departments, so
--       the same district is spelled differently (e.g. "Jangoan",
--       "JANGAON", "Jangaon"). If names don't match, joins silently lose
--       rows. Keeping fixes in tables (not hidden inside code) makes every
--       correction visible and easy to explain.
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

-- ---------------------------------------------------------------------
-- 2.1 Official district list
--   The MGNREGA spelling is used as the official one (MGNREGA is our
--   main data). Hyderabad is fully urban and has NO MGNREGA, so it is
--   marked has_mgnrega = FALSE and dropped from every file.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CORE.DIM_DISTRICT (
  district_name VARCHAR,
  has_mgnrega   BOOLEAN
);

INSERT INTO CORE.DIM_DISTRICT (district_name, has_mgnrega) VALUES
  ('Adilabad', TRUE), ('Bhadradri Kothagudem', TRUE), ('Hanumakonda', TRUE),
  ('Jagtial', TRUE), ('Jangaon', TRUE), ('Jayashanker Bhopalapally', TRUE),
  ('Jogulamba Gadwal', TRUE), ('Kamareddy', TRUE), ('Karimnagar', TRUE),
  ('Khammam', TRUE), ('Kumram Bheem(Asifabad)', TRUE), ('Mahabubabad', TRUE),
  ('Mahabubnagar', TRUE), ('Mancherial', TRUE), ('Medak', TRUE),
  ('Medchal', TRUE), ('Mulugu', TRUE), ('Nagarkurnool', TRUE),
  ('Nalgonda', TRUE), ('Narayanpet', TRUE), ('Nirmal', TRUE),
  ('Nizamabad', TRUE), ('Peddapalli', TRUE), ('Rajanna Sirsilla', TRUE),
  ('Rangareddy', TRUE), ('Sangareddy', TRUE), ('Siddipet', TRUE),
  ('Suryapet', TRUE), ('Vikarabad', TRUE), ('Wanaparthy', TRUE),
  ('Warangal', TRUE), ('Yadadri Bhuvanagiri', TRUE),
  ('Hyderabad', FALSE);

-- ---------------------------------------------------------------------
-- 2.2 Spelling list (alias)
--   We compare names in UPPER CASE, so "Nizamabad" = "NIZAMABAD".
--   First, every official name points to itself ...
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CORE.DISTRICT_ALIAS (
  alias_upper   VARCHAR,   -- spelling as found in a file, in capitals
  district_name VARCHAR,   -- official name
  note          VARCHAR    -- where the spelling comes from
);

INSERT INTO CORE.DISTRICT_ALIAS (alias_upper, district_name, note)
SELECT UPPER(district_name), district_name, 'official name' FROM CORE.DIM_DISTRICT;

-- ... then the spellings that are different.
INSERT INTO CORE.DISTRICT_ALIAS (alias_upper, district_name, note) VALUES
  -- rainfall file
  ('JANGOAN',                 'Jangaon',                  'rainfall spelling'),
  ('JAYASHANKAR BHUPALPALLY', 'Jayashanker Bhopalapally', 'rainfall spelling'),
  ('KUMURAMBHEEM ASIFABAD',   'Kumram Bheem(Asifabad)',   'rainfall spelling'),
  ('MEDCHAL MALKAJGIRI',      'Medchal',                  'rainfall spelling'),
  ('RAJANNA SIRCILLA',        'Rajanna Sirsilla',         'rainfall spelling'),
  ('WARANGAL URBAN',          'Hanumakonda',              'old name, renamed in 2021'),
  ('WARANGAL RURAL',          'Warangal',                 'old name, renamed in 2021'),
  -- groundwater file
  ('BHADRADRI',               'Bhadradri Kothagudem',     'groundwater short name'),
  ('BHUPALPALLY',             'Jayashanker Bhopalapally', 'groundwater short name'),
  ('JAGITYAL',                'Jagtial',                  'groundwater spelling'),
  ('JOGULAMBA(GADWAL)',       'Jogulamba Gadwal',         'groundwater spelling'),
  ('KUMURAM BHEEM',           'Kumram Bheem(Asifabad)',   'groundwater short name'),
  ('PEDDAPALLY',              'Peddapalli',               'groundwater spelling'),
  ('SIRCILLA',                'Rajanna Sirsilla',         'groundwater short name'),
  ('YADADRI',                 'Yadadri Bhuvanagiri',      'groundwater short name');

-- ---------------------------------------------------------------------
-- 2.3 Settings (one row). Every date and threshold lives here, so a
--     change is made once and the whole pipeline follows.
--
--   baseline_start / baseline_end : the months used to learn what is
--       "normal" demand. ONLY the training years (Apr 2020 - Mar 2024),
--       so the 2024-25 and 2025-26 test years never influence "normal".
--   valid_start : first predicted month of the validation year 2024-25
--   test_start  : first predicted month of the final test year 2025-26
--   unusual_z_threshold : a month is "unusually high" when its robust
--       z-score is above 2 (= far above what is normal for that district
--       and month; about 1 in 20 months).
--   min_spread  : smallest allowed "normal wobble" (on the log scale),
--       so a district that hardly ever changes cannot make tiny rises
--       look huge (this is exactly what broke the other pipeline).
--   rain_pct_cap : rainfall % above normal is capped at +300 %, because
--       in dry months the normal is 1-2 mm and the % explodes (+2,825 %).
--   agri_max_age_days : a weekly crop report older than this is too old
--       to describe the current month, so it is not used.
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CORE.PIPELINE_CONFIG (
  baseline_start      DATE,
  baseline_end        DATE,
  valid_start         DATE,
  test_start          DATE,
  unusual_z_threshold FLOAT,
  min_spread          FLOAT,
  rain_pct_cap        FLOAT,
  agri_max_age_days   INTEGER
);

INSERT INTO CORE.PIPELINE_CONFIG VALUES
  ('2020-04-01', '2024-03-01', '2024-04-01', '2025-04-01', 2.0, 0.05, 300.0, 100);

-- ---------------------------------------------------------------------
-- 2.4 Agriculture report corrections
--   The weekly crop reports were read from 268 PDF files. Checking them
--   one by one (each report must fit between the week before and after,
--   and sown area only grows during a season) showed 10 faulty reports.
--   Each report is identified by the number at the start of its PDF
--   file name, e.g. raw/weekly_reports/1105_Yasangi_...pdf -> 1105.
--
--   action = 'REDATE' : wrong or missing date -> use new_report_date
--   action = 'SEASON' : missing season        -> use new_season
--   action = 'DROP'   : exact duplicate of another week -> remove
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE CORE.AGRI_REPORT_FIXES (
  file_number     INTEGER,
  action          VARCHAR,
  new_report_date DATE,
  new_agri_year   VARCHAR,
  new_season      VARCHAR,
  reason          VARCHAR
);

INSERT INTO CORE.AGRI_REPORT_FIXES VALUES
  (1105, 'REDATE', '2022-02-16', '2021-22', NULL, 'date blank in file; taken from the PDF name (16-02-2022)'),
  (1106, 'REDATE', '2022-02-23', '2021-22', NULL, 'date blank in file; taken from the PDF name (23-02-2022)'),
  (1159, 'REDATE', '2022-12-07', '2022-23', NULL, 'date blank; PDF name says 07-12-202 (cut off), Yasangi 2022-23 -> 07-12-2022'),
  (1097, 'REDATE', '2022-01-19', '2021-22', NULL, 'year typo: Yasangi 2021-22 report printed as 19-01-2021'),
  (1098, 'REDATE', '2022-01-27', '2021-22', NULL, 'year typo: Yasangi 2021-22 report printed as 27-01-2021'),
  (1183, 'REDATE', '2023-03-15', '2022-23', NULL, 'year typo: Yasangi 2022-23 report printed as 15-03-2022'),
  (1263, 'REDATE', '2024-02-07', '2023-24', NULL, 'year typo: Yasangi 2023-24 report printed as 07-02-2023'),
  (1032, 'REDATE', '2021-09-29', '2021-22', NULL, 'month typo: end-of-season Kharif totals (12.97 M acres) printed as 29-06-2021'),
  (550,  'SEASON', NULL,         NULL,      'Kharif', 'season blank; PDF name says Vanakalam (= Kharif)'),
  (1093, 'DROP',   NULL,         NULL,      NULL, 'same numbers as the 29-12-2021 report (1094) but dated 22-12-2021; report 1087 is the real 22-12-2021');

-- Check: 33 districts (32 + Hyderabad), 48 spellings, 1 settings row, 10 fixes
SELECT (SELECT COUNT(*) FROM CORE.DIM_DISTRICT)      AS districts,
       (SELECT COUNT(*) FROM CORE.DISTRICT_ALIAS)    AS spellings,
       (SELECT COUNT(*) FROM CORE.PIPELINE_CONFIG)   AS settings_rows,
       (SELECT COUNT(*) FROM CORE.AGRI_REPORT_FIXES) AS agri_fixes;
