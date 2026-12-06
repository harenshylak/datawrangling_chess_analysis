# Run SQL checks and exports on the report's DBI connection.
# Opening resolution, joins and summaries stay in the displayed SQL stages.

sql_course_prepare <- function(con, extension_dir = ".duckdb_extensions") {
  extension_dir <- normalizePath(extension_dir, mustWork = TRUE)
  DBI::dbExecute(
    con,
    paste("SET extension_directory =", DBI::dbQuoteString(con, extension_dir))
  )
  DBI::dbExecute(con, "LOAD excel")
  invisible(con)
}

sql_course_validate_export <- function(con, output_dir = "output/duckdb") {
  checks_sql <- paste(readLines("sql/validation.sql", warn = FALSE), collapse = "\n")
  DBI::dbExecute(con, checks_sql)

  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  evidence_dir <- file.path(output_dir, "evidence")
  dir.create(evidence_dir, recursive = TRUE, showWarnings = FALSE)

  exports <- c(
    games = "SELECT * FROM games ORDER BY game_id",
    opening_summary_all = paste(
      "SELECT * FROM opening_summary_all ORDER BY opening_family"
    ),
    opening_summary_display = paste(
      "SELECT * FROM opening_summary_display",
      "ORDER BY win_rate DESC, games DESC, opening_family"
    ),
    weather_summary = "SELECT * FROM weather_summary ORDER BY band_order",
    validation_metrics = "SELECT * FROM validation_metrics ORDER BY metric",
    validation_checks = "SELECT * FROM validation_checks ORDER BY metric",
    quality_checks = "SELECT * FROM quality_checks ORDER BY check_name",
    safety_check_results = "SELECT * FROM safety_check_results ORDER BY check_name"
  )
  evidence <- c(
    lichess_appended = "SELECT * FROM lichess_reference",
    family_reference = "SELECT * FROM family_reference ORDER BY opening_family",
    label_matches = "SELECT * FROM opening_lookup ORDER BY raw_opening",
    prefix_candidates = "SELECT * FROM initial_candidates WHERE stage = 'prefix'",
    alias_candidates = "SELECT * FROM alias_candidates ORDER BY raw_opening",
    opening_games = "SELECT * FROM opening_games ORDER BY game_id",
    game_weather = "SELECT * FROM game_weather ORDER BY game_id",
    source_hashes = "SELECT * FROM source_hashes ORDER BY source"
  )

  # SQL writes its own tables, preserving identifiers, dates and null values.
  for (name in names(exports)) {
    target <- file.path(output_dir, paste0(name, ".csv"))
    DBI::dbExecute(con, paste0(
      "COPY (", exports[[name]], ") TO ", DBI::dbQuoteString(con, target),
      " (FORMAT CSV, HEADER true, NULL '', DATEFORMAT '%Y-%m-%d')"
    ))
  }
  for (name in names(evidence)) {
    target <- file.path(evidence_dir, paste0(name, ".csv"))
    DBI::dbExecute(con, paste0(
      "COPY (", evidence[[name]], ") TO ", DBI::dbQuoteString(con, target),
      " (FORMAT CSV, HEADER true, NULL '', DATEFORMAT '%Y-%m-%d')"
    ))
  }

  source_hashes <- DBI::dbGetQuery(
    con, "SELECT source, actual_sha256 FROM source_hashes ORDER BY source"
  )
  sql_hashes <- DBI::dbGetQuery(con, paste(
    "SELECT filename, sha256(content) AS hash FROM read_blob(",
    "['sql/pipeline.sql', 'sql/validation.sql']) ORDER BY filename"
  ))
  metadata <- list(
    specification_version = "1.0",
    implementation_style = "explicit SQL stages executed through the course DBI connection",
    execution_host = "R DBI / duckdb; no Python SQL host used by the report",
    duckdb_version = DBI::dbGetQuery(con, "SELECT version() AS version")$version[[1]],
    r_duckdb_package_version = as.character(utils::packageVersion("duckdb")),
    raw_sha256 = as.list(stats::setNames(
      source_hashes$actual_sha256, source_hashes$source
    )),
    sql_sha256 = as.list(stats::setNames(
      sql_hashes$hash, basename(sql_hashes$filename)
    ))
  )
  jsonlite::write_json(
    metadata, file.path(output_dir, "run_metadata.json"),
    auto_unbox = TRUE, pretty = TRUE
  )

  summary <- DBI::dbGetQuery(con, paste(
    "SELECT 'Baseline checks' AS check_group, count(*) AS checks,",
    "count(*) FILTER (WHERE passed) AS passed FROM validation_checks",
    "UNION ALL SELECT 'Quality checks', count(*),",
    "count(*) FILTER (WHERE passed) FROM quality_checks",
    "UNION ALL SELECT 'Matching safety checks', count(*),",
    "count(*) FILTER (WHERE passed) FROM safety_check_results"
  ))
  stopifnot(all(summary$checks == summary$passed))
  writeLines(c(
    "# DuckDB SQL validation", "",
    "All 73 measured baseline checks, additional quality checks and synthetic",
    "matching safety checks passed on the report's R DBI connection.",
    "All transformations run in SQL against original raw files. R supplies the",
    "connection, runs the separate SQL checks and exports SQL result tables."
  ), file.path(output_dir, "validation_report.md"))
  summary
}
