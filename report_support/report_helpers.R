# Presentation helpers. These read validated exports; they do not implement a
# fifth raw-to-analysis pipeline or refresh Excel during Quarto rendering.
library(dplyr)
library(readr)
library(stringr)
library(knitr)

options(knitr.kable.NA = "—", scipen = 999)
knitr::opts_chunk$set(echo = FALSE, warning = FALSE, message = FALSE)

read_output <- function(framework, file) {
  read_csv(file.path("output", framework, paste0(file, ".csv")),
           show_col_types = FALSE, progress = FALSE,
           col_types = cols(.default = col_character()))
}
numeric_columns <- function(data, columns) {
  data |> mutate(across(all_of(columns), as.numeric))
}
frameworks <- c("pandas", "tidyverse", "duckdb", "power_query")
metrics <- lapply(frameworks, function(f) {
  read_output(f, "validation_metrics") |> numeric_columns("value")
}) |> setNames(frameworks)
checks <- lapply(frameworks, function(f) read_output(f, "validation_checks")) |>
  setNames(frameworks)
stopifnot(all(vapply(checks, function(x) nrow(x) == 73 &&
  all(tolower(x$passed) == "true"), logical(1))))
for (framework in frameworks) {
  stopifnot(identical(metrics$pandas |> arrange(metric),
                      metrics[[framework]] |> arrange(metric)))
}
metric <- function(name, framework = "pandas") {
  value <- metrics[[framework]]$value[metrics[[framework]]$metric == name]
  stopifnot(length(value) == 1)
  value
}
games <- read_output("pandas", "games") |>
  numeric_columns(c("tavg_f", "tavg_c", "prcp"))
labels <- read_csv("output/pandas/evidence/label_matches.csv", show_col_types = FALSE,
                  progress = FALSE, col_types = cols(.default = col_character()))
opening_all <- read_output("pandas", "opening_summary_all") |>
  numeric_columns(c("games", "wins", "losses", "draws", "win_rate"))
opening_display <- read_output("pandas", "opening_summary_display") |>
  numeric_columns(c("games", "wins", "losses", "draws", "win_rate"))
weather_summary <- read_output("pandas", "weather_summary") |>
  numeric_columns(c("band_order", "games", "wins", "losses", "draws", "win_rate"))
comparison <- read_csv("output/power_query/comparison_summary.csv", show_col_types = FALSE,
                       progress = FALSE)
stopifnot(nrow(comparison) == 15, all(comparison$passed),
          all(comparison$mismatches == 0))
source_manifest <- read_csv("output/opening_matching_evidence/source_sha256.csv",
                           show_col_types = FALSE, progress = FALSE)
stopifnot(nrow(source_manifest) == 7)
for (i in seq_len(nrow(source_manifest))) {
  stopifnot(digest::digest(file = source_manifest$source[i], algo = "sha256") ==
              source_manifest$sha256[i])
}

tbl <- function(data, caption = NULL, digits = 2, escape = TRUE) {
  cat('\n<div class="table-wrap">\n')
  print(knitr::kable(data, format = "html", escape = escape, row.names = FALSE,
                    caption = caption, digits = digits))
  cat('\n</div>\n')
}
rate_table <- function(data) {
  data |> mutate(win_rate = sprintf("%.1f%%", win_rate * 100)) |>
    rename(`Opening family` = opening_family, Games = games, Wins = wins,
           Losses = losses, Draws = draws, `Win rate` = win_rate)
}
source_block <- function(path, language, label = path) {
  code <- readLines(path, warn = FALSE, encoding = "UTF-8")
  cat('\n<details class="source-code"><summary>',
      htmltools::htmlEscape(paste0(label, " · ", length(code), " lines")),
      '</summary><div>\n\n', sep = "")
  cat(paste0("```", language, "\n"), paste(code, collapse = "\n"),
      "\n```\n\n</div></details>\n", sep = "")
}
download_link <- function(path, label, mime, filename = basename(path)) {
  encoded <- base64enc::base64encode(path, linewidth = 0)
  cat('<a class="download" download="', htmltools::htmlEscape(filename),
      '" href="data:', mime, ';base64,', encoded, '">',
      htmltools::htmlEscape(label), '</a>\n', sep = "")
}
family_sample <- function(framework) {
  read_output(framework, "games") |>
    select(game_id, game_date, opening_family, opening_match_status, weather_status) |>
    slice_head(n = 5) |>
    rename(`Game ID` = game_id, Date = game_date, `Opening family` = opening_family,
           `Opening stage` = opening_match_status, Weather = weather_status)
}
stage_counts <- c(
  metric("opening_raw_exact_matched_games"), metric("opening_normalized_exact_matched_games"),
  metric("opening_prefix_matched_games"), metric("opening_final_matched_games"))
stage_table <- data.frame(
  Stage = c("Raw family equality", "Normalized equality", "Longest family prefix", "After reviewed naming rules"),
  `Matched games` = sprintf("%d (%.2f%%)", as.integer(stage_counts), stage_counts / nrow(games) * 100),
  `Unmatched games` = as.integer(nrow(games) - stage_counts),
  check.names = FALSE
)
