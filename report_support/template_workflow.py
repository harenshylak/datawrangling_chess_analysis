"""Generate step-oriented Quarto tabs from the independent canonical sources.

This copies code for execution/presentation, adds small previews and shows saved
native Excel tables. It does not introduce a raw-to-result transformation.
Run from the project root before rendering report.qmd.
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
SUPPORT = ROOT / "report_support"
JOIN_IDS = '"839446636", "839478272", "841150280", "108309651619", "142338431040"'
OPENING_LABELS = [
    "Caro Kann Defense",
    "Center Game Accepted Normal Variation",
    "Kings Fianchetto Opening 1...e6 2.Bg2",
    "Giuoco Piano Game",
    "Undefined",
]
PY_OPENING_LABELS = repr(OPENING_LABELS)
R_OPENING_LABELS = "c(" + ", ".join(f'"{name}"' for name in OPENING_LABELS) + ")"
SQL_OPENING_ORDER = ",\n        ".join(
    f"({index}, '{name}')" for index, name in enumerate(OPENING_LABELS, start=1)
)
CENTER_LABEL = "Center Game Accepted Normal Variation"


def r_opening_preview(data, columns):
    """Select the same observed labels in the same order for presentation."""
    return (
        data
        + f" |> filter(raw_opening %in% {R_OPENING_LABELS})"
        + f" |> arrange(match(raw_opening, {R_OPENING_LABELS}))"
        + " |> select(" + ", ".join(columns) + ")"
    )


def stages(path, marker):
    source = (ROOT / path).read_text(encoding="utf-8")
    parts = re.split(rf"(?m)^{marker} %% (.+)\n", source)
    return parts[0].strip(), list(zip(parts[1::2], parts[2::2]))


def chunk(language, code, label, visible=True, asis=False, fold=False,
          connection=False, hide_results=False):
    header = f"{language}, connection=con" if connection else language
    options = [f"#| label: {label}", f"#| echo: {str(visible).lower()}"]
    if fold:
        options += ["#| code-fold: true", '#| code-summary: "Show this step’s code"']
    if asis:
        options += ["#| results: asis"]
    if hide_results:
        options += ["#| results: hide"]
    if language == "sql":
        options = [option.replace("#|", "--|", 1) for option in options]
    return "\n```{" + header + "}\n" + "\n".join(options) + "\n" + code.strip() + "\n```\n"


def python_preview(code, label):
    return chunk("python", f'print(({code}).to_html(index=False, na_rep="—"))',
                 label, False, True)


def r_preview(code, label, caption=None):
    caption_arg = f', "{caption}"' if caption else ""
    return chunk("r", f"tbl({code}{caption_arg})", label, False, True)


def m_source(path, start=None, end=None):
    source = (ROOT / "excel/queries" / path).read_text(encoding="utf-8")
    if start:
        source = source[source.index(start):]
    if end:
        source = source[:source.index(end)]
    # Fragments are named Applied Steps from a larger let expression.
    source = source.strip()
    label = f"Power Query code for {Path(path).stem}" + (" (excerpt)" if start or end else "")
    return (
        '\n<details class="source-code"><summary>' + label + '</summary>\n\n'
        + f'```powerquery\n// {path}\n' + source
        + '\n```\n\n</details>\n'
    )


def native_sheet(sheet):
    return ('readxl::read_excel("excel/chess_analysis.xlsx", '
            f'sheet = "{sheet}")')


python_prelude, py_stages = stages("python/pipeline.py", "#")
r_prelude, r_stages = stages("r/pipeline.R", "#")
_, sql_stages = stages("sql/pipeline.sql", "--")
assert len(py_stages) == len(r_stages) == 8 and len(sql_stages) == 7
python_prelude = re.sub(
    r'^"""(.*?)"""',
    lambda match: "\n".join("# " + line for line in match[1].strip().splitlines()),
    python_prelude, count=1, flags=re.S,
)
python_prelude = (
    'import sys\nfrom pathlib import Path\n'
    'sys.path.insert(0, str(Path.cwd() / "python"))\n'
    '__file__ = str(Path.cwd() / "python/pipeline.py")\n\n' + python_prelude
)

py_previews = {
    1: 'pd.DataFrame({"Source": ["Chess.com", "Lichess appended", "NOAA"], "Rows": [len(chess), len(lichess), len(raw_weather)]})',
    2: 'family_reference.head(5)',
    3: f'labels.set_index("raw_opening").loc[{PY_OPENING_LABELS}].reset_index().filter(items=["raw_opening", "normalized_opening", "prefix_family"])',
    4: f'labels.set_index("raw_opening").loc[{PY_OPENING_LABELS}].reset_index().filter(items=["raw_opening", "opening_family", "opening_match_status", "opening_alias_id"])',
    5: 'opening_games.filter(items=["game_id", "game_date", "raw_user_result", "result", "analysis_eligible"]).head(5)',
    6: f'games.loc[games["game_id"].isin([{JOIN_IDS}]), ["game_id", "game_date", "weather_status", "tavg_f", "prcp"]].sort_values(["game_date", "game_id"])',
    7: 'opening_summary_display.head(5)',
}
r_previews = {
    1: 'data.frame(Source = c("Chess.com", "Lichess appended", "NOAA"), Rows = c(nrow(chess), nrow(lichess_raw), nrow(raw_weather)))',
    2: 'family_reference |> slice_head(n = 5)',
    3: r_opening_preview("labels", ["raw_opening", "normalized_opening", "prefix_family"]),
    4: r_opening_preview("labels", ["raw_opening", "opening_family", "opening_match_status", "opening_alias_id"]),
    5: 'opening_games |> select(game_id, game_date, raw_user_result, result, analysis_eligible) |> slice_head(n = 5)',
    6: f'games |> filter(game_id %in% c({JOIN_IDS})) |> select(game_id, game_date, weather_status, tavg_f, prcp) |> arrange(game_date, game_id)',
    7: 'opening_summary_display |> slice_head(n = 5)',
}
sql_previews = {
    1: "SELECT 'Chess.com' AS source, count(*) AS rows FROM raw_chess\nUNION ALL SELECT 'Lichess appended', count(*) FROM raw_lichess\nUNION ALL SELECT 'NOAA', count(*) FROM raw_weather;",
    2: 'SELECT opening_family, family_key FROM family_reference\nORDER BY opening_family LIMIT 5;',
    3: f"WITH examples(display_order, raw_opening) AS (\n    VALUES {SQL_OPENING_ORDER}\n)\nSELECT l.raw_opening, l.normalized_opening,\n       r.opening_family AS prefix_family\nFROM opening_labels l JOIN examples e USING (raw_opening)\nLEFT JOIN initial_resolution r\n  ON r.raw_opening = l.raw_opening AND r.stage = 'prefix'\nORDER BY e.display_order;",
    4: f"WITH examples(display_order, raw_opening) AS (\n    VALUES {SQL_OPENING_ORDER}\n)\nSELECT l.raw_opening, l.opening_family,\n       l.opening_match_status, l.opening_alias_id\nFROM opening_lookup l JOIN examples e USING (raw_opening)\nORDER BY e.display_order;",
    5: 'SELECT game_id, game_date, raw_user_result, result, analysis_eligible\nFROM opening_games ORDER BY game_id LIMIT 5;',
    6: "SELECT game_id, game_date, weather_status, tavg_f, prcp\nFROM games WHERE game_id IN ('839446636', '839478272', '841150280',\n                            '108309651619', '142338431040')\nORDER BY game_date, game_id;",
    7: 'SELECT * FROM opening_summary_display\nORDER BY win_rate DESC, games DESC, opening_family LIMIT 5;',
}

step_titles = {
    1: "Read the sources and append Lichess",
    2: "Prepare opening families and comparison text",
    3: "Find a unique family at the start of each label",
    4: "Apply the reviewed naming rules",
    5: "Prepare games and attach the opening lookup",
    6: "Attach daily weather without losing games",
    7: "Summarize the two analysis populations",
    8: "Save the outputs and validate the workflow",
}
step_notes = {
    1: "We read the original workbook, five TSV files and weather CSV. We append the five Lichess volumes in code and read the naming-rule table. We then check the row counts before making any changes.",
    2: "We take the text before the first colon as the Lichess family and retain one reference row per family. We convert names from both sources to lowercase and apply the same punctuation and spacing rules. Keeping the original labels beside these comparison keys lets us see what changed. We first check exact matches before trying family names at the start of a label.",
    3: "We look for family names at the start of each label, matching whole words. If several names fit, we keep the longest one, provided it identifies just one family. We do this once for each distinct label before joining the lookup to games.\n\nThe tables follow five labels through the matching steps. The label `Center Game Accepted Normal Variation` begins with both `Center Game` and `Center Game Accepted`. Their comparison keys have lengths 11 and 20, so the longer family is retained. The candidate table shows why this label receives the more specific family. A dash in the five-row preview means the prefix step has not assigned a family.",
    4: "For labels with no family match and no conflicting candidates, we apply one naming rule to the leading phrase and keep the rest of the label. We check the revised text against the reference again and record which rule was used. Labels already matched in the previous step keep their families.\n\nThe preview follows the same five labels from the preceding step. The Caro-Kann and Center Game Accepted assignments stay in place. The alternate-name rule resolves King's Fianchetto to Hungarian Opening. A separate parent-family rule groups Giuoco Piano under Italian Game. `Undefined` remains a placeholder with no family or rule ID.",
    5: "We select useful columns, keep game IDs as text, convert the dates and standardize the player's result. Abandoned games remain in the table but are flagged as ineligible for analysis. We left join the opening lookup to games, keeping a game even when its opening is unresolved.",
    6: "We convert NOAA dates and left join the daily weather table to games, keeping missing measurements. A flag records whether a date matched, and a separate status explains whether an unmatched date falls in a calendar gap or outside the coverage period. Celsius values depend on our inferred Fahrenheit interpretation. The output shows five games with different weather-join results.",
    7: "The opening summary uses eligible games with a resolved family. The displayed ranking then requires at least ten games. The weather summary uses eligible games with a measured temperature and does not require a resolved opening. For each group, we count wins, losses and draws, then divide wins by games.",
    8: "We save the game table, summaries and intermediate results, then check source row counts, opening matches, unique game IDs, missing values and the number of games included in each summary. We then compare the completed outputs across all four tools.",
}

excel_sections = {
    1: (
        "`RawSources` reads the original workbook and weather CSV. `Lichess` uses `List.Transform` and `Table.Combine` to append volumes A–E. The query also retains the source volume.\n"
        + m_source("Lichess.pq")
        + '\n![Appending the five Lichess files in Power Query.](images/power_query/03_lichess_append_steps.png){fig-alt="Lichess append query with Applied Steps"}\n'
        + r_preview(native_sheet("Lichess") + ' |> select(eco, name, source_volume) |> slice_head(n = 5)', "workflow-excel-output-1", "Appended Lichess reference in Excel")
    ),
    2: (
        "`fnNormalizeOpening` applies the same text-cleaning rules. `CanonicalFamilies` selects distinct family names and adds comparison keys. `OpeningLookup` prepares the distinct game labels.\n"
        + m_source("fnNormalizeOpening.pq") + m_source("CanonicalFamilies.pq")
        + '\n![Opening-family names beside their comparison keys and key lengths in Power Query. The Applied Steps show how the reference is reduced to one row per family.](images/power_query/17_canonical_family_keys.jpg){fig-alt="CanonicalFamilies names, comparison keys, key lengths and Applied Steps"}\n'
        + r_preview(native_sheet("CanonicalFamilies") + ' |> select(opening_family, family_key) |> slice_head(n = 5)', "workflow-excel-output-2", "Opening families and comparison keys in Excel")
    ),
    3: (
        "In `OpeningLookup`, the candidate table is filtered to leading whole phrases. `PrefixLengths` groups by raw label. We count the longest candidates before accepting a family. The Applied Steps show the filtering and grouping used to select the family.\n"
        + m_source("OpeningLookup.pq", "    // 3. Pair", "    // 4. One")
        + '\n![Filtering and grouping possible opening-family matches in Power Query.](images/power_query/09_course_matching_steps.png){fig-alt="OpeningLookup candidate and grouping steps"}\n'
        + r_preview(r_opening_preview(native_sheet("OpeningLookup"), ["raw_opening", "normalized_opening", "prefix_family"]), "workflow-excel-output-3", "Opening-family matches before the naming rules in Excel")
        + r_preview(native_sheet("CanonicalFamilies") + ' |> filter(opening_family %in% c("Center Game", "Center Game Accepted")) |> select(opening_family, family_key, key_length) |> arrange(key_length)', "workflow-excel-candidates-3", "Center Game and Center Game Accepted comparison keys in Excel")
    ),
    4: (
        "`OpeningLookup` selects unresolved labels, joins them to the naming rules and replaces the leading phrase when one rule applies. The final table retains original labels, family assignments and rule IDs. The excerpt is part of the same query as the previous step.\n"
        + m_source("OpeningLookup.pq", "    // 4. One", "    // 5. Build")
        + '\n![OpeningLookup shows the original labels, comparison text, assigned families, matching methods and rule IDs. The Applied Steps show how these assignments were made.](images/power_query/18_opening_lookup_aliases.jpg){fig-alt="OpeningLookup with raw labels, families, matching methods, naming-rule IDs and Applied Steps"}\n'
        + r_preview(r_opening_preview(native_sheet("OpeningLookup"), ["raw_opening", "opening_family", "opening_match_status", "opening_alias_id"]), "workflow-excel-output-4", "Opening-family assignments after the naming rules in Excel")
    ),
    5: (
        "`GameStages` selects and renames game fields, types the date and ratings, checks the dotted-date text, recodes results and merges the opening lookup. The excerpt stops before its weather merge.\n"
        + m_source("GameStages.pq", "    Selected =", "    WeatherJoin =")
        + '\n![GameStages at OpeningExpanded, immediately before WeatherJoin. The visible columns retain game IDs, typed game dates, original dotted-date text and original outcome fields. The prepared result and eligibility fields appear in the table below.](images/power_query/19_game_opening_merge.jpg){fig-alt="GameStages OpeningExpanded step with game IDs, typed dates, dotted-date text and original outcomes before weather enrichment"}\n'
        + r_preview(native_sheet("GameStages") + ' |> select(game_id, game_date, raw_user_result, result, analysis_eligible) |> slice_head(n = 5)', "workflow-excel-output-5", "Prepared game dates and results in Excel")
    ),
    6: (
        "`Weather` parses ISO dates and numeric fields while preserving nulls, and checks the station/date key. `GameStages` merges on the date, expands the measurements and creates the match/status fields. `Games` retains the final 22 columns.\n"
        + m_source("Weather.pq")
        + '\n![Weather at the Dates step, showing the selected columns and their date and numeric types.](images/power_query/13_template_weather_types.png){fig-alt="Weather Dates step showing column names, types and Applied Steps"}\n'
        + m_source("GameStages.pq", "    WeatherJoin =", "    CheckedJoins =")
        + '\n![Weather dates, measurements, match flags and coverage status after the merge in GameStages. The table below includes game IDs so the joined records can be followed.](images/power_query/14_template_game_weather_columns.png){fig-alt="GameStages weather columns and Applied Steps after the weather join"}\n'
        + r_preview(native_sheet("Games") + f' |> filter(game_id %in% c({JOIN_IDS})) |> select(game_id, game_date, weather_status, tavg_f, prcp) |> arrange(game_date, game_id)', "workflow-excel-output-6", "Five games after the weather join in Excel")
    ),
    7: (
        "`OpeningSummaryAll` groups eligible resolved games. `OpeningSummaryDisplay` applies the ten-game threshold. `WeatherSummary` groups eligible temperatures independently of opening resolution. The query below shows the opening aggregation.\n"
        + m_source("OpeningSummaryAll.pq") + m_source("OpeningSummaryDisplay.pq")
        + r_preview(native_sheet("OpeningSummaryDisplay") + ' |> slice_head(n = 5)', "workflow-excel-output-7", "Opening summary in Excel")
        + '\n![The three temperature groups and their game outcomes in WeatherSummary.](images/power_query/15_template_weather_summary.png){fig-alt="WeatherSummary temperature groups and Applied Steps"}\n'
        + r_preview(native_sheet("WeatherSummary"), "workflow-excel-weather-output-7", "Temperature summary in Excel")
    ),
    8: (
        "`ValidationMetrics` records the measured counts. `ValidationChecks` compares them with the expected values, while `QualityChecks` and `SafetyChecks` check data quality and test the opening-matching rules.\n"
        + '\n![ValidationChecks compares expected and measured values. TRUE indicates a passed check. This preview shows part of the 73-check table.](images/power_query/02_validation_checks.png){fig-alt="ValidationChecks showing expected values, measured values and TRUE pass flags"}\n'
        + r_preview(native_sheet("ValidationChecks") + ' |> slice_head(n = 5)', "workflow-excel-output-8", "First five Excel validation checks")
        + r_preview('data.frame(Check_set = c("Baseline", "Quality", "Matching safety"), Checks = c(nrow(' + native_sheet("ValidationChecks") + '), nrow(' + native_sheet("QualityChecks") + '), nrow(' + native_sheet("SafetyChecks") + ')))', "workflow-excel-check-counts-8", "Number of Excel checks in each group")
    ),
}

content = """<!-- Generated by report_support/template_workflow.py; edit its generator. -->

