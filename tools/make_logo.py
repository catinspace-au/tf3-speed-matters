"""Render the mod's preview image in the frame both catinspace TF3 mods share.

The frame is fixed: a night-blue background with faint orbits and stars, an orange
accent bar, the mod's name and summary from mod/_metadata/modinfo.json on the left,
and art/card.svg drawn in a dark card on the right. Only art/card.svg differs
between mods, so keep this file identical in both repos.

    uv run tools/make_logo.py
"""

import json
import random
import shutil
import subprocess
import textwrap
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
WIDTH, HEIGHT = 1920, 1080
CARD_X, CARD_Y, CARD_SIZE = 1060, 110, 720
CARD_ART = 560
FONT = "Helvetica Neue, Helvetica, Arial, sans-serif"


def stars(seed: int = 7, count: int = 60) -> str:
    """Return SVG dots for the star field, the same on every render.

    Args:
        seed: Random seed, fixed so the background never changes between renders.
        count: Number of stars.

    Returns:
        SVG circle elements, one per line.
    """
    rng = random.Random(seed)
    dots = []
    for _ in range(count):
        x, y = rng.uniform(0, WIDTH), rng.uniform(0, HEIGHT)
        radius, opacity = rng.uniform(1.2, 3.2), rng.uniform(0.15, 0.55)
        dots.append(
            f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{radius:.1f}" '
            f'fill="#ffffff" fill-opacity="{opacity:.2f}"/>'
        )
    return "\n    ".join(dots)


def badge(cx: int = 1810, cy: int = 985) -> str:
    """Return the catinspace mark: a cat's head in nebula sunglasses, bottom right.

    Args:
        cx: Centre x of the head.
        cy: Centre y of the head.

    Returns:
        SVG for the mark.
    """
    return f"""<g transform="translate({cx} {cy})">
    <path d="M -58 -10 L -64 -66 L -26 -42 Q 0 -50 26 -42 L 64 -66 L 58 -10 Q 62 40 0 56 Q -62 40 -58 -10 Z"
          fill="#8d93a6" stroke="#c6cbd8" stroke-width="3"/>
    <line x1="-62" y1="-6" x2="62" y2="-6" stroke="#2b2d38" stroke-width="5"/>
    <circle cx="-26" cy="-4" r="22" fill="url(#lensBlue)" stroke="#2b2d38" stroke-width="5"/>
    <circle cx="26" cy="-4" r="22" fill="url(#lensRed)" stroke="#2b2d38" stroke-width="5"/>
    <circle cx="-32" cy="-12" r="2" fill="#ffffff"/>
    <circle cx="-20" cy="2" r="1.4" fill="#ffffff" fill-opacity="0.8"/>
    <circle cx="20" cy="-12" r="1.6" fill="#ffffff" fill-opacity="0.8"/>
    <circle cx="32" cy="4" r="2" fill="#ffffff"/>
    <path d="M -6 24 L 6 24 L 0 31 Z" fill="#2b2d38"/>
  </g>"""


def text_block(lines: list[str], x: int, top: float, step: float, size: int) -> str:
    """Return SVG text elements for lines stacked from `top`.

    Args:
        lines: The lines, already wrapped.
        x: Left edge.
        top: Baseline of the first line.
        step: Distance between baselines.
        size: Font size, or 0 to inherit it.

    Returns:
        SVG text elements, one per line.
    """
    size_attr = f' font-size="{size}"' if size else ""
    return "\n    ".join(
        f'<text x="{x}" y="{top + i * step:.0f}"{size_attr}>{escape(line)}</text>'
        for i, line in enumerate(lines)
    )


