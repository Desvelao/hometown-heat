#!/usr/bin/env python3
"""Draws the app icon (the wanted star with the name's initials) from app.properties and Bangers.

Writes icon.svg (letters as outlined paths) and assets/icon/*.png (Android launcher layers).
Needs fontTools and Pillow. Run it again after changing the name in app.properties.
"""
import math
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT = ROOT / "assets/fonts/Bangers-Regular.ttf"
STAR = [(50, 0), (61.8, 35), (98, 35), (68.5, 57), (79.5, 92), (50, 71), (20.5, 92), (31.5, 57), (2, 35), (38.2, 35)]
INK, GOLD, RED = "#111111", "#ffd400", "#ff2d55"
S = 432


def initials() -> str:
    name = ""
    for line in (ROOT / "app.properties").read_text(encoding="utf-8").splitlines():
        if line.startswith("APP_NAME="):
            name = line.split("=", 1)[1]
    return "".join(w[0] for w in name.upper().split()[:2]) or "?"


def star(x, y, w, h):
    return [(x + px / 100 * w, y + py / 100 * h) for px, py in STAR]


def rays(scale=1.0):
    """Alternating 10 degree wedges around (50%, 52%), as polygons with their colour."""
    cx, cy, out = S / 2, S * 0.52, S * 2
    for i in range(36):
        a0, a1 = math.radians(i * 10 - 90), math.radians(i * 10 + 10 - 90)
        yield [(cx, cy), (cx + out * math.cos(a0), cy + out * math.sin(a0)), (cx + out * math.cos(a1), cy + out * math.sin(a1))], \
            "#24306a" if i % 2 == 0 else "#1f2a5c"


def svg() -> str:
    font = TTFont(FONT)
    gs, cmap, upem = font.getGlyphSet(), font.getBestCmap(), font["head"].unitsPerEm
    k = 96 / upem
    text = initials()
    width = sum(font["hmtx"][cmap[ord(c)]][0] * k + 2 for c in text) - 2
    x, paths = (S - width) / 2, []
    for c in text:
        pen = SVGPathPen(gs)
        gs[cmap[ord(c)]].draw(pen)
        paths.append(f'<path transform="translate({x:.1f} 262) scale({k:.5f} {-k:.5f})" d="{pen.getCommands()}"/>')
        x += font["hmtx"][cmap[ord(c)]][0] * k + 2
    pts = lambda p: " ".join(f"{a:.1f},{b:.1f}" for a, b in p)
    wedge = "".join(f'<polygon points="{pts(p)}" fill="{c}"/>' for p, c in rays())
    glyphs = "".join(paths)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{S}" height="{S}" viewBox="0 0 {S} {S}">'
            f'<clipPath id="c"><rect width="{S}" height="{S}"/></clipPath><g clip-path="url(#c)">{wedge}'
            f'<polygon points="{pts(star(76, 80, 300, 290))}" fill="{INK}"/>'
            f'<polygon points="{pts(star(66, 70, 300, 290))}" fill="{INK}"/>'
            f'<polygon points="{pts(star(82, 86, 268, 258))}" fill="{GOLD}"/>'
            f'<g fill="{INK}" stroke="{INK}" stroke-width="10" stroke-linejoin="round">{glyphs}</g>'
            f'<g fill="{RED}">{glyphs}</g></g></svg>\n')


def png(layer: str, size: int, zoom: float = 1.0) -> Image.Image:
    q = 4
    n = S * q
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if layer in ("full", "background"):
        for p, c in rays():
            d.polygon([(a * q, b * q) for a, b in p], fill=c)
    if layer in ("full", "foreground"):
        def t(p):  # zoom around the centre
            return [((a - S / 2) * zoom + S / 2) * q for a, b in [(p[0], 0)]][0], ((p[1] - S / 2) * zoom + S / 2) * q
        for dx, dy, col, box in ((10, 10, INK, (66, 70, 300, 290)), (0, 0, INK, (66, 70, 300, 290)), (0, 0, GOLD, (82, 86, 268, 258))):
            d.polygon([t((a + dx, b + dy)) for a, b in star(*box)], fill=col)
        f = ImageFont.truetype(str(FONT), int(96 * zoom * q))
        d.text((S / 2 * q, 222 * q if zoom == 1 else ((222 - S / 2) * zoom + S / 2) * q), initials(), font=f, fill=RED,
               anchor="mm", stroke_width=int(3 * zoom * q), stroke_fill=INK)
    return img.resize((size, size), Image.LANCZOS)


if __name__ == "__main__":
    (ROOT / "icon.svg").write_text(svg(), encoding="utf-8")
    out = ROOT / "assets/icon"
    out.mkdir(parents=True, exist_ok=True)
    png("full", 192).save(out / "main_192.png")
    png("foreground", 432, 0.8).save(out / "foreground_432.png")
    png("background", 432).save(out / "background_432.png")
    print("icon written")
