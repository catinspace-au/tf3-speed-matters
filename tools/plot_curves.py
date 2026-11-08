"""Draw the design-doc charts into docs/img from points the mod's own Lua computes.

Run from anywhere with `uv run tools/plot_curves.py [vehicle-dir]`. The vehicle
directory defaults to the macOS Steam install's `base/content/vehicle`.
"""

import re
import statistics
import subprocess
import sys
import tempfile
import zipfile
from collections import defaultdict
from pathlib import Path

import matplotlib
from matplotlib.figure import Figure

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "img"
DEFAULT_VEHICLES = (
    Path.home()
    / "Library/Application Support/Steam/steamapps/common/Transport Fever 3"
    / "base/content/vehicle"
)

# Okabe-Ito, readable with any common colour blindness.
BLUE, ORANGE, GREEN, RED, GREY = "#0072B2", "#E69F00", "#009E73", "#D55E00", "#666666"
PURPLE = "#CC79A7"

type Series = dict[str, tuple[list[float], list[float]]]

# Load variants and consist positions share one label, kenworth_k100e_box included.
FAMILY_SUFFIX = re.compile(r"_(box|bulk|stake|tank|univ|front|end|middle\d*)$")


def run(argv: list[str], **kwargs: object) -> str:
    """Run a command from the repo root and return its stdout."""
    result = subprocess.run(
        argv,
        cwd=ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
        **kwargs,
    )
    return result.stdout


def vehicle_costs(vehicles: Path, scratch: Path) -> str:
    """Unpack every vehicle .mdl and re-derive its base-game price and running cost."""
    paths = []
    for archive in sorted(vehicles.glob("*/*.zip")):
        with zipfile.ZipFile(archive) as zf:
            for name in zf.namelist():
                if name.endswith(".mdl"):
                    target = scratch / archive.stem / Path(name).name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(zf.read(name))
                    paths.append(str(target))
    listing = scratch / "mdls.txt"
    listing.write_text("\n".join(paths) + "\n", encoding="utf-8", newline="\n")
    return run(["luajit", "tools/vehicle_costs.lua", str(listing)])


def load_points(vehicles: Path) -> tuple[dict[str, Series], dict[str, float]]:
    """Extract model metadata and costs, then have the Lua side compute every point.

    Args:
        vehicles: The game's `base/content/vehicle` directory.

    Returns:
        Points by chart then series, and the scalar annotations the Lua emits.
    """
    metadata = run([sys.executable, "-I", "tools/model_metadata.py", str(vehicles)])
    with tempfile.TemporaryDirectory() as tmp:
        scratch = Path(tmp)
        meta_tsv = scratch / "metadata.tsv"
        cost_tsv = scratch / "costs.tsv"
        meta_tsv.write_text(metadata, encoding="utf-8", newline="\n")
        cost_tsv.write_text(
            vehicle_costs(vehicles, scratch), encoding="utf-8", newline="\n"
        )
        raw = run(["luajit", "tools/curve_points.lua", str(meta_tsv), str(cost_tsv)])

    charts: dict[str, Series] = defaultdict(lambda: defaultdict(lambda: ([], [])))
    meta: dict[str, float] = {}
    for line in raw.splitlines():
        chart, series, x, y = line.split("\t")
        if chart == "meta":
            meta[series] = float(y)
            continue
        xs, ys = charts[chart][series]
        xs.append(float(x))
        ys.append(float(y))
    return charts, meta


def save(fig: Figure, name: str) -> None:
    """Write a chart as SVG with no timestamp, so a rerun only diffs when it changes."""
    fig.savefig(OUT / name, metadata={"Date": None}, bbox_inches="tight")


