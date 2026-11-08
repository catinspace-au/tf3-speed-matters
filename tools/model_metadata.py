"""Tabulate vehicle model metadata from the TF3 base vehicle zips as TSV on stdout."""

import re
import sys
import zipfile
from pathlib import Path

FIELDS = [
    "kind",
    "model",
    "yearFrom",
    "yearTo",
    "topSpeed_kmh",
    "power_kw",
    "tractive_kn",
    "weightEmpty_t",
    "lifespan",
    "carrier",
    "capacity_total",
    "cargo_included",
    "classes_included",
]


def first_number(pattern: str, text: str) -> str:
    """Return the first capture of `pattern` in `text`, or an empty string."""
    match = re.search(pattern, text)
    return match.group(1) if match else ""


def row_for(kind: str, model: str, text: str) -> dict[str, str]:
    """Pull one model's fields out of its .mdl source."""
    top_speed = first_number(r"topSpeed\s*=\s*([\d.]+)", text)
    weight = first_number(r"weightEmpty\s*=\s*([\d.]+)", text)
    powers = [float(p) for p in re.findall(r"\bpower\s*=\s*([\d.]+)", text)]
    tractive = [float(t) for t in re.findall(r"tractiveEffort\s*=\s*([\d.]+)", text)]
    capacities = [int(c) for c in re.findall(r"capacity\s*=\s*(\d+)", text)]
    cargo = sorted(
        set(re.findall(r"cargoTypesIncluded\s*=\s*\{([^}]*)\}", text)) - {" ", ""}
    )
    classes = sorted(
        set(re.findall(r"cargoClassesIncluded\s*=\s*\{([^}]*)\}", text)) - {" ", ""}
    )
    return {
        "kind": kind,
        "model": model,
        "yearFrom": first_number(r"yearFrom\s*=\s*(\d+)", text),
        "yearTo": first_number(r"yearTo\s*=\s*(\d+)", text),
        "topSpeed_kmh": f"{float(top_speed) * 3.6:.0f}" if top_speed else "",
        "power_kw": f"{sum(powers):.0f}" if powers else "",
        "tractive_kn": f"{sum(tractive):.0f}" if tractive else "",
        "weightEmpty_t": f"{float(weight) / 1000:.1f}" if weight else "",
        "lifespan": first_number(r"lifespan\s*=\s*(\d+)", text),
        "carrier": first_number(r'carrier\s*=\s*"(\w+)"', text),
        "capacity_total": str(sum(capacities)),
        "cargo_included": "|".join(c.strip() for c in cargo),
        "classes_included": "|".join(c.strip() for c in classes),
    }


def main(vehicle_root: Path) -> int:
    """Print one TSV row per transport vehicle under `vehicle_root`."""
    print("\t".join(FIELDS))
    for archive in sorted(vehicle_root.glob("*/*.zip")):
        kind = archive.parent.name
        with zipfile.ZipFile(archive) as zf:
            for name in zf.namelist():
                if not name.endswith(".mdl"):
                    continue
                text = zf.read(name).decode("utf-8", errors="replace")
                if "transportVehicle" not in text:
                    continue
                row = row_for(kind, Path(name).stem, text)
                print("\t".join(row[f] for f in FIELDS))
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
