"""Write the mod options into mod/mod.json from options.lua and config.lua.

Run from anywhere with `uv run tools/gen_params.py`. Rerun after changing either file.
"""

import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD_JSON = ROOT / "mod" / "mod.json"


def main() -> int:
    """Regenerate the params list and report how many options it holds."""
    result = subprocess.run(
        ["luajit", "tools/params_json.lua"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
    )
    params = json.loads(result.stdout)
    mod = json.loads(MOD_JSON.read_text(encoding="utf-8"))
    mod["params"] = params
    text = json.dumps(mod, indent=4, sort_keys=True, ensure_ascii=True) + "\n"
    MOD_JSON.write_text(text, encoding="utf-8", newline="\n")
    groups: dict[str, int] = {}
    for p in params:
        groups[p["group"]] = groups.get(p["group"], 0) + 1
    print(f"{len(params)} options: " + ", ".join(f"{g} {n}" for g, n in groups.items()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
