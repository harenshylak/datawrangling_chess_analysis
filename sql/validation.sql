-- Separate development checks; no observational transformations happen here.

CREATE TEMP VIEW source_hashes AS
SELECT filename AS source, sha256(content) AS actual_sha256
FROM read_blob([
    'data/raw/chesscom/mygames_chesscom.xlsx',
    'data/raw/lichess/a.tsv', 'data/raw/lichess/b.tsv',
    'data/raw/lichess/c.tsv', 'data/raw/lichess/d.tsv',
    'data/raw/lichess/e.tsv',
    'data/raw/weather/noaa_chennai_daily_raw.csv'
]);

CREATE TEMP TABLE source_manifest AS
SELECT * FROM read_csv(
    'output/opening_matching_evidence/source_sha256.csv', header = true, all_varchar = true
);

SELECT CASE WHEN count(*) = 7 AND bool_and(actual_sha256 = sha256)
    THEN true ELSE error('Raw source hashes differ from the reviewed snapshot') END
FROM source_hashes JOIN source_manifest USING (source);

SELECT CASE WHEN count(*) = count(DISTINCT alias_id)
    AND count(*) = count(DISTINCT source_prefix)
    AND bool_and(source_prefix = normalize_opening(source_prefix))
    AND bool_and(target_family IN (SELECT opening_family FROM family_reference))
    AND count(*) FILTER (WHERE alias_id IS NULL OR source_prefix IS NULL
                               OR target_family IS NULL) = 0
    THEN true ELSE error('Invalid or conflicting alias configuration') END
FROM aliases;

SELECT CASE WHEN count(*) = count(DISTINCT raw_opening)
    THEN true ELSE error('Multiple aliases apply to one unresolved label') END
FROM alias_candidates;

SELECT CASE WHEN count(*) FILTER (
    WHERE r.opening_family IS DISTINCT FROM a.target_family
) = 0 THEN true ELSE error('Alias resolved to the wrong target family') END
FROM alias_candidates a LEFT JOIN alias_resolution r USING (raw_opening);

SELECT CASE WHEN count(*) = (SELECT count(*) FROM opening_labels)
    AND count(*) = count(DISTINCT raw_opening)
    THEN true ELSE error('Opening lookup is not unique at raw-label grain') END
FROM opening_lookup;

SELECT CASE WHEN count(*) FILTER (WHERE
    (raw_exact_family IS NOT NULL AND raw_exact_family IS DISTINCT FROM opening_family)
    OR (normalized_exact_family IS NOT NULL
        AND normalized_exact_family IS DISTINCT FROM opening_family)
    OR (prefix_family IS NOT NULL AND prefix_family IS DISTINCT FROM opening_family)
) = 0 THEN true ELSE error('An earlier successful family was reassigned') END
FROM opening_lookup;

SELECT CASE WHEN bool_and(gameId IS NOT NULL AND gameId = trunc(gameId)
    AND gameId < 9007199254740992) AND count(*) = count(DISTINCT gameId)
    AND bool_and(userRating IS NOT NULL AND userRating = trunc(userRating))
    AND bool_and(opponentRating IS NOT NULL AND opponentRating = trunc(opponentRating))
    THEN true ELSE error('Missing, duplicate or nonintegral IDs/ratings') END
FROM raw_chess;

SELECT CASE WHEN count(*) FILTER (WHERE result IS NULL OR game_date IS NULL
    OR user_color NOT IN ('white', 'black') OR user_color IS NULL
    OR time_class NOT IN ('rapid', 'blitz', 'daily') OR time_class IS NULL) = 0
    AND (SELECT count(*) FROM raw_chess
         WHERE CAST(gameDate AS DATE) IS DISTINCT FROM
               CAST(strptime(trim(date), '%Y.%m.%d') AS DATE)) = 0
    THEN true ELSE error('Invalid dates, outcomes, colors or time classes') END
FROM prepared_games;

SELECT CASE WHEN count(*) = (SELECT count(*) FROM raw_chess)
    AND count(*) = count(DISTINCT game_id)
    THEN true ELSE error('Opening join changed the game grain') END
FROM opening_games;

SELECT CASE WHEN count(*) = count(weather_date)
    AND count(*) = count(DISTINCT weather_date)
    AND (SELECT bool_and(STATION = 'IN020040900'
                         AND NAME = 'MADRAS MINAMBAKKAM, IN') FROM raw_weather)
    THEN true ELSE error('Missing/duplicate dates or unexpected NOAA station') END
