"""Chart presentation of SQL-computed result rows only."""

from pathlib import Path
import os
import tempfile

os.environ.setdefault(
    "MPLCONFIGDIR", str(Path(tempfile.gettempdir()) / "chess_matplotlib")
)
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import PercentFormatter

FIGURES = Path(__file__).resolve().parents[1] / "figures"


def draw_charts(openings, weather, metrics):
    """Draw the completed SQL result rows without further analysis."""
    FIGURES.mkdir(exist_ok=True)
    plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10})
    fig, ax = plt.subplots(figsize=(10, 8))
    ax.barh(
        range(len(openings)),
        [r["win_rate"] for r in openings],
        color="#366a89",
        height=0.7,
    )
    ax.set_yticks(
        range(len(openings)), [r["opening_family"] for r in openings]
    )
    ax.invert_yaxis()
    ax.set_xlim(0, 1)
    ax.xaxis.set_major_formatter(PercentFormatter(1))
    ax.set_xlabel("Win rate · wins / (wins + losses + draws)")
    ax.set_title(
        "Opening performance in the personal game history\n"
        "DuckDB SQL · at least 10 eligible games per family",
        loc="left",
        pad=15,
    )
    for i, row in enumerate(openings):
        ax.text(
            row["win_rate"] + 0.012,
            i,
            f"{row['win_rate']:.1%}  ·  n={row['games']}",
            va="center",
            fontsize=9,
        )
    ax.grid(axis="x", color="#e4e8eb", linewidth=0.7)
    ax.set_axisbelow(True)
    ax.spines[["top", "right", "left"]].set_visible(False)
    ax.tick_params(axis="y", length=0)
    fig.subplots_adjust(left=0.28, right=0.97, bottom=0.12, top=0.88)
    fig.text(
        0.28,
        0.035,
        f"{metrics['opening_display_games']} games across "
        f"{metrics['opening_display_families']} families. "
        "Abandoned and unresolved openings excluded.\n"
        "Descriptive rates; small samples and mixed time controls "
        "limit interpretation.",
        fontsize=9,
        color="#47515a",
    )
    fig.savefig(FIGURES / "duckdb_opening_win_rates.png", dpi=180)
    plt.close(fig)

    fig, ax = plt.subplots(figsize=(7, 4.5))
    ax.bar(
        range(len(weather)),
        [r["win_rate"] for r in weather],
        color=["#6c9eb9", "#8b9b82", "#bd805c"],
        width=0.6,
    )
    ax.set_xticks(
        range(3),
        ["Cooler\nTAVG ≤ 83", "Moderate\n83 < TAVG ≤ 88", "Hotter\nTAVG > 88"],
    )
    ax.set_ylim(0, 1)
    ax.yaxis.set_major_formatter(PercentFormatter(1))
    ax.set_ylabel("Win rate")
    ax.set_title(
        "A small Chennai temperature comparison\n"
        "DuckDB SQL · eligible games with matched TAVG",
        loc="left",
        pad=14,
    )
    for i, row in enumerate(weather):
        ax.text(
            i,
            row["win_rate"] + 0.025,
            f"{row['win_rate']:.1%}\nn={row['games']}",
            ha="center",
            fontsize=10,
        )
    ax.spines[["top", "right"]].set_visible(False)
    fig.subplots_adjust(left=0.12, right=0.97, bottom=0.28, top=0.80)
    fig.text(
        0.12,
        0.055,
        "TAVG interpreted as °F; export units unverified.\n"
        f"{metrics['weather_eligible_games']} games on "
        f"{metrics['weather_eligible_dates']} dates; "
        "descriptive comparison, not a causal result.",
        fontsize=9,
        color="#47515a",
    )
    fig.savefig(FIGURES / "duckdb_weather_win_rates.png", dpi=180)
    plt.close(fig)
