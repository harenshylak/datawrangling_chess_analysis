# Read-only comparison of completed outputs; never transforms raw inputs.
# Run after Rscript r/pipeline.R: Rscript r/compare_with_pandas.R
suppressPackageStartupMessages({
  library(dplyr)
  library(readr)
  library(tibble)
})
script_arg <- grep("^--file=", commandArgs(), value = TRUE)
root <- if (length(script_arg)) {
  # Rscript encodes spaces in --file arguments as ~+~.
  script_path <- gsub("~+~", " ", sub("^--file=", "", script_arg[[1]]),
                      fixed = TRUE)
  dirname(dirname(normalizePath(script_path)))
} else normalizePath(getwd())
output <- file.path(root, "output/tidyverse")
tolerance <- 1e-10
files <- c(
  "games.csv" = "game_id", "opening_summary_all.csv" = "opening_family",
  "opening_summary_display.csv" = "opening_family",
  "weather_summary.csv" = "temperature_band", "validation_metrics.csv" = "metric"
)
real_fields <- c("tavg_f", "tavg_c", "prcp", "win_rate")
integer_fields <- c("user_rating", "opponent_rating", "rating_difference",
                    "games", "wins", "losses", "draws", "band_order", "value")
checks <- list()
differences <- list(tibble(
  file = character(), key = character(), column = character(),
  pandas = character(), tidyverse = character(), reason = character()
))
summary_rows <- list()
read_output <- function(framework, filename) {
  # Explicit text reading keeps IDs exact and exposes raw text/boolean differences.
  read_csv(file.path(root, "output", framework, filename), na = "",
           trim_ws = FALSE, col_types = cols(.default = col_character()))
}
for (filename in names(files)) {
  key <- files[[filename]]
  pandas <- read_output("pandas", filename)
  tidyverse <- read_output("tidyverse", filename)
  if (!identical(names(pandas), names(tidyverse))) {
    stop("Output schema/order differs for ", filename, call. = FALSE)
  }
  if (anyNA(pandas[[key]]) || anyNA(tidyverse[[key]]) ||
      anyDuplicated(pandas[[key]]) || anyDuplicated(tidyverse[[key]])) {
    stop("Missing or duplicate comparison key in ", filename, call. = FALSE)
  }
  joined <- full_join(
    mutate(pandas, pandas_row = TRUE),
    mutate(tidyverse, tidyverse_row = TRUE), by = key,
    suffix = c("_pandas", "_tidyverse"), relationship = "one-to-one",
    na_matches = "never"
  )
  missing_key <- is.na(joined$pandas_row) | is.na(joined$tidyverse_row)
  checks[[length(checks) + 1L]] <- tibble(
    file = filename, column = key, checked_values = nrow(joined),
    mismatches = sum(missing_key), null_mismatches = 0L,
    max_abs_difference = 0
  )
  if (any(missing_key)) {
    differences[[length(differences) + 1L]] <- tibble(
      file = filename, key = joined[[key]][missing_key], column = key,
      pandas = ifelse(is.na(joined$pandas_row[missing_key]), NA, "present"),
      tidyverse = ifelse(is.na(joined$tidyverse_row[missing_key]), NA, "present"),
      reason = "key absent in one output"
    )
  }
  for (column in setdiff(names(pandas), key)) {
    left <- joined[[paste0(column, "_pandas")]]
    right <- joined[[paste0(column, "_tidyverse")]]
    null_mismatch <- xor(is.na(left), is.na(right))
    present <- !is.na(left) & !is.na(right)
    bad <- null_mismatch
    maximum <- 0
    if (column %in% c(real_fields, integer_fields)) {
      a <- suppressWarnings(as.numeric(left))
      b <- suppressWarnings(as.numeric(right))
      invalid <- present & (!is.finite(a) | !is.finite(b))
      delta <- abs(a - b)
      allowed <- if (column %in% real_fields) tolerance else 0
      bad <- bad | invalid | (present & !invalid & delta > allowed)
      if (any(present & !invalid)) maximum <- max(delta[present & !invalid])
    } else {
      bad[present] <- left[present] != right[present]
    }
    checks[[length(checks) + 1L]] <- tibble(
      file = filename, column = column, checked_values = nrow(joined),
      mismatches = sum(bad), null_mismatches = sum(null_mismatch),
      max_abs_difference = maximum
    )
    if (any(bad)) {
      differences[[length(differences) + 1L]] <- tibble(
        file = filename, key = joined[[key]][bad], column = column,
        pandas = left[bad], tidyverse = right[bad],
        reason = ifelse(null_mismatch[bad], "null position differs",
                        "value differs or numeric value is invalid")
      )
    }
  }
  file_checks <- bind_rows(checks) |> filter(file == filename)
  summary_rows[[length(summary_rows) + 1L]] <- tibble(
    file = filename, pandas_rows = nrow(pandas), tidyverse_rows = nrow(tidyverse),
    columns_checked = ncol(pandas), checked_values = sum(file_checks$checked_values),
    mismatches = sum(file_checks$mismatches),
    null_mismatches = sum(file_checks$null_mismatches),
    max_abs_difference = max(file_checks$max_abs_difference),
    passed = all(file_checks$mismatches == 0)
  )
}
checks <- bind_rows(checks)
differences <- bind_rows(differences)
summary <- bind_rows(summary_rows)
write_csv(checks, file.path(output, "pandas_comparison_checks.csv"), na = "")
write_csv(differences, file.path(output, "pandas_comparison_differences.csv"), na = "")
summary |>
  mutate(passed = if_else(passed, "true", "false")) |>
  write_csv(file.path(output, "pandas_comparison_summary.csv"), na = "")
