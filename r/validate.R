# Development validation of tidyverse's own raw sources and saved stage tables.
# Run after r/pipeline.R. Expected values are read only after measurement.
library(dplyr)
library(readr)
library(readxl)
library(stringr)
root <- normalizePath(".")
output <- file.path(root, "output/tidyverse")
chess <- read_excel("data/raw/chesscom/mygames_chesscom.xlsx", trim_ws = FALSE)
parts <- lapply(letters[1:5], function(v) {
  read_tsv(paste0("data/raw/lichess/", v, ".tsv"),
           col_types = cols(.default = col_character()), trim_ws = FALSE)
})
lichess <- bind_rows(parts)
raw_weather <- read_csv("data/raw/weather/noaa_chennai_daily_raw.csv",
                        col_types = cols(DATE = col_date(), PRCP = col_double(),
                                         TAVG = col_double(), TMAX = col_double(), TMIN = col_double()))
aliases <- read_csv("config/opening_aliases.csv", show_col_types = FALSE)
games <- read_csv(file.path(output, "games.csv"), trim_ws = FALSE,
                  col_types = cols(game_id = col_character(), game_date = col_date()))
opening_games <- read_csv(file.path(output, "evidence/opening_games.csv"),
                          col_types = cols(game_id = col_character()), trim_ws = FALSE)
joined <- read_csv(file.path(output, "evidence/game_weather.csv"),
                   col_types = cols(game_id = col_character()), trim_ws = FALSE)
labels <- read_csv(file.path(output, "evidence/label_matches.csv"),
                   show_col_types = FALSE, trim_ws = FALSE)
families <- read_csv(file.path(output, "evidence/family_reference.csv"),
                     show_col_types = FALSE, trim_ws = FALSE)
full <- read_csv(file.path(output, "opening_summary_all.csv"), show_col_types = FALSE)
display <- read_csv(file.path(output, "opening_summary_display.csv"), show_col_types = FALSE)
weather_summary <- read_csv(file.path(output, "weather_summary.csv"), show_col_types = FALSE)
opening_sample <- games |> filter(analysis_eligible, !is.na(opening_family))
weather_sample <- games |> filter(analysis_eligible, weather_match, !is.na(tavg_f))
stage_games <- chess |>
  left_join(labels, by = c("opening" = "raw_opening"), relationship = "many-to-one")
collisions <- families |> add_count(family_key) |> filter(n > 1)

metrics <- list(
  chess_raw_rows = nrow(chess), chess_raw_columns = ncol(chess),
  chess_duplicate_game_ids = sum(duplicated(chess$gameId)),
  chess_missing_game_dates = sum(is.na(chess$gameDate)),
  chess_unique_game_dates = n_distinct(chess$gameDate),
  chess_raw_opening_labels = n_distinct(chess$opening),
  chess_missing_openings = sum(is.na(chess$opening)),
  chess_undefined_opening_games = sum(chess$opening == "Undefined"),
  lichess_combined_rows = nrow(lichess),
  lichess_complete_duplicate_rows = sum(duplicated(lichess)),
  lichess_unique_eco_codes = n_distinct(lichess$eco),
  lichess_unique_opening_names = n_distinct(lichess$name),
  lichess_missing_eco = sum(is.na(lichess$eco)),
  lichess_missing_name = sum(is.na(lichess$name)),
  lichess_missing_pgn = sum(is.na(lichess$pgn)),
  lichess_opening_families = nrow(families),
  normalized_family_key_collision_rows = nrow(collisions),
  opening_alias_rule_count = nrow(aliases),
  opening_final_matched_games = sum(!is.na(games$opening_family)),
  opening_final_unmatched_games = sum(is.na(games$opening_family)),
  opening_final_ambiguous_games = sum(games$opening_match_status == "ambiguous"),
  opening_represented_families = n_distinct(games$opening_family, na.rm = TRUE),
  rows_after_opening_join = nrow(opening_games),
  unique_ids_after_opening_join = n_distinct(opening_games$game_id),
  rows_after_weather_join = nrow(joined), unique_ids_after_weather_join = n_distinct(joined$game_id),
  analysis_eligible_games = sum(games$analysis_eligible),
  opening_eligible_games = nrow(opening_sample), opening_eligible_families = nrow(full),
  opening_display_games = sum(display$games), opening_display_families = nrow(display),
  weather_raw_rows = nrow(raw_weather), weather_raw_columns = ncol(raw_weather),
  weather_duplicate_dates = sum(duplicated(raw_weather$DATE)),
  weather_missing_calendar_dates = length(setdiff(
    seq(min(raw_weather$DATE), max(raw_weather$DATE), by = "day"), raw_weather$DATE)),
  weather_date_matched_games = sum(games$weather_match),
  weather_unmatched_games = sum(!games$weather_match),
  weather_before_coverage_games = sum(games$weather_status == "before_coverage"),
  weather_after_coverage_games = sum(games$weather_status == "after_coverage"),
  weather_calendar_gap_games = sum(games$weather_status == "missing_date_within_coverage"),
  weather_eligible_games = nrow(weather_sample),
  weather_eligible_dates = n_distinct(weather_sample$game_date),
  weather_eligible_unresolved_opening_games = sum(is.na(weather_sample$opening_family)),
  weather_null_band_games = sum(is.na(games$temperature_band))
)
for (i in seq_along(parts)) metrics[[paste0("lichess_", letters[i], "_rows")]] <- nrow(parts[[i]])
for (stage in c("raw_exact", "normalized_exact", "prefix")) {
  column <- paste0(stage, "_family")
  metrics[[paste0("opening_", stage, "_matched_games")]] <- sum(!is.na(stage_games[[column]]))
  metrics[[paste0("opening_", stage, "_unmatched_games")]] <- sum(is.na(stage_games[[column]]))
}
for (outcome in c("Win", "Loss", "Draw", "Abandoned")) {
  metrics[[paste0("result_", tolower(outcome), "_games")]] <- sum(games$result == outcome)
}
for (field in c("PRCP", "TAVG", "TMAX", "TMIN")) {
  metrics[[paste0("weather_missing_", tolower(field))]] <- sum(is.na(raw_weather[[field]]))
  column <- if (field == "TAVG") "tavg_f" else tolower(field)
  metrics[[paste0("weather_matched_", tolower(field), "_games")]] <-
    sum(joined$weather_match & !is.na(joined[[column]]))
}
for (band in c("cooler", "moderate", "hotter")) {
  metrics[[paste0("weather_", band, "_all_games")]] <- sum(games$temperature_band == band, na.rm = TRUE)
  metrics[[paste0("weather_", band, "_eligible_games")]] <- sum(weather_sample$temperature_band == band)
}
observed <- tibble(metric = names(metrics), value = as.numeric(unlist(metrics))) |> arrange(metric)
expected <- read_csv("config/expected_validation.csv", show_col_types = FALSE)
checks <- expected |> rename(expected_value = value) |>
  full_join(observed, by = "metric", relationship = "one-to-one") |>
  mutate(passed = !is.na(value) & value == expected_value)
