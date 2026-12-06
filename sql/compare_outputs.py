"""Compare completed SQL exports with Pandas and R using DuckDB queries only.

This verifier never supplies input data to the transformation pipeline.
"""

from pathlib import Path
import os
import duckdb

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "output/duckdb"
FILES = {
    "games.csv": "game_id",
    "opening_summary_all.csv": "opening_family",
    "opening_summary_display.csv": "opening_family",
    "weather_summary.csv": "temperature_band",
    "validation_metrics.csv": "metric",
}
REAL_FIELDS = {"tavg_f", "tavg_c", "prcp", "win_rate"}
INTEGER_FIELDS = {
    "user_rating",
    "opponent_rating",
    "rating_difference",
    "games",
    "wins",
    "losses",
    "draws",
    "band_order",
    "value",
}


def literal(text):
    return "'" + str(text).replace("'", "''") + "'"


def identifier(text):
    return '"' + text.replace('"', '""') + '"'


def main():
    os.chdir(ROOT)
    connection = duckdb.connect()
    connection.execute(
        """
        CREATE TEMP TABLE comparison_checks (
            reference_framework VARCHAR, file VARCHAR, column_name VARCHAR,
            checked_values BIGINT, mismatches BIGINT, null_mismatches BIGINT,
            max_abs_difference DOUBLE
        );
        CREATE TEMP TABLE comparison_differences (
            reference_framework VARCHAR, file VARCHAR, key_value VARCHAR,
            column_name VARCHAR, duckdb_value VARCHAR, reference_value VARCHAR,
            reason VARCHAR
        );
        CREATE TEMP TABLE comparison_summary (
            reference_framework VARCHAR, file VARCHAR, duckdb_rows BIGINT,
            reference_rows BIGINT, columns_checked BIGINT,
            checked_values BIGINT, mismatches BIGINT, null_mismatches BIGINT,
            max_abs_difference DOUBLE, passed BOOLEAN
        );
    """
    )
    for framework in ["pandas", "tidyverse"]:
        for filename, key in FILES.items():
            for view, source in [
                ("actual_output", "duckdb"),
                ("reference_output", framework),
            ]:
                path = ROOT / "output" / source / filename
                connection.execute(
                    f"CREATE OR REPLACE TEMP VIEW {view} AS "
                    f"SELECT * FROM read_csv({literal(path)}, "
                    "header=true, all_varchar=true)"
                )
            columns = [
                r[0]
                for r in connection.execute(
                    "DESCRIBE actual_output"
                ).fetchall()
            ]
            reference_columns = [
                r[0]
                for r in connection.execute(
                    "DESCRIBE reference_output"
                ).fetchall()
            ]
            if columns != reference_columns:
                raise ValueError(
                    f"Schema/order differs: {framework}/{filename}"
                )
            row_counts = []
            for view in ["actual_output", "reference_output"]:
                counts = connection.execute(
                    f"SELECT count(*),count({identifier(key)}),"
                    f"count(DISTINCT {identifier(key)}) FROM {view}"
                ).fetchone()
                if not counts[0] == counts[1] == counts[2]:
                    raise ValueError(
                        f"Missing/duplicate keys: {view}/{filename}"
                    )
                row_counts.append(counts[0])
            nonkeys = [col for col in columns if col != key]
            selection = [
                f"a.{identifier(key)} AS actual_key",
                f"r.{identifier(key)} AS reference_key",
            ]
            for col in nonkeys:
                selection += [
                    f"a.{identifier(col)} AS {identifier('a_' + col)}",
                    f"r.{identifier(col)} AS {identifier('r_' + col)}",
                ]
            connection.execute(
                "CREATE OR REPLACE TEMP VIEW paired AS SELECT "
                + ", ".join(selection)
                + " FROM actual_output a FULL JOIN reference_output r ON "
                + f"a.{identifier(key)} = r.{identifier(key)}"
            )
            context = f"{literal(framework)}, {literal(filename)}"
            connection.execute(
                f"""
                INSERT INTO comparison_checks
                SELECT {context}, {literal(key)}, count(*),
                    count(*) FILTER (
                        WHERE actual_key IS NULL OR reference_key IS NULL),
                    0, 0 FROM paired;
                INSERT INTO comparison_differences
                SELECT {context}, coalesce(actual_key,reference_key),
                    {literal(key)},
                    actual_key, reference_key, 'key absent in one output'
                FROM paired WHERE actual_key IS NULL OR reference_key IS NULL;
            """
            )
            for col in nonkeys:
                a, r = identifier("a_" + col), identifier("r_" + col)
                null_bad = f"(({a} IS NULL) <> ({r} IS NULL))"
                both = f"({a} IS NOT NULL AND {r} IS NOT NULL)"
                maximum = "0.0"
                if col in REAL_FIELDS | INTEGER_FIELDS:
                    an, rn = (
                        f"TRY_CAST({a} AS DOUBLE)",
                        f"TRY_CAST({r} AS DOUBLE)",
                    )
                    invalid = (
                        f"({an} IS NULL OR {rn} IS NULL OR "
                        f"NOT isfinite({an}) OR NOT isfinite({rn}))"
                    )
                    allowed = "1e-10" if col in REAL_FIELDS else "0"
                    if col in INTEGER_FIELDS:
                        invalid = (
                            f"({invalid} OR {an} <> trunc({an}) "
                            f"OR {rn} <> trunc({rn}))"
                        )
                    bad = (
                        f"({null_bad} OR ({both} AND ({invalid} "
                        f"OR abs({an}-{rn}) > {allowed})))"
                    )
                    maximum = (
                        f"coalesce(max(CASE WHEN {both} AND NOT {invalid} "
                        f"THEN abs({an}-{rn}) END),0.0)"
                    )
                else:
                    bad = f"({a} IS DISTINCT FROM {r})"
                connection.execute(
                    f"""
                    INSERT INTO comparison_checks
                    SELECT {context}, {literal(col)}, count(*),
                        count(*) FILTER (WHERE {bad}),
                        count(*) FILTER (WHERE {null_bad}), {maximum}
                    FROM paired;
                    INSERT INTO comparison_differences
                    SELECT {context}, coalesce(actual_key,reference_key),
                        {literal(col)}, {a}, {r},
                        CASE WHEN {null_bad} THEN 'null position differs'
                            ELSE 'value differs or numeric value is invalid'
                            END
                    FROM paired WHERE {bad};
                """
                )
            connection.execute(
                f"""
                INSERT INTO comparison_summary
                SELECT {context}, {row_counts[0]}, {row_counts[1]},
                    {len(columns)},
                    sum(checked_values), sum(mismatches), sum(null_mismatches),
                    max(max_abs_difference), bool_and(mismatches = 0)
                FROM comparison_checks
                WHERE reference_framework = {literal(framework)}
                  AND file = {literal(filename)};
            """
            )
    for name in [
        "comparison_checks",
        "comparison_differences",
        "comparison_summary",
    ]:
        connection.execute(
            f"COPY (SELECT * FROM {name} ORDER BY reference_framework,file) "
            f"TO {literal(OUTPUT / (name + '.csv'))} "
            "(FORMAT CSV, HEADER true, NULL '')"
        )
    rows = connection.execute(
        "SELECT * FROM comparison_summary ORDER BY reference_framework,file"
    ).fetchall()
    totals = connection.execute(
        "SELECT sum(mismatches),sum(null_mismatches),max(max_abs_difference) "
        "FROM comparison_summary"
    ).fetchone()
    report = [
        "# DuckDB, Pandas and Tidyverse Comparison",
        "",
        "Run `.venv-duckdb/bin/python "
        "sql/compare_outputs.py` after the independent",
        "pipelines. This verifier reads completed exports "
        "only and compares them",
        "using SQL queries. It does not participate in "
        "transformations or repair data.",
        "",
        "| Reference | Output | SQL rows | Reference rows "
        "| Columns | Mismatches |",
        "| --- | --- | ---: | ---: | ---: | ---: |",
    ]
    for (
        reference,
        file,
        sql_rows,
        ref_rows,
        columns,
        checked,
        mismatches,
        nulls,
        maximum,
        passed,
    ) in rows:
        report.append(
            f"| {reference} | {file} | {sql_rows} | {ref_rows} | "
            f"{columns} | {mismatches} |"
        )
    report += [
        "",
        f"Total value/key mismatches: {totals[0]}",
        f"Total null-position mismatches: {totals[1]}",
        f"Largest absolute numeric difference: {totals[2]:.17g}",
        "",
        "Each games comparison covers all 962 IDs and all 22 columns. IDs,",
        "dates, text, booleans, key coverage and null "
        "positions must agree exactly.",
        "Integer counts/ratings compare exactly; real "
        "values use absolute tolerance",
        "1e-10. Invalid numeric strings/nonfinite values "
        "fail, rather than vanish",
        "as nulls. No computational rounding hides discrepancies.",
        "",
        "Per-column checks and offending keys/values are "
        "saved in the comparison",
        "CSVs. Native table storage and numeric CSV "
        "formatting may differ without",
        "changing logical values. Chart image bytes need "
        "not match across libraries.",
        "",
        "This comparator measures SQL against Pandas and R. "
        "See output/cross_framework_validation.md",
        "for the separately measured comparison including native Excel Power Query.",
    ]
    (OUTPUT / "comparison_report.md").write_text(
        "\n".join(report) + "\n", encoding="utf-8"
    )
    connection.close()
    if totals[0]:
        raise ValueError(
            "Unexplained SQL/Pandas/R differences remain; "
            "inspect comparison_differences.csv"
        )
    print("SQL agrees with Pandas and R across all five core exports.")
    print(f"Value/key mismatches: {totals[0]}; null mismatches: {totals[1]}.")
    print(f"Maximum numeric difference: {totals[2]:.17g}")


if __name__ == "__main__":
    main()
