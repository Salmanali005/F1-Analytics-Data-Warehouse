SET search_path = project_dw, public;

-- Q1. Season points and growth %
WITH s AS (
    SELECT r.season_year,
           COUNT(DISTINCT f.race_key) AS races,
           COUNT(*)                   AS entries,
           SUM(f.points)              AS total_points
    FROM fact_race_results f
    JOIN dim_race r ON r.race_key = f.race_key
    WHERE f.race_key <> -1
    GROUP BY r.season_year
)
SELECT season_year, races, entries, total_points,
       ROUND(100.0 * (total_points - LAG(total_points) OVER (ORDER BY season_year))
             / NULLIF(LAG(total_points) OVER (ORDER BY season_year), 0), 1) AS growth_pct
FROM s
ORDER BY season_year;

-- Q2. Monthly points and growth %
WITH m AS (
    SELECT dd.year, dd.month, dd.month_name,
           COUNT(DISTINCT f.race_key) AS races,
           SUM(f.points)              AS points
    FROM fact_race_results f
    JOIN dim_date dd ON dd.date_key = f.date_key
    WHERE f.date_key <> -1
    GROUP BY dd.year, dd.month, dd.month_name
)
SELECT year, month, month_name, races, points,
       ROUND(100.0 * (points - LAG(points) OVER (ORDER BY year, month))
             / NULLIF(LAG(points) OVER (ORDER BY year, month), 0), 1) AS growth_pct
FROM m
ORDER BY year, month;

-- Q3. Top 10 drivers by wins
SELECT d.full_name,
       COUNT(*)           AS race_entries,
       SUM(f.is_win)      AS wins,
       SUM(f.is_podium)   AS podiums,
       SUM(f.points)      AS total_points
FROM fact_race_results f
JOIN dim_driver d ON d.driver_key = f.driver_key
WHERE f.driver_key <> -1
GROUP BY d.driver_key, d.full_name
ORDER BY wins DESC, total_points DESC
LIMIT 10;