def frame(name: str, summary: str, card_art: str) -> str:
    """Return the full preview SVG for one mod.

    Args:
        name: The mod's name, wrapped onto up to three lines.
        summary: The one-line tagline under the name.
        card_art: SVG drawn in a CARD_ART-square box, placed in the card.

    Returns:
        The SVG document.
    """
    title = textwrap.wrap(name, width=9) or [name]
    size = 140 if len(title) <= 2 else 108
    top = 470 - (len(title) - 1) * size * 0.55
    tagline_top = top + len(title) * size * 1.05 - size * 0.35 + 60
    scale = (CARD_SIZE - 100) / CARD_ART
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}" viewBox="0 0 {WIDTH} {HEIGHT}">
  <defs>
    <radialGradient id="sky" cx="30%" cy="35%" r="90%">
      <stop offset="0" stop-color="#2a2a63"/>
      <stop offset="1" stop-color="#0b0b22"/>
    </radialGradient>
    <linearGradient id="cardFill" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#1f2a3a"/>
      <stop offset="1" stop-color="#121a26"/>
    </linearGradient>
    <filter id="soft" x="-10%" y="-10%" width="120%" height="120%">
      <feGaussianBlur stdDeviation="22"/>
    </filter>
    <clipPath id="cardClip">
      <rect x="{CARD_X}" y="{CARD_Y}" width="{CARD_SIZE}" height="{CARD_SIZE}" rx="48"/>
    </clipPath>
    <radialGradient id="lensRed" cx="40%" cy="35%" r="70%">
      <stop offset="0" stop-color="#ff8a6b"/>
      <stop offset="0.5" stop-color="#d4304a"/>
      <stop offset="1" stop-color="#3b0f2e"/>
    </radialGradient>
    <radialGradient id="lensBlue" cx="40%" cy="35%" r="70%">
      <stop offset="0" stop-color="#9ab8ff"/>
      <stop offset="0.5" stop-color="#5a3fc0"/>
      <stop offset="1" stop-color="#140f3b"/>
    </radialGradient>
  </defs>

  <rect width="{WIDTH}" height="{HEIGHT}" fill="url(#sky)"/>
  <g fill="none" stroke="#8fb4ff" stroke-opacity="0.10" stroke-width="3">
    <ellipse cx="560" cy="560" rx="520" ry="170" transform="rotate(-14 560 560)"/>
    <ellipse cx="560" cy="560" rx="760" ry="250" transform="rotate(-14 560 560)"/>
    <ellipse cx="560" cy="560" rx="1040" ry="340" transform="rotate(-14 560 560)"/>
  </g>
  <g>
    {stars()}
  </g>

  <rect x="140" y="{top - size - 40:.0f}" width="90" height="12" rx="6" fill="#ff9a3c"/>
  <g font-family="{FONT}" font-weight="800" fill="#ffffff" letter-spacing="-3">
    {text_block(title, 140, top, size * 1.05, size)}
  </g>
  <g font-family="{FONT}" font-weight="500" fill="#c9d6ee" font-size="40">
    {text_block(textwrap.wrap(summary, width=34), 144, tagline_top, 52, 0)}
  </g>

  <rect x="{CARD_X + 10}" y="{CARD_Y + 30}" width="{CARD_SIZE}" height="{CARD_SIZE}" rx="48" fill="#000" fill-opacity="0.45" filter="url(#soft)"/>
  <rect x="{CARD_X}" y="{CARD_Y}" width="{CARD_SIZE}" height="{CARD_SIZE}" rx="48" fill="url(#cardFill)"/>
  <g clip-path="url(#cardClip)">
    <g transform="translate({CARD_X + 50} {CARD_Y + 50}) scale({scale:.4f})">
      {card_art}
    </g>
  </g>

  {badge()}
</svg>
"""


def main() -> int:
    """Write art/logo.svg and render it to mod/_metadata/0.png.

    Returns:
        Process exit code.
    """
    converter = shutil.which("rsvg-convert")
    if converter is None:
        print("rsvg-convert not found: brew install librsvg")
        return 1
    with (ROOT / "mod/_metadata/modinfo.json").open(encoding="utf-8") as f:
        info = json.load(f)
    card = (ROOT / "art/card.svg").read_text(encoding="utf-8")
    svg_path = ROOT / "art/logo.svg"
    svg_path.write_text(
        frame(info["name"], info.get("summary", ""), card),
        encoding="utf-8",
        newline="\n",
    )
    png_path = ROOT / "mod/_metadata/0.png"
    subprocess.run(
        [converter, "-w", str(WIDTH), "-h", str(HEIGHT), str(svg_path), "-o", str(png_path)],
        check=True,
        encoding="utf-8",
        errors="replace",
    )
    print(f"wrote {svg_path.relative_to(ROOT)} and {png_path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
