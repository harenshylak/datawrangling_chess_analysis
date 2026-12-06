# Independent raw-to-result tidyverse workflow.
# Run Rscript r/pipeline.R from the project root; then Rscript r/validate.R.
library(dplyr)
library(tidyr)
library(readr)
library(readxl)
library(stringr)

root <- normalizePath(".")
output <- file.path(root, "output/tidyverse")

normalize_opening <- function(text) {
  text |>
    str_to_lower(locale = "en") |>
    str_replace_all(fixed("'"), "") |>
    str_replace_all(fixed("’"), "") |>
    str_replace_all("[-:,.()+]", " ") |>
    str_squish()
}

# %% 1. Read original sources and append the five reference volumes.
chess <- read_excel(file.path(root, "data/raw/chesscom/mygames_chesscom.xlsx"),
                    trim_ws = FALSE)
parts <- lapply(letters[1:5], function(volume) {
  read_tsv(file.path(root, paste0("data/raw/lichess/", volume, ".tsv")),
           col_types = cols(.default = col_character()), trim_ws = FALSE)
})
lichess_raw <- bind_rows(parts)
raw_weather <- read_csv(
  file.path(root, "data/raw/weather/noaa_chennai_daily_raw.csv"),
  col_types = cols(.default = col_character(), DATE = col_date(),
                   PRCP = col_double(), TAVG = col_double(),
                   TMAX = col_double(), TMIN = col_double()), trim_ws = FALSE
)
aliases <- read_csv(file.path(root, "config/opening_aliases.csv"),
                    col_types = cols(.default = col_character()), trim_ws = FALSE)

# %% 2. Derive canonical families and prepare distinct observed labels.
lichess <- lichess_raw |>
  separate_wider_delim(name, delim = ":",
                       names = c("opening_family", "variation"),
                       too_few = "align_start", too_many = "merge",
                       cols_remove = FALSE)
family_reference <- lichess |>
  distinct(opening_family) |>
  mutate(family_key = normalize_opening(opening_family))
labels <- chess |>
  distinct(raw_opening = opening) |>
  mutate(normalized_opening = normalize_opening(raw_opening))
raw_reference <- family_reference |>
  select(raw_opening = opening_family, raw_exact_family = opening_family)
exact_reference <- family_reference |>
  add_count(family_key, name = "family_count") |>
  filter(family_count == 1L) |>
  select(normalized_opening = family_key,
         normalized_exact_family = opening_family)
labels <- labels |>
  left_join(raw_reference, by = join_by(raw_opening),
             relationship = "one-to-one", na_matches = "never") |>
  left_join(exact_reference, by = join_by(normalized_opening),
             relationship = "many-to-one", na_matches = "never")

# %% 3. Pair, filter and group candidates to resolve the longest unique family.
prefix_candidates <- labels |>
  filter(!is.na(normalized_opening), normalized_opening != "undefined") |>
  cross_join(family_reference) |>
  filter(normalized_opening == family_key |
           startsWith(normalized_opening, paste0(family_key, " "))) |>
  mutate(key_length = str_length(family_key))
prefix_lengths <- prefix_candidates |>
  group_by(raw_opening) |>
  summarise(key_length = max(key_length), .groups = "drop")
prefix_best <- prefix_candidates |>
  inner_join(prefix_lengths, by = join_by(raw_opening, key_length)) |>
  distinct(raw_opening, opening_family)
prefix_counts <- prefix_best |>
  count(raw_opening, name = "prefix_count")
prefix_matches <- prefix_best |>
  left_join(prefix_counts, by = join_by(raw_opening)) |>
  filter(prefix_count == 1L) |>
  select(raw_opening, prefix_family = opening_family)
labels <- labels |>
  left_join(prefix_matches, by = join_by(raw_opening),
             relationship = "one-to-one") |>
  left_join(prefix_counts, by = join_by(raw_opening),
             relationship = "one-to-one") |>
  mutate(prefix_count = coalesce(prefix_count, 0L))