lines <- c(
  "# Tidyverse and Pandas Comparison", "",
  "Run `Rscript r/compare_with_pandas.R` after both independent pipelines.",
  "This comparator reads their completed exports only. It does not supply",
  "transformation data to either pipeline, recompute assignments, repair",
  "records or change the source outputs.", "",
  "| Output | Pandas rows | R rows | Columns checked | Mismatches |",
  "| --- | ---: | ---: | ---: | ---: |"
)
for (i in seq_len(nrow(summary))) {
  item <- summary[i, ]
  lines <- c(lines, paste0(
    "| ", item$file, " | ", item$pandas_rows, " | ", item$tidyverse_rows,
    " | ", item$columns_checked, " | ", item$mismatches, " |"
  ))
}
lines <- c(
  lines, "",
  paste("Total value/key mismatches:", sum(summary$mismatches)),
  paste("Total null-position mismatches:", sum(summary$null_mismatches)),
  paste("Largest numeric absolute difference:",
        format(max(summary$max_abs_difference), digits = 17)), "",
  "IDs, dates, text, booleans and null positions are compared exactly.",
  "Counts and integer values are exact numeric comparisons. Real measurements,",
  "converted temperatures and rates use the frozen absolute tolerance 1e-10.",
  "No rounding is used to hide discrepancies. Native storage types and CSV",
  "number formatting may differ while representing the same logical value.", "",
  "Both schemas must have identical column order, and keys must be unique,",
  "nonmissing and present in both outputs. The games comparison checks all",
  "962 IDs and all 22 columns, including opening family/status/alias IDs,",
  "raw text preservation, weather matches/statuses, temperature bands,",
  "ratings, eligibility and measurement missingness.", "",
  "Per-column checks and any offending keys/values are preserved in CSVs.",
  "Chart image bytes are not compared: each framework uses its own charting",
  "library to render its independently computed summaries. This comparator",
  "covers Pandas and tidyverse only; see output/cross_framework_validation.md",
  "for the separately measured four-framework comparison."
)
writeLines(lines, file.path(output, "pandas_comparison.md"), useBytes = TRUE)
print(summary, n = Inf, width = Inf)
if (nrow(differences)) stop("Unexplained Pandas/tidyverse differences remain.")
message("Pandas and tidyverse agree on all compared keys, values and null positions.")
