SET search_path = project_dw, public;

-- BEFORE: Q8 (Circuits with highest DNF rate)
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.circuit_name, c.country,
       COUNT(*) AS entries,
       SUM(f.is_dnf) AS dnfs,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 1) AS dnf_rate_pct
FROM fact_race_results f
JOIN dim_circuit c ON c.circuit_key = f.circuit_key
WHERE f.circuit_key <> -1
GROUP BY c.circuit_key, c.circuit_name, c.country
HAVING COUNT(*) >= 100
ORDER BY dnf_rate_pct DESC
LIMIT 10;

-- BEFORE: Q11 (Championship top 3 after each round for a season)
EXPLAIN (ANALYZE, BUFFERS)
SELECT r.season_year, r.round, r.race_name,
       s.standing_position, d.full_name, s.cumulative_points, s.cumulative_wins
FROM fact_driver_standings s
JOIN dim_race r ON r.race_key = s.race_key
JOIN dim_driver d ON d.driver_key = s.driver_key
WHERE r.season_year = 2021
  AND s.standing_position <= 3
ORDER BY r.round, s.standing_position;

-- BEFORE: Q4 (Top 3 winners in each decade)
EXPLAIN (ANALYZE, BUFFERS)
WITH w AS (
    SELECT dd.decade, d.driver_key, d.full_name, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_driver d ON d.driver_key = f.driver_key
    JOIN dim_date dd ON dd.date_key = f.date_key
    WHERE f.driver_key <> -1 AND f.date_key <> -1
    GROUP BY dd.decade, d.driver_key, d.full_name
    HAVING SUM(f.is_win) > 0
),
r AS (
    SELECT w.*, RANK() OVER (PARTITION BY decade ORDER BY wins DESC) AS rnk
    FROM w
)
SELECT decade, rnk, full_name, wins
FROM r
WHERE rnk <= 3
ORDER BY decade, rnk, full_name;

-- BEFORE: Q5 (Top 3 constructors by points in each season)
EXPLAIN (ANALYZE, BUFFERS)
WITH c AS (
    SELECT r.season_year, k.constructor_key, k.constructor_name,
           SUM(f.points) AS points, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_race r ON r.race_key = f.race_key
    JOIN dim_constructor k ON k.constructor_key = f.constructor_key
    WHERE f.constructor_key <> -1 AND f.race_key <> -1
    GROUP BY r.season_year, k.constructor_key, k.constructor_name
),
r AS (
    SELECT c.*, RANK() OVER (PARTITION BY season_year ORDER BY points DESC) AS rnk
    FROM c
)
SELECT season_year, rnk, constructor_name, points, wins
FROM r
WHERE rnk <= 3
ORDER BY season_year DESC, rnk;

-- BEFORE: Q12 (Round at which each champion first took the lead)
EXPLAIN (ANALYZE, BUFFERS)
WITH last_round AS (
    SELECT season_year, MAX(round) AS final_round
    FROM dim_race
    WHERE race_key <> -1
    GROUP BY season_year
),
champion AS (
    SELECT r.season_year, s.driver_key, lr.final_round
    FROM fact_driver_standings s
    JOIN dim_race r ON r.race_key = s.race_key
    JOIN last_round lr ON lr.season_year = r.season_year AND lr.final_round = r.round
    WHERE s.standing_position = 1
),
first_lead AS (
    SELECT c.season_year, c.driver_key, c.final_round, MIN(r.round) AS first_lead_round
    FROM champion c
    JOIN fact_driver_standings s ON s.driver_key = c.driver_key
    JOIN dim_race r ON r.race_key = s.race_key
                   AND r.season_year = c.season_year
    WHERE s.standing_position = 1
    GROUP BY c.season_year, c.driver_key, c.final_round
)
SELECT fl.season_year, d.full_name AS champion,
       fl.first_lead_round, fl.final_round AS races_in_season
FROM first_lead fl
JOIN dim_driver d ON d.driver_key = fl.driver_key
ORDER BY fl.season_year;


-- CREATE INDEXES
-- Q8
CREATE INDEX IF NOT EXISTS idx_fact_results_circuit_key ON fact_race_results (circuit_key);
CREATE INDEX IF NOT EXISTS idx_fact_results_dnf ON fact_race_results (circuit_key) WHERE is_dnf = 1;

-- Q11
CREATE INDEX IF NOT EXISTS idx_dim_race_season_year ON dim_race (season_year);
CREATE INDEX IF NOT EXISTS idx_fact_standings_race_pos ON fact_driver_standings (race_key, standing_position);
CREATE INDEX IF NOT EXISTS idx_fact_standings_driver_key ON fact_driver_standings (driver_key);

-- Q4
CREATE INDEX IF NOT EXISTS idx_dim_date_decade ON dim_date (decade);
CREATE INDEX IF NOT EXISTS idx_fact_results_date_key ON fact_race_results (date_key);
CREATE INDEX IF NOT EXISTS idx_fact_results_driver_key ON fact_race_results (driver_key);

-- Q5
CREATE INDEX IF NOT EXISTS idx_fact_results_constructor_key ON fact_race_results (constructor_key);

-- Q12
CREATE INDEX IF NOT EXISTS idx_fact_standings_champ_lead
    ON fact_driver_standings (driver_key, race_key)
    WHERE standing_position = 1;

