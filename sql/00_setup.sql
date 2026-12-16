-- =====================================================================
-- STEP 0 : SETUP  (run once)
-- =====================================================================
-- WHAT WE ARE BUILDING
--   A "data pipeline": a fixed list of steps that turns 4 messy original
--   files into ONE clean table that a machine-learning model can learn from.
--
--   Original files (as downloaded)            Final table
--   -----------------------------             -----------
--   MGNREGA work demand  (monthly)   \
--   Rainfall             (monthly)    \  -->  ML.TRAINING_SET
--   Groundwater levels   (wells)      /       one row = one district, one month
--   Agriculture sowing   (weekly)    /        + "will NEXT month be unusual?"
--
-- WHY SNOWFLAKE?
--   * It keeps every step as SQL, so anyone can re-run it and get the
--     same answer (reproducible research).
--   * Raw data is never edited: every fix is written down as a query,
--     so we can show the examiner exactly what was changed and why.
--
-- HOW THE DATABASE IS ORGANISED (5 "folders" = schemas)
--   RAW      -> the files exactly as uploaded. Never changed.
--   CORE     -> small reference tables we type in ourselves
--               (district list, spelling fixes, settings, report fixes)
--   STAGING  -> cleaned copy of each file (fixed names, dates, numbers)
--   FEATURES -> calculated "clues" (normal level, lags, rain deficit ...)
--   ML       -> the final model table + quality report
--
-- This is a NEW database (MGNREGA_EWS_FINAL). It does not touch any
-- older database in the account.
-- =====================================================================

-- Use the admin role so we are allowed to create a warehouse and database.
USE ROLE ACCOUNTADMIN;

-- A "warehouse" is the computer that runs our queries.
-- XSMALL = smallest/cheapest. AUTO_SUSPEND = 60 -> it switches itself off
-- after 60 seconds of no work, so free-trial credits are not wasted.
CREATE WAREHOUSE IF NOT EXISTS EWS_FINAL_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE EWS_FINAL_WH;

-- One database for the whole project.
CREATE DATABASE IF NOT EXISTS MGNREGA_EWS_FINAL;
USE DATABASE MGNREGA_EWS_FINAL;

-- The 5 schemas (folders) described above.
CREATE SCHEMA IF NOT EXISTS RAW;
CREATE SCHEMA IF NOT EXISTS CORE;
CREATE SCHEMA IF NOT EXISTS STAGING;
CREATE SCHEMA IF NOT EXISTS FEATURES;
CREATE SCHEMA IF NOT EXISTS ML;

-- A "file format" tells Snowflake how to read our CSV files:
--   SKIP_HEADER = 1            first line is column names, not data
--   FIELD_OPTIONALLY_ENCLOSED  text inside "..." may contain commas
--   ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE
--                              the groundwater file has 9 empty junk
--                              columns at the end; we just ignore them
--   NULL_IF                    these texts mean "no value"
CREATE OR REPLACE FILE FORMAT RAW.CSV_FMT
  TYPE = CSV
  SKIP_HEADER = 1
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE
  TRIM_SPACE = TRUE
  EMPTY_FIELD_AS_NULL = TRUE
  NULL_IF = ('', 'NULL', 'NaN', 'nan')
  ENCODING = 'UTF8';

-- A "stage" is an upload folder inside Snowflake.
CREATE OR REPLACE STAGE RAW.UPLOAD_STAGE
  FILE_FORMAT = RAW.CSV_FMT;

-- Check: which account / database / warehouse are we in?
SELECT CURRENT_ACCOUNT() AS account, CURRENT_DATABASE() AS database_now, CURRENT_WAREHOUSE() AS warehouse_now;

-- ---------------------------------------------------------------------
-- NEXT (by hand, in the Snowsight website):
--   Data (left menu) -> Databases -> MGNREGA_EWS_FINAL -> RAW -> Stages
--   -> UPLOAD_STAGE -> "+ Files" -> upload the 4 files from the folder
--   "upload_these_4_files". Then run 01_load_raw.sql.
-- ---------------------------------------------------------------------
