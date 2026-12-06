# Chess openings and game performance

Team 5 Data Wrangling

This project brings together personal Chess.com games, the Lichess opening
reference and daily Chennai weather. We standardize opening names, resolve
synonyms and broader family groupings, join weather by date, and compare win
rates for opening families with at least ten eligible games. A small descriptive
comparison looks at results on cooler, moderate and hotter days.

The same workflow starts independently from the raw files in Python Pandas,
R tidyverse, DuckDB SQL and Excel Power Query. The final game table has 962 rows
and 22 columns. One row represents one chess game.

## Read the report

Download `report.html` and open it in a browser. It is self-contained, including
its images, code and results. `report.qmd` is the executable Quarto source.

## Repository contents

| Path | Purpose |
| --- | --- |
| `data/raw/` | Original Chess.com workbook, five Lichess TSVs and NOAA CSV |
| `config/` | Fourteen opening naming rules and 73 expected validation values |
| `python/` | Pandas workflow, validation and charts |
| `r/` | Independent tidyverse workflow, validation, charts and comparison |
| `sql/` | Independent SQL workflow, validation, runners and comparison |
| `excel/chess_analysis.xlsx` | Native Excel workbook with embedded Power Query queries |
| `excel/queries/` | The 17 Power Query M source files |
| `report_support/` | Report execution and presentation helpers |
| `images/` | Report screenshots and figures |
| `output/opening_matching_evidence/source_sha256.csv` | Checksums for the seven raw files |
| `output/specification_diagnostics/family_frequencies.csv` | Frozen family-count regression reference used by SQL validation |

Generated outputs, package environments, caches, drafts and study documents are
excluded. The two CSVs retained under `output/` are validation inputs. They are
not cleaned observational inputs for the other implementations.

## Set up a fresh clone

Install R 4.5 or newer, Python 3, Quarto and Excel Desktop with Power Query.
RStudio is useful for opening `Data Wrangling.Rproj` and rendering the report.
Run all commands below from the repository root. Initial setup needs internet
access to download packages and the official DuckDB Excel extension.

Install the R packages in an R session from the project root.

```r
source("report_support/course_environment.R")
install.packages(
  c("tidyverse", "readxl", "gt", "gtExtras", "reticulate", "DBI", "duckdb",
    "digest", "jsonlite", "knitr", "htmltools", "base64enc"),
  lib = ".runtime/r-library",
  repos = "https://cloud.r-project.org"
)
```

The report checks the course package minimum versions, including Pandas 3,
dplyr 1.2, gtExtras 0.6.1 and DuckDB 1.5.5. Reticulate creates a managed Python
environment with Pandas, NumPy, pyjanitor, openpyxl and Matplotlib. Use the R
wrapper below for Pandas so an older system installation is not selected.

Set up the separate Python environment used by the SQL output comparator.
On macOS or Linux use the following commands. On Windows, use the corresponding
`.venv-duckdb/Scripts/python.exe` paths.

```sh
python3 -m venv .venv-duckdb
.venv-duckdb/bin/python -m pip install -r sql/requirements.txt
.venv-duckdb/bin/python sql/setup_extension.py
```

Install the Excel extension for the R DuckDB runtime as well. The Python and R
DuckDB installations can use different versions, so each needs its matching
extension. In R, run the following once.

```r
source("report_support/course_environment.R")
dir.create(".duckdb_extensions", showWarnings = FALSE)
con <- DBI::dbConnect(duckdb::duckdb())
DBI::dbExecute(con, paste(
  "SET extension_directory =",
  DBI::dbQuoteString(con, normalizePath(".duckdb_extensions"))
))
DBI::dbExecute(con, "INSTALL excel FROM 'https://extensions.duckdb.org'")
DBI::dbExecute(con, "LOAD excel")
DBI::dbDisconnect(con, shutdown = TRUE)
```

## Run the independent implementations

```sh
Rscript report_support/run_course_python.R python/pipeline.py
Rscript report_support/run_course_python.R python/validate.py
Rscript r/pipeline.R
Rscript r/validate.R
Rscript sql/run_course_pipeline.R
```

Each reads the original raw files and shared rule configuration. Outputs are
written under `output/pandas/`, `output/tidyverse/` and `output/duckdb/`.
Charts are written under `figures/`.

For Excel, open `excel/chess_analysis.xlsx`. In Power Query, change the
`ProjectRoot` parameter to the absolute path of this clone, including its final
path separator. Refresh All, inspect `ValidationChecks`, `QualityChecks` and
`SafetyChecks`, then save. Excel may require the workbook-specific option to
allow combining the local sources. All queries read local project files.

The workbook also contains saved results from the observed November 15 refresh.
Quarto reads those saved tables and does not execute M or refresh Excel.

## Compare results

After running the implementations and saving the Excel workbook, run these
commands.

```sh
Rscript r/compare_with_pandas.R
.venv-duckdb/bin/python sql/compare_outputs.py
Rscript report_support/run_course_python.R excel/export_and_compare.py
```

Checks cover the game-level table, opening summaries, weather summary and
validation metrics. Keys, text, missing-value positions and counts must agree.
Real numbers use an absolute tolerance of `1e-10`.

## Rebuild the report

```sh
python3 report_support/render_report.py
```

The render executes the Pandas, tidyverse and SQL transformations and compares
their results with the saved native Excel tables. It recreates the outputs
needed for the final report. Render after completing the setup above.

Alternatively, open the RStudio project, restart R, open `report.qmd` and click
Render. If transformation source files change, first regenerate the displayed
workflow with `python3 report_support/template_workflow.py`.

On a Mac where an unrelated Pandoc appears first on PATH, the render wrapper
selects Quarto's bundled Pandoc. When using the RStudio Render button, the same
choice can be made for the current session with this command.

```r
Sys.setenv(PATH = paste(Sys.getenv("RSTUDIO_PANDOC"), Sys.getenv("PATH"),
                       sep = .Platform$path.sep))
```

The current report uses `.venv-duckdb/bin/python` for its SQL comparison command.
On Windows, that command in `report.qmd` needs the Windows environment path.

## Data and interpretation

The Chess.com workbook contains 962 personal games. The five TSV files from
[Lichess chess-openings](https://github.com/lichess-org/chess-openings) contain
3,865 reference entries. The NOAA file contains 4,107 daily records for station
IN020040900, Madras Minambakkam, Chennai, and comes from
[NOAA Climate Data Online](https://www.ncei.noaa.gov/cdo-web/).

Raw files are preserved unchanged. Opening matching uses explicit text
transformations, whole-phrase family matching and documented naming rules.
Missing precipitation is retained as missing. Temperature is interpreted as
Fahrenheit, but the original export settings have not been verified. Weather
coverage ends before the chess history ends, so unmatched games remain in the
game table. Results are descriptive and do not establish that weather causes
changes in performance.