FROM weather;

SELECT CASE WHEN count(*) = (SELECT count(*) FROM raw_chess)
    AND count(*) = count(DISTINCT game_id)
    THEN true ELSE error('Weather join changed the game grain') END
FROM game_weather;

-- Measured validation metrics: every value is computed by SQL.
CREATE TEMP TABLE validation_metrics AS
SELECT 'chess_raw_rows' AS metric, CAST((SELECT count(*) FROM raw_chess) AS BIGINT) AS value
UNION ALL
SELECT 'chess_raw_columns' AS metric, CAST((SELECT count(*) FROM duckdb_columns() WHERE table_name = 'raw_chess') AS BIGINT) AS value
UNION ALL
SELECT 'chess_duplicate_game_ids' AS metric, CAST((SELECT count(*) - count(DISTINCT gameId) FROM raw_chess) AS BIGINT) AS value
UNION ALL
SELECT 'chess_missing_game_dates' AS metric, CAST((SELECT count(*) FROM raw_chess WHERE gameDate IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'chess_unique_game_dates' AS metric, CAST((SELECT count(DISTINCT CAST(gameDate AS DATE)) FROM raw_chess) AS BIGINT) AS value
UNION ALL
SELECT 'chess_raw_opening_labels' AS metric, CAST((SELECT count(DISTINCT opening) FROM raw_chess) AS BIGINT) AS value
UNION ALL
SELECT 'chess_missing_openings' AS metric, CAST((SELECT count(*) FROM raw_chess WHERE opening IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'chess_undefined_opening_games' AS metric, CAST((SELECT count(*) FROM raw_chess WHERE opening = 'Undefined') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_a_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE source_file = 'data/raw/lichess/a.tsv') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_b_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE source_file = 'data/raw/lichess/b.tsv') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_c_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE source_file = 'data/raw/lichess/c.tsv') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_d_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE source_file = 'data/raw/lichess/d.tsv') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_e_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE source_file = 'data/raw/lichess/e.tsv') AS BIGINT) AS value
UNION ALL
SELECT 'lichess_combined_rows' AS metric, CAST((SELECT count(*) FROM raw_lichess) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_complete_duplicate_rows' AS metric, CAST((SELECT (SELECT count(*) FROM raw_lichess) - count(*) FROM (SELECT DISTINCT eco, name, pgn FROM raw_lichess)) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_unique_eco_codes' AS metric, CAST((SELECT count(DISTINCT eco) FROM raw_lichess) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_unique_opening_names' AS metric, CAST((SELECT count(DISTINCT name) FROM raw_lichess) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_missing_eco' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE eco IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_missing_name' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE name IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_missing_pgn' AS metric, CAST((SELECT count(*) FROM raw_lichess WHERE pgn IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'lichess_opening_families' AS metric, CAST((SELECT count(*) FROM family_reference) AS BIGINT) AS value
UNION ALL
SELECT 'normalized_family_key_collision_rows' AS metric, CAST((SELECT coalesce(sum(n), 0) FROM (SELECT count(*) AS n FROM family_reference GROUP BY family_key HAVING count(*) > 1)) AS BIGINT) AS value
UNION ALL
SELECT 'opening_alias_rule_count' AS metric, CAST((SELECT count(*) FROM aliases) AS BIGINT) AS value
UNION ALL
SELECT 'opening_raw_exact_matched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.raw_exact_family IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_raw_exact_unmatched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.raw_exact_family IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_normalized_exact_matched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.normalized_exact_family IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_normalized_exact_unmatched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.normalized_exact_family IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_prefix_matched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.prefix_family IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_prefix_unmatched_games' AS metric, CAST((SELECT count(*) FROM raw_chess c LEFT JOIN opening_lookup l ON c.opening = l.raw_opening WHERE l.prefix_family IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_final_matched_games' AS metric, CAST((SELECT count(*) FROM games WHERE opening_family IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_final_unmatched_games' AS metric, CAST((SELECT count(*) FROM games WHERE opening_family IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_final_ambiguous_games' AS metric, CAST((SELECT count(*) FROM games WHERE opening_match_status = 'ambiguous') AS BIGINT) AS value
UNION ALL
SELECT 'opening_represented_families' AS metric, CAST((SELECT count(DISTINCT opening_family) FROM games) AS BIGINT) AS value
UNION ALL
SELECT 'rows_after_opening_join' AS metric, CAST((SELECT count(*) FROM opening_games) AS BIGINT) AS value
UNION ALL
SELECT 'unique_ids_after_opening_join' AS metric, CAST((SELECT count(DISTINCT game_id) FROM opening_games) AS BIGINT) AS value
UNION ALL
SELECT 'rows_after_weather_join' AS metric, CAST((SELECT count(*) FROM game_weather) AS BIGINT) AS value
UNION ALL
SELECT 'unique_ids_after_weather_join' AS metric, CAST((SELECT count(DISTINCT game_id) FROM game_weather) AS BIGINT) AS value
UNION ALL
SELECT 'result_win_games' AS metric, CAST((SELECT count(*) FROM games WHERE result = 'Win') AS BIGINT) AS value
UNION ALL
SELECT 'result_loss_games' AS metric, CAST((SELECT count(*) FROM games WHERE result = 'Loss') AS BIGINT) AS value
UNION ALL
SELECT 'result_draw_games' AS metric, CAST((SELECT count(*) FROM games WHERE result = 'Draw') AS BIGINT) AS value
UNION ALL
SELECT 'result_abandoned_games' AS metric, CAST((SELECT count(*) FROM games WHERE result = 'Abandoned') AS BIGINT) AS value
UNION ALL
SELECT 'analysis_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible) AS BIGINT) AS value
UNION ALL
SELECT 'opening_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND opening_family IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'opening_eligible_families' AS metric, CAST((SELECT count(*) FROM opening_summary_all) AS BIGINT) AS value
UNION ALL
SELECT 'opening_display_games' AS metric, CAST((SELECT sum(games) FROM opening_summary_display) AS BIGINT) AS value
UNION ALL
SELECT 'opening_display_families' AS metric, CAST((SELECT count(*) FROM opening_summary_display) AS BIGINT) AS value
UNION ALL
SELECT 'weather_raw_rows' AS metric, CAST((SELECT count(*) FROM raw_weather) AS BIGINT) AS value
UNION ALL
SELECT 'weather_raw_columns' AS metric, CAST((SELECT count(*) FROM duckdb_columns() WHERE table_name = 'raw_weather') AS BIGINT) AS value
UNION ALL
SELECT 'weather_duplicate_dates' AS metric, CAST((SELECT count(*) - count(DISTINCT weather_date) FROM weather) AS BIGINT) AS value
UNION ALL
SELECT 'weather_missing_calendar_dates' AS metric, CAST((SELECT date_diff('day', min(weather_date), max(weather_date)) + 1 - count(DISTINCT weather_date) FROM weather) AS BIGINT) AS value
UNION ALL
SELECT 'weather_missing_prcp' AS metric, CAST((SELECT count(*) FROM weather WHERE prcp IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_missing_tavg' AS metric, CAST((SELECT count(*) FROM weather WHERE tavg_f IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_missing_tmax' AS metric, CAST((SELECT count(*) FROM weather WHERE tmax IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_missing_tmin' AS metric, CAST((SELECT count(*) FROM weather WHERE tmin IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_date_matched_games' AS metric, CAST((SELECT count(*) FROM games WHERE weather_match) AS BIGINT) AS value
UNION ALL
SELECT 'weather_unmatched_games' AS metric, CAST((SELECT count(*) FROM games WHERE NOT weather_match) AS BIGINT) AS value
UNION ALL
SELECT 'weather_before_coverage_games' AS metric, CAST((SELECT count(*) FROM games WHERE weather_status = 'before_coverage') AS BIGINT) AS value
UNION ALL
SELECT 'weather_after_coverage_games' AS metric, CAST((SELECT count(*) FROM games WHERE weather_status = 'after_coverage') AS BIGINT) AS value
UNION ALL
SELECT 'weather_calendar_gap_games' AS metric, CAST((SELECT count(*) FROM games WHERE weather_status = 'missing_date_within_coverage') AS BIGINT) AS value
UNION ALL
SELECT 'weather_matched_tavg_games' AS metric, CAST((SELECT count(*) FROM game_weather WHERE weather_match AND tavg_f IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_matched_prcp_games' AS metric, CAST((SELECT count(*) FROM game_weather WHERE weather_match AND prcp IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_matched_tmax_games' AS metric, CAST((SELECT count(*) FROM game_weather WHERE weather_match AND tmax IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_matched_tmin_games' AS metric, CAST((SELECT count(*) FROM game_weather WHERE weather_match AND tmin IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND weather_match AND tavg_f IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_eligible_dates' AS metric, CAST((SELECT count(DISTINCT game_date) FROM games WHERE analysis_eligible AND weather_match AND tavg_f IS NOT NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_eligible_unresolved_opening_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND weather_match AND tavg_f IS NOT NULL AND opening_family IS NULL) AS BIGINT) AS value
UNION ALL
SELECT 'weather_cooler_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND temperature_band = 'cooler') AS BIGINT) AS value
UNION ALL
SELECT 'weather_moderate_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND temperature_band = 'moderate') AS BIGINT) AS value
UNION ALL
SELECT 'weather_hotter_eligible_games' AS metric, CAST((SELECT count(*) FROM games WHERE analysis_eligible AND temperature_band = 'hotter') AS BIGINT) AS value
UNION ALL
SELECT 'weather_cooler_all_games' AS metric, CAST((SELECT count(*) FROM games WHERE temperature_band = 'cooler') AS BIGINT) AS value
UNION ALL
SELECT 'weather_moderate_all_games' AS metric, CAST((SELECT count(*) FROM games WHERE temperature_band = 'moderate') AS BIGINT) AS value
UNION ALL
SELECT 'weather_hotter_all_games' AS metric, CAST((SELECT count(*) FROM games WHERE temperature_band = 'hotter') AS BIGINT) AS value
UNION ALL
SELECT 'weather_null_band_games' AS metric, CAST((SELECT count(*) FROM games WHERE temperature_band IS NULL) AS BIGINT) AS value;

CREATE TEMP TABLE validation_checks AS
SELECT e.metric, CAST(e.value AS BIGINT) AS expected_value, m.value,
       coalesce(m.value = CAST(e.value AS BIGINT), false) AS passed
FROM read_csv('config/expected_validation.csv', header = true, all_varchar = true) e
LEFT JOIN validation_metrics m USING (metric);
SELECT CASE WHEN count(*) = 73 AND count(DISTINCT metric) = 73
    AND bool_and(passed) THEN true
    ELSE error('Required numeric baseline validation failed; inspect validation_checks')
END FROM validation_checks;

CREATE TEMP TABLE quality_checks AS
SELECT 'game_date_range' AS check_name,
    min(game_date) = DATE '2014-05-16' AND max(game_date) = DATE '2026-01-08'
    AS passed FROM games
UNION ALL
SELECT 'weather_date_range', first_date = DATE '2014-05-16'
    AND last_date = DATE '2025-08-24' FROM weather_bounds
UNION ALL
SELECT 'raw_trace_fields_preserved', count(*) FILTER (WHERE
    g.raw_opening IS DISTINCT FROM r.opening
    OR g.raw_user_result IS DISTINCT FROM r.userResult
    OR g.raw_result IS DISTINCT FROM r.result
    OR g.game_date IS DISTINCT FROM CAST(r.gameDate AS DATE)
) = 0
FROM games g FULL JOIN raw_chess r
    ON g.game_id = CAST(CAST(r.gameId AS BIGINT) AS VARCHAR)
UNION ALL
SELECT 'ids_present_and_unique', count(*) = count(DISTINCT game_id)
    AND count(*) FILTER (WHERE game_id IS NULL
        OR NOT regexp_full_match(game_id, '[0-9]+')) = 0 FROM games
UNION ALL
SELECT 'opening_family_counts', count(*) FILTER (
    WHERE s.games IS DISTINCT FROM CAST(e.games AS BIGINT)
) = 0
FROM opening_summary_all s FULL JOIN read_csv(
    'output/specification_diagnostics/family_frequencies.csv', header = true, all_varchar = true
) e USING (opening_family)
UNION ALL
SELECT 'eligibility_matches_outcome', bool_and(
    analysis_eligible = (result IN ('Win', 'Loss', 'Draw'))
) FROM games
UNION ALL
SELECT 'temperature_missingness', count(*) FILTER (WHERE
    (tavg_f IS NULL) IS DISTINCT FROM (tavg_c IS NULL)
    OR (temperature_band IS NOT NULL)
       IS DISTINCT FROM (weather_match AND tavg_f IS NOT NULL)
    OR (tavg_c IS NOT NULL AND NOT isfinite(tavg_c))
) = 0 FROM games
UNION ALL
SELECT 'alias_id_status_agree', count(*) FILTER (WHERE
    (opening_match_status = 'aliases')
    IS DISTINCT FROM (opening_alias_id IS NOT NULL)
) = 0 FROM games
UNION ALL
SELECT 'no_family_for_unresolved', count(*) FILTER (WHERE
    opening_match_status IN ('placeholder', 'ambiguous', 'unmatched')
    AND opening_family IS NOT NULL
) = 0 FROM games
UNION ALL
SELECT 'summary_outcomes_reconcile', count(*) FILTER (
    WHERE games <> wins + losses + draws
       OR (games > 0 AND (win_rate IS NULL OR NOT isfinite(win_rate)
                          OR win_rate < 0 OR win_rate > 1))
       OR (games = 0 AND win_rate IS NOT NULL)
) = 0 FROM (
    SELECT games, wins, losses, draws, win_rate FROM opening_summary_all
    UNION ALL SELECT games, wins, losses, draws, win_rate FROM weather_summary
)
UNION ALL
SELECT 'opening_summary_population', (SELECT sum(games) FROM opening_summary_all)
    = (SELECT count(*) FROM games WHERE analysis_eligible AND opening_family IS NOT NULL)
UNION ALL
SELECT 'weather_summary_population', (SELECT sum(games) FROM weather_summary)
    = (SELECT count(*) FROM games WHERE analysis_eligible AND weather_match
                                           AND tavg_f IS NOT NULL)
UNION ALL
SELECT 'raw_hashes_unchanged', count(*) = 7 AND bool_and(actual_sha256 = sha256)
FROM source_hashes JOIN source_manifest USING (source);
SELECT CASE WHEN bool_and(coalesce(passed, false)) THEN true
    ELSE error('Additional data-quality check failed; inspect quality_checks') END
FROM quality_checks;

-- Synthetic records exercise safety behavior; they never enter the game data.
CREATE TEMP TABLE safety_check_results AS
WITH labels(raw_opening, text, expected_family, expected_ambiguous) AS (
    VALUES ('long', 'test accepted line', 'Test Accepted', false),
           ('boundary', 'testimony', NULL, false),
           ('tie', 'a b', NULL, true), ('missing', NULL, NULL, false),
           ('Undefined', 'test', NULL, false)
), families(opening_family, key) AS (
    VALUES ('Test', 'test'), ('Test Accepted', 'test accepted'),
           ('A-B', 'a b'), ('A B', 'a b')
), candidates AS (
    SELECT l.raw_opening, f.opening_family, length(f.key) AS key_length
    FROM labels l JOIN families f ON (f.key IS NOT NULL AND f.key <> '' AND (l.text = f.key OR starts_with(l.text, f.key || ' ')))
    WHERE normalize_opening(l.raw_opening) <> 'undefined'
), greatest AS (
    SELECT raw_opening, max(key_length) AS key_length
    FROM candidates GROUP BY raw_opening
), best AS (
    SELECT DISTINCT c.raw_opening, c.opening_family
    FROM candidates c JOIN greatest USING (raw_opening, key_length)
), resolution AS (
    SELECT raw_opening, count(*) AS n,
           CASE WHEN count(*) = 1 THEN min(opening_family) END AS family
    FROM best GROUP BY raw_opening
)
SELECT l.raw_opening AS check_name,
       (r.family IS NOT DISTINCT FROM l.expected_family)
       AND coalesce(r.n > 1, false) = l.expected_ambiguous AS passed
FROM labels l LEFT JOIN resolution r USING (raw_opening)
UNION ALL
SELECT 'normalization', normalize_opening('  Caro-Kann  Defense ') = 'caro kann defense'
    AND normalize_opening('Queen''s Pawn') = 'queens pawn'
    AND normalize_opening('Réti') = 'réti'
    AND normalize_opening(NULL::VARCHAR) IS NULL;
SELECT CASE WHEN bool_and(coalesce(passed, false)) THEN true
    ELSE error('Synthetic matching safety check failed') END
FROM safety_check_results;
