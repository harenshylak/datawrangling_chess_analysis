"""Read native Excel query results, export CSVs, and compare all frameworks.

This script never authors the workbook or performs its transformations.
Run only after Excel Desktop has completed Refresh All and saved the workbook.
"""

import csv
import hashlib
import json
import math
from datetime import date, datetime, timezone
from pathlib import Path
from zipfile import ZipFile

import openpyxl

ROOT = Path(__file__).resolve().parents[1]
WORKBOOK = ROOT / "excel/chess_analysis.xlsx"
OUTPUT = ROOT / "output/power_query"
TABLES = {
    "Games": ("games.csv", "game_id"),
    "OpeningSummaryAll": ("opening_summary_all.csv", "opening_family"),
    "OpeningSummaryDisplay": ("opening_summary_display.csv", "opening_family"),
    "WeatherSummary": ("weather_summary.csv", "temperature_band"),
    "ValidationMetrics": ("validation_metrics.csv", "metric"),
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


def serialize(value):
    """Keep identifiers, dates, booleans and missingness unambiguous in CSV."""
    if value is None:
        return ""
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, (date, datetime)):
        return (
            value.date().isoformat()
            if isinstance(value, datetime)
            else value.isoformat()
        )
    return str(value)


def extract_table(workbook, name):
    """Find a native loaded query table by its table or worksheet name."""
    for sheet in workbook:
        for table_name in sheet.tables:
            if (
                table_name.casefold() == name.casefold()
                or sheet.title.casefold() == name.casefold()
            ):
                ref = sheet.tables[table_name].ref
                cells = sheet[ref]
                headers = [cell.value for cell in cells[0]]
                rows = [[cell.value for cell in row] for row in cells[1:]]
                if len(headers) != len(set(headers)) or any(h is None for h in headers):
                    raise ValueError(f"Invalid headers in {name}")
                if any(cell.data_type == "e" for row in cells for cell in row):
                    raise ValueError(f"Excel errors in {name}")
                return headers, rows
    raise ValueError(f"Native loaded query table not found: {name}")


def write_csv(path, headers, rows):
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow(headers)
        writer.writerows([[serialize(v) for v in row] for row in rows])


def read_csv(path):
    with path.open(newline="", encoding="utf-8-sig") as handle:
        reader = csv.DictReader(handle)
        return reader.fieldnames, list(reader)


