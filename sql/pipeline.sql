-- Independent course-style SQL workflow; specification 1.0 is unchanged.
-- Run through sql/run_pipeline.py, which executes SQL and exports results only.

-- %% 1. Read original sources directly in DuckDB.

LOAD excel;

-- Explicit XLSX types avoid incorrect inference from the first blank wonBy cell.

CREATE TEMP TABLE raw_chess (
    userAccuracy DOUBLE, opponentAccuracy DOUBLE, gameUrl VARCHAR,
    gameId DOUBLE, timeClass VARCHAR, fen VARCHAR, userColor VARCHAR,
    userRating DOUBLE, opponent VARCHAR, opponentRating DOUBLE,
    opponentUrl VARCHAR, result VARCHAR, wonBy VARCHAR, date VARCHAR,
    openingUrl VARCHAR, opening VARCHAR, startTime VARCHAR, endTime VARCHAR,
    moveCount DOUBLE, outcome VARCHAR, gameDate TIMESTAMP,
    gameTimestamp TIMESTAMP, userResult VARCHAR,
    gameNum_timeClass DOUBLE, gameNum_overall DOUBLE
);

COPY raw_chess FROM 'data/raw/chesscom/mygames_chesscom.xlsx'
    (FORMAT xlsx, HEADER true, SHEET 'Sheet1');

CREATE TEMP TABLE raw_lichess AS
SELECT eco, name, pgn, filename AS source_file
FROM read_csv([
    'data/raw/lichess/a.tsv', 'data/raw/lichess/b.tsv',
    'data/raw/lichess/c.tsv', 'data/raw/lichess/d.tsv',
    'data/raw/lichess/e.tsv'
], delim = '\t', header = true, all_varchar = true, filename = true);

CREATE TEMP TABLE raw_weather AS
SELECT * FROM read_csv('data/raw/weather/noaa_chennai_daily_raw.csv',
                      header = true, all_varchar = true);

CREATE TEMP TABLE aliases AS
SELECT * FROM read_csv('config/opening_aliases.csv', header = true, all_varchar = true);

-- Small shared text expression; all table transformations below use ordinary SQL.

