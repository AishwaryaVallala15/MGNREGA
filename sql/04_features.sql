-- =====================================================================
-- STEP 4 : BUILD THE "CLUES" (FEATURES)  (STAGING -> FEATURES)
-- =====================================================================
-- WHAT: turn clean numbers into clues a model can use, e.g.
--       "demand this month compared with normal", "rain deficit in the
--       last 3 months", "groundwater deeper than usual".
-- WHY : a raw number like "45,000 households" means nothing on its own:
--       in a big district in May it is normal, in a small district in
--       September it is a crisis. Clues are always "compared with what
--       is normal for this district at this time of year".
--
-- RULE AGAINST CHEATING (data leakage): every clue for month t uses
-- only information available by the end of month t. The thing we
-- predict is month t+1.
-- =====================================================================
USE DATABASE MGNREGA_EWS_FINAL;
USE WAREHOUSE EWS_FINAL_WH;

-- =====================================================================
-- 4.1 What is NORMAL demand? -> FEATURES.MGNREGA_BASELINE
-- ---------------------------------------------------------------------
-- Idea in plain words:
--   (a) Work on a LOG scale: log(1 + households). On a log scale a rise
--       from 10,000 to 20,000 counts the same as 1,000 to 2,000
--       (both = doubled), so big and small districts are judged fairly.
--   (b) NORMAL level = the MEDIAN log-demand of that district in that
--       calendar month (e.g. Nalgonda in May) over the training years
--       Apr 2020 - Mar 2024. Median, not average, so one crazy year
--       (COVID 2020) cannot drag "normal" up.
--   (c) NORMAL WOBBLE (spread) = how far a district usually moves away
--       from its normal: robust MAD = 1.4826 x median(|actual - normal|),
--       pooled over ALL ~48 training months of the district (so it is
--       stable), with a minimum of 0.05 (so it can never be ~0).
--   (d) ROBUST Z-SCORE = (actual - normal) / wobble
--       z = 0  : exactly normal
--       z = 2  : far above normal -> "UNUSUALLY HIGH"
--
-- Why not compare only with the same month in earlier years (the
-- other pipeline's method)? With 2-5 earlier values the wobble is
-- often tiny, so normal rises got z-scores up to 92 and 14 % of all
-- months were called "unusual". Pooling 48 months fixes that.
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.MGNREGA_BASELINE AS
WITH cfg AS (SELECT * FROM CORE.PIPELINE_CONFIG),
m AS (
  SELECT district_name, month_date, cal_month, households_demanding_work,
         LN(1 + households_demanding_work) AS log_demand        -- (a)
  FROM STAGING.STG_MGNREGA
),
normal_level AS (                                               -- (b)
  SELECT m.district_name, m.cal_month, MEDIAN(m.log_demand) AS normal_log_demand
  FROM m CROSS JOIN cfg
  WHERE m.month_date BETWEEN cfg.baseline_start AND cfg.baseline_end
    AND m.log_demand IS NOT NULL
  GROUP BY m.district_name, m.cal_month
),
with_normal AS (
  SELECT m.*, n.normal_log_demand, m.log_demand - n.normal_log_demand AS residual
  FROM m
  LEFT JOIN normal_level n ON n.district_name = m.district_name AND n.cal_month = m.cal_month
),
wobble AS (                                                     -- (c)
  SELECT w.district_name,
         GREATEST(1.4826 * MEDIAN(ABS(w.residual)), MAX(cfg.min_spread)) AS normal_spread
  FROM with_normal w CROSS JOIN cfg
  WHERE w.month_date BETWEEN cfg.baseline_start AND cfg.baseline_end
    AND w.residual IS NOT NULL
  GROUP BY w.district_name
)
SELECT
  w.district_name,
  w.month_date,
  w.cal_month,
  w.households_demanding_work,
  w.log_demand,
  w.normal_log_demand,
  ROUND(EXP(w.normal_log_demand) - 1)                  AS normal_households,   -- normal, back in households
  s.normal_spread,
  w.residual / s.normal_spread                         AS robust_z,             -- (d)
  CASE WHEN w.log_demand IS NULL THEN NULL
       WHEN w.residual / s.normal_spread > cfg.unusual_z_threshold THEN 1
       ELSE 0 END                                      AS is_unusual_high
FROM with_normal w
JOIN wobble s ON s.district_name = w.district_name
CROSS JOIN cfg;


-- =====================================================================
-- 4.2 Demand clues -> FEATURES.MGNREGA_FEATURES
-- ---------------------------------------------------------------------
-- LAG(x, 1) = value of x one month earlier (same district).
--   log_demand_lag1 / lag2 / lag12 : demand 1, 2 and 12 months ago
--   log_change_1m   : change since last month  (momentum)
--   log_change_12m  : change since same month last year
--   demand_robust_z : how unusual this month is (from 4.1)
--   demand_robust_z_lag1 : how unusual last month was
--   unusual_count_last3  : how many of the last 3 months were unusual
--                          (unusual demand tends to come in waves)
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.MGNREGA_FEATURES AS
SELECT
  b.district_name,
  b.month_date,
  b.households_demanding_work,
  b.log_demand,
  b.robust_z                                                                          AS demand_robust_z,
  b.is_unusual_high,
  LAG(b.log_demand, 1)  OVER (PARTITION BY b.district_name ORDER BY b.month_date)    AS log_demand_lag1,
  LAG(b.log_demand, 2)  OVER (PARTITION BY b.district_name ORDER BY b.month_date)    AS log_demand_lag2,
  LAG(b.log_demand, 12) OVER (PARTITION BY b.district_name ORDER BY b.month_date)    AS log_demand_lag12,
  b.log_demand - LAG(b.log_demand, 1)  OVER (PARTITION BY b.district_name ORDER BY b.month_date) AS log_change_1m,
  b.log_demand - LAG(b.log_demand, 12) OVER (PARTITION BY b.district_name ORDER BY b.month_date) AS log_change_12m,
  LAG(b.robust_z, 1)    OVER (PARTITION BY b.district_name ORDER BY b.month_date)    AS demand_robust_z_lag1,
  SUM(b.is_unusual_high) OVER (PARTITION BY b.district_name ORDER BY b.month_date
                               ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)            AS unusual_count_last3
FROM FEATURES.MGNREGA_BASELINE b;


-- =====================================================================
-- 4.3 Rainfall clues -> FEATURES.RAIN_FEATURES
-- ---------------------------------------------------------------------
--   rain_dev_mm       : actual - normal rainfall (mm). Negative = deficit.
--   rain_anom_pct_cap : % above/below normal, kept between -100 and +300
--                       (dry-month normals of 1-2 mm make % explode)
--   rain_3m_ratio     : last 3 months rain / last 3 months normal
--                       (1.0 = normal, 0.6 = 40 % short). Crops and farm
--                       work depend on the season, not one month.
--   rain_dev_mm_lag1  : last month's deviation
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.RAIN_FEATURES AS
WITH cfg AS (SELECT * FROM CORE.PIPELINE_CONFIG),
r AS (
  SELECT s.*,
    s.rainfall_mm - s.rainfall_normal_mm                                   AS rain_dev_mm,
    IFF(s.rainfall_normal_mm > 0,
        (s.rainfall_mm - s.rainfall_normal_mm) / s.rainfall_normal_mm * 100, NULL) AS rain_pct,
    SUM(s.rainfall_mm)        OVER (PARTITION BY s.district_name ORDER BY s.month_date
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rain_3m_mm,
    SUM(s.rainfall_normal_mm) OVER (PARTITION BY s.district_name ORDER BY s.month_date
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rain_3m_normal_mm,
    COUNT(s.rainfall_mm)      OVER (PARTITION BY s.district_name ORDER BY s.month_date
                                    ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS rain_3m_months
  FROM STAGING.STG_RAINFALL s
)
SELECT
  r.district_name,
  r.month_date,
  r.rainfall_mm,
  r.rain_dev_mm,
  LEAST(GREATEST(r.rain_pct, -100), cfg.rain_pct_cap)                       AS rain_anom_pct_cap,
  IFF(r.rain_3m_months = 3 AND r.rain_3m_normal_mm > 0,
      r.rain_3m_mm / r.rain_3m_normal_mm, NULL)                             AS rain_3m_ratio,
  LAG(r.rain_dev_mm, 1) OVER (PARTITION BY r.district_name ORDER BY r.month_date) AS rain_dev_mm_lag1
FROM r CROSS JOIN cfg;


-- =====================================================================
-- 4.4 Groundwater clues -> FEATURES.GW_FEATURES
-- ---------------------------------------------------------------------
-- Wells cannot be followed one by one (names change, 1,200 -> 1,700
-- wells over time), so we use the district MEDIAN depth each month.
--   * July 2021 is missing for every well -> filled with the average of
--     June and August 2021 (flag gw_is_filled = 1).
--   * Apr-Dec 2020: no groundwater data exists -> stays empty (NULL).
--   gw_depth_m         : median depth to water (m)
--   gw_dev_vs_normal_m : depth - normal depth for this calendar month
--                        (normal from training years only).
--                        Positive = deeper = drier than usual.
--   gw_change_1m / 12m : change since last month / same month last year
--   gw_share_dry       : share of wells that were completely dry
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.GW_FEATURES AS
WITH cfg AS (SELECT * FROM CORE.PIPELINE_CONFIG),
calendar AS (                       -- every district x month we need
  SELECT DISTINCT district_name, month_date FROM STAGING.STG_RAINFALL
),
monthly AS (
  SELECT district_name, month_date,
         MEDIAN(depth_m)                        AS depth_median_m,
         COUNT(depth_m)                         AS wells_with_value,
         SUM(IFF(is_dry, 1, 0))                 AS wells_dry
  FROM STAGING.STG_GW_READING
  GROUP BY district_name, month_date
),
first_month AS (SELECT MIN(month_date) AS first_gw_month FROM monthly),
joined AS (
  SELECT c.district_name, c.month_date, m.depth_median_m, m.wells_with_value, m.wells_dry,
         LAG(m.depth_median_m)  OVER (PARTITION BY c.district_name ORDER BY c.month_date) AS prev_depth,
         LEAD(m.depth_median_m) OVER (PARTITION BY c.district_name ORDER BY c.month_date) AS next_depth
  FROM calendar c
  LEFT JOIN monthly m ON m.district_name = c.district_name AND m.month_date = c.month_date
),
filled AS (                         -- fill a single missing month between two known months
  SELECT j.district_name, j.month_date, j.wells_with_value, j.wells_dry,
    IFF(j.depth_median_m IS NULL AND j.month_date > f.first_gw_month
        AND j.prev_depth IS NOT NULL AND j.next_depth IS NOT NULL,
        (j.prev_depth + j.next_depth) / 2, j.depth_median_m)            AS gw_depth_m,
    IFF(j.depth_median_m IS NULL AND j.month_date > f.first_gw_month
        AND j.prev_depth IS NOT NULL AND j.next_depth IS NOT NULL, 1, 0) AS gw_is_filled
  FROM joined j CROSS JOIN first_month f
),
gw_normal AS (                      -- normal depth per district & calendar month (training years)
  SELECT f.district_name, MONTH(f.month_date) AS cal_month, MEDIAN(f.gw_depth_m) AS normal_depth_m
  FROM filled f CROSS JOIN cfg
  WHERE f.month_date BETWEEN cfg.baseline_start AND cfg.baseline_end
    AND f.gw_depth_m IS NOT NULL
  GROUP BY f.district_name, MONTH(f.month_date)
)
SELECT
  f.district_name,
  f.month_date,
  f.gw_depth_m,
  f.gw_is_filled,
  f.gw_depth_m - n.normal_depth_m                                                          AS gw_dev_vs_normal_m,
  f.gw_depth_m - LAG(f.gw_depth_m, 1)  OVER (PARTITION BY f.district_name ORDER BY f.month_date) AS gw_change_1m,
  f.gw_depth_m - LAG(f.gw_depth_m, 12) OVER (PARTITION BY f.district_name ORDER BY f.month_date) AS gw_change_12m,
  IFF(f.wells_with_value + f.wells_dry > 0, f.wells_dry / (f.wells_with_value + f.wells_dry), NULL) AS gw_share_dry
FROM filled f
LEFT JOIN gw_normal n ON n.district_name = f.district_name AND n.cal_month = MONTH(f.month_date);


-- =====================================================================
-- 4.5 Crop mix of each district -> FEATURES.AGRI_CROP_MIX
-- ---------------------------------------------------------------------
-- What share of a district's main-crop area is paddy, cotton, maize ...
-- A cotton district and a paddy district have different farm-job
-- calendars, so the same month can mean different things.
-- These describe the DISTRICT (they do not change month to month).
-- Average of the 3 official DES years 2020-21 .. 2022-23 (all inside
-- the training period), so one odd year does not decide the mix.
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.AGRI_CROP_MIX AS
WITH per_year AS (
  SELECT district_name, agri_year,
    SUM(IFF(crop = 'Rice',         area_acres, 0)) AS paddy,
    SUM(IFF(crop = 'Cotton(lint)', area_acres, 0)) AS cotton,
    SUM(IFF(crop = 'Maize',        area_acres, 0)) AS maize,
    SUM(IFF(crop = 'Arhar/Tur',    area_acres, 0)) AS redgram,
    SUM(IFF(crop = 'Groundnut',    area_acres, 0)) AS groundnut,
    SUM(IFF(crop = 'Soyabean',     area_acres, 0)) AS soyabean
  FROM STAGING.STG_AGRI_DES
  GROUP BY district_name, agri_year
),
avg3 AS (
  SELECT district_name,
    AVG(paddy) AS paddy, AVG(cotton) AS cotton, AVG(maize) AS maize,
    AVG(redgram) AS redgram, AVG(groundnut) AS groundnut, AVG(soyabean) AS soyabean
  FROM per_year
  GROUP BY district_name
),
t AS (
  SELECT *, paddy + cotton + maize + redgram + groundnut + soyabean AS crop6 FROM avg3
)
SELECT
  district_name,
  crop6                         AS agri_crop6_area_acres,
  paddy     / NULLIF(crop6, 0)  AS agri_share_paddy,
  cotton    / NULLIF(crop6, 0)  AS agri_share_cotton,
  maize     / NULLIF(crop6, 0)  AS agri_share_maize,
  redgram   / NULLIF(crop6, 0)  AS agri_share_redgram,
  groundnut / NULLIF(crop6, 0)  AS agri_share_groundnut,
  soyabean  / NULLIF(crop6, 0)  AS agri_share_soyabean
FROM t;


-- =====================================================================
-- 4.6 Sowing progress each month -> FEATURES.AGRI_SOWING
-- ---------------------------------------------------------------------
-- From the weekly reports: is sowing ahead of or behind normal?
-- Less sowing = less farm work = more people may ask for MGNREGA work.
--
-- "AS-OF" RULE (no future information):
--   for month t, use the LATEST report dated on or before the last day
--   of month t, and at most 100 days old. Between seasons, the last
--   report of the season is carried forward (that is what an officer
--   would know), but never for more than 100 days, and never a report
--   from a different year.
-- All clues are ratios: 1.0 = normal, 0.8 = 20 % behind normal.
-- A ratio is left empty when the normal is tiny (start of a season),
-- because dividing by almost zero gives meaningless numbers.
-- =====================================================================
CREATE OR REPLACE TABLE FEATURES.AGRI_SOWING AS
WITH cfg AS (SELECT * FROM CORE.PIPELINE_CONFIG),
months AS (
  SELECT DISTINCT district_name, month_date FROM STAGING.STG_MGNREGA
),
report AS (           -- one row per district x report, crops side by side
  SELECT district_name, report_date, season,
    MAX(IFF(crop = 'TOTAL ALL CROPS', sown_acres,           NULL)) AS tot_sown,
    MAX(IFF(crop = 'TOTAL ALL CROPS', normal_to_date_acres, NULL)) AS tot_normal_to_date,
    MAX(IFF(crop = 'TOTAL ALL CROPS', season_normal_acres,  NULL)) AS tot_season_normal,
    MAX(IFF(crop = 'TOTAL ALL CROPS', last_year_sown_acres, NULL)) AS tot_last_year,
    MAX(IFF(crop = 'PADDY',   sown_acres,           NULL)) AS paddy_sown,
    MAX(IFF(crop = 'PADDY',   normal_to_date_acres, NULL)) AS paddy_normal,
    MAX(IFF(crop = 'COTTON',  sown_acres,           NULL)) AS cotton_sown,
    MAX(IFF(crop = 'COTTON',  normal_to_date_acres, NULL)) AS cotton_normal,
    MAX(IFF(crop = 'MAIZE',   sown_acres,           NULL)) AS maize_sown,
    MAX(IFF(crop = 'MAIZE',   normal_to_date_acres, NULL)) AS maize_normal,
    MAX(IFF(crop = 'REDGRAM', sown_acres,           NULL)) AS redgram_sown,
    MAX(IFF(crop = 'REDGRAM', normal_to_date_acres, NULL)) AS redgram_normal
  FROM STAGING.STG_AGRI_WEEKLY
  GROUP BY district_name, report_date, season
),
latest AS (           -- the as-of rule
  SELECT m.district_name, m.month_date, r.report_date, r.season,
         r.tot_sown, r.tot_normal_to_date, r.tot_season_normal, r.tot_last_year,
         r.paddy_sown, r.paddy_normal, r.cotton_sown, r.cotton_normal,
         r.maize_sown, r.maize_normal, r.redgram_sown, r.redgram_normal
  FROM months m CROSS JOIN cfg
  JOIN report r
    ON  r.district_name = m.district_name
    AND r.report_date <= LAST_DAY(m.month_date)
    AND r.report_date >  DATEADD(day, -cfg.agri_max_age_days, LAST_DAY(m.month_date))
  QUALIFY ROW_NUMBER() OVER (PARTITION BY m.district_name, m.month_date
                             ORDER BY r.report_date DESC, r.season) = 1
)
SELECT
  district_name,
  month_date,
  report_date                                                    AS agri_report_date,
  DATEDIFF(day, report_date, LAST_DAY(month_date))               AS agri_report_age_days,
  IFF(season = 'Kharif', 1, 0)                                   AS agri_is_kharif_report,
  IFF(tot_normal_to_date >= 1000, tot_sown / tot_normal_to_date, NULL) AS agri_sown_vs_normal_to_date,
  IFF(tot_season_normal  >= 1000, tot_sown / tot_season_normal,  NULL) AS agri_sown_pct_season_normal,
  IFF(tot_last_year      >= 1000, tot_sown / tot_last_year,      NULL) AS agri_sown_vs_last_year,
  IFF(paddy_normal   >= 100, paddy_sown   / paddy_normal,   NULL) AS agri_paddy_vs_normal_to_date,
  IFF(cotton_normal  >= 100, cotton_sown  / cotton_normal,  NULL) AS agri_cotton_vs_normal_to_date,
  IFF(maize_normal   >= 100, maize_sown   / maize_normal,   NULL) AS agri_maize_vs_normal_to_date,
  IFF(redgram_normal >= 100, redgram_sown / redgram_normal, NULL) AS agri_redgram_vs_normal_to_date
FROM latest;


-- Check: rows per feature table
SELECT 'MGNREGA_BASELINE' AS table_name, COUNT(*) AS rows_ FROM FEATURES.MGNREGA_BASELINE
UNION ALL SELECT 'MGNREGA_FEATURES', COUNT(*) FROM FEATURES.MGNREGA_FEATURES
UNION ALL SELECT 'RAIN_FEATURES',    COUNT(*) FROM FEATURES.RAIN_FEATURES
UNION ALL SELECT 'GW_FEATURES',      COUNT(*) FROM FEATURES.GW_FEATURES
UNION ALL SELECT 'AGRI_CROP_MIX',    COUNT(*) FROM FEATURES.AGRI_CROP_MIX
UNION ALL SELECT 'AGRI_SOWING',      COUNT(*) FROM FEATURES.AGRI_SOWING;