# %% 4. Apply one leading alias only to unresolved, unambiguous labels.
alias_pairs <- labels |>
  filter(is.na(prefix_family), prefix_count <= 1L,
         !is.na(normalized_opening), normalized_opening != "undefined") |>
  cross_join(aliases) |>
  filter(normalized_opening == source_prefix |
           startsWith(normalized_opening, paste0(source_prefix, " "))) |>
  mutate(alias_key = paste0(
    normalize_opening(target_family),
    str_sub(normalized_opening, str_length(source_prefix) + 1L)
  ))
stopifnot(!anyDuplicated(alias_pairs$raw_opening))
alias_candidates <- alias_pairs |>
  cross_join(family_reference) |>
  filter(alias_key == family_key |
           startsWith(alias_key, paste0(family_key, " "))) |>
  mutate(key_length = str_length(family_key))
alias_lengths <- alias_candidates |>
  group_by(raw_opening) |>
  summarise(key_length = max(key_length), .groups = "drop")
alias_best <- alias_candidates |>
  inner_join(alias_lengths, by = join_by(raw_opening, key_length)) |>
  distinct(raw_opening, opening_family)
alias_counts <- alias_best |> count(raw_opening, name = "alias_count")
alias_matches <- alias_best |>
  left_join(alias_counts, by = join_by(raw_opening)) |>
  filter(alias_count == 1L) |>
  select(raw_opening, alias_family = opening_family)
labels <- labels |>
  left_join(alias_pairs |>
              select(raw_opening, opening_alias_id = alias_id,
                     alias_key, target_family),
            by = join_by(raw_opening), relationship = "one-to-one") |>
  left_join(alias_matches, by = join_by(raw_opening),
             relationship = "one-to-one") |>
  left_join(alias_counts, by = join_by(raw_opening),
             relationship = "one-to-one") |>
  mutate(
    alias_count = coalesce(alias_count, 0L),
    opening_family = coalesce(prefix_family, alias_family),
    opening_match_status = case_when(
      normalized_opening == "undefined" ~ "placeholder",
      prefix_count > 1L | alias_count > 1L ~ "ambiguous",
      !is.na(raw_exact_family) ~ "raw_exact",
      !is.na(normalized_exact_family) ~ "normalized_exact",
      !is.na(prefix_family) ~ "family_prefix",
      !is.na(alias_family) ~ "aliases",
      TRUE ~ "unmatched"
    )
  )
used_aliases <- labels |> filter(!is.na(opening_alias_id))
stopifnot(all(used_aliases$alias_family == used_aliases$target_family))
opening_lookup <- labels |>
  select(raw_opening, normalized_opening, opening_family,
         opening_match_status, opening_alias_id)

# %% 5. Prepare games and left join the unique opening lookup.
prepared_games <- chess |>
  select(game_id = gameId, game_date = gameDate,
         raw_user_result = userResult, raw_result = result,
         user_color = userColor, user_rating = userRating,
         opponent_rating = opponentRating, time_class = timeClass,
         raw_opening = opening) |>
  mutate(
    game_id = format(game_id, scientific = FALSE, trim = TRUE, digits = 22),
    game_date = as.Date(game_date, tz = "UTC"),
    result = case_when(
      str_to_lower(str_trim(raw_user_result)) == "win" ~ "Win",
      str_to_lower(str_trim(raw_user_result)) == "loss" ~ "Loss",
      str_to_lower(str_trim(raw_user_result)) == "draw" ~ "Draw",
      str_to_lower(str_trim(raw_user_result)) == "abandoned" ~ "Abandoned",
      TRUE ~ NA_character_
    ),
    analysis_eligible = result %in% c("Win", "Loss", "Draw"),
    rating_difference = user_rating - opponent_rating
  )
opening_games <- prepared_games |>
  left_join(opening_lookup, by = join_by(raw_opening),
             relationship = "many-to-one", na_matches = "never")
stopifnot(nrow(opening_games) == nrow(chess))

# %% 6. Prepare daily weather, left join by date, preserve missing measurements.
weather <- raw_weather |>
  select(weather_date = DATE, tavg_f = TAVG, prcp = PRCP,
         tmax = TMAX, tmin = TMIN) |>
  mutate(date_present = TRUE)
