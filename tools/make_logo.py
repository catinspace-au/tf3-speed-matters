"""Render the mod's preview image, the cat badge bottom right.

With art/hero.jpg, a 1920x1080 in-game shot, the shot goes full-bleed with the
mod's name and summary from mod/_metadata/modinfo.json bottom left over a dark
fade. Without it, the frame is a night-blue background with faint orbits and
stars, the name and summary on the left, and art/card.svg in a dark card on the
right. Only the art differs between mods, so the file copies to another mod as is.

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


def badge(size: int = 190, margin: int = 36) -> str:
    """Return the catinspace mark, art/cat-badge.png, bottom right on a soft shadow.

    Args:
        size: Diameter of the badge.
        margin: Gap to the right and bottom edges.

    Returns:
        SVG for the mark.
    """
    x, y = WIDTH - size - margin, HEIGHT - size - margin
    r = size / 2
    return f"""<circle cx="{x + r:.0f}" cy="{y + r + 8:.0f}" r="{r:.0f}" fill="#000" fill-opacity="0.5" filter="url(#badgeShadow)"/>
  <image href="cat-badge.png" x="{x}" y="{y}" width="{size}" height="{size}"/>"""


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
    <filter id="badgeShadow" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="10"/>
    </filter>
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


def hero_frame(name: str, summary: str) -> str:
    """Return the preview SVG with art/hero.jpg full-bleed and the text bottom left.

    Args:
        name: The mod's name, on one line.
        summary: The one-line tagline under the name.

    Returns:
        The SVG document.
    """
    tagline = textwrap.wrap(summary, width=26)
    tagline_top = HEIGHT - 110 - (len(tagline) - 1) * 52
    title_top = tagline_top - 80
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}" viewBox="0 0 {WIDTH} {HEIGHT}">
  <defs>
    <linearGradient id="fade" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0.45" stop-color="#0b0b22" stop-opacity="0"/>
      <stop offset="1" stop-color="#0b0b22" stop-opacity="0.92"/>
    </linearGradient>
    <filter id="badgeShadow" x="-30%" y="-30%" width="160%" height="160%">
      <feGaussianBlur stdDeviation="10"/>
    </filter>
  </defs>

  <image href="hero.jpg" width="{WIDTH}" height="{HEIGHT}" preserveAspectRatio="xMidYMid slice"/>
  <rect width="{WIDTH}" height="{HEIGHT}" fill="url(#fade)"/>

  <rect x="140" y="{title_top - 160:.0f}" width="90" height="12" rx="6" fill="#ff9a3c"/>
  <g font-family="{FONT}" font-weight="800" fill="#ffffff" letter-spacing="-3" font-size="128">
    <text x="136" y="{title_top:.0f}">{escape(name)}</text>
  </g>
  <g font-family="{FONT}" font-weight="500" fill="#e2e9f7" font-size="44">
    {text_block(tagline, 142, tagline_top, 52, 0)}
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
    name, summary = info["name"], info.get("summary", "")
    if (ROOT / "art/hero.jpg").exists():
        svg = hero_frame(name, summary)
    else:
        svg = frame(name, summary, (ROOT / "art/card.svg").read_text(encoding="utf-8"))
    svg_path = ROOT / "art/logo.svg"
    svg_path.write_text(svg, encoding="utf-8", newline="\n")
    png_path = ROOT / "mod/_metadata/0.png"
    subprocess.run(
        [
            converter,
            "-w",
            str(WIDTH),
            "-h",
            str(HEIGHT),
            str(svg_path),
            "-o",
            str(png_path),
        ],
        check=True,
        encoding="utf-8",
        errors="replace",
    )
    print(f"wrote {svg_path.relative_to(ROOT)} and {png_path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
