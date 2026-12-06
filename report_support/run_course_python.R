# Run a Python script with the same managed packages used by the report.
# Example: Rscript report_support/run_course_python.R python/validate.py
source("report_support/course_environment.R")
library(reticulate)
py_require(c(
  "pandas>=3.0",
  "numpy",
  "pyjanitor"
), python_version = ">=3.11")
py_require(c("openpyxl", "matplotlib"))

arguments <- commandArgs(trailingOnly = TRUE)
script <- if (length(arguments)) arguments[[1]] else "python/pipeline.py"
script <- normalizePath(script, mustWork = TRUE)
py_run_file(script, local = FALSE, convert = FALSE)