stopifnot(nrow(checks) == 73L, all(checks$passed), nrow(games) == nrow(chess),
          ncol(games) == 22L, !anyDuplicated(games$game_id), !anyNA(games$game_id),
          all(games$result %in% c("Win", "Loss", "Draw", "Abandoned")),
          !anyDuplicated(raw_weather$DATE), !anyNA(raw_weather$DATE),
          all(raw_weather$STATION == "IN020040900"),
          all(raw_weather$NAME == "MADRAS MINAMBAKKAM, IN"),
          !anyDuplicated(aliases$alias_id), !anyDuplicated(aliases$source_prefix),
          !anyNA(aliases), all(aliases$target_family %in% families$opening_family),
          identical(is.na(games$tavg_c), is.na(games$tavg_f)),
          identical(!is.na(games$temperature_band), games$weather_match & !is.na(games$tavg_f)),
          identical(!is.na(games$opening_alias_id), games$opening_match_status == "aliases"),
          min(games$game_date) == as.Date("2014-05-16"),
          max(games$game_date) == as.Date("2026-01-08"),
          min(raw_weather$DATE) == as.Date("2014-05-16"),
          max(raw_weather$DATE) == as.Date("2025-08-24"),
          all(as.Date(str_trim(chess$date), "%Y.%m.%d") == as.Date(chess$gameDate)))
trace <- tibble(game_id = format(chess$gameId, scientific = FALSE, trim = TRUE, digits = 22)) |>
  left_join(games, by = "game_id", relationship = "one-to-one")
stopifnot(identical(trace$raw_opening, chess$opening),
          identical(trace$raw_user_result, chess$userResult), identical(trace$raw_result, chess$result))
for (column in c("raw_exact_family", "normalized_exact_family", "prefix_family")) {
  rows <- !is.na(labels[[column]])
  stopifnot(all(labels[[column]][rows] == labels$opening_family[rows]))
}
for (table in list(full, display, weather_summary)) {
  stopifnot(all(table$games == table$wins + table$losses + table$draws),
            all(between(table$win_rate, 0, 1)))
}
stopifnot(sum(full$games) == nrow(opening_sample),
          sum(weather_summary$games) == nrow(weather_sample))
manifest <- read_csv("output/opening_matching_evidence/source_sha256.csv", show_col_types = FALSE)
hashes <- vapply(manifest$source, function(path) digest::digest(file = path, algo = "sha256"), character(1))
stopifnot(identical(unname(hashes), manifest$sha256))
write_csv(observed, file.path(output, "validation_metrics.csv"))
write_csv(checks, file.path(output, "validation_checks.csv"))
jsonlite::write_json(list(specification_version = "1.0",
                          implementation_style = "course-style explicit stages",
                          R_version = as.character(getRversion()),
                          raw_sha256 = as.list(setNames(hashes, manifest$source))),
                     file.path(output, "run_metadata.json"), auto_unbox = TRUE, pretty = TRUE)
writeLines(c("# Tidyverse validation", "", "All 73 independently measured checks passed.",
             "All 962 games and 22 fields, original trace text and seven raw hashes are preserved.",
             "The core workflow is r/pipeline.R; this file performs separate development checks."),
            file.path(output, "validation_report.md"))
message("Tidyverse validation: all 73 measured checks passed; seven raw hashes unchanged.")