CREATE MACRO normalize_opening(txt) AS
    trim(regexp_replace(
        translate(replace(replace(lower(txt), '''', ''), '’', ''),
                  '-:,.()+', '       '), '\s+', ' ', 'g'
    ));

-- %% 2. Derive distinct canonical families and normalize comparison keys.

CREATE TEMP TABLE lichess_reference AS
SELECT *, split_part(name, ':', 1) AS opening_family FROM raw_lichess;

CREATE TEMP TABLE family_reference AS
SELECT DISTINCT opening_family, normalize_opening(opening_family) AS family_key
FROM lichess_reference;

CREATE TEMP TABLE opening_labels AS
SELECT DISTINCT opening AS raw_opening,
       normalize_opening(opening) AS normalized_opening
FROM raw_chess;

-- %% 3. Form candidates, then group to select a unique longest family.

CREATE TEMP TABLE initial_candidates AS
SELECT 'raw_exact' AS stage, l.raw_opening, f.opening_family,
       length(f.opening_family) AS key_length
FROM opening_labels l JOIN family_reference f ON l.raw_opening = f.opening_family
WHERE l.normalized_opening <> 'undefined'
UNION ALL
SELECT 'normalized_exact', l.raw_opening, f.opening_family, length(f.family_key)
FROM opening_labels l JOIN family_reference f
    ON l.normalized_opening = f.family_key
WHERE l.normalized_opening <> 'undefined'
UNION ALL
SELECT 'prefix', l.raw_opening, f.opening_family, length(f.family_key)
FROM opening_labels l JOIN family_reference f
    ON (f.family_key IS NOT NULL AND f.family_key <> ''
        AND (l.normalized_opening = f.family_key OR starts_with(l.normalized_opening, f.family_key || ' ')))
WHERE l.normalized_opening <> 'undefined';

CREATE TEMP TABLE initial_resolution AS
WITH greatest AS (
    SELECT stage, raw_opening, max(key_length) AS key_length
    FROM initial_candidates GROUP BY stage, raw_opening
), best AS (
    SELECT DISTINCT c.stage, c.raw_opening, c.opening_family
    FROM initial_candidates c JOIN greatest g
    USING (stage, raw_opening, key_length)
)
SELECT stage, raw_opening, count(*) AS candidate_count,
       CASE WHEN count(*) = 1 THEN min(opening_family) END AS opening_family
FROM best GROUP BY stage, raw_opening;

-- %% 4. Apply one documented leading alias only on unresolved labels.

CREATE TEMP TABLE alias_candidates AS
SELECT l.raw_opening, l.normalized_opening, a.alias_id, a.source_prefix,
       a.target_family,
       normalize_opening(a.target_family)
           || substring(l.normalized_opening, length(a.source_prefix) + 1)
           AS effective_key
FROM opening_labels l
LEFT JOIN initial_resolution p ON p.stage = 'prefix'
    AND p.raw_opening = l.raw_opening
CROSS JOIN aliases a
WHERE p.opening_family IS NULL AND coalesce(p.candidate_count, 0) <= 1
    AND l.normalized_opening <> 'undefined'
    AND (a.source_prefix IS NOT NULL AND a.source_prefix <> ''
        AND (l.normalized_opening = a.source_prefix OR starts_with(l.normalized_opening, a.source_prefix || ' ')));

CREATE TEMP TABLE alias_family_candidates AS
SELECT a.raw_opening, f.opening_family, length(f.family_key) AS key_length
FROM alias_candidates a JOIN family_reference f
    ON (f.family_key IS NOT NULL AND f.family_key <> ''
        AND (a.effective_key = f.family_key OR starts_with(a.effective_key, f.family_key || ' ')));

CREATE TEMP TABLE alias_resolution AS
WITH greatest AS (
    SELECT raw_opening, max(key_length) AS key_length
    FROM alias_family_candidates GROUP BY raw_opening
), best AS (
    SELECT DISTINCT c.raw_opening, c.opening_family
    FROM alias_family_candidates c JOIN greatest g
    USING (raw_opening, key_length)
)
SELECT raw_opening, count(*) AS candidate_count,
       CASE WHEN count(*) = 1 THEN min(opening_family) END AS opening_family
FROM best GROUP BY raw_opening;

CREATE TEMP TABLE opening_lookup AS
SELECT l.raw_opening, l.normalized_opening,
       coalesce(p.opening_family, ar.opening_family) AS opening_family,
       CASE
           WHEN l.normalized_opening = 'undefined' THEN 'placeholder'
           WHEN p.candidate_count > 1 OR ar.candidate_count > 1 THEN 'ambiguous'
           WHEN r.opening_family IS NOT NULL THEN 'raw_exact'
           WHEN n.opening_family IS NOT NULL THEN 'normalized_exact'
           WHEN p.opening_family IS NOT NULL THEN 'family_prefix'
           WHEN ar.opening_family IS NOT NULL THEN 'aliases'
           ELSE 'unmatched'
       END AS opening_match_status,
       a.alias_id AS opening_alias_id,
       r.opening_family AS raw_exact_family,
       n.opening_family AS normalized_exact_family,
       p.opening_family AS prefix_family
FROM opening_labels l
LEFT JOIN initial_resolution r ON r.stage = 'raw_exact'
    AND r.raw_opening = l.raw_opening
LEFT JOIN initial_resolution n ON n.stage = 'normalized_exact'
    AND n.raw_opening = l.raw_opening
LEFT JOIN initial_resolution p ON p.stage = 'prefix'
    AND p.raw_opening = l.raw_opening
LEFT JOIN alias_candidates a ON a.raw_opening = l.raw_opening
LEFT JOIN alias_resolution ar ON ar.raw_opening = l.raw_opening;

-- %% 5. Prepare games and left join the unique opening lookup.

CREATE TEMP TABLE prepared_games AS
WITH recoded AS (
    SELECT CAST(CAST(gameId AS BIGINT) AS VARCHAR) AS game_id,
           CAST(gameDate AS DATE) AS game_date,
           userResult AS raw_user_result, result AS raw_result,
           CASE lower(trim(userResult))
               WHEN 'win' THEN 'Win' WHEN 'loss' THEN 'Loss'
               WHEN 'draw' THEN 'Draw' WHEN 'abandoned' THEN 'Abandoned'
           END AS result,
           userColor AS user_color, CAST(userRating AS BIGINT) AS user_rating,
           CAST(opponentRating AS BIGINT) AS opponent_rating,
           CAST(userRating - opponentRating AS BIGINT) AS rating_difference,
           timeClass AS time_class, opening AS raw_opening
    FROM raw_chess
)
SELECT *, result IN ('Win', 'Loss', 'Draw') AS analysis_eligible FROM recoded;

CREATE TEMP TABLE opening_games AS
SELECT g.*, l.normalized_opening, l.opening_family,
       l.opening_match_status, l.opening_alias_id
FROM prepared_games g LEFT JOIN opening_lookup l USING (raw_opening);

-- %% 6. Prepare daily weather and preserve unmatched dates and measurements.

CREATE TEMP TABLE weather AS
SELECT CAST(DATE AS DATE) AS weather_date,
       CAST(TAVG AS DOUBLE) AS tavg_f, CAST(PRCP AS DOUBLE) AS prcp,
       CAST(TMAX AS DOUBLE) AS tmax, CAST(TMIN AS DOUBLE) AS tmin
FROM raw_weather;

CREATE TEMP TABLE weather_bounds AS
SELECT min(weather_date) AS first_date, max(weather_date) AS last_date FROM weather;

-- Celsius and bands are conditional on the disclosed Fahrenheit interpretation.

CREATE TEMP TABLE game_weather AS
SELECT g.*, w.tavg_f, w.prcp, w.tmax, w.tmin,
       w.weather_date IS NOT NULL AS weather_match,
       CASE WHEN w.weather_date IS NOT NULL THEN 'matched'
            WHEN g.game_date < b.first_date THEN 'before_coverage'
            WHEN g.game_date > b.last_date THEN 'after_coverage'
            ELSE 'missing_date_within_coverage' END AS weather_status
FROM opening_games g LEFT JOIN weather w ON g.game_date = w.weather_date
CROSS JOIN weather_bounds b;

CREATE TEMP TABLE games AS
SELECT game_id, game_date, raw_user_result, raw_result, result,
       analysis_eligible, user_color, user_rating, opponent_rating,
       rating_difference, time_class, raw_opening, normalized_opening,
       opening_family, opening_match_status, opening_alias_id,
       weather_match, weather_status, tavg_f,
       (tavg_f - 32.0) * 5.0 / 9.0 AS tavg_c,
       CASE WHEN NOT weather_match OR tavg_f IS NULL THEN NULL
            WHEN tavg_f <= 83 THEN 'cooler'
            WHEN tavg_f <= 88 THEN 'moderate'
            ELSE 'hotter' END AS temperature_band,
       prcp
FROM game_weather;

-- %% 7. Summarize opening and weather populations independently.

CREATE TEMP TABLE opening_summary_all AS
WITH grouped AS (
    SELECT opening_family, count(*) AS games,
           sum(CASE WHEN result = 'Win' THEN 1 ELSE 0 END)::BIGINT AS wins,
           sum(CASE WHEN result = 'Loss' THEN 1 ELSE 0 END)::BIGINT AS losses,
           sum(CASE WHEN result = 'Draw' THEN 1 ELSE 0 END)::BIGINT AS draws
    FROM games WHERE analysis_eligible AND opening_family IS NOT NULL
    GROUP BY opening_family
)
SELECT *, wins::DOUBLE / games AS win_rate FROM grouped;

CREATE TEMP TABLE opening_summary_display AS
SELECT * FROM opening_summary_all WHERE games >= 10;

CREATE TEMP TABLE weather_summary AS
WITH band_order(band_order, temperature_band) AS (
    VALUES (1, 'cooler'), (2, 'moderate'), (3, 'hotter')
), grouped AS (
    SELECT temperature_band, count(*) AS games,
           sum(CASE WHEN result = 'Win' THEN 1 ELSE 0 END)::BIGINT AS wins,
           sum(CASE WHEN result = 'Loss' THEN 1 ELSE 0 END)::BIGINT AS losses,
           sum(CASE WHEN result = 'Draw' THEN 1 ELSE 0 END)::BIGINT AS draws
    FROM games WHERE analysis_eligible AND weather_match AND tavg_f IS NOT NULL
    GROUP BY temperature_band
)
SELECT b.band_order, b.temperature_band, coalesce(g.games, 0) AS games,
       coalesce(g.wins, 0) AS wins, coalesce(g.losses, 0) AS losses,
       coalesce(g.draws, 0) AS draws,
       g.wins::DOUBLE / nullif(g.games, 0) AS win_rate
FROM band_order b LEFT JOIN grouped g USING (temperature_band);