def compare(actual_path, reference_path, key):
    columns, actual = read_csv(actual_path)
    reference_columns, reference = read_csv(reference_path)
    if columns != reference_columns:
        raise ValueError(f"Schema/order differs: {reference_path}")
    indexed = []
    for rows in (actual, reference):
        if any(row[key] == "" for row in rows):
            raise ValueError(f"Missing keys: {actual_path.name}")
        lookup = {row[key]: row for row in rows}
        if len(lookup) != len(rows):
            raise ValueError(f"Duplicate keys: {actual_path.name}")
        indexed.append(lookup)
    a, r = indexed
    differences = []
    maximum = 0.0
    for item in sorted(set(a) | set(r)):
        if item not in a or item not in r:
            differences.append([item, key, "absent key"])
            continue
        for column in columns:
            av, rv = a[item][column], r[item][column]
            if av == "" or rv == "":
                same = av == rv
            elif column in REAL_FIELDS | INTEGER_FIELDS:
                an, rn = float(av), float(rv)
                finite = math.isfinite(an) and math.isfinite(rn)
                integral = column not in INTEGER_FIELDS or (
                    an.is_integer() and rn.is_integer()
                )
                difference = abs(an - rn)
                if finite:
                    maximum = max(maximum, difference)
                same = (
                    finite
                    and integral
                    and difference <= (1e-10 if column in REAL_FIELDS else 0)
                )
            else:
                same = av == rv
            if not same:
                differences.append([item, column, f"{av!r} != {rv!r}"])
    return len(actual), len(reference), len(columns), maximum, differences


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    workbook = openpyxl.load_workbook(WORKBOOK, data_only=True)
    with ZipFile(WORKBOOK) as package:
        if "xl/connections.xml" not in package.namelist():
            raise ValueError("Workbook has no native data connections")
        if not any(name.startswith("xl/queryTables/") for name in package.namelist()):
            raise ValueError("Workbook has no native query tables")
    for table, (filename, _) in TABLES.items():
        headers, rows = extract_table(workbook, table)
        write_csv(OUTPUT / filename, headers, rows)
    for table, filename in [
        ("ValidationChecks", "validation_checks.csv"),
        ("QualityChecks", "quality_checks.csv"),
        ("SafetyChecks", "safety_checks.csv"),
    ]:
        headers, rows = extract_table(workbook, table)
        write_csv(OUTPUT / filename, headers, rows)
        records = [dict(zip(headers, row)) for row in rows]
        if not records or any(row["passed"] is not True for row in records):
            raise ValueError(f"Native Excel validation failed: {table}")
        if table == "ValidationChecks" and len(records) != 73:
            raise ValueError("Expected 73 independently measured baseline checks")
        if table == "SafetyChecks" and len(records) != 5:
            raise ValueError("Expected five native matching safety checks")

    hash_rows = []
    _, manifest = read_csv(ROOT / "output/opening_matching_evidence/source_sha256.csv")
    for source in manifest:
        actual = hashlib.sha256((ROOT / source["source"]).read_bytes()).hexdigest()
        hash_rows.append(
            [source["source"], source["sha256"], actual, actual == source["sha256"]]
        )
    write_csv(
        OUTPUT / "raw_integrity_checks.csv",
        ["source", "expected_sha256", "actual_sha256", "passed"],
        hash_rows,
    )
    if len(hash_rows) != 7 or not all(row[-1] for row in hash_rows):
        raise ValueError("Original raw source hash mismatch")

    summary, failures = [], []
    for framework in ("pandas", "tidyverse", "duckdb"):
        for filename, key in TABLES.values():
            n, nr, nc, maximum, differences = compare(
                OUTPUT / filename, ROOT / "output" / framework / filename, key
            )
            summary.append(
                [
                    framework,
                    filename,
                    n,
                    nr,
                    nc,
                    len(differences),
                    maximum,
                    not differences,
                ]
            )
            failures.extend([[framework, filename] + row for row in differences])
    write_csv(
        OUTPUT / "comparison_summary.csv",
        [
            "reference",
            "file",
            "power_query_rows",
            "reference_rows",
            "columns",
            "mismatches",
            "max_abs_difference",
            "passed",
        ],
        summary,
    )
    write_csv(
        OUTPUT / "comparison_differences.csv",
        ["reference", "file", "key", "column", "difference"],
        failures,
    )
    report = [
        "# Power Query Cross-Framework Comparison",
        "",
        "These tables were read from the saved native Excel workbook after refresh. The export/comparison script performs no wrangling and never writes the workbook.",
        "",
        "| Reference | Output | Power Query rows | Reference rows | Columns | Mismatches |",
        "| --- | --- | ---: | ---: | ---: | ---: |",
    ]
    report.extend(
        f"| {f} | {name} | {n} | {nr} | {nc} | {bad} |"
        for f, name, n, nr, nc, bad, _, _ in summary
    )
    report += [
        "",
        f"Maximum absolute numeric difference: {max(row[6] for row in summary):.17g}. Real tolerance: 1e-10. Keys, text, dates, integer counts and null positions are compared exactly.",
        "",
        "All seven original raw file hashes agree with the reviewed manifest.",
        "",
        "Native refresh and screenshot observations are recorded separately in the development log; a saved cache alone does not establish refresh.",
    ]
    (OUTPUT / "comparison_report.md").write_text(
        "\n".join(report) + "\n", encoding="utf-8"
    )
    metadata = {
        "extracted_at_utc": datetime.now(timezone.utc).isoformat(),
        "workbook": str(WORKBOOK.relative_to(ROOT)),
        "workbook_sha256": hashlib.sha256(WORKBOOK.read_bytes()).hexdigest(),
        "worksheets": workbook.sheetnames,
        "m_source_sha256": {
            p.name: hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted((ROOT / "excel/queries").glob("*.pq"))
        },
        "comparison_failures": len(failures),
    }
    (OUTPUT / "export_metadata.json").write_text(
        json.dumps(metadata, indent=2) + "\n", encoding="utf-8"
    )
    if failures:
        raise ValueError(
            f"{len(failures)} cross-framework differences; inspect comparison_differences.csv"
        )
    print(
        f"73 baseline checks and all native quality checks passed. All 15 comparisons passed; 7 raw hashes unchanged. Workbook: {WORKBOOK}"
    )


if __name__ == "__main__":
    main()
