"""Chart presentation only: no cleaning, matching or analytical grouping."""

from pathlib import Path
import os
import tempfile

# Configure the writable cache and headless backend before importing pyplot.
os.environ.setdefault(
    "MPLCONFIGDIR", str(Path(tempfile.gettempdir()) / "chess_matplotlib")
)
import matplotlib  # noqa: E402

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.ticker import PercentFormatter  # noqa: E402

FIGURES = Path(__file__).resolve().parents[1] / "figures"
MIN_GAMES = 10
LOWER_CUT = 83
UPPER_CUT = 88


def draw_charts(openings, weather, weather_dates):
    FIGURES.mkdir(exist_ok=True)
    plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10})
    fig, ax = plt.subplots(figsize=(10, 8))
    positions = list(range(len(openings)))
    ax.barh(positions, openings.win_rate, color="#366a89", height=0.7)
    ax.set_yticks(positions, openings.opening_family)
    ax.invert_yaxis()
    ax.set_xlim(0, 1)
    ax.xaxis.set_major_formatter(PercentFormatter(1))
    ax.set_xlabel("Win rate · wins / (wins + losses + draws)")
    ax.set_title(
        "Opening performance in the personal game history\n"
        f"Pandas · at least {MIN_GAMES} eligible games per family",
        loc="left",
        pad=15,
    )
    for pos, row in enumerate(openings.itertuples(index=False)):
        ax.text(
            row.win_rate + 0.012,
            pos,
            f"{row.win_rate:.1%}  ·  n={row.games}",
            va="center",
            fontsize=9,
        )
    ax.set_axisbelow(True)
    ax.grid(axis="x", color="#e4e8eb", linewidth=0.7)
    ax.spines[["top", "right", "left"]].set_visible(False)
    ax.tick_params(axis="y", length=0)
    fig.subplots_adjust(left=0.28, right=0.97, bottom=0.12, top=0.88)
    fig.text(
        0.28,
        0.035,
        f"{openings.games.sum()} games across {len(openings)} families. "
        "Abandoned and unresolved openings excluded.\n"
        "Descriptive rates; small samples and mixed time controls "
        "limit interpretation.",
        fontsize=9,
        color="#47515a",
    )
    fig.savefig(FIGURES / "pandas_opening_win_rates.png", dpi=180)
    plt.close(fig)

    fig, ax = plt.subplots(figsize=(7, 4.5))
    ax.bar(
        range(3),
        weather.win_rate,
        color=["#6c9eb9", "#8b9b82", "#bd805c"],
        width=0.6,
    )
    ax.set_xticks(
        range(3),
        [
            f"Cooler\nTAVG ≤ {LOWER_CUT}",
            f"Moderate\n{LOWER_CUT} < TAVG ≤ {UPPER_CUT}",
            f"Hotter\nTAVG > {UPPER_CUT}",
        ],
    )
    ax.set_ylim(0, 1)
    ax.yaxis.set_major_formatter(PercentFormatter(1))
    ax.set_ylabel("Win rate")
    ax.set_title(
        "A small Chennai temperature comparison\n"
        "Pandas · eligible games with matched TAVG",
        loc="left",
        pad=14,
    )
    for pos, row in enumerate(weather.itertuples(index=False)):
        ax.text(
            pos,
            row.win_rate + 0.025,
            f"{row.win_rate:.1%}\nn={row.games}",
            ha="center",
            fontsize=10,
        )
    ax.spines[["top", "right"]].set_visible(False)
    fig.subplots_adjust(left=0.12, right=0.97, bottom=0.28, top=0.80)
    fig.text(
        0.12,
        0.055,
        "TAVG interpreted as °F; export units unverified.\n"
        f"{weather.games.sum()} games on {weather_dates} dates; "
        "descriptive comparison, not a causal result.",
        fontsize=9,
        color="#47515a",
    )
    fig.savefig(FIGURES / "pandas_weather_win_rates.png", dpi=180)
    plt.close(fig)
