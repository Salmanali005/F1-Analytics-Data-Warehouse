SET search_path = project_dw, public;

-- ROLLUP 1: Country -> Constructor nationality -> Constructor (2014+)
SELECT
    CASE WHEN GROUPING(ci.country) = 1          THEN 'ALL REGIONS'    ELSE ci.country          END AS region,
    CASE WHEN GROUPING(k.nationality) = 1       THEN 'ALL CATEGORIES' ELSE k.nationality       END AS category,
    CASE WHEN GROUPING(k.constructor_name) = 1  THEN 'ALL PRODUCTS'   ELSE k.constructor_name  END AS product,
    CASE GROUPING(ci.country, k.nationality, k.constructor_name)
         WHEN 0 THEN 'Product revenue'
         WHEN 1 THEN 'Category total'
         WHEN 3 THEN 'Region total'
         WHEN 7 THEN 'GRAND TOTAL'
    END AS row_level,
    SUM(f.points) AS total_points,
    COUNT(*)      AS entries
FROM fact_race_results f
JOIN dim_circuit ci     ON ci.circuit_key     = f.circuit_key
JOIN dim_constructor k  ON k.constructor_key  = f.constructor_key
JOIN dim_race r         ON r.race_key         = f.race_key
WHERE f.circuit_key <> -1 AND f.constructor_key <> -1
  AND r.season_year >= 2014
GROUP BY ROLLUP (ci.country, k.nationality, k.constructor_name)
ORDER BY ci.country NULLS LAST, k.nationality NULLS LAST, k.constructor_name NULLS LAST;

-- ROLLUP 2: Era -> Season
SELECT
    CASE WHEN GROUPING(s.era_label) = 1   THEN 'ALL ERAS'    ELSE s.era_label                END AS era,
    CASE WHEN GROUPING(r.season_year) = 1 THEN 'ERA TOTAL'   ELSE r.season_year::TEXT        END AS season,
    COUNT(DISTINCT f.race_key) AS races,
    SUM(f.points)              AS total_points,
    SUM(f.is_win)              AS wins,
    SUM(f.is_dnf)              AS dnfs
FROM fact_race_results f
JOIN dim_race r   ON r.race_key     = f.race_key
JOIN dim_season s ON s.season_year  = r.season_year
WHERE f.race_key <> -1
GROUP BY ROLLUP (s.era_label, r.season_year)
ORDER BY s.era_label NULLS LAST, r.season_year NULLS LAST;

-- CUBE 1: Era x Status category
SELECT
    CASE WHEN GROUPING(s.era_label) = 1         THEN 'ALL ERAS'     ELSE s.era_label         END AS era,
    CASE WHEN GROUPING(st.status_category) = 1  THEN 'ALL STATUSES' ELSE st.status_category  END AS status_category,
    COUNT(*)                                   AS entries,
    SUM(f.is_dnf)                              AS dnfs,
    ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 1) AS dnf_rate_pct
FROM fact_race_results f
JOIN dim_race r    ON r.race_key      = f.race_key
JOIN dim_season s  ON s.season_year   = r.season_year
JOIN dim_status st ON st.status_key   = f.status_key
WHERE f.race_key <> -1 AND f.status_key <> -1
GROUP BY CUBE (s.era_label, st.status_category)
ORDER BY s.era_label NULLS LAST, st.status_category NULLS LAST;

-- CUBE 2: Decade x Constructor nationality
SELECT
    CASE WHEN GROUPING(dd.decade) = 1       THEN 'ALL DECADES'       ELSE dd.decade::TEXT   END AS decade,
    CASE WHEN GROUPING(k.nationality) = 1   THEN 'ALL NATIONALITIES' ELSE k.nationality     END AS constructor_nationality,
    SUM(f.is_win) AS wins,
    SUM(f.points) AS total_points
FROM fact_race_results f
JOIN dim_date dd        ON dd.date_key        = f.date_key
JOIN dim_constructor k  ON k.constructor_key  = f.constructor_key
WHERE f.date_key <> -1 AND f.constructor_key <> -1
GROUP BY CUBE (dd.decade, k.nationality)
ORDER BY dd.decade NULLS LAST, k.nationality NULLS LAST;