### Setup for the independent implementations

Each version first loads the packages or connects to its data sources. The tabs
below show this setup before the wrangling steps.

::: {.panel-tabset group="framework"}

## R tidyverse
"""
content += chunk("r", r_prelude, "workflow-r-setup", fold=True)
content += r_preview('data.frame(R = as.character(getRversion()), dplyr = as.character(packageVersion("dplyr")))', "workflow-r-setup-output")
content += "\n## Python pandas\n"
content += chunk("python", python_prelude, "workflow-python-setup", fold=True)
content += python_preview('pd.DataFrame({"Python": [sys.version.split()[0]], "pandas": [pd.__version__]})', "workflow-python-setup-output")
content += "\n## DuckDB SQL\n"
content += chunk("r", 'source("sql/sql_course_support.R")\nsql_course_prepare(con)', "workflow-sql-setup", fold=True)
content += chunk("sql", 'SELECT version() AS duckdb_version;', "workflow-sql-setup-output", False, connection=True)
content += "\n## Excel Power Query\n"
content += "`ProjectRoot` gives Power Query the location of the source files. `RawSources` reads those files and the naming rules. The workbook contains 17 queries, functions and a parameter.\n"
content += '\n![The ProjectRoot parameter sets the source folder. The queries pane shows how the workbook is organized.](images/power_query/16_project_root_queries.jpg){fig-alt="ProjectRoot parameter and a partial list of workbook queries"}\n'
content += r_preview('data.frame(Query = c("RawSources", "Lichess", "CanonicalFamilies", "OpeningLookup", "Weather", "GameStages", "Games"), Purpose = c("Original local sources", "Append five volumes", "Family reference", "Resolve distinct labels", "Daily date key", "Game enrichments", "Final game table"))', "workflow-excel-setup-output")
content += "\n:::\n"

for number in range(1, 9):
    content += f"\n### Step {number}: {step_titles[number]}\n\n{step_notes[number]}\n"
    content += '\n::: {.panel-tabset group="framework"}\n\n## R tidyverse\n'
    content += chunk("r", r_stages[number - 1][1], f"workflow-r-step-{number}", fold=True)
    if number < 8:
        content += r_preview(r_previews[number], f"workflow-r-output-{number}")
    else:
        content += chunk("r", 'source("r/validate.R", local = new.env(parent = globalenv()))', "workflow-r-validate", fold=True)
        content += r_preview('read_output("tidyverse", "validation_checks") |> slice_head(n = 5)', "workflow-r-output-8", "First five measured R checks")
    if number == 3:
        content += r_preview(
            f'prefix_candidates |> filter(raw_opening == "{CENTER_LABEL}") |> select(opening_family, family_key, key_length) |> arrange(key_length)',
            "workflow-r-candidates-3", "Center Game and Center Game Accepted comparison keys in R",
        )
    if number == 7:
        content += r_preview("weather_summary", "workflow-r-weather-output-7")
    content += "\n## Python pandas\n"
    content += chunk("python", py_stages[number - 1][1], f"workflow-python-step-{number}", fold=True)
    if number < 8:
        content += python_preview(py_previews[number], f"workflow-python-output-{number}")
    else:
        content += chunk("python", 'import runpy\nvalidation = runpy.run_path(str(ROOT / "python/validate.py"))', "workflow-python-validate", fold=True)
        content += python_preview('validation["checks"].head(5)', "workflow-python-output-8")
    if number == 3:
        content += python_preview(
            f'prefix_candidates.loc[prefix_candidates["raw_opening"].eq("{CENTER_LABEL}"), ["opening_family", "family_key", "key_length"]].sort_values("key_length")',
            "workflow-python-candidates-3",
        )
    if number == 7:
        content += python_preview("weather_summary", "workflow-python-weather-output-7")
    content += "\n## DuckDB SQL\n"
    if number < 8:
        content += chunk("sql", sql_stages[number - 1][1], f"workflow-sql-step-{number}", fold=True, connection=True, hide_results=True)
        content += chunk("sql", sql_previews[number], f"workflow-sql-output-{number}", False, connection=True)
        if number == 3:
            content += chunk(
                "sql",
                "SELECT c.opening_family, f.family_key, c.key_length\n"
                "FROM initial_candidates c JOIN family_reference f USING (opening_family)\n"
                f"WHERE c.stage = 'prefix' AND c.raw_opening = '{CENTER_LABEL}'\n"
                "ORDER BY c.key_length;",
                "workflow-sql-candidates-3", False, connection=True,
            )
        if number == 7:
            content += chunk("sql", 'SELECT * FROM weather_summary ORDER BY band_order;', "workflow-sql-weather-output-7", False, connection=True)
    else:
        content += "We run the SQL validation queries and export the completed tables with `COPY`. R manages the database connection and exports, while SQL performs the wrangling.\n"
        content += chunk("r", 'sql_course_validate_export(con)', "workflow-sql-validate", fold=True)
        content += chunk("sql", 'SELECT metric, expected_value, value, passed\nFROM validation_checks ORDER BY metric LIMIT 5;', "workflow-sql-output-8", False, connection=True)
    content += "\n## Excel Power Query\n\n" + excel_sections[number] + "\n:::\n"
    if number == 4:
        content += "\n{{< include report_support/template_synonyms.qmd >}}\n"
    if number == 6:
        content += "\n{{< include report_support/template_weather.qmd >}}\n"

(SUPPORT / "template_workflow.qmd").write_text(content, encoding="utf-8")
print("Prepared eight independent workflow steps in synchronized framework tabs.")
