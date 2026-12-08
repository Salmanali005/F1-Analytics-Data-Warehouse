-- 1. vw_monthly_sales: points trend by month
CREATE OR REPLACE VIEW project_reporting.vw_monthly_sales AS
WITH m AS (
    SELECT dd.year::INT  AS year,
           dd.month::INT AS month,
           dd.month_name,
           dd.quarter::INT AS quarter,
           dd.decade::INT  AS decade,
           COUNT(DISTINCT f.race_key)  AS races,
           COUNT(*)                    AS entries,
           COUNT(DISTINCT f.driver_key) AS active_drivers,
           SUM(f.points)               AS total_points,
           SUM(f.is_win)               AS wins,
           SUM(f.is_podium)            AS podiums,
           SUM(f.is_dnf)               AS dnfs
    FROM project_dw.fact_race_results f
    JOIN project_dw.dim_date dd ON dd.date_key = f.date_key
    WHERE f.date_key <> -1
    GROUP BY dd.year, dd.month, dd.month_name, dd.quarter, dd.decade
)
SELECT m.*,
       MAKE_DATE(m.year, m.month, 1) AS month_start,
       ROUND(100.0 * m.dnfs / NULLIF(m.entries, 0), 2) AS dnf_rate_pct,
       ROUND(100.0 * (m.total_points - LAG(m.total_points) OVER (ORDER BY m.year, m.month))
             / NULLIF(LAG(m.total_points) OVER (ORDER BY m.year, m.month), 0), 1) AS points_growth_pct
FROM m;

-- 2. vw_customer_analysis: one row per driver with a segment
CREATE OR REPLACE VIEW project_reporting.vw_customer_analysis AS
WITH d AS (
    SELECT f.driver_key,
           COUNT(*)                     AS race_entries,
           SUM(f.is_win)                AS wins,
           SUM(f.is_podium)             AS podiums,
           SUM(f.points)                AS total_points,
           SUM(f.is_dnf)                AS dnfs,
           COUNT(DISTINCT r.season_year)    AS seasons_active,
           COUNT(DISTINCT f.constructor_key) AS constructors_driven,
           MIN(r.season_year)           AS first_season,
           MAX(r.season_year)           AS last_season
    FROM project_dw.fact_race_results f
    JOIN project_dw.dim_race r ON r.race_key = f.race_key
    WHERE f.driver_key <> -1
    GROUP BY f.driver_key
)
SELECT dr.driver_key,
       dr.full_name,
       dr.driver_code,
       dr.nationality,
       d.race_entries, d.wins, d.podiums, d.total_points, d.dnfs,
       d.seasons_active, d.constructors_driven, d.first_season, d.last_season,
       ROUND(d.total_points / NULLIF(d.race_entries, 0), 2)        AS avg_points_per_entry,
       ROUND(100.0 * d.wins / NULLIF(d.race_entries, 0), 2)        AS win_rate_pct,
       ROUND(100.0 * d.dnfs / NULLIF(d.race_entries, 0), 2)        AS dnf_rate_pct,
       CASE WHEN d.wins >= 10          THEN 'Elite (10+ wins)'
            WHEN d.wins >= 1           THEN 'Race Winner'
            WHEN d.podiums >= 1        THEN 'Podium Finisher'
            WHEN d.total_points > 0    THEN 'Points Scorer'
            ELSE 'No Points'
       END AS driver_segment
FROM d
JOIN project_dw.dim_driver dr ON dr.driver_key = d.driver_key;

-- 3. vw_product_performance: constructor x season
CREATE OR REPLACE VIEW project_reporting.vw_product_performance AS
SELECT k.constructor_key,
       k.constructor_name,
       k.nationality AS constructor_nationality,
       r.season_year,
       s.era_label,
       COUNT(DISTINCT f.race_key) AS races,
       COUNT(*)                   AS entries,
       SUM(f.points)              AS total_points,
       SUM(f.is_win)              AS wins,
       SUM(f.is_podium)           AS podiums,
       SUM(f.is_dnf)              AS dnfs,
       SUM(CASE WHEN st.status_category = 'Mechanical Failure' THEN 1 ELSE 0 END) AS mechanical_failures,
       ROUND(AVG(f.points), 2)                          AS avg_points_per_entry,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 2)       AS dnf_rate_pct
FROM project_dw.fact_race_results f
JOIN project_dw.dim_constructor k ON k.constructor_key = f.constructor_key
JOIN project_dw.dim_race r        ON r.race_key        = f.race_key
JOIN project_dw.dim_status st     ON st.status_key     = f.status_key
LEFT JOIN project_dw.dim_season s ON s.season_year     = r.season_year
WHERE f.constructor_key <> -1 AND f.race_key <> -1
GROUP BY k.constructor_key, k.constructor_name, k.nationality, r.season_year, s.era_label;

-- 4. vw_circuit_analysis: circuit and country x season (bonus)
CREATE OR REPLACE VIEW project_reporting.vw_circuit_analysis AS
SELECT c.circuit_key,
       c.circuit_name,
       c.location,
       c.country,
       r.season_year,
       COUNT(DISTINCT f.race_key) AS races,
       COUNT(*)                   AS entries,
       SUM(f.points)              AS total_points,
       SUM(f.is_dnf)              AS dnfs,
       SUM(CASE WHEN st.status_category = 'Mechanical Failure'  THEN 1 ELSE 0 END) AS mechanical_failures,
       SUM(CASE WHEN st.status_category = 'Accident/Collision'  THEN 1 ELSE 0 END) AS accidents,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 2) AS dnf_rate_pct
FROM project_dw.fact_race_results f
JOIN project_dw.dim_circuit c ON c.circuit_key = f.circuit_key
JOIN project_dw.dim_race r    ON r.race_key    = f.race_key
JOIN project_dw.dim_status st ON st.status_key = f.status_key
WHERE f.circuit_key <> -1 AND f.race_key <> -1
GROUP BY c.circuit_key, c.circuit_name, c.location, c.country, r.season_year;
