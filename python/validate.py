"""Development checks on Pandas' own raw files and saved stage/result tables.

This does not transform observations or supply inputs to any other framework.
Run after pipeline.py. Expected values are consulted only after measurement.
"""

from pathlib import Path
import hashlib
import importlib.metadata
import json

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "output/pandas"
chess = pd.read_excel(ROOT / "data/raw/chesscom/mygames_chesscom.xlsx")
parts = [
    pd.read_csv(ROOT / f"data/raw/lichess/{v}.tsv", sep="\t") for v in "abcde"
]
lichess = pd.concat(parts, ignore_index=True)
raw_weather = pd.read_csv(ROOT / "data/raw/weather/noaa_chennai_daily_raw.csv")
aliases = pd.read_csv(ROOT / "config/opening_aliases.csv")
games = pd.read_csv(
    OUT / "games.csv", dtype={"game_id": "string"}, parse_dates=["game_date"]
)
opening_games = pd.read_csv(
    OUT / "evidence/opening_games.csv", dtype={"game_id": "string"}
)
joined = pd.read_csv(
    OUT / "evidence/game_weather.csv", dtype={"game_id": "string"}
)
labels = pd.read_csv(OUT / "evidence/label_matches.csv")
families = pd.read_csv(OUT / "evidence/family_reference.csv")
full = pd.read_csv(OUT / "opening_summary_all.csv")
display = pd.read_csv(OUT / "opening_summary_display.csv")
weather_summary = pd.read_csv(OUT / "weather_summary.csv")
weather_dates = pd.to_datetime(raw_weather["DATE"])
opening_sample = games.query("analysis_eligible and opening_family.notna()")
weather_sample = games.query(
    "analysis_eligible and weather_match and tavg_f.notna()"
)
stage_games = chess.merge(
    labels,
    left_on="opening",
    right_on="raw_opening",
    how="left",
    validate="many_to_one",
)

metrics = {
    "chess_raw_rows": len(chess),
    "chess_raw_columns": chess.shape[1],
    "chess_duplicate_game_ids": chess.gameId.duplicated().sum(),
    "chess_missing_game_dates": chess.gameDate.isna().sum(),
    "chess_unique_game_dates": chess.gameDate.nunique(),
    "chess_raw_opening_labels": chess.opening.nunique(),
    "chess_missing_openings": chess.opening.isna().sum(),
    "chess_undefined_opening_games": chess.opening.eq("Undefined").sum(),
    "lichess_combined_rows": len(lichess),
    "lichess_complete_duplicate_rows": lichess.duplicated().sum(),
    "lichess_unique_eco_codes": lichess.eco.nunique(),
    "lichess_unique_opening_names": lichess.name.nunique(),
    "lichess_missing_eco": lichess.eco.isna().sum(),
    "lichess_missing_name": lichess.name.isna().sum(),
    "lichess_missing_pgn": lichess.pgn.isna().sum(),
    "lichess_opening_families": len(families),
    "normalized_family_key_collision_rows": families.family_key.duplicated(
        keep=False
    ).sum(),
    "opening_alias_rule_count": len(aliases),
    "opening_final_matched_games": games.opening_family.notna().sum(),
    "opening_final_unmatched_games": games.opening_family.isna().sum(),
    "opening_final_ambiguous_games": games.opening_match_status.eq(
        "ambiguous"
    ).sum(),
    "opening_represented_families": games.opening_family.nunique(),
    "rows_after_opening_join": len(opening_games),
    "unique_ids_after_opening_join": opening_games.game_id.nunique(),
    "rows_after_weather_join": len(joined),
    "unique_ids_after_weather_join": joined.game_id.nunique(),
    "analysis_eligible_games": games.analysis_eligible.sum(),
    "opening_eligible_games": len(opening_sample),
    "opening_eligible_families": len(full),
    "opening_display_games": display.games.sum(),
    "opening_display_families": len(display),
    "weather_raw_rows": len(raw_weather),
    "weather_raw_columns": raw_weather.shape[1],
    "weather_duplicate_dates": weather_dates.duplicated().sum(),
    "weather_missing_calendar_dates": len(
        pd.date_range(weather_dates.min(), weather_dates.max()).difference(
            weather_dates
        )
    ),
    "weather_date_matched_games": games.weather_match.sum(),
    "weather_unmatched_games": (~games.weather_match).sum(),
    "weather_before_coverage_games": games.weather_status.eq(
        "before_coverage"
    ).sum(),
    "weather_after_coverage_games": games.weather_status.eq(
        "after_coverage"
    ).sum(),
    "weather_calendar_gap_games": games.weather_status.eq(
        "missing_date_within_coverage"
    ).sum(),
    "weather_eligible_games": len(weather_sample),
    "weather_eligible_dates": weather_sample.game_date.nunique(),
    "weather_eligible_unresolved_opening_games": (
        weather_sample.opening_family.isna().sum()
    ),
    "weather_null_band_games": games.temperature_band.isna().sum(),
}
for volume, part in zip("abcde", parts):
    metrics[f"lichess_{volume}_rows"] = len(part)
for stage, column in [
    ("raw_exact", "raw_exact_family"),
    ("normalized_exact", "normalized_exact_family"),
    ("prefix", "prefix_family"),
]:
    metrics[f"opening_{stage}_matched_games"] = (
        stage_games[column].notna().sum()
    )
    metrics[f"opening_{stage}_unmatched_games"] = (
        stage_games[column].isna().sum()
    )
for outcome in ["Win", "Loss", "Draw", "Abandoned"]:
    metrics[f"result_{outcome.lower()}_games"] = games.result.eq(outcome).sum()
for field in ["PRCP", "TAVG", "TMAX", "TMIN"]:
    metrics[f"weather_missing_{field.lower()}"] = (
        raw_weather[field].isna().sum()
    )
    column = "tavg_f" if field == "TAVG" else field.lower()
    metrics[f"weather_matched_{field.lower()}_games"] = (
        joined.weather_match & joined[column].notna()
    ).sum()
for band in ["cooler", "moderate", "hotter"]:
    metrics[f"weather_{band}_all_games"] = games.temperature_band.eq(
        band
    ).sum()
    metrics[f"weather_{band}_eligible_games"] = (
        weather_sample.temperature_band.eq(band).sum()
    )

observed = pd.DataFrame(
    metrics.items(), columns=["metric", "value"]
).sort_values("metric")
expected = pd.read_csv(ROOT / "config/expected_validation.csv")
checks = (
    expected.rename(columns={"value": "expected_value"})
    .merge(observed, on="metric", how="outer", validate="one_to_one")
    .assign(passed=pd.col("value").eq(pd.col("expected_value")))
)
assert len(checks) == 73 and checks.passed.all(), checks.query(
    "not passed"
).to_string()
assert games.shape == (len(chess), 22) and games.game_id.is_unique
assert games.result.isin(["Win", "Loss", "Draw", "Abandoned"]).all()
assert aliases.alias_id.is_unique and aliases.source_prefix.is_unique
assert (
    aliases.notna().all().all()
    and aliases.target_family.isin(families.opening_family).all()
)
assert weather_dates.is_unique and weather_dates.notna().all()
assert raw_weather.STATION.eq("IN020040900").all()
assert raw_weather.NAME.eq("MADRAS MINAMBAKKAM, IN").all()
assert games.game_date.min() == pd.Timestamp("2014-05-16")
assert games.game_date.max() == pd.Timestamp("2026-01-08")
assert weather_dates.min() == pd.Timestamp("2014-05-16")
assert weather_dates.max() == pd.Timestamp("2025-08-24")
assert games.tavg_c.isna().equals(games.tavg_f.isna())
assert games.temperature_band.notna().equals(
    games.weather_match & games.tavg_f.notna()
)
assert games.opening_alias_id.notna().equals(
    games.opening_match_status.eq("aliases")
)
assert pd.to_datetime(chess.date.str.strip(), format="%Y.%m.%d").equals(
    chess.gameDate
)
trace = games.set_index("game_id").loc[
    chess.gameId.astype("int64").astype("string")
]
for source, target in [
    ("opening", "raw_opening"),
    ("userResult", "raw_user_result"),
    ("result", "raw_result"),
]:
    assert (
        trace[target].tolist() == chess[source].tolist()
    ), "Raw trace field changed"
for column in ["raw_exact_family", "normalized_exact_family", "prefix_family"]:
    rows = labels[column].notna()
    assert labels.loc[rows, column].equals(labels.loc[rows, "opening_family"])
for summary in [full, display, weather_summary]:
    assert summary.games.eq(
        summary.wins + summary.losses + summary.draws
    ).all()
    assert summary.win_rate.between(0, 1).all()
assert full.games.sum() == len(opening_sample)
assert weather_summary.games.sum() == len(weather_sample)
manifest = pd.read_csv(
    ROOT / "output/opening_matching_evidence/source_sha256.csv"
)
actual = {
    row.source: hashlib.sha256((ROOT / row.source).read_bytes()).hexdigest()
    for row in manifest.itertuples()
}
assert actual == dict(
    zip(manifest.source, manifest.sha256)
), "Raw sources changed"

observed.to_csv(OUT / "validation_metrics.csv", index=False)
checks.to_csv(OUT / "validation_checks.csv", index=False)
(OUT / "run_metadata.json").write_text(
    json.dumps(
        {
            "specification_version": "1.0",
            "implementation_style": "course-style explicit stages",
            "packages": {
                name: importlib.metadata.version(name)
                for name in ["pandas", "openpyxl", "matplotlib"]
            },
            "raw_sha256": actual,
        },
        indent=2,
    )
    + "\n"
)
(OUT / "validation_report.md").write_text(
    "# Pandas validation\n\nAll 73 independently measured checks passed. "
    "All 962 games and 22 fields are retained; raw trace fields and seven "
    "source hashes are unchanged. Core transformations are in "
    "`python/pipeline.py`; this separate "
    "file validates its own raw sources and saved stages.\n"
)
print(
    "Pandas validation: all 73 measured checks passed; "
    "seven raw hashes unchanged."
)