-- Q4. Top 3 winners in each decade
WITH w AS (
    SELECT dd.decade, d.driver_key, d.full_name, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_driver d ON d.driver_key = f.driver_key
    JOIN dim_date dd  ON dd.date_key  = f.date_key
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

-- Q5. Top 3 constructors by points in each season
WITH c AS (
    SELECT r.season_year, k.constructor_key, k.constructor_name,
           SUM(f.points) AS points, SUM(f.is_win) AS wins
    FROM fact_race_results f
    JOIN dim_race r        ON r.race_key        = f.race_key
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

-- Q6. Average points per entry by constructor
SELECT k.constructor_name,
       COUNT(*)                   AS entries,
       ROUND(AVG(f.points), 2)    AS avg_points_per_entry,
       SUM(f.points)              AS total_points
FROM fact_race_results f
JOIN dim_constructor k ON k.constructor_key = f.constructor_key
WHERE f.constructor_key <> -1
GROUP BY k.constructor_key, k.constructor_name
HAVING COUNT(*) >= 200
ORDER BY avg_points_per_entry DESC
LIMIT 15;

-- Q7. Grid position vs finish and win rate
SELECT f.grid_position,
       COUNT(*)                                      AS starts,
       ROUND(AVG(f.finish_position), 2)              AS avg_finish_position,
       SUM(f.is_win)                                 AS wins,
       ROUND(100.0 * SUM(f.is_win) / COUNT(*), 1)    AS win_pct
FROM fact_race_results f
WHERE f.grid_position BETWEEN 1 AND 20
GROUP BY f.grid_position
ORDER BY f.grid_position;

-- Q8. Circuits with the highest DNF rate
SELECT c.circuit_name, c.country,
       COUNT(*)                                       AS entries,
       SUM(f.is_dnf)                                  AS dnfs,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 1)     AS dnf_rate_pct
FROM fact_race_results f
JOIN dim_circuit c ON c.circuit_key = f.circuit_key
WHERE f.circuit_key <> -1
GROUP BY c.circuit_key, c.circuit_name, c.country
HAVING COUNT(*) >= 100
ORDER BY dnf_rate_pct DESC
LIMIT 10;

-- Q9. Top 3 retirement causes in each decade
WITH c AS (
    SELECT dd.decade, st.status_text, COUNT(*) AS retirements
    FROM fact_race_results f
    JOIN dim_status st ON st.status_key = f.status_key
    JOIN dim_date dd   ON dd.date_key   = f.date_key
    WHERE f.is_dnf = 1 AND f.status_key <> -1 AND f.date_key <> -1
    GROUP BY dd.decade, st.status_text
),
r AS (
    SELECT c.*, RANK() OVER (PARTITION BY decade ORDER BY retirements DESC) AS rnk
    FROM c
)
SELECT decade, rnk, status_text, retirements
FROM r
WHERE rnk <= 3
ORDER BY decade, rnk, status_text;

-- Q10. Driver nationalities with the most wins
SELECT d.nationality,
       SUM(f.is_win)                                              AS wins,
       COUNT(DISTINCT CASE WHEN f.is_win = 1 THEN f.driver_key END) AS different_winners
FROM fact_race_results f
JOIN dim_driver d ON d.driver_key = f.driver_key
WHERE f.driver_key <> -1
GROUP BY d.nationality
HAVING SUM(f.is_win) > 0
ORDER BY wins DESC
LIMIT 10;

-- Q11. Championship top 3 after each round (change the season)
SELECT r.season_year, r.round, r.race_name,
       s.standing_position, d.full_name, s.cumulative_points, s.cumulative_wins
FROM fact_driver_standings s
JOIN dim_race r   ON r.race_key   = s.race_key
JOIN dim_driver d ON d.driver_key = s.driver_key
WHERE r.season_year = 2021
  AND s.standing_position <= 3
ORDER BY r.round, s.standing_position;

-- Q12. Round at which each champion first took the lead
WITH last_round AS (
    SELECT season_year, MAX(round) AS final_round
    FROM dim_race
    WHERE race_key <> -1
    GROUP BY season_year
),
champion AS (
    SELECT r.season_year, s.driver_key, lr.final_round
    FROM fact_driver_standings s
    JOIN dim_race r        ON r.race_key = s.race_key
    JOIN last_round lr     ON lr.season_year = r.season_year AND lr.final_round = r.round
    WHERE s.standing_position = 1
),
first_lead AS (
    SELECT c.season_year, c.driver_key, c.final_round, MIN(r.round) AS first_lead_round
    FROM champion c
    JOIN fact_driver_standings s ON s.driver_key = c.driver_key
    JOIN dim_race r              ON r.race_key = s.race_key
                                AND r.season_year = c.season_year
    WHERE s.standing_position = 1
    GROUP BY c.season_year, c.driver_key, c.final_round
)
SELECT fl.season_year, d.full_name AS champion,
       fl.first_lead_round, fl.final_round AS races_in_season
FROM first_lead fl
JOIN dim_driver d ON d.driver_key = fl.driver_key
ORDER BY fl.season_year;

-- Q13. Drivers with the most constructors
SELECT d.full_name,
       COUNT(DISTINCT e.constructor_key) AS constructors,
       COUNT(DISTINCT e.season_key)      AS seasons
FROM fact_driver_season_entry e
JOIN dim_driver d ON d.driver_key = e.driver_key
WHERE e.driver_key <> -1 AND e.constructor_key <> -1
GROUP BY d.driver_key, d.full_name
ORDER BY constructors DESC, seasons DESC
LIMIT 10;

-- Q14. Drivers and constructors per season
SELECT s.season_year, s.era_label,
       COUNT(DISTINCT e.driver_key)      AS drivers,
       COUNT(DISTINCT e.constructor_key) AS constructors
FROM fact_driver_season_entry e
JOIN dim_season s ON s.season_key = e.season_key
WHERE e.season_key <> -1 AND e.driver_key <> -1
GROUP BY s.season_year, s.era_label
ORDER BY s.season_year;