def fare_chart(points: Series, meta: dict[str, float]) -> None:
    """Fare multiplier against how late or early the delivery is."""
    fig = Figure(figsize=(8, 5))
    ax = fig.add_subplot()
    ax.set_xscale("log")
    ax.axvspan(0.2, 1, color=GREEN, alpha=0.06)
    ax.axvspan(1, 5, color=RED, alpha=0.06)
    ax.axvline(1, color=GREY, linestyle=":", linewidth=1)
    ax.axhline(1, color=GREY, linestyle=":", linewidth=1)

    # Caps are labelled on the late side, floors on the early side, where no curve runs.
    for group, style in (("cargo", "--"), ("passengers", "-.")):
        for edge, x, nudge in (("cap", 1.05, 0.03), ("floor", 0.21, 0.0)):
            level = meta[f"{group}.{edge}"]
            ax.axhline(level, color=GREY, linestyle=style, linewidth=0.8)
            above = group == "passengers" or edge == "cap"
            y = level + nudge if above else level - 0.06
            ax.text(
                x, y + (0.01 if above else 0), f"{group} {edge} {level:g}", fontsize=8
            )

    styles = {
        "meat (900 s)": (RED, "-"),
        "books (1800 s)": (BLUE, "-"),
        "iron ore (4500 s)": (GREEN, "-"),
        "passengers (1800 s)": (ORANGE, "--"),
    }
    for name, (colour, line) in styles.items():
        xs, ys = points[name]
        ax.plot(xs, ys, color=colour, linestyle=line, linewidth=2, label=name)

    xs, ys = points["books (1800 s)"]
    for r, text_at in ((0.5, (0.23, 1.7)), (2, (1.1, 0.1))):
        m = min(zip(xs, ys, strict=True), key=lambda p: abs(p[0] - r))[1]
        label = f"books, {'half' if r < 1 else 'twice'} the time: {m:.2f}x"
        ax.plot([r], [m], "o", color=BLUE)
        ax.annotate(
            label,
            (r, m),
            xytext=text_at,
            fontsize=9,
            arrowprops={"arrowstyle": "->", "color": BLUE},
        )

    ax.text(0.22, 0.05, "early", color=GREEN, fontsize=10)
    ax.text(4.0, 0.05, "late", color=RED, fontsize=10)
    ax.set_xlim(0.2, 5)
    ax.set_ylim(0, 2.15)
    ticks = [0.25, 0.5, 1, 2, 4]
    labels = [
        "0.25\n4x early",
        "0.5\n2x early",
        "1\non time",
        "2\n2x late",
        "4\n4x late",
    ]
    ax.set_xticks(ticks, labels)
    ax.minorticks_off()
    ax.set_xlabel("r = actual delivery time / expected time (log scale)")
    ax.set_ylabel("fare multiplier m")
    ax.set_title("Fare multiplier against delivery time")
    ax.legend(loc="upper right", title="cargo (its tolerance)")
    save(fig, "fare-curve.svg")


def town_chart(items: Series, ratings: Series) -> None:
    """Per-delivery town score, and the Delivery rating it projects to."""
    fig = Figure(figsize=(11, 4.6))
    left, right = fig.subplots(1, 2)

    styles = {
        "base game: on time or late": (RED, ":"),
        "fare multiplier m (books)": (GREY, "--"),
        "town score g": (BLUE, "-"),
    }
    for name, (colour, line) in styles.items():
        xs, ys = items[name]
        left.plot(xs, ys, color=colour, linestyle=line, linewidth=2, label=name)
    left.set_xscale("log")
    left.set_xticks([0.25, 0.5, 1, 2, 4], ["0.25", "0.5", "1", "2", "4"])
    left.minorticks_off()
    left.set_xlim(0.2, 5)
    left.set_ylim(0, 1.6)
    left.axvline(1, color=GREY, linestyle=":", linewidth=1)
    left.set_xlabel("r for one delivery (log scale)")
    left.set_ylabel("what one delivery counts for")
    left.set_title("One delivery")
    left.legend(loc="upper right", fontsize=9)

    levels = ["VeryPoor", "Poor", "Mediocre", "Good", "VeryGood", "Excellent"]
    for i, level in enumerate(levels):
        right.axhspan(i / 6, (i + 1) / 6, color=GREEN, alpha=0.03 + 0.03 * i)
        right.text(4.1, (i + 0.5) / 6, f" {level}", va="center", fontsize=8)
    styles = {
        "base game, spread 0.00": (RED, ":"),
        "base game, spread 0.25": (RED, "-"),
        "mod controlled, spread 0.00": (BLUE, ":"),
        "mod controlled, spread 0.25": (BLUE, "-"),
        "mod controlled, spread 0.50": (BLUE, "--"),
    }
    for name, (colour, line) in styles.items():
        xs, ys = ratings[name]
        right.plot(xs, ys, color=colour, linestyle=line, linewidth=2, label=name)
    right.set_xscale("log")
    right.set_xticks([0.5, 1, 2, 4], ["0.5", "1", "2", "4"])
    right.minorticks_off()
    right.set_xlim(0.5, 4)
    right.set_ylim(0, 1)
    right.set_xlabel("median r across the town's deliveries (log scale)")
    right.set_ylabel("Delivery rating, Medium difficulty")
    right.set_title("The town")
    right.legend(loc="upper right", fontsize=9)
    fig.tight_layout()
    save(fig, "town-rating.svg")


