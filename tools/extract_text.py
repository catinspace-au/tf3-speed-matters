"""Extract the text members of every TF3 content zip into a scratch tree.

Zip-relative paths are kept.
"""

import pathlib
import sys
import zipfile

INSTALL = pathlib.Path(sys.argv[1])
DST = pathlib.Path(sys.argv[2])
TEXT = (
    ".lua",
    ".tl",
    ".json",
    ".po",
    ".mdl",
    ".con",
    ".eco",
    ".txt",
    ".csv",
    ".module",
    ".mu",
    ".tlx",
)

files = 0
for root in (INSTALL / "base", INSTALL / "dlcs", INSTALL / "mods"):
    for zp in sorted(root.rglob("*.zip")):
        rel = zp.relative_to(INSTALL).with_suffix("")
        try:
            with zipfile.ZipFile(zp) as zf:
                for info in zf.infolist():
                    if info.is_dir() or not info.filename.lower().endswith(TEXT):
                        continue
                    out = DST / rel / info.filename
                    out.parent.mkdir(parents=True, exist_ok=True)
                    out.write_bytes(zf.read(info))
                    files += 1
        except Exception as exc:  # noqa: BLE001
            print(f"SKIP {zp}: {exc}")
print(f"files={files}")
