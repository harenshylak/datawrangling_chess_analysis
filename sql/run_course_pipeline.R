# Run the independent SQL implementation from the project root.
source("report_support/course_environment.R")
library(DBI)
library(duckdb)

drv <- duckdb(shared_home = FALSE)
con <- dbConnect(drv)
tryCatch({
  source("sql/sql_course_support.R")
  sql_course_prepare(con)
  pipeline_sql <- paste(
    readLines("sql/pipeline.sql", warn = FALSE), collapse = "\n"
  )
  dbExecute(con, pipeline_sql)
  print(sql_course_validate_export(con))
}, finally = {
  dbDisconnect(con, shutdown = TRUE)
})