def weight_chart(points: Series, meta: dict[str, float]) -> None:
    """How much one truck counts toward the expectation across its life."""
    ramp = meta["weight.rampYears"]
    xs, ys = points["truck"]
    fig = Figure(figsize=(8, 3.6))
    ax = fig.add_subplot()
    ax.fill_between(xs, ys, color=BLUE, alpha=0.15)
    ax.plot(xs, ys, color=BLUE, linewidth=2)
    for year, text in ((1980, "on sale 1980"), (2020, "production ends 2020")):
        ax.axvline(year, color=GREY, linestyle=":", linewidth=1)
        ax.text(year, 1.08, text, ha="center", fontsize=9)
    ax.annotate(
        f"eases in over {ramp:.0f} years\n(a road vehicle launched in 1980)",
        (1980 + ramp / 2, 0.5),
        xytext=(1984, 0.3),
        fontsize=9,
        arrowprops={"arrowstyle": "->", "color": GREY},
    )
    ax.annotate(
        f"eases out over {ramp:.0f} years",
        (2020 + ramp / 2, 0.5),
        xytext=(2006, 0.3),
        fontsize=9,
        arrowprops={"arrowstyle": "->", "color": GREY},
    )
    ax.set_xlim(1975, 2030)
    ax.set_ylim(0, 1.2)
    ax.set_xlabel("year")
    ax.set_ylabel("weight w")
    ax.set_title("How much one truck counts toward the expectation")
    save(fig, "model-weight.svg")


def ramp_chart(points: Series) -> None:
    """Ramp years against launch year per carrier, fitted curves over the research."""
    fig = Figure(figsize=(8, 4.6))
    ax = fig.add_subplot()
    colours = {
        "ROAD": BLUE,
        "TRAM": ORANGE,
        "RAIL": GREEN,
        "WATER": PURPLE,
        "AIR": RED,
    }
    for carrier, colour in colours.items():
        xs, ys = points[f"{carrier}::fit"]
        ax.plot(xs, ys, color=colour, linewidth=2, label=carrier.lower())
        xs, ys = points[f"{carrier}::anchor"]
        ax.plot(xs, ys, "o", color=colour, markersize=5)
    ax.plot([], [], "o", color=GREY, label="research")
    ax.annotate(
        "rail and water 1960 dip,\nsmoothed out",
        (1960, 20),
        xytext=(1975, 6),
        fontsize=8,
        arrowprops={"arrowstyle": "->", "color": GREY},
    )
    ax.set_xlim(1850, 2050)
    ax.set_ylim(0, 45)
    ax.set_xlabel("on sale from")
    ax.set_ylabel("ramp, years")
    ax.set_title("Expected norm ramp by carrier")
    ax.legend(loc="upper right", ncols=3, fontsize=9)
    ax.grid(alpha=0.3)
    save(fig, "ramp-years.svg")


def reference_chart(points: Series) -> None:
    """Expected top speed on the road against the fastest model on sale."""
    fig = Figure(figsize=(8, 5))
    ax = fig.add_subplot()
    for cargo, colour in (("books", BLUE), ("passengers", ORANGE)):
        xs, ys = points[f"{cargo}: fastest on sale"]
        ax.step(
            xs,
            ys,
            where="post",
            color=colour,
            linewidth=1,
            alpha=0.5,
            label=f"{cargo}: fastest on sale",
        )
        xs, ys = points[f"{cargo}: expected"]
        ax.plot(xs, ys, color=colour, linewidth=2.5, label=f"{cargo}: expected")
    ax.set_xlim(1880, 2050)
    ax.set_ylim(0, 130)
    ax.set_xlabel("year")
    ax.set_ylabel("top speed, km/h")
    ax.set_title("The expected norm on the road, base game vehicles")
    ax.legend(loc="upper left")
    ax.grid(alpha=0.3)
    save(fig, "reference-speed.svg")


def cost_chart(charts: dict[str, Series]) -> None:
    """Yearly cost per unit carried, as shipped and balanced, against launch year."""
    panels = (
        ("Trucks", ["truck"]),
        ("Buses", ["bus"]),
        ("Trams", ["tram"]),
        ("Rail, air and water", ["waggon", "train", "plane", "helicopter", "ship"]),
    )
    fig = Figure(figsize=(11, 8))
    axes = fig.subplots(2, 2).flatten()
    for ax, (title, kinds) in zip(axes, panels, strict=True):
        labelled = []
        for kind in kinds:
            series = charts.get(f"cost:{kind}", {})
            base = {
                k.split("::")[1]: v
                for k, v in series.items()
                if k.startswith("base game")
            }
            mod = {
                k.split("::")[1]: v for k, v in series.items() if k.startswith("mod")
            }
            if not base:
                continue
            median = statistics.median(ys[0] for _, ys in base.values())
            for name, (xs, ys) in base.items():
                before, after = ys[0] / median, mod[name][1][0] / median
                ax.plot([xs[0], xs[0]], [before, after], color=GREY, linewidth=0.6)
                ax.plot([xs[0]], [before], "o", color=RED, markersize=4)
                ax.plot([xs[0]], [after], "o", color=BLUE, markersize=4)
                labelled.append((before, xs[0], name))
        shown: set[str] = set()
        for before, year, name in sorted(labelled, reverse=True):
            family = FAMILY_SUFFIX.sub("", name)
            if family in shown or len(shown) == 3:
                continue
            shown.add(family)
            ax.annotate(
                family,
                (year, before),
                xytext=(4, 2),
                textcoords="offset points",
                fontsize=7,
            )
        ax.axhline(1, color=GREY, linestyle=":", linewidth=1)
        ax.set_title(title)
        ax.set_ylim(0.5, 2.0)
        ax.set_xlabel("on sale from")
        ax.set_ylabel("yearly cost per unit carried, x median")
    axes[0].plot([], [], "o", color=RED, label="base game")
    axes[0].plot([], [], "o", color=BLUE, label="mod controlled")
    axes[0].legend(loc="upper left", fontsize=9)
    fig.tight_layout()
    save(fig, "vehicle-cost-index.svg")


