# Formula 1 Analytics Data Warehouse

**DL3004 Final Project: Phase 1 (Dimensional Design), Phase 2 (Physical Data Warehouse & ETL Pipeline) and Phase 3 (OLAP Analytics, Performance Optimization & BI Dashboard)**

A Kimball-style data warehouse for Formula 1 race and championship data from 1950 onward. A Python + SQL pipeline loads the Ergast Formula 1 World Championship CSV files into PostgreSQL, cleans them in a staging layer and builds a star schema (3 fact tables, 7 dimensions) that answers 10 business questions about drivers, constructors, circuits and seasons. Phase 3 turns the warehouse into a decision-support system: analytical SQL, ROLLUP/CUBE queries, reporting views, indexing benchmarks and a 3-page Power BI dashboard that ends in a management decision.

| Roll No | Team member |
|---|---|
| 24L-2580 | Sanan Zahid |
| 24L-2525 | Munam Ansari |
| 24L-2593 | Noyan Siddiqui |
| 24L-2542 | Salman Ali |

**Contents:** [Phase 1: Design](#phase-1--business-analysis-and-dimensional-design) · [Phase 2: Implementation](#phase-2--physical-data-warehouse-and-etl-pipeline) · [Phase 3: Analytics & BI](#phase-3--olap-analytics-performance-optimization-and-bi-dashboard) · [Setup and run](#29-setup-and-run) · [Run Phase 3](#39-run-phase-3) · [Documents](#312-documents)

---

# Phase 1 – Business Analysis and Dimensional Design

Phase 1 designed the model around business questions rather than copying the source tables. All Phase 1 documents are in [`docs/phase1/`](docs/phase1).

## 1.1 Problem, Objectives and Scope

The Ergast data is spread over many linked CSV files. Even a simple question such as "which circuits have the highest retirement rate?" needs several joins, missing-value handling and a definition of "retirement", repeated for every new question. The goal is one consistent structure for fast, repeatable analysis.

- **Objectives:** measure driver and constructor performance (BO1), explain the effect of grid position, circuit and reliability (BO2), follow a championship round by round (BO3), and understand driver-team lineups and field size (BO4).
- **Stakeholders:** team strategists and analysts, journalists and commentators, fans and statisticians.
- **In scope:** race results, driver standings and driver-constructor lineups for all seasons. **Out of scope:** constructor standings, lap times, pit stops, qualifying, real-time data.

| ID | Business requirement | Questions |
|---|---|---|
| BR1 | Count and compare wins, podiums and points by driver and constructor, by season, decade and nationality | BQ1, BQ2, BQ6 |
| BR2 | Compare starting grid position with finishing position | BQ3 |
| BR3 | Measure the DNF rate by circuit and show causes of retirement over time | BQ4, BQ5 |
| BR4 | Show how driver points and positions change after each race | BQ7, BQ8 |
| BR5 | Show how many constructors each driver raced for and how many drivers took part each season | BQ9, BQ10 |
| BR6 | Allow every result to be analysed by driver, constructor, circuit, race, date and finishing status | All |

## 1.2 The 10 Business Questions

| ID | Question | Fact table |
|---|---|---|
| BQ1 | Which drivers have won the most races, and how does this change by decade? | `fact_race_results` |
| BQ2 | How many points does each constructor score each season? | `fact_race_results` |
| BQ3 | How does grid position relate to finishing position? How often does pole become a win? | `fact_race_results` |
| BQ4 | Which circuits have the highest DNF rate? | `fact_race_results` |
| BQ5 | What are the most common causes of retirement, and how do they change by decade? | `fact_race_results` |
| BQ6 | Which countries have produced the most winners? | `fact_race_results` |
| BQ7 | How does the championship battle develop round by round? | `fact_driver_standings` |
| BQ8 | At which round do eventual champions first take the lead? | `fact_driver_standings` |
| BQ9 | For how many different constructors has each driver raced? | `fact_driver_season_entry` |
| BQ10 | How many drivers took part in each season? | `fact_driver_season_entry` |

## 1.3 Dimensional Model

The conceptual, logical and physical star schema diagrams are in [`docs/phase1/Star_Schema_F1_Analytics_Data_Warehouse.pdf`](docs/phase1/Star_Schema_F1_Analytics_Data_Warehouse.pdf); the column-level definitions are in the [Data Dictionary](docs/phase1/Data_Dictionary_F1_Analytics_Data_Warehouse.xlsx). Facts and dimensions in short:

| Fact table | Type | Grain: one row = … | Key |
|---|---|---|---|
| `fact_race_results` | Transaction | one driver's result in one race, for the constructor they drove for | `race_key, driver_key` |
| `fact_driver_standings` | Periodic snapshot | one driver's championship position and cumulative points after one race | `race_key, driver_key` |
| `fact_driver_season_entry` | Factless | one driver driving for one constructor in one season | `season_key, driver_key, constructor_key` |

| Dimension | Natural key | Hierarchy | SCD | Used by |
|---|---|---|:-:|---|
| `dim_date` | race date (`date_key` = yyyymmdd) | Day → Month → Quarter → Year → Decade | 0 | results, standings |
| `dim_race` | `raceId` | Race → Round → Season | 0 | results, standings |
| `dim_season` | `year` | Season → Era | 0 | lineup |
| `dim_driver` ★ | `driverId` | Driver → Nationality | 1 | all three |
| `dim_constructor` ★ | `constructorId` | Constructor → Nationality | 1 | results, lineup |
| `dim_circuit` | `circuitId` | Circuit → Location → Country | 1 | results |
| `dim_status` | `statusId` | Status → Category | 0 | results |

★ conformed dimension shared across fact tables (`dim_date` is shared by results and standings).

| Fact table | date | race | season | driver | constructor | circuit | status |
|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| `fact_race_results` | ✓ | ✓ |  | ✓ | ✓ | ✓ | ✓ |
| `fact_driver_standings` | ✓ | ✓ |  | ✓ |  |  |  |
| `fact_driver_season_entry` |  |  | ✓ | ✓ | ✓ |  |  |

## 1.4 Measures and Business Rules

| Fact | Measures | Additivity |
|---|---|---|
| `fact_race_results` | `points`, `laps_completed`, `is_win`, `is_podium`, `is_points_finish`, `is_dnf` | Additive |
| | `grid_position`, `finish_position`, `race_time_ms`, `fastest_lap_speed` | Non-additive |
| | `result_id` (source id kept for traceability) | Degenerate dimension |
| `fact_driver_standings` | `cumulative_points`, `cumulative_wins` | Semi-additive (sum across drivers at one race, never across races) |
| | `standing_position` | Non-additive |
| `fact_driver_season_entry` | none: the row itself is the fact | Count rows |

- **Win** = finishing position 1; **podium** = position 1–3; **points finish** = points > 0.
- **DNF** = status category is not `Finished` and not `Lapped`.
- **Missing data** (for example race time and fastest lap in older seasons) stays `NULL` and is never estimated.
- **Unknown members:** every dimension has a row with key `-1`, so a missing foreign key never drops a fact row.
- **SCD:** driver, constructor and circuit changes are overwritten (Type 1); race, season, date and status are fixed (Type 0).

**Key design decisions:** the lineup fact includes constructor in its grain because a driver can race for two teams in one season; standings values are semi-additive (never summed across races); every dimension has an Unknown row (`-1`) so no fact row is lost; missing historical values stay `NULL`; Ergast is the single source of truth.

---

# Phase 2 – Physical Data Warehouse and ETL Pipeline

Phase 2 implements the Phase 1 design in PostgreSQL: source files → staging → warehouse → data quality validation, all started by one command.

## 2.1 Requirements Checklist

| Phase 2 requirement | Where it is implemented | Status |
|---|---|:-:|
| **Data source** (Kaggle; 100+ dimension rows, 10,000+ fact rows) | Ergast F1 dataset; 3,728 dimension rows, 27,587 + 35,813 fact rows | ✓ |
| **Architecture:** `project_staging` → `project_dw` → `project_reporting` | `sql/01_schemas.sql` (creates the three schemas); the reporting views are added in Phase 3 (`sql/09_reporting_views.sql`) | ✓ |
| **Staging layer:** staging tables, remove duplicates, handle NULLs, standardise text, convert types | `sql/01_schemas.sql` (staging `CREATE TABLE`), `etl/01_extract_load_staging.py`, `sql/02_staging_clean.sql`, `cleaning_log` | ✓ |
| **Dimensions with surrogate keys** (business key → surrogate key) | `sql/03_dw_ddl.sql`, `sql/04_load_dimensions.sql` | ✓ |
| **Fact loading** via business key → surrogate key lookup | `sql/05_load_facts.sql` | ✓ |
| **Data quality:** completeness, accuracy, integrity | `sql/06_data_quality.sql` → `project_dw.dq_log` (49 checks) | ✓ |
| **ETL orchestration** | `etl/run_pipeline.py` | ✓ |
| **Reports** (Data Cleaning, Data Quality) | [`docs/phase2/`](docs/phase2) | ✓ |

## 2.2 Architecture and Technology

```
 Kaggle CSVs        project_staging            project_dw              project_reporting          Power BI
 (7 files)   ──►   stg_* tables (clean)  ──►  7 dimensions + 3 facts ──►  4 reporting views  ──►  3-page dashboard
  data/            pandas load + SQL clean    surrogate keys, FKs        (Phase 3)               (Phase 3)
                                                      │
                                                      ▼
                                              project_dw.dq_log (49 checks)
```

- **Database:** PostgreSQL 14+ · **ETL:** Python 3.9+ (pandas, SQLAlchemy, psycopg2, python-dotenv) and plain SQL
- **Load style:** batch, idempotent full reload (every step drops or truncates and rebuilds, so the pipeline can be re-run safely)
- **Credentials:** read from a `.env` file that is git-ignored

## 2.3 Pipeline Steps

`python etl/run_pipeline.py` runs these in order and stops on the first error (each SQL file runs in one transaction and is rolled back on failure).

| Step | File | Purpose |
|---|---|---|
| 1 | `sql/01_schemas.sql` | Create `project_staging`, `project_dw`, `project_reporting` and the 7 staging tables (raw `TEXT` landing columns) |
| 2 | `etl/01_extract_load_staging.py` | Read the 7 CSVs and load them into `project_staging` |
| 3 | `sql/02_staging_clean.sql` | Deduplicate, standardise text, handle NULLs, cast types, write `cleaning_log` |
| 4 | `sql/03_dw_ddl.sql` | Create the 7 dimensions and 3 fact tables with keys and foreign keys |
| 5 | `sql/04_load_dimensions.sql` | Load dimensions with surrogate keys, Unknown members, derived attributes |
| 6 | `sql/05_load_facts.sql` | Load facts by looking up surrogate keys |
| 7 | `sql/06_data_quality.sql` | Run 49 validation checks and log them |

The Phase 3 SQL files (`07`–`10`) are **not** part of `run_pipeline.py`; run them afterwards as described in [3.9 Run Phase 3](#39-run-phase-3).

## 2.4 Staging Layer

**Staging tables** (`sql/01_schemas.sql`): the 7 `stg_*` tables are created with explicit `CREATE TABLE` statements. Every column is `TEXT` (a raw landing zone); `02_staging_clean.sql` later converts each column to its proper type. The tables are dropped and recreated on every run.

**Extract and load** (`01_extract_load_staging.py`): the Ergast null marker `\N` becomes a real SQL `NULL`; columns are renamed to `snake_case` (`raceId` → `race_id`); only the needed columns of `races.csv` are kept; rows are appended into the staging tables.

| Staging table | Source file | Rows |
|---|---|--:|
| `stg_circuits` | `circuits.csv` | 78 |
| `stg_constructors` | `constructors.csv` | 214 |
| `stg_drivers` | `drivers.csv` | 867 |
| `stg_races` | `races.csv` | 1,172 |
| `stg_status` | `status.csv` | 141 |
| `stg_results` | `results.csv` | 27,678 |
| `stg_driver_standings` | `driver_standings.csv` | 35,813 |

**Cleaning** (`02_staging_clean.sql`), every action logged in `project_staging.cleaning_log` (table, action, rows affected, timestamp, final row counts):

| Rule | Detail |
|---|---|
| Remove duplicates | One row kept per natural key (`circuit_id`, `constructor_id`, `driver_id`, `race_id`, `status_id`, `result_id`, `driver_standings_id`), using `ctid` to pick the survivor |
| Standardise text | Trim, collapse repeated spaces, empty string → `NULL`; `*_ref` lower-case, driver `code` upper-case, `nationality` in title case |
| Handle NULLs | `NULL` points in results → `0`; values not recorded in early seasons (race time, fastest-lap speed, unclassified positions) stay `NULL` and are never estimated |
| Convert data types | Text → `INT`, `SMALLINT`, `NUMERIC(p,s)`, `BIGINT`, `DATE`, `TIME` on all 7 tables (for example `points` → `NUMERIC(5,2)`, `dob` → `DATE`) |

Text standardisation example: `"  british  "` and `"BRITISH"` both become `British` in `nationality`.

## 2.5 Dimensions and Surrogate Keys

Each dimension has an integer surrogate key generated by the database (`GENERATED BY DEFAULT AS IDENTITY`); the source id is kept as a unique natural key.

| Before (source) | After (warehouse) |
|---|---|
| `driver_id = 1` (Lewis Hamilton) | `driver_key = 1`, `driver_id = 1` |
| `constructor_id = 1` (McLaren) | `constructor_key = 1`, `constructor_id = 1` |
| race date `2008-03-16` | `date_key = 20080316` |

Load rules (`04_load_dimensions.sql`):
- **Unknown members:** every dimension gets a row with key `-1` and text `Unknown` before the real data, so a failed lookup never drops a fact row.
- **`dim_date`:** generated from the distinct race dates with day, month, month name, quarter, year, decade and weekday.
- **`dim_driver.full_name`:** forename + space + surname.
- **`dim_season.era_label`:** ≤1960 Pioneer · 1961–1976 Rear-engine and aerodynamics · 1977–1988 Turbo · 1989–2005 Naturally aspirated · 2006–2013 V8 · 2014+ Hybrid.
- **`dim_status.status_category`:** the 141 raw statuses are grouped by text rules:

| Category | Rule |
|---|---|
| Finished | `Finished` |
| Lapped | matches `+N Lap(s)` |
| Accident/Collision | Accident, Collision, Collision damage, Spun off |
| Mechanical Failure | text contains a mechanical term (engine, gearbox, brakes, hydraulics, electrical, suspension, overheating, …) |
| Other | everything else |

## 2.6 Fact Loading

Facts are loaded by mapping each business key to the surrogate key of its dimension with a `LEFT JOIN`; a missing match falls back to `-1`:

```sql
SELECT COALESCE(dr.race_key, -1),   COALESCE(dd.driver_key, -1),
       COALESCE(dc.constructor_key, -1), COALESCE(ds.status_key, -1), ...
FROM  (SELECT DISTINCT ON (race_id, driver_id) * FROM project_staging.stg_results
       ORDER BY race_id, driver_id, position_order, result_id) s
LEFT JOIN dim_race dr        ON dr.race_id        = s.race_id
LEFT JOIN dim_driver dd      ON dd.driver_id      = s.driver_id
LEFT JOIN dim_constructor dc ON dc.constructor_id = s.constructor_id
LEFT JOIN dim_status ds      ON ds.status_id      = s.status_id;
```

Derived measures in `fact_race_results`: `is_win` (position = 1), `is_podium` (position 1–3), `is_points_finish` (points > 0), `is_dnf` (status category is not Finished or Lapped). A `NULL` position gives 0 for win and podium.

| Warehouse table | Rows | Source rows | Note |
|---|--:|--:|---|
| `fact_race_results` | 27,587 | 27,678 | 91 duplicate driver-race records not loaded (one row per driver per race) |
| `fact_driver_standings` | 35,813 | 35,813 | all rows loaded |
| `fact_driver_season_entry` | 3,602 | n/a | distinct (season, driver, constructor) |
| All 7 dimensions | 3,728 | n/a | includes the 7 Unknown rows |

## 2.7 Data Quality Validation (`sql/06_data_quality.sql`)

Each check writes one row to `project_dw.dq_log` (`category`, `check_name`, `expected`, `actual`, `status`, `checked_at`). `INFO` checks record an expected count and always pass.

| Pillar | What it verifies | Checks | Passed |
|---|---|:-:|:-:|
| Completeness | Mandatory attributes are not NULL; historical NULLs counted (race time 70.1%, fastest lap 70.1%, finish position 39.4% of results) | 11 | 11 |
| Accuracy | Row counts, total points, wins and podiums reconcile to staging; `is_dnf` matches status category; one winner per race | 8 | 4 |
| Integrity | All 12 fact-to-dimension keys resolve and none map to Unknown; no duplicate keys | 27 | 27 |
| Volume | ≥10,000 rows in each large fact, ≥100 dimension rows | 3 | 3 |
| **Total** | | **49** | **45** |

All four flagged checks are explained in the [Data Quality Report](docs/phase2/Data_Quality_Report_F1_Analytics_Data_Warehouse.pdf):

| Check | Expected | Actual | Cause |
|---|--:|--:|---|
| Fact rows = staging rows | 27,678 | 27,587 | 91 duplicate driver-race records dropped by the one-row-per-driver-per-race grain |
| `SUM(points)` fact = staging | 57,631.05 | 57,624.89 | same cause (-6.16 points, 0.01%) |
| `SUM(is_podium)` = staging position ≤ 3 | 3,528 | 3,526 | same cause (-2 podiums) |
| Races with more than one winner | 0 | 3 | source data: three historical races have two drivers at position 1 |

Wins reconcile exactly (1,172). Read the log with `SELECT * FROM project_dw.dq_log ORDER BY check_id;`.

## 2.8 Repository Structure

```
.
├── etl/
│   ├── 01_extract_load_staging.py   # CSV → staging tables
│   └── run_pipeline.py              # runs the 7 Phase 2 steps, prints the DQ results
├── sql/
│   ├── 01_schemas.sql              # schemas + staging tables
│   ├── 02_staging_clean.sql
│   ├── 03_dw_ddl.sql
│   ├── 04_load_dimensions.sql
│   ├── 05_load_facts.sql
│   ├── 06_data_quality.sql
│   ├── 07_analytical_queries.sql   # Phase 3: 14 analytical queries (Q1–Q14)
│   ├── 08_olap_queries.sql         # Phase 3: 2 ROLLUP + 2 CUBE queries
│   ├── 09_reporting_views.sql      # Phase 3: 4 views in project_reporting
│   └── 10_indexing.sql             # Phase 3: EXPLAIN (ANALYZE, BUFFERS) benchmark + 14 indexes
├── dashboard/                      # Phase 3: Power BI file (.pbix or .pbit)
├── docs/
│   ├── phase1/   # proposal, requirements, questions, fact/dimension, grain, star schema, data dictionary
│   ├── phase2/   # data cleaning report, data quality report
│   └── phase3/   # indexing report, dashboard screenshots, business insights report
├── presentation/ # final presentation (PPT)
├── data/         # NOT in the repo: you add the CSVs (git-ignored)
├── .env          # NOT in the repo: your DB credentials (git-ignored)
└── README.md
```

## 2.9 Setup and Run

Run everything on your own machine; you need a local PostgreSQL server.

1. **Install** Python 3.9+ and PostgreSQL 14+ (with pgAdmin or `psql`). For Phase 3 you also need **Power BI Desktop** (Windows).
2. **Clone and install packages**
   ```bash
   git clone https://github.com/Salmanali005/F1-Analytics-Data-Warehouse.git
   cd F1-Analytics-Data-Warehouse
   python -m venv venv
   venv\Scripts\activate          # Windows  (macOS/Linux: source venv/bin/activate)
   pip install pandas sqlalchemy psycopg2-binary python-dotenv
   ```
3. **Create an empty database**
   ```sql
   CREATE DATABASE f1_warehouse;
   ```
4. **Get the dataset** (not stored in the repo). On Kaggle download *Formula 1 World Championship* by Rohan Rao (`rohanrao/formula-1-world-championship-1950-2020`) and copy these 7 files into a `data/` folder in the repo root: `circuits.csv`, `constructors.csv`, `drivers.csv`, `races.csv`, `results.csv`, `status.csv`, `driver_standings.csv`. Or with the Kaggle CLI:
   ```bash
   pip install kaggle
   kaggle datasets download -d rohanrao/formula-1-world-championship-1950-2020 -p data --unzip
   ```
   The other files in the download (lap times, pit stops, qualifying, constructor standings) are out of scope and ignored. Row counts in this README match the version of the dataset used for the reports (1,172 races); a newer version may give slightly different totals.
5. **Create `.env` in the repo root**
   ```
   DB_USER=postgres
   DB_PASSWORD=your_password
   DB_HOST=localhost
   DB_PORT=5432
   DB_NAME=f1_warehouse
   ```
6. **Run from the repo root** (paths are relative)
   ```bash
   python etl/run_pipeline.py
   ```
   Expected: seven `[OK]` lines, the data quality table and `FAILED checks: 4`.
7. **Verify**
   ```sql
   SELECT COUNT(*) FROM project_dw.fact_race_results;                 -- 27587
   SELECT status, COUNT(*) FROM project_dw.dq_log GROUP BY status;    -- 45 PASS, 4 FAIL
   SELECT * FROM project_staging.cleaning_log ORDER BY log_id;
   ```

**Troubleshooting:** `FileNotFoundError: data/...csv` means you did not run from the repo root or a CSV is missing; `password authentication failed` or `connection refused` means check `.env` and that PostgreSQL is running; `database "f1_warehouse" does not exist` means create it first (step 3).

## 2.10 Example Queries

```sql
-- BQ1: drivers with the most wins
SELECT d.full_name, SUM(f.is_win) AS wins
FROM project_dw.fact_race_results f
JOIN project_dw.dim_driver d ON d.driver_key = f.driver_key
WHERE f.driver_key <> -1
GROUP BY d.full_name ORDER BY wins DESC LIMIT 10;

-- BQ4: circuits with the highest DNF rate (at least 100 entries)
SELECT c.circuit_name, COUNT(*) AS entries,
       ROUND(100.0 * SUM(f.is_dnf) / COUNT(*), 1) AS dnf_rate_pct
FROM project_dw.fact_race_results f
JOIN project_dw.dim_circuit c ON c.circuit_key = f.circuit_key
WHERE f.circuit_key <> -1
GROUP BY c.circuit_name HAVING COUNT(*) >= 100
ORDER BY dnf_rate_pct DESC LIMIT 10;
```

## 2.11 Limitations and Next Steps

- **Row reconciliation:** 91 of 27,678 result rows (0.33%) are not loaded because the grain is one row per driver per race. For an exact match, add `result_id` (already stored as a degenerate dimension) to the primary key and remove the `DISTINCT ON` filter.
- **Multi-winner races:** three historical races have two drivers at position 1 in the source; they are kept as recorded.
- **Status categories** come from text matching; new status values fall into `Other` until the rules are extended.
- There is no `requirements.txt` (install the packages in step 2).
- Phase 3 limitations are listed in [3.10](#310-limitations-and-next-steps).

---

# Phase 3 – OLAP Analytics, Performance Optimization and BI Dashboard

Phase 3 turns the warehouse into a decision-support system. It adds an analytical SQL layer, OLAP queries (ROLLUP and CUBE), reporting views, an indexing benchmark and a 3-page Power BI dashboard connected to the warehouse. All Phase 3 documents are in [`docs/phase3/`](docs/phase3).

**Reading the template names:** the brief uses a sales vocabulary, so the required view names (`vw_monthly_sales`, `vw_customer_analysis`, `vw_product_performance`) are kept. In this project **sales = points, orders = race entries, customers = drivers, products = constructors, region = circuit country**.

## 3.1 Requirements Checklist

| Phase 3 requirement | Where it is implemented | Status |
|---|---|:-:|
| **Analytical SQL** with SUM, AVG, COUNT; monthly trend with growth | `sql/07_analytical_queries.sql`: 14 queries; Q2 returns month, points and growth % | ✓ |
| **OLAP: ROLLUP** (Region → Category → Product with product, category, region and grand totals) | `sql/08_olap_queries.sql`: ROLLUP 1 (country → constructor nationality → constructor) and ROLLUP 2 (era → season) | ✓ |
| **OLAP: CUBE** (for example Region × Channel) | `sql/08_olap_queries.sql`: CUBE 1 (era × status category) and CUBE 2 (decade × constructor nationality) | ✓ |
| **Reporting views** `vw_monthly_sales`, `vw_customer_analysis`, `vw_product_performance` | `sql/09_reporting_views.sql` in `project_reporting` (plus a bonus `vw_circuit_analysis`) | ✓ |
| **Query optimisation:** EXPLAIN ANALYZE before, CREATE INDEX, EXPLAIN ANALYZE after, compare time and cost | `sql/10_indexing.sql` and [Indexing Report](docs/phase3/Indexing_Report_DWProject.pdf) | ✓ |
| **Power BI dashboard** connected to the warehouse: Page 1 Executive Overview, Page 2 Detailed Analysis, Page 3 Decision Page | `dashboard/` (Power BI file) and [Dashboard Screenshots](docs/phase3/Formula_1_Dashboard_Screenshots_Report.pdf) | ✓ |
| **Business Insights Report** | [`Final_Business_Insights_DWProj.pdf`](docs/phase3/Final_Business_Insights_DWProj.pdf) | ✓ |
| **Final presentation** | [`presentation/`](presentation) | ✓ |

## 3.2 Analytical SQL Layer (`sql/07_analytical_queries.sql`)

Fourteen queries written against the star schema. They all filter out the Unknown member (`key <> -1`) and use `NULLIF` to avoid division by zero. Together they answer all 10 business questions.

| Query | What it answers | Business question | Techniques |
|---|---|---|---|
| Q1 | Season points and growth % | BQ2 | `SUM`, `COUNT`, CTE, `LAG()` |
| Q2 | **Monthly points and growth %** (Month, Points, Growth) | BQ2 | CTE, `LAG()` over year and month |
| Q3 | Top 10 drivers by wins, podiums and points | BQ1 | `SUM`, `COUNT`, `ORDER BY … LIMIT` |
| Q4 | Top 3 winners in each decade | BQ1 | CTEs, `RANK() OVER (PARTITION BY decade)` |
| Q5 | Top 3 constructors by points in each season | BQ2 | CTEs, `RANK() OVER (PARTITION BY season)` |
| Q6 | Average points per entry by constructor (200+ entries) | BQ2 | `AVG`, `HAVING` |
| Q7 | Grid position vs average finish and win rate | BQ3 | `AVG`, conditional ratio |
| Q8 | Circuits with the highest DNF rate (100+ entries) | BQ4 | `SUM(is_dnf)`, `HAVING`, ratio |
| Q9 | Top 3 retirement causes in each decade | BQ5 | CTEs, `RANK() OVER (PARTITION BY decade)` |
| Q10 | Driver nationalities with the most wins | BQ6 | `SUM`, `COUNT(DISTINCT CASE …)` |
| Q11 | Championship top 3 after each round (season is a parameter, default 2021) | BQ7 | 3-table join on `fact_driver_standings` |
| Q12 | Round at which each champion first took the lead | BQ8 | three chained CTEs, `MAX`, `MIN` |
| Q13 | Drivers with the most constructors | BQ9 | `COUNT(DISTINCT …)` on the factless fact |
| Q14 | Drivers and constructors per season, with era | BQ10 | `COUNT(DISTINCT …)` |

## 3.3 OLAP Implementation (`sql/08_olap_queries.sql`)

Four queries, two `ROLLUP` and two `CUBE`. Subtotal rows are labelled with `GROUPING()` instead of showing `NULL`.

| Query | Operator | Dimensions | Measures | Output |
|---|---|---|---|---|
| ROLLUP 1 | `ROLLUP(country, constructor nationality, constructor)` (2014+) | Circuit country → Constructor nationality → Constructor | points, entries | `row_level` = **Product revenue**, **Category total**, **Region total**, **GRAND TOTAL** (`GROUPING` values 0, 1, 3, 7) |
| ROLLUP 2 | `ROLLUP(era, season)` | Era → Season | races, points, wins, DNFs | season rows, **ERA TOTAL**, **ALL ERAS** |
| CUBE 1 | `CUBE(era, status category)` | Era × Status category | entries, DNFs, DNF rate % | every combination of subtotals, including **ALL ERAS** and **ALL STATUSES** |
| CUBE 2 | `CUBE(decade, constructor nationality)` | Decade × Constructor nationality | wins, points | every combination, including **ALL DECADES** and **ALL NATIONALITIES** |

ROLLUP is used for the strict hierarchies of the model (country → nationality → constructor, era → season). CUBE is used where two independent dimensions need to be read in every direction (era × status, decade × nationality). CUBE 1 is the cross-tab behind the reliability finding on the decision page.

## 3.4 Reporting Views (`sql/09_reporting_views.sql`)

Four views in `project_reporting` pre-aggregate the warehouse for Power BI.

| View | Grain | Key columns |
|---|---|---|
| `vw_monthly_sales` | one row per year and month | races, entries, active drivers, total points, wins, podiums, DNFs, DNF rate %, `points_growth_pct` (`LAG`), `month_start` |
| `vw_customer_analysis` | one row per driver | entries, wins, podiums, points, DNFs, seasons active, constructors driven, first and last season, average points per entry, win rate %, DNF rate %, **`driver_segment`** |
| `vw_product_performance` | one row per constructor and season | races, entries, points, wins, podiums, DNFs, mechanical failures, average points per entry, DNF rate %, era |
| `vw_circuit_analysis` (bonus) | one row per circuit and season | races, entries, points, DNFs, mechanical failures, accidents, with location and country |

**Driver segments** (`vw_customer_analysis`): *Elite (10+ wins)* → *Race Winner* (1+ win) → *Podium Finisher* → *Points Scorer* → *No Points*.

## 3.5 Query Optimisation (`sql/10_indexing.sql`)

**Method:** `EXPLAIN (ANALYZE, BUFFERS)` on five analytical queries (Q8, Q11, Q4, Q5, Q12) before and after creating **14 B-tree indexes** (including two partial indexes). The dataset is about 27.6K rows in `fact_race_results` and 35.8K rows in `fact_driver_standings`.

**Indexes created**

| Target query | Indexes |
|---|---|
| Q8 | `idx_fact_results_circuit_key`; partial `idx_fact_results_dnf (circuit_key) WHERE is_dnf = 1` |
| Q11 | `idx_dim_race_season_year`; `idx_fact_standings_race_pos (race_key, standing_position)`; `idx_fact_standings_driver_key` |
| Q4 | `idx_dim_date_decade`; `idx_fact_results_date_key`; `idx_fact_results_driver_key` |
| Q5 | `idx_fact_results_constructor_key` |
| Q12 | partial `idx_fact_standings_champ_lead (driver_key, race_key) WHERE standing_position = 1` |
| Supporting | `idx_fact_results_status_key`, `idx_fact_standings_date_key`, `idx_fact_entry_driver_key`, `idx_fact_entry_constructor_key` |

**Results** (full details and plan screenshots in the [Indexing Report](docs/phase3/Indexing_Report_DWProject.pdf))

| Query | Cost before → after | Execution time before → after | Plan change |
|---|---|---|---|
| Q8 circuit DNF rate | 931.72 → 931.72 | 15.228 ms → 70.643 ms | Seq Scan kept |
| Q11 championship top 3 (2021) | 595.86 → **274.35** (-54%) | 0.341 ms → 2.106 ms | Bitmap Index Scan on `idx_dim_race_season_year`; standings use `idx_fact_standings_race_pos` |
| Q4 top winners per decade | 1511.20 → 1511.20 | 31.277 ms → 92.618 ms | Seq Scan kept |
| Q5 top constructors per season | 4407.68 → 4407.68 | 52.220 ms → 114.204 ms | Seq Scan kept |
| Q12 first championship lead | 456.39 → **116.26** (-75%) | 5.122 ms → 19.884 ms | Index Only Scan on `idx_fact_standings_champ_lead` (0 heap fetches) |

**Takeaways**
- **Selective filters benefit most.** Q11 and Q12 filter on `season_year = 2021`, `standing_position <= 3` and `standing_position = 1`, which match targeted B-tree indexes, so the planner cost falls by 54% and 75%.
- **Broad aggregations keep sequential scans.** Q8, Q4 and Q5 aggregate most of a ~27.6K-row fact table, so the planner correctly keeps the sequential scan and the cost is unchanged.
- **Execution time is not a reliable yardstick at this size.** A single `EXPLAIN ANALYZE` run on a table this small is dominated by cache and buffer state, and the "after" runs were slower in the captured screenshots even where the plan was identical (Q8, Q4, Q5). Planner cost is the fairer comparison; a larger dataset or repeated warm runs would be needed to show timing gains.

## 3.6 Power BI Dashboard

**Connection:** Power BI Desktop connects to PostgreSQL (`localhost`, database `f1_warehouse`) in Import mode. It reads the 3 facts and 7 dimensions from `project_dw` (Unknown rows excluded from the dimensions) and the 4 views from `project_reporting`.

**Model:** 14 data tables plus a `_Measure` table holding **24 DAX measures**, joined by 13 relationships (the 12 fact-to-dimension keys plus `dim_race` → `dim_season`). Theme: custom dark theme, 1920 × 1080 pages.

| Measure group | Examples |
|---|---|
| Volume | `Total Points`, `Race Entries`, `Drivers`, `Wins`, `Podiums`, `DNFs` |
| Rates | `DNF Rate %`, `Win %`, `Pole Win %`, `Avg Points per Entry`, `Mech Share %` |
| Era comparison | `DNF Pre-Hybrid`, `DNF Hybrid`, `Mech Share Hybrid` (use `REMOVEFILTERS` on `dim_season`) |
| Time and ranking | `Points LY`, `Points Growth %`, `Cumulative Points`, `Standing` |
| Decision | `Decision Text` builds the decision sentence from the measures above, so it refreshes with the data |

**Pages** (screenshots in [`Formula_1_Dashboard_Screenshots_Report.pdf`](docs/phase3/Formula_1_Dashboard_Screenshots_Report.pdf))

| Page | Required content | What the dashboard shows |
|---|---|---|
| **1. Executive Overview** | Revenue, Orders and Customers KPIs; sales trend | KPI cards for **points, race entries, drivers and DNF rate**; era slicer; drivers and points by season; total points by decade; top drivers by wins |
| **2. Detailed Analysis** | Product, regional and customer analysis | One page with four views switched by bookmarks (see below) |
| **3. Decision Page** | Management decision | Decision banner, KPI cards (Pole Win %, DNF Hybrid, Mech Share Hybrid), DNF rate by era, win % by grid position, DNF by status category, and a Decision / Why / Action / Impact / Risk panel |

**Page 2 bookmark views**

| Bookmark | Brief requirement | Visuals |
|---|---|---|
| Product (constructors and drivers) | Product analysis | Constructor points by season, total points and average points per entry by constructor, top winning drivers, decade range slider |
| Regional | Regional analysis | Map of race entries by country, DNF rate by circuit, DNFs by decade and status category, wins by nationality |
| Customer (driver segments) | Customer segmentation | Split of all drivers by segment, average points per entry by segment, constructors driven, top drivers with wins, podiums and DNF rate |
| Race and Championship | (extension, BQ3, BQ7, BQ10) | Win % and average finish by starting grid, cumulative points by round, drivers per season, round-by-round standings table, season slicer |

## 3.7 Business Insights and Decision

Full write-up: [Final Business Insights Report](docs/phase3/Final_Business_Insights_DWProj.pdf).

**Decision:** *Prioritise qualifying and one-lap pace.*

| | |
|---|---|
| **Why** | The DNF rate fell from **48.6% before the hybrid era to 17.3%** in the hybrid era, while **pole position wins 42.79%** of races (with strong shares from P2 and P3). With far fewer retirements, grid position carries more weight. |
| **Action** | Move development effort toward qualifying pace and clean starts to secure front-row slots, while keeping a smaller, focused reliability programme. |
| **Impact** | A better starting slot sharply raises win probability; win percentage is highest on pole and falls quickly further back. |
| **Risk** | Reliability is not solved: **mechanical failures are still 51% of hybrid-era DNFs**, and new technical regulations can reset reliability risk. Track the DNF rate every season. |

**Supporting findings**

| Area | Finding | Recommended action |
|---|---|---|
| Overview and eras | About 27K race entries and 861 drivers. Total points peak in the 2010s, helped by larger points scales and fewer retirements. | Compare eras by rate, not by raw points |
| Constructors and drivers | Ferrari leads all-time constructor points, then Mercedes, Red Bull and McLaren. Mercedes and Red Bull lead average points per entry. Lewis Hamilton leads wins, ahead of Michael Schumacher and Max Verstappen. | Separate long-run totals from per-entry efficiency |
| Regional | Phoenix street circuit, Long Beach and Detroit Street Circuit show the highest DNF rates. | Tailor setup and risk management to high-attrition circuits |
| Driver segments | Of 861 drivers, 508 (59%) scored no points and only 35 (4.07%) are in the Elite (10+ wins) segment. | Protect points finishes; the segment pyramid is steep |
| Grid and championship | Win percentage is highest on pole; average finish worsens steadily from the back of the grid; points gaps form from Round 1. | Prioritise qualifying |

## 3.8 Phase 3 Deliverables

| Deliverable | Location |
|---|---|
| Analytical SQL queries | [`sql/07_analytical_queries.sql`](sql/07_analytical_queries.sql) |
| OLAP queries | [`sql/08_olap_queries.sql`](sql/08_olap_queries.sql) |
| Reporting views | [`sql/09_reporting_views.sql`](sql/09_reporting_views.sql) |
| Indexing report (PDF) and benchmark script | [`docs/phase3/Indexing_Report_DWProject.pdf`](docs/phase3/Indexing_Report_DWProject.pdf), [`sql/10_indexing.sql`](sql/10_indexing.sql) |
| Power BI dashboard | [`dashboard/`](dashboard) |
| Dashboard screenshots (PDF) | [`docs/phase3/Formula_1_Dashboard_Screenshots_Report.pdf`](docs/phase3/Formula_1_Dashboard_Screenshots_Report.pdf) |
| Business insights report (PDF) | [`docs/phase3/Final_Business_Insights_DWProj.pdf`](docs/phase3/Final_Business_Insights_DWProj.pdf) |
| Final presentation (PPT) | [`presentation/F1_Analytics_Data_Warehouse.pptx`](presentation/F1_Analytics_Data_Warehouse.pptx) |

## 3.9 Run Phase 3

Phase 3 runs after the Phase 2 pipeline has built the warehouse (steps 1–7 of [2.9](#29-setup-and-run)). Run the SQL files from the repo root with `psql`, or paste them into pgAdmin's Query Tool.

```bash
psql -U postgres -d f1_warehouse -f sql/09_reporting_views.sql      # create the 4 views
psql -U postgres -d f1_warehouse -f sql/07_analytical_queries.sql   # run Q1–Q14
psql -U postgres -d f1_warehouse -f sql/08_olap_queries.sql         # run ROLLUP and CUBE queries
psql -U postgres -d f1_warehouse -f sql/10_indexing.sql             # EXPLAIN (before), then create indexes
```

1. **Views first.** Re-running `run_pipeline.py` drops and rebuilds the warehouse tables with `CASCADE`, which also drops the reporting views, so **re-run `09_reporting_views.sql` after every pipeline run**.
2. **Verify the views**
   ```sql
   SELECT driver_segment, COUNT(*) FROM project_reporting.vw_customer_analysis GROUP BY driver_segment;
   SELECT * FROM project_reporting.vw_monthly_sales ORDER BY year, month LIMIT 5;
   ```
3. **Benchmark.** `10_indexing.sql` contains the "before" `EXPLAIN (ANALYZE, BUFFERS)` statements, then the `CREATE INDEX` statements. To repeat the comparison, run the file once, then run the five `EXPLAIN` statements again (or drop the indexes and run the file again). Execution times vary between runs.
4. **Dashboard.** Open the Power BI file in `dashboard/`. If it is a `.pbit` template, Power BI asks for the PostgreSQL server (`localhost`) and database (`f1_warehouse`) and your credentials, then loads the data. Use **Refresh** after reloading the warehouse.

## 3.10 Limitations and Next Steps

- **Template-style names.** The required view names use sales vocabulary; the mapping is given at the top of Phase 3. `ROLLUP 1` labels its levels in the same vocabulary (Region, Category, Product).
- **Timing evidence.** Execution times in the indexing report come from single runs on a small dataset, so planner cost is the main comparison (see 3.5).
- **Status categories** come from text matching, so the mechanical-failure share (51% in the hybrid era) depends on those rules.
- **Pole win % reflects both driver and car.** It shows that grid position matters, not why a car qualifies well.
- **Points are not comparable across eras.** Scoring systems and season lengths changed, so use rates (DNF %, win %) when comparing eras.
- **Q11** has its season hard-coded (2021); change the `WHERE r.season_year = …` filter to inspect another season.
- **Next steps:** add `result_id` to the fact key (see 2.11), add constructor standings, lap times and pit stops, and schedule dashboard refreshes as new races are added.

## 3.11 Example Phase 3 Queries

```sql
-- Monthly points with growth (Q2 pattern, via the reporting view)
SELECT year, month, month_name, total_points, points_growth_pct
FROM project_reporting.vw_monthly_sales
ORDER BY year, month;

-- ROLLUP: points by region → category → product, with totals
SELECT CASE WHEN GROUPING(ci.country) = 1 THEN 'ALL REGIONS' ELSE ci.country END AS region,
       CASE WHEN GROUPING(k.nationality) = 1 THEN 'ALL CATEGORIES' ELSE k.nationality END AS category,
       CASE WHEN GROUPING(k.constructor_name) = 1 THEN 'ALL PRODUCTS' ELSE k.constructor_name END AS product,
       SUM(f.points) AS total_points
FROM project_dw.fact_race_results f
JOIN project_dw.dim_circuit ci    ON ci.circuit_key    = f.circuit_key
JOIN project_dw.dim_constructor k ON k.constructor_key = f.constructor_key
WHERE f.circuit_key <> -1 AND f.constructor_key <> -1
GROUP BY ROLLUP (ci.country, k.nationality, k.constructor_name);

-- Driver segmentation (reporting view)
SELECT driver_segment, COUNT(*) AS drivers, ROUND(AVG(avg_points_per_entry), 2) AS avg_points_per_entry
FROM project_reporting.vw_customer_analysis
GROUP BY driver_segment ORDER BY drivers;
```

## 3.12 Documents

| Phase | Document |
|---|---|
| 1 | [Project Proposal](docs/phase1/Project_Proposal_F1_Analytics_Data_Warehouse.pdf) · [Business Requirements](docs/phase1/Business_Requirements_Document_F1_Analytics_Data_Warehouse.pdf) · [10 Business Questions](docs/phase1/10_Business_Questions_F1_Analytics_Data_Warehouse.pdf) · [Fact & Dimension Identification](docs/phase1/Fact_Dimension_Identification_F1_Analytics_Data_Warehouse.pdf) · [Grain Definition](docs/phase1/Grain_Definition_Document_F1_Analytics_Data_Warehouse.pdf) · [Star Schema](docs/phase1/Star_Schema_F1_Analytics_Data_Warehouse.pdf) · [Data Dictionary](docs/phase1/Data_Dictionary_F1_Analytics_Data_Warehouse.xlsx) |
| 2 | [Data Cleaning Report](docs/phase2/Data_Cleaning_Report_F1_Analytics_Data_Warehouse.pdf) · [Data Quality Report](docs/phase2/Data_Quality_Report_F1_Analytics_Data_Warehouse.pdf) |
| 3 | [Indexing Report](docs/phase3/Indexing_Report_DWProject.pdf) · [Dashboard Screenshots](docs/phase3/Formula_1_Dashboard_Screenshots_Report.pdf) · [Final Business Insights Report](docs/phase3/Final_Business_Insights_DWProj.pdf) · [Final Presentation](presentation/F1_Analytics_Data_Warehouse.pptx) |

**Data source:** Ergast Formula 1 World Championship dataset via Kaggle, accepted as the single source of truth; no outside data is added.