-- Extra
CREATE INDEX IF NOT EXISTS idx_fact_results_status_key ON fact_race_results (status_key);
CREATE INDEX IF NOT EXISTS idx_fact_standings_date_key ON fact_driver_standings (date_key);
CREATE INDEX IF NOT EXISTS idx_fact_entry_driver_key ON fact_driver_season_entry (driver_key);
CREATE INDEX IF NOT EXISTS idx_fact_entry_constructor_key ON fact_driver_season_entry (constructor_key);

-- AFTER: Q8
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.circuit_name, c.country,
       COUNT(*) AS entries,	
       SUM(f.is_dnf) AS dnfs,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 1) AS dnf_rate_pct
FROM fact_race_results f
JOIN dim_circuit c ON c.circuit_key = f.circuit_key
WHERE f.circuit_key <> -1
GROUP BY c.circuit_key, c.circuit_name, c.country
HAVING COUNT(*) >= 100
ORDER BY dnf_rate_pct DESC
LIMIT 10;

-- AFTER: Q11
EXPLAIN (ANALYZE, BUFFERS)
SELECT r.season_year, r.round, r.race_name,
       s.standing_position, d.full_name, s.cumulative_points, s.cumulative_wins
FROM fact_driver_standings s
JOIN dim_race r ON r.race_key = s.race_key
JOIN dim_driver d ON d.driver_key = s.driver_key
WHERE r.season_year = 2021
  AND s.standing_position <= 3
ORDER BY r.round, s.standing_position;

-- AFTER: Q4
EXPLAIN (ANALYZE, BUFFERS)
WITH w AS (
    SELECT dd.decade, d.driver_key, d.full_name, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_driver d ON d.driver_key = f.driver_key
    JOIN dim_date dd ON dd.date_key = f.date_key
    WHERE f.driver_key <> -1 AND f.date_key <> -1
    GROUP BY dd.decade, d.driver_key, d.full_name
    HAVING SUM(f.is_win) > 0
),
r AS (
    SELECT w.*, RANK() OVER (PARTITION BY decade ORDER BY wins DESC) AS rnk
    FROM w
)
SELECT decade, rnk, full_name, wins
FROM r
WHERE rnk <= 3
ORDER BY decade, rnk, full_name;

-- AFTER: Q5 (Top 3 constructors by points in each season)
EXPLAIN (ANALYZE, BUFFERS)
WITH c AS (
    SELECT r.season_year, k.constructor_key, k.constructor_name,
           SUM(f.points) AS points, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_race r ON r.race_key = f.race_key
    JOIN dim_constructor k ON k.constructor_key = f.constructor_key
    WHERE f.constructor_key <> -1 AND f.race_key <> -1
    GROUP BY r.season_year, k.constructor_key, k.constructor_name
),
r AS (
    SELECT c.*, RANK() OVER (PARTITION BY season_year ORDER BY points DESC) AS rnk
    FROM c
)
SELECT season_year, rnk, constructor_name, points, wins
FROM r
WHERE rnk <= 3
ORDER BY season_year DESC, rnk;

-- AFTER: Q12 (Round at which each champion first took the lead)
EXPLAIN (ANALYZE, BUFFERS)
WITH last_round AS (
    SELECT season_year, MAX(round) AS final_round
    FROM dim_race
    WHERE race_key <> -1
    GROUP BY season_year
),
champion AS (
    SELECT r.season_year, s.driver_key, lr.final_round
    FROM fact_driver_standings s
    JOIN dim_race r ON r.race_key = s.race_key
    JOIN last_round lr ON lr.season_year = r.season_year AND lr.final_round = r.round
    WHERE s.standing_position = 1
),
first_lead AS (
    SELECT c.season_year, c.driver_key, c.final_round, MIN(r.round) AS first_lead_round
    FROM champion c
    JOIN fact_driver_standings s ON s.driver_key = c.driver_key
    JOIN dim_race r ON r.race_key = s.race_key
                   AND r.season_year = c.season_year
    WHERE s.standing_position = 1
    GROUP BY c.season_year, c.driver_key, c.final_round
)
SELECT fl.season_year, d.full_name AS champion,
       fl.first_lead_round, fl.final_round AS races_in_season
FROM first_lead fl
JOIN dim_driver d ON d.driver_key = fl.driver_key
ORDER BY fl.season_year;


-- DROP INDEX IF EXISTS idx_fact_results_driver_key;
-- DROP INDEX IF EXISTS idx_fact_results_constructor_key;
-- DROP INDEX IF EXISTS idx_fact_results_circuit_key;
-- DROP INDEX IF EXISTS idx_fact_results_date_key;
-- DROP INDEX IF EXISTS idx_fact_results_status_key;
-- DROP INDEX IF EXISTS idx_fact_results_dnf;

-- DROP INDEX IF EXISTS idx_fact_standings_driver_key;
-- DROP INDEX IF EXISTS idx_fact_standings_date_key;
-- DROP INDEX IF EXISTS idx_fact_standings_race_pos;

-- DROP INDEX IF EXISTS idx_fact_entry_driver_key;
-- DROP INDEX IF EXISTS idx_fact_entry_constructor_key;

-- DROP INDEX IF EXISTS idx_dim_race_season_year;
-- DROP INDEX IF EXISTS idx_dim_date_decade;

-- DROP INDEX IF EXISTS idx_fact_standings_champ_lead;