"""Prepare chess games, opening families and daily weather with Pandas.

Run with report_support/run_course_python.R; see python/README.md.
Requires Pandas 3 for the column expressions used in assign().
"""

from pathlib import Path

import pandas as pd

from plot_results import draw_charts

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "output/pandas"


def normalize_opening(text):
    """Normalize punctuation and whitespace in opening comparison text."""
    return (
        text.astype("string")
        .str.lower()
        .str.replace("'", "", regex=False)
        .str.replace("’", "", regex=False)
        .str.replace(r"[-:,.()+]", " ", regex=True)
        .str.replace(r"\s+", " ", regex=True)
        .str.strip()
    )


def whole_phrase(text, key):
    """Match a leading family phrase at a whole-word boundary."""
    return (
        pd.notna(text)
        and pd.notna(key)
        and key != ""
        and (text == key or text.startswith(key + " "))
    )


# %% 1. Read the original sources and append the five reference volumes.
chess = pd.read_excel(ROOT / "data/raw/chesscom/mygames_chesscom.xlsx")
parts = [
    pd.read_csv(ROOT / f"data/raw/lichess/{v}.tsv", sep="\t") for v in "abcde"
]
lichess = pd.concat(parts, ignore_index=True)
raw_weather = pd.read_csv(ROOT / "data/raw/weather/noaa_chennai_daily_raw.csv")
aliases = pd.read_csv(ROOT / "config/opening_aliases.csv")

# %% 2. Prepare reference families and distinct observed labels.
family_reference = (
    lichess.assign(opening_family=pd.col("name").str.split(":", n=1).str[0])
    .filter(items=["opening_family"])
    .drop_duplicates()
    .assign(family_key=normalize_opening(pd.col("opening_family")))
    .reset_index(drop=True)
)
labels = (
    chess.filter(items=["opening"])
    .rename(columns={"opening": "raw_opening"})
    .drop_duplicates()
    .assign(normalized_opening=normalize_opening(pd.col("raw_opening")))
    .reset_index(drop=True)
)
# Exact joins provide simple baselines; validate prevents lookup expansion.
raw_reference = (
    family_reference.rename(columns={"opening_family": "raw_opening"})
    .assign(raw_exact_family=pd.col("raw_opening"))
    .filter(items=["raw_opening", "raw_exact_family"])
)
exact_reference = (
    family_reference.merge(
        family_reference.groupby("family_key")
        .agg(family_count=("opening_family", "size"))
        .reset_index(),
        on="family_key",
    )
    .query("family_count == 1")
    .rename(
        columns={
            "family_key": "normalized_opening",
            "opening_family": "normalized_exact_family",
        }
    )
    .filter(items=["normalized_opening", "normalized_exact_family"])
)
labels = labels.merge(
    raw_reference, how="left", on="raw_opening", validate="one_to_one"
).merge(
    exact_reference,
    how="left",
    on="normalized_opening",
    validate="many_to_one",
)

# %% 3. Pair labels and families; retain the unique longest prefix.
prefix_candidates = (
    labels.query(
        "normalized_opening.notna() and normalized_opening != 'undefined'"
    )
    .merge(family_reference, how="cross")
    # A different prefix per row needs this short text comparison in Pandas.
    .assign(
        is_candidate=lambda d: [
            whole_phrase(text, key)
            for text, key in zip(d["normalized_opening"], d["family_key"])
        ]
    )
    .query("is_candidate")
    .assign(key_length=pd.col("family_key").str.len())
)
prefix_lengths = (
    prefix_candidates.groupby("raw_opening")
    .agg(key_length=("key_length", "max"))
    .reset_index()
)
prefix_best = (
    prefix_candidates.merge(prefix_lengths, on=["raw_opening", "key_length"])
    .filter(items=["raw_opening", "opening_family"])
    .drop_duplicates()
)
prefix_counts = (
    prefix_best.groupby("raw_opening")
    .agg(prefix_count=("opening_family", "size"))
    .reset_index()
)
prefix_matches = (
    prefix_best.merge(prefix_counts, on="raw_opening")
    .query("prefix_count == 1")
    .rename(columns={"opening_family": "prefix_family"})
    .filter(items=["raw_opening", "prefix_family"])
)
labels = (
    labels.merge(
        prefix_matches, on="raw_opening", how="left", validate="one_to_one"
    )
    .merge(prefix_counts, on="raw_opening", how="left", validate="one_to_one")
    .assign(prefix_count=pd.col("prefix_count").fillna(0).astype(int))
)

# %% 4. Rewrite one leading alias only on unresolved, unambiguous labels.
alias_pairs = (
    labels.query(
        "prefix_family.isna() and prefix_count <= 1 and "
        "normalized_opening.notna() and normalized_opening != 'undefined'"
    )
    .merge(aliases, how="cross")
    .assign(
        applies=lambda d: [
            whole_phrase(text, key)
            for text, key in zip(d["normalized_opening"], d["source_prefix"])
        ]
    )
    .query("applies")
    .assign(
        alias_key=lambda d: [
            target + text[len(source) :]
            for text, source, target in zip(
                d["normalized_opening"],
                d["source_prefix"],
                normalize_opening(d["target_family"]),
            )
        ]
    )
)
assert (
    not alias_pairs["raw_opening"].duplicated().any()
), "Multiple aliases apply"
alias_candidates = (
    alias_pairs.merge(family_reference, how="cross")
    .assign(
        is_candidate=lambda d: [
            whole_phrase(text, key)
            for text, key in zip(d["alias_key"], d["family_key"])
        ]
    )
    .query("is_candidate")
    .assign(key_length=pd.col("family_key").str.len())
)
alias_lengths = (
    alias_candidates.groupby("raw_opening")
    .agg(key_length=("key_length", "max"))
    .reset_index()
)
alias_best = (
    alias_candidates.merge(alias_lengths, on=["raw_opening", "key_length"])
    .filter(items=["raw_opening", "opening_family"])
    .drop_duplicates()
)
alias_counts = (
    alias_best.groupby("raw_opening")
    .agg(alias_count=("opening_family", "size"))
    .reset_index()
)
alias_matches = (
    alias_best.merge(alias_counts, on="raw_opening")
    .query("alias_count == 1")
    .rename(columns={"opening_family": "alias_family"})
    .filter(items=["raw_opening", "alias_family"])
)
labels = (
    labels.merge(
        alias_pairs.filter(
            items=["raw_opening", "alias_id", "alias_key", "target_family"]
        ),
        on="raw_opening",
        how="left",
        validate="one_to_one",
    )
    .merge(alias_matches, on="raw_opening", how="left", validate="one_to_one")
    .merge(alias_counts, on="raw_opening", how="left", validate="one_to_one")
    .rename(columns={"alias_id": "opening_alias_id"})
    .assign(
        alias_count=pd.col("alias_count").fillna(0).astype(int),
        opening_family=pd.col("prefix_family").combine_first(
            pd.col("alias_family")
        ),
        opening_match_status=lambda d: pd.Series(
            "unmatched", index=d.index
        ).case_when(
            [
                (d["normalized_opening"].eq("undefined"), "placeholder"),
                (
                    (d["prefix_count"] > 1) | (d["alias_count"] > 1),
                    "ambiguous",
                ),
                (d["raw_exact_family"].notna(), "raw_exact"),
                (d["normalized_exact_family"].notna(), "normalized_exact"),
                (d["prefix_family"].notna(), "family_prefix"),
                (d["alias_family"].notna(), "aliases"),
            ]
        ),
        final_family=pd.col("opening_family"),
    )
)
assert (
    labels.query("opening_alias_id.notna()")
    .eval("alias_family == target_family")
    .all()
), "Alias did not resolve to its documented target"
opening_lookup = labels.filter(
    items=[
        "raw_opening",
        "normalized_opening",
        "opening_family",
        "opening_match_status",
        "opening_alias_id",
    ]
)

# %% 5. Select, rename, type and recode games; enrich through a left join.
prepared_games = (
    chess.filter(
        items=[
            "gameId",
            "gameDate",
            "userResult",
            "result",
            "userColor",
            "userRating",
            "opponentRating",
            "timeClass",
            "opening",
        ]
    )
    .rename(
        columns={
            "gameId": "game_id",
            "gameDate": "game_date",
            "userResult": "raw_user_result",
            "result": "raw_result",
            "userColor": "user_color",
            "userRating": "user_rating",
            "opponentRating": "opponent_rating",
            "timeClass": "time_class",
            "opening": "raw_opening",
        }
    )
    .assign(
        game_id=pd.col("game_id").astype("int64").astype("string"),
        game_date=lambda d: pd.to_datetime(
            d["game_date"], errors="raise"
        ).dt.normalize(),
        user_rating=pd.col("user_rating").astype("int64"),
        opponent_rating=pd.col("opponent_rating").astype("int64"),
        result=pd.col("raw_user_result")
        .str.strip()
        .str.lower()
        .replace(
            {
                "win": "Win",
                "loss": "Loss",
                "draw": "Draw",
                "abandoned": "Abandoned",
            }
        ),
        analysis_eligible=pd.col("result").isin(["Win", "Loss", "Draw"]),
        rating_difference=pd.col("user_rating") - pd.col("opponent_rating"),
    )
)
opening_games = prepared_games.merge(
    opening_lookup, on="raw_opening", how="left", validate="many_to_one"
)
assert len(opening_games) == len(chess), "Opening join changed the game grain"

# %% 6. Prepare daily weather and preserve missing dates and measurements.
weather = (
    raw_weather.filter(items=["DATE", "TAVG", "PRCP", "TMAX", "TMIN"])
    .rename(
        columns={
            "DATE": "weather_date",
            "TAVG": "tavg_f",
            "PRCP": "prcp",
            "TMAX": "tmax",
            "TMIN": "tmin",
        }
    )
    .assign(
        weather_date=lambda d: pd.to_datetime(
            d["weather_date"], format="%Y-%m-%d"
        )
    )
)
first_weather_date = weather["weather_date"].min()
last_weather_date = weather["weather_date"].max()
game_weather = opening_games.merge(
    weather,
    left_on="game_date",
    right_on="weather_date",
    how="left",
    validate="many_to_one",
).assign(
    weather_match=pd.col("weather_date").notna(),
    weather_status=lambda d: pd.Series(
        "missing_date_within_coverage", index=d.index
    ).case_when(
        [
            (d["weather_match"], "matched"),
            (d["game_date"] < first_weather_date, "before_coverage"),
            (d["game_date"] > last_weather_date, "after_coverage"),
        ]
    ),
    # Conversion is conditional on the disclosed Fahrenheit interpretation.
    tavg_c=(pd.col("tavg_f") - 32) * 5 / 9,
    temperature_band=lambda d: pd.Series(
        pd.NA, index=d.index, dtype="string"
    ).case_when(
        [
            (d["tavg_f"].le(83), "cooler"),
            (d["tavg_f"].gt(83) & d["tavg_f"].le(88), "moderate"),
            (d["tavg_f"].gt(88), "hotter"),
        ]
    ),
)
games = (
    game_weather.filter(
        items=[
            "game_id",
            "game_date",
            "raw_user_result",
            "raw_result",
            "result",
            "analysis_eligible",
            "user_color",
            "user_rating",
            "opponent_rating",
            "rating_difference",
            "time_class",
            "raw_opening",
            "normalized_opening",
            "opening_family",
            "opening_match_status",
            "opening_alias_id",
            "weather_match",
            "weather_status",
            "tavg_f",
            "tavg_c",
            "temperature_band",
            "prcp",
        ]
    )
    .sort_values("game_id")
    .reset_index(drop=True)
)
assert games["game_id"].is_unique and len(games) == len(
    chess
), "Game grain changed"

# %% 7. Summarize opening and weather populations separately.
opening_summary_all = (
    games.query("analysis_eligible and opening_family.notna()")
    .assign(
        wins=pd.col("result").eq("Win").astype(int),
        losses=pd.col("result").eq("Loss").astype(int),
        draws=pd.col("result").eq("Draw").astype(int),
    )
    .groupby("opening_family")
    .agg(
        games=("game_id", "size"),
        wins=("wins", "sum"),
        losses=("losses", "sum"),
        draws=("draws", "sum"),
    )
    .reset_index()
    .assign(win_rate=pd.col("wins") / pd.col("games"))
    .sort_values("opening_family")
    .reset_index(drop=True)
)
opening_summary_display = (
    opening_summary_all.query("games >= 10")
    .sort_values(
        ["win_rate", "games", "opening_family"], ascending=[False, False, True]
    )
    .reset_index(drop=True)
)
weather_summary = (
    games.query("analysis_eligible and weather_match and tavg_f.notna()")
    .assign(
        wins=pd.col("result").eq("Win").astype(int),
        losses=pd.col("result").eq("Loss").astype(int),
        draws=pd.col("result").eq("Draw").astype(int),
    )
    .groupby("temperature_band")
    .agg(
        games=("game_id", "size"),
        wins=("wins", "sum"),
        losses=("losses", "sum"),
        draws=("draws", "sum"),
    )
    .reset_index()
    .assign(
        win_rate=pd.col("wins") / pd.col("games"),
        band_order=pd.col("temperature_band").map(
            {"cooler": 1, "moderate": 2, "hotter": 3}
        ),
    )
    .filter(
        items=[
            "band_order",
            "temperature_band",
            "games",
            "wins",
            "losses",
            "draws",
            "win_rate",
        ]
    )
    .sort_values("band_order")
    .reset_index(drop=True)
)

# %% 8. Save final tables and intermediate outputs.
OUTPUT.mkdir(parents=True, exist_ok=True)
# CSV boolean spelling is an export convention; the native table stays logical.
csv_games = games.assign(
    analysis_eligible=pd.col("analysis_eligible").astype("string").str.lower(),
    weather_match=pd.col("weather_match").astype("string").str.lower(),
)
for name, table in {
    "games": csv_games,
    "opening_summary_all": opening_summary_all,
    "opening_summary_display": opening_summary_display,
    "weather_summary": weather_summary,
}.items():
    table.to_csv(
        OUTPUT / f"{name}.csv",
        index=False,
        na_rep="",
        date_format="%Y-%m-%d",
        float_format="%.17g",
    )
evidence = OUTPUT / "evidence"
evidence.mkdir(exist_ok=True)
for name, table in {
    "family_reference": family_reference,
    "label_matches": labels,
    "prefix_candidates": prefix_candidates,
    "alias_candidates": alias_pairs,
    "opening_games": opening_games,
    "game_weather": game_weather,
    "lichess_appended": lichess,
}.items():
    table.to_csv(
        evidence / f"{name}.csv",
        index=False,
        na_rep="",
        date_format="%Y-%m-%d",
        float_format="%.17g",
    )

draw_charts(
    opening_summary_display,
    weather_summary,
    games.query("analysis_eligible and weather_match")["game_date"].nunique(),
)
print(
    f"Pandas: {len(games)} games; "
    f"{games['opening_family'].notna().sum()} opening matches."
)