first_weather_date <- min(weather$weather_date)
last_weather_date <- max(weather$weather_date)
game_weather <- opening_games |>
  left_join(weather, by = join_by(game_date == weather_date),
             relationship = "many-to-one", na_matches = "never") |>
  mutate(
    weather_match = coalesce(date_present, FALSE),
    weather_status = case_when(
      weather_match ~ "matched",
      game_date < first_weather_date ~ "before_coverage",
      game_date > last_weather_date ~ "after_coverage",
      TRUE ~ "missing_date_within_coverage"
    ),
    # Conversion is conditional on the disclosed Fahrenheit interpretation.
    tavg_c = (tavg_f - 32) * 5 / 9,
    temperature_band = case_when(
      is.na(tavg_f) ~ NA_character_,
      tavg_f <= 83 ~ "cooler",
      tavg_f <= 88 ~ "moderate",
      TRUE ~ "hotter"
    )
  )
games <- game_weather |>
  select(
    game_id, game_date, raw_user_result, raw_result, result, analysis_eligible,
    user_color, user_rating, opponent_rating, rating_difference, time_class,
    raw_opening, normalized_opening, opening_family, opening_match_status,
    opening_alias_id, weather_match, weather_status, tavg_f, tavg_c,
    temperature_band, prcp
  ) |>
  arrange(game_id, .locale = "C")
stopifnot(nrow(games) == nrow(chess), !anyDuplicated(games$game_id))

# %% 7. Summarize opening and weather populations independently.
opening_summary_all <- games |>
  filter(analysis_eligible, !is.na(opening_family)) |>
  group_by(opening_family) |>
  summarise(games = n(), wins = sum(result == "Win"),
            losses = sum(result == "Loss"), draws = sum(result == "Draw"),
            .groups = "drop") |>
  mutate(win_rate = wins / games) |>
  arrange(opening_family, .locale = "C")
opening_summary_display <- opening_summary_all |>
  filter(games >= 10) |>
  arrange(desc(win_rate), desc(games), opening_family, .locale = "C")
weather_summary <- games |>
  filter(analysis_eligible, weather_match, !is.na(tavg_f)) |>
  group_by(temperature_band) |>
  summarise(games = n(), wins = sum(result == "Win"),
            losses = sum(result == "Loss"), draws = sum(result == "Draw"),
            .groups = "drop") |>
  mutate(
    win_rate = wins / games,
    band_order = case_when(temperature_band == "cooler" ~ 1L,
                          temperature_band == "moderate" ~ 2L,
                          temperature_band == "hotter" ~ 3L)
  ) |>
  select(band_order, temperature_band, games, wins, losses, draws, win_rate) |>
  arrange(band_order)

# %% 8. Save completed tables and inspectable stage evidence.
dir.create(output, recursive = TRUE, showWarnings = FALSE)
# CSV boolean spelling is an export convention; games remains a logical tibble.
games |>
  mutate(analysis_eligible = str_to_lower(as.character(analysis_eligible)),
         weather_match = str_to_lower(as.character(weather_match))) |>
  write_csv(file.path(output, "games.csv"), na = "")
write_csv(opening_summary_all, file.path(output, "opening_summary_all.csv"), na = "")
write_csv(opening_summary_display, file.path(output, "opening_summary_display.csv"), na = "")
write_csv(weather_summary, file.path(output, "weather_summary.csv"), na = "")
evidence <- file.path(output, "evidence")
dir.create(evidence, showWarnings = FALSE)
write_csv(family_reference, file.path(evidence, "family_reference.csv"), na = "")
write_csv(labels, file.path(evidence, "label_matches.csv"), na = "")
write_csv(prefix_candidates, file.path(evidence, "prefix_candidates.csv"), na = "")
write_csv(alias_pairs, file.path(evidence, "alias_candidates.csv"), na = "")
write_csv(opening_games, file.path(evidence, "opening_games.csv"), na = "")
write_csv(game_weather, file.path(evidence, "game_weather.csv"), na = "")
write_csv(lichess, file.path(evidence, "lichess_appended.csv"), na = "")

# Plotting is separate and consumes these completed summaries.
source(file.path(root, "r/plot_results.R"), local = TRUE)
make_charts(opening_summary_display, weather_summary,
            games |> filter(analysis_eligible, weather_match) |>
              summarise(dates = n_distinct(game_date)) |> pull(dates))
message("Tidyverse: ", nrow(games), " games; ",
        sum(!is.na(games$opening_family)), " opening matches.")