def inflation_chart(points: Series, meta: dict[str, float]) -> None:
    """Yearly rate cash erodes at, for each mode."""
    fig = Figure(figsize=(8, 4.2))
    ax = fig.add_subplot()
    styles = {"flat": (GREY, "--"), "historic": (BLUE, "-"), "random": (ORANGE, "-")}
    for mode, (colour, line) in styles.items():
        xs, ys = points[mode]
        ax.plot(xs, ys, color=colour, linestyle=line, linewidth=2, label=mode)
    ax.set_ylim(0, 5)
    for key, index in meta.items():
        if key.startswith("cpi."):
            year = int(key[4:])
            ax.axvline(year, color=GREY, linestyle=":", linewidth=0.8)
            ax.text(year, 4.9, f" CPI {index:g}", fontsize=7, rotation=90, va="top")
    ax.set_xlim(1850, 2050)
    ax.set_xlabel("year")
    ax.set_ylabel("cash erosion, % a year")
    ax.set_title("How fast idle cash loses value")
    ax.legend(loc="upper left", bbox_to_anchor=(0.02, 0.86))
    ax.grid(alpha=0.3)
    save(fig, "inflation-rate.svg")


def modernise_chart(points: Series, title: str, name: str) -> None:
    """Earning power of each vehicle across its life, base game and mod controlled."""
    import matplotlib.cm as cm  # noqa: PLC0415

    base = {k.split("::")[1]: v for k, v in points.items() if k.startswith("base game")}
    mod = {k.split("::")[1]: v for k, v in points.items() if k.startswith("mod")}
    median = statistics.median(ys[0] for _, ys in base.values())
    launches = [xs[0] for xs, _ in base.values()]
    first, last = min(launches), max(launches)
    fig = Figure(figsize=(11, 4.8))
    axes = fig.subplots(1, 2, sharey=True)
    for ax, series, panel in (
        (axes[0], base, "Base game"),
        (axes[1], mod, "Mod controlled"),
    ):
        for label, (xs, ys) in sorted(series.items(), key=lambda kv: kv[1][0][0]):
            colour = cm.viridis((xs[0] - first) / (last - first))
            ax.plot(xs, [y / median for y in ys], color=colour, linewidth=1.8)
            ax.annotate(
                label.split(" (")[0],
                (xs[0], ys[0] / median),
                xytext=(2, 3),
                textcoords="offset points",
                fontsize=6,
                color=colour,
            )
        ax.axhline(1, color=GREY, linestyle=":", linewidth=1)
        ax.set_title(panel)
        ax.set_xlabel("year")
        ax.grid(alpha=0.3)
        ax.set_xlim(1880, 2080)
    axes[0].set_ylabel("earning power, x base game median")
    fig.suptitle(title, fontsize=11)
    fig.tight_layout()
    save(fig, name)


def main() -> int:
    """Draw every chart."""
    vehicles = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_VEHICLES
    matplotlib.rcParams["svg.hashsalt"] = "speed-matters"
    OUT.mkdir(parents=True, exist_ok=True)
    charts, meta = load_points(vehicles)
    fare_chart(charts["fare"], meta)
    town_chart(charts["townItem"], charts["townRating"])
    inflation_chart(charts["inflation"], meta)
    weight_chart(charts["weight"], meta)
    ramp_chart(charts["ramp"])
    reference_chart(charts["reference"])
    cost_chart(charts)
    modernise_chart(
        charts["modernise"],
        "Books by truck on a 10 km line, each truck from launch to end of life",
        "modernise.svg",
    )
    modernise_chart(
        charts["moderniseBus"],
        "Passengers by bus on a 10 km line, each bus from launch to end of life",
        "modernise-bus.svg",
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
