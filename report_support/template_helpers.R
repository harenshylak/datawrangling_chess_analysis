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
