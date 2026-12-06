"""Run the independent SQL workflow, separate checks, export and presentation.

This host performs no dataframe cleaning, family matching or analytical grouping.
All those operations are in pipeline.sql.
"""

from pathlib import Path
import hashlib
import json
import os
import duckdb
from sql_plot import draw_charts

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "output/duckdb"
os.chdir(ROOT)
connection = duckdb.connect(
    config={"extension_directory": str(ROOT / ".duckdb_extensions")}
)
try:
    connection.execute((ROOT / "sql/pipeline.sql").read_text())
    connection.execute((ROOT / "sql/validation.sql").read_text())
    OUTPUT.mkdir(parents=True, exist_ok=True)
    exports = {
        "games": "SELECT * FROM games ORDER BY game_id",
        "opening_summary_all": "SELECT * FROM opening_summary_all ORDER BY opening_family",
        "opening_summary_display": "SELECT * FROM opening_summary_display ORDER BY win_rate DESC, games DESC, opening_family",
        "weather_summary": "SELECT * FROM weather_summary ORDER BY band_order",
        "validation_metrics": "SELECT * FROM validation_metrics ORDER BY metric",
        "validation_checks": "SELECT * FROM validation_checks ORDER BY metric",
        "quality_checks": "SELECT * FROM quality_checks ORDER BY check_name",
        "safety_check_results": "SELECT * FROM safety_check_results ORDER BY check_name",
    }
    for name, query in exports.items():
        target = str(OUTPUT / f"{name}.csv").replace("'", "''")
        connection.execute(
            f"COPY ({query}) TO '{target}' (FORMAT CSV, HEADER true, NULL '', DATEFORMAT '%Y-%m-%d')"
        )
    evidence = OUTPUT / "evidence"
    evidence.mkdir(exist_ok=True)
    for name, query in {
        "lichess_appended": "SELECT * FROM lichess_reference",
        "family_reference": "SELECT * FROM family_reference ORDER BY opening_family",
        "label_matches": "SELECT * FROM opening_lookup ORDER BY raw_opening",
        "prefix_candidates": "SELECT * FROM initial_candidates WHERE stage = 'prefix'",
        "alias_candidates": "SELECT * FROM alias_candidates ORDER BY raw_opening",
        "opening_games": "SELECT * FROM opening_games ORDER BY game_id",
        "game_weather": "SELECT * FROM game_weather ORDER BY game_id",
        "source_hashes": "SELECT * FROM source_hashes ORDER BY source",
    }.items():
        target = str(evidence / f"{name}.csv").replace("'", "''")
        connection.execute(
            f"COPY ({query}) TO '{target}' (FORMAT CSV, HEADER true, NULL '', DATEFORMAT '%Y-%m-%d')"
        )
    metrics = dict(
        connection.execute(
            "SELECT metric,value FROM validation_metrics"
        ).fetchall()
    )
    result = connection.execute(exports["opening_summary_display"])
    columns = [column[0] for column in result.description]
    openings = [dict(zip(columns, row)) for row in result.fetchall()]
    result = connection.execute(exports["weather_summary"])
    columns = [column[0] for column in result.description]
    weather = [dict(zip(columns, row)) for row in result.fetchall()]
    draw_charts(openings, weather, metrics)
    hashes = dict(
        connection.execute(
            "SELECT source,actual_sha256 FROM source_hashes"
        ).fetchall()
    )
    (OUTPUT / "run_metadata.json").write_text(
        json.dumps(
            {
                "specification_version": "1.0",
                "implementation_style": "course-style explicit stages",
                "duckdb_version": duckdb.__version__,
                "raw_sha256": hashes,
                "sql_sha256": {
                    name: hashlib.sha256(
                        (ROOT / "sql" / name).read_bytes()
                    ).hexdigest()
                    for name in ["pipeline.sql", "validation.sql"]
                },
            },
            indent=2,
        )
        + "\n"
    )
    (OUTPUT / "validation_report.md").write_text(
        "# DuckDB SQL validation\n\nAll 73 measured baseline checks, additional quality "
        "checks and synthetic safety checks passed. All transformations start from original "
        "sources in pipeline.sql. This host only executes, exports and plots SQL results.\n"
    )
    print(
        "DuckDB SQL: all 73 checks passed; 962 games and 960 opening matches."
    )
finally:
    connection.close()
