-- =====================================================================
-- STEP 5 : THE FINAL MODEL TABLE -> ML.TRAINING_SET
-- =====================================================================
-- WHAT: join all clues into ONE table.
--   One row = one district at the end of one month (feature_month).
--   The question each row answers:
--     "Knowing everything up to the end of this month, will NEXT month
--      (target_month) have unusually high MGNREGA demand?"
--     target_unusual_next = 1 (yes) / 0 (no)
--   This is what makes it an EARLY WARNING: the answer is about the
--   future month, and only past/current information is used.
--
-- SPLIT BY TIME (never random):
--   TRAIN : predicted months Apr 2020 - Mar 2024 (FY 2020-21 .. 2023-24)
--   VALID : predicted months Apr 2024 - Mar 2025 (FY 2024-25)
--   TEST  : predicted months Apr 2025 - Mar 2026 (FY 2025-26) = final exam
--   A random split would let the model learn from 2025 and be tested
--   on 2023 - that is "seeing the future", so results would look
--   better than they really are.
--
-- IMPORTANT: Colab uses EVERY column except district_name,
-- feature_month, target_month, split and the target as a clue. So
-- this table must contain only clues; helper numbers (actual next-month
-- demand etc.) go to a separate table ML.TARGET_DETAILS.
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

CREATE OR REPLACE TABLE ML.TRAINING_SET AS
WITH cfg AS (SELECT * FROM CORE.PIPELINE_CONFIG),
with_target AS (
  -- LEAD(x, 1) = value of x one month LATER (same district) = the answer
  SELECT f.*,
    ADD_MONTHS(f.month_date, 1)                                                            AS target_month,
    LEAD(f.month_date, 1)      OVER (PARTITION BY f.district_name ORDER BY f.month_date) AS next_row_month,
    LEAD(f.is_unusual_high, 1) OVER (PARTITION BY f.district_name ORDER BY f.month_date) AS target_unusual_next
  FROM FEATURES.MGNREGA_FEATURES f
)
SELECT
  -- ---------- who / when ----------
  t.district_name,
  t.month_date                                       AS feature_month,
  t.target_month,
  CASE WHEN t.target_month < cfg.valid_start THEN 'TRAIN'
       WHEN t.target_month < cfg.test_start  THEN 'VALID'
       ELSE 'TEST' END                               AS split,

  -- ---------- the answer the model must learn ----------
  t.target_unusual_next,

  -- ---------- calendar of the predicted month (known in advance) ----------
  MONTH(t.target_month)                              AS target_cal_month,
  CASE WHEN MONTH(t.target_month) IN (3, 4, 5)        THEN 'SUMMER_LEAN'   -- no farm work, peak MGNREGA
       WHEN MONTH(t.target_month) IN (6, 7, 8, 9, 10) THEN 'KHARIF'        -- monsoon crop season
       ELSE 'RABI' END                               AS target_season,     -- winter crop season
  nb.normal_log_demand                               AS target_month_normal_log_demand,

  -- ---------- demand clues (up to feature_month) ----------
  t.log_demand,
  t.log_demand_lag1,
  t.log_demand_lag2,
  t.log_demand_lag12,
  t.log_change_1m,
  t.log_change_12m,
  t.demand_robust_z,
  t.demand_robust_z_lag1,
  -- NEW clue: today's level compared with NEXT month's normal.
  -- If demand is already above what is normal for next month, an
  -- unusual next month is more likely.
  (t.log_demand - nb.normal_log_demand) / bl.normal_spread AS demand_gap_to_next_normal,
  t.is_unusual_high                                  AS unusual_this_month,
  t.unusual_count_last3,

  -- ---------- rainfall clues (feature_month) ----------
  r.rainfall_mm,
  r.rain_dev_mm,
  r.rain_dev_mm_lag1,
  r.rain_anom_pct_cap,
  r.rain_3m_ratio,

  -- ---------- groundwater clues (feature_month) ----------
  g.gw_depth_m,
  g.gw_dev_vs_normal_m,
  g.gw_change_1m,
  g.gw_change_12m,
  g.gw_share_dry,
  g.gw_is_filled,

  -- ---------- agriculture: district crop mix ----------
  cm.agri_crop6_area_acres,
  cm.agri_share_paddy,
  cm.agri_share_cotton,
  cm.agri_share_maize,
  cm.agri_share_redgram,
  cm.agri_share_groundnut,
  cm.agri_share_soyabean,

  -- ---------- agriculture: sowing progress (as of feature_month) ----------
  s.agri_sown_vs_normal_to_date,
  s.agri_sown_pct_season_normal,
  s.agri_sown_vs_last_year,
  s.agri_paddy_vs_normal_to_date,
  s.agri_cotton_vs_normal_to_date,
  s.agri_maize_vs_normal_to_date,
  s.agri_redgram_vs_normal_to_date,
  s.agri_is_kharif_report,
  s.agri_report_age_days

FROM with_target t
CROSS JOIN cfg
LEFT JOIN FEATURES.MGNREGA_BASELINE nb ON nb.district_name = t.district_name AND nb.month_date = t.target_month
LEFT JOIN FEATURES.MGNREGA_BASELINE bl ON bl.district_name = t.district_name AND bl.month_date = t.month_date
LEFT JOIN FEATURES.RAIN_FEATURES    r  ON r.district_name  = t.district_name AND r.month_date  = t.month_date
LEFT JOIN FEATURES.GW_FEATURES      g  ON g.district_name  = t.district_name AND g.month_date  = t.month_date
LEFT JOIN FEATURES.AGRI_CROP_MIX    cm ON cm.district_name = t.district_name
LEFT JOIN FEATURES.AGRI_SOWING      s  ON s.district_name  = t.district_name AND s.month_date  = t.month_date
-- keep a row only if next month's answer is known and really is the next month
-- (drops Mar 2026, whose next month is not in the data, and Medchal's
--  10 unreported months from June 2025)
WHERE t.target_unusual_next IS NOT NULL
  AND t.next_row_month = t.target_month;


-- =====================================================================
-- Helper table for the dashboard and for checking results:
-- the ACTUAL numbers of each predicted month.
-- !! Never give these columns to the model - that would be cheating !!
-- =====================================================================
CREATE OR REPLACE TABLE ML.TARGET_DETAILS AS
SELECT
  district_name,
  month_date                 AS target_month,
  households_demanding_work  AS actual_households,
  normal_households,
  robust_z                   AS actual_robust_z,
  is_unusual_high
FROM FEATURES.MGNREGA_BASELINE;


-- Look at the result: rows and unusual months per split and per year
SELECT split, COUNT(*) AS rows_, SUM(target_unusual_next) AS unusual,
       ROUND(AVG(target_unusual_next) * 100, 1) AS unusual_pct
FROM ML.TRAINING_SET
GROUP BY split
ORDER BY MIN(target_month);

SELECT IFF(MONTH(target_month) >= 4, YEAR(target_month), YEAR(target_month) - 1) AS fy_start_year,
       COUNT(*) AS rows_, SUM(target_unusual_next) AS unusual
FROM ML.TRAINING_SET
GROUP BY 1 ORDER BY 1;

-- =====================================================================
-- Download for Colab: run the next line, then click the download
-- button on the result and choose CSV.
-- =====================================================================
SELECT * FROM ML.TRAINING_SET ORDER BY district_name, feature_month;
