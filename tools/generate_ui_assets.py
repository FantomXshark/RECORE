"""RE:CORE / Part 9: generates the custom cursors and the Windows icon.

Outputs (all committed to the repository, no third-party assets):
  assets/ui/cursor_arrow.png    - neon aiming reticle, 32x32, hotspot (16, 16)
  assets/ui/cursor_point.png    - brighter hover reticle, 32x32, hotspot (16, 16)
  assets/ui/cursor_cross.png    - game crosshair, 32x32, hotspot (16, 16)
  assets/ui/cursor_ibeam.png    - text caret, 24x24, hotspot (12, 12)
  assets/ui/icon.png            - 256x256 RGB icon (same design as icon.svg)
  assets/ui/icon.ico            - multi-resolution Windows icon (16..256)

Run:  python tools/generate_ui_assets.py
"""
from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
UI_DIR = ROOT / "assets" / "ui"

TEAL = (76, 215, 232)
TEAL_BRIGHT = (185, 250, 255)
TEAL_DIM = (40, 128, 150)
GOLD = (255, 180, 84)
GOLD_LIGHT = (255, 236, 190)
DARK = (6, 12, 24)
DARK_EDGE = (10, 20, 36)
SUPERSAMPLE = 4


def _finish(img: Image.Image, size: int) -> Image.Image:
    return img.resize((size, size), Image.Resampling.LANCZOS)


def _ring(draw: ImageDraw.ImageDraw, c: float, r: float, s: int, color, width: float) -> None:
    w = max(1, int(round(width * s)))
    box = [c - r * s, c - r * s, c + r * s, c + r * s]
    draw.ellipse(box, outline=color, width=w)


def make_arrow() -> Image.Image:
    size = 32
    s = SUPERSAMPLE
    w = size * s
    c = w / 2.0
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = 9.0
    # Soft outer glow.
    _ring(d, c, r + 2.0, s, (76, 215, 232, 55), 3.0)
    # Dark outline + neon ring.
    _ring(d, c, r, s, DARK_EDGE + (235,), 3.6)
    _ring(d, c, r, s, TEAL + (255,), 1.6)
    # Inner dim ring.
    _ring(d, c, r - 3.2, s, TEAL_DIM + (210,), 1.0)
    # Four cardinal ticks with dark outline for readability on any background.
    for angle in (0.0, 90.0, 180.0, 270.0):
        a = math.radians(angle)
        x0, y0 = c + math.cos(a) * (r + 3.0) * s, c + math.sin(a) * (r + 3.0) * s
        x1, y1 = c + math.cos(a) * (r + 6.2) * s, c + math.sin(a) * (r + 6.2) * s
        d.line([x0, y0, x1, y1], fill=DARK_EDGE + (245,), width=int(3.4 * s))
        d.line([x0, y0, x1, y1], fill=TEAL_BRIGHT + (255,), width=int(1.5 * s))
    # Centre dot: dark base, neon ring, warm core.
    d.ellipse([c - 3.6 * s, c - 3.6 * s, c + 3.6 * s, c + 3.6 * s], fill=DARK_EDGE + (245,))
    d.ellipse([c - 2.4 * s, c - 2.4 * s, c + 2.4 * s, c + 2.4 * s], fill=TEAL + (255,))
    d.ellipse([c - 1.2 * s, c - 1.2 * s, c + 1.2 * s, c + 1.2 * s], fill=GOLD_LIGHT + (255,))
    return _finish(img, size)


def make_point() -> Image.Image:
    size = 32
    s = SUPERSAMPLE
    w = size * s
    c = w / 2.0
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = 10.0
    # Glow + brighter ring for hover / buttons.
    _ring(d, c, r + 2.5, s, (120, 240, 250, 70), 4.0)
    _ring(d, c, r, s, DARK_EDGE + (240,), 4.2)
    _ring(d, c, r, s, TEAL_BRIGHT + (255,), 2.0)
    _ring(d, c, r - 4.0, s, GOLD + (230,), 1.2)
    # Four corner brackets.
    for angle in (45.0, 135.0, 225.0, 315.0):
        a = math.radians(angle)
        a0, a1 = a - 0.30, a + 0.30
        p0 = (c + math.cos(a0) * (r + 4.4) * s, c + math.sin(a0) * (r + 4.4) * s)
        p1 = (c + math.cos(a1) * (r + 4.4) * s, c + math.sin(a1) * (r + 4.4) * s)
        d.line([p0, p1], fill=DARK_EDGE + (240,), width=int(3.0 * s))
        d.line([p0, p1], fill=GOLD_LIGHT + (255,), width=int(1.4 * s))
    # Warm centre.
    d.ellipse([c - 3.4 * s, c - 3.4 * s, c + 3.4 * s, c + 3.4 * s], fill=DARK_EDGE + (245,))
    d.ellipse([c - 2.2 * s, c - 2.2 * s, c + 2.2 * s, c + 2.2 * s], fill=GOLD + (255,))
    d.ellipse([c - 1.0 * s, c - 1.0 * s, c + 1.0 * s, c + 1.0 * s], fill=GOLD_LIGHT + (255,))
    return _finish(img, size)


def make_cross() -> Image.Image:
    size = 32
    s = SUPERSAMPLE
    w = size * s
    c = w / 2.0
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = 11.0
    _ring(d, c, r + 1.6, s, (76, 215, 232, 45), 3.0)
    _ring(d, c, r, s, DARK_EDGE + (230,), 3.0)
    _ring(d, c, r, s, TEAL + (245,), 1.3)
    # Four crosshair strokes with a gap around the centre.
    for angle in (0.0, 90.0, 180.0, 270.0):
        a = math.radians(angle)
        x0, y0 = c + math.cos(a) * 4.0 * s, c + math.sin(a) * 4.0 * s
        x1, y1 = c + math.cos(a) * (r - 1.5) * s, c + math.sin(a) * (r - 1.5) * s
        d.line([x0, y0, x1, y1], fill=DARK_EDGE + (245,), width=int(3.2 * s))
        d.line([x0, y0, x1, y1], fill=TEAL_BRIGHT + (255,), width=int(1.4 * s))
    d.ellipse([c - 2.6 * s, c - 2.6 * s, c + 2.6 * s, c + 2.6 * s], fill=DARK_EDGE + (245,))
    d.ellipse([c - 1.5 * s, c - 1.5 * s, c + 1.5 * s, c + 1.5 * s], fill=GOLD_LIGHT + (255,))
    return _finish(img, size)


def make_ibeam() -> Image.Image:
    size = 24
    s = SUPERSAMPLE
    w = size * s
    c = w / 2.0
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    top, bottom = 4.0 * s, (size - 4.0) * s
    # Dark outline strokes, then neon strokes.
    for color, width in ((DARK_EDGE + (245,), 3.2), (TEAL_BRIGHT + (255,), 1.5)):
        px = max(1, int(round(width * s)))
        d.line([c, top, c, bottom], fill=color, width=px)
        d.line([c - 3.2 * s, top, c + 3.2 * s, top], fill=color, width=px)
        d.line([c - 3.2 * s, bottom, c + 3.2 * s, bottom], fill=color, width=px)
    return _finish(img, size)


def make_icon() -> Image.Image:
    """Pixel-exact 128x128 version of assets/ui/icon.svg (scaled to 256)."""
    base = Image.new("RGBA", (128, 128), (11, 18, 32, 255))
    d = ImageDraw.Draw(base)
    d.rectangle([8, 8, 119, 119], fill=(16, 27, 46, 255))
    outer = [(56, 12), (72, 12), (72, 20), (84, 20), (84, 28), (92, 28), (92, 40),
             (100, 40), (100, 56), (108, 56), (108, 72), (100, 72), (100, 88),
             (92, 88), (92, 100), (84, 100), (84, 108), (72, 108), (72, 116),
             (56, 116), (56, 108), (44, 108), (44, 100), (36, 100), (36, 88),
             (28, 88), (28, 72), (20, 72), (20, 56), (28, 56), (28, 40),
             (36, 40), (36, 28), (44, 28), (44, 20), (56, 20)]
    d.polygon(outer, fill=TEAL + (255,))
    inner = [(56, 28), (72, 28), (72, 36), (80, 36), (80, 44), (88, 44), (88, 84),
             (80, 84), (80, 92), (72, 92), (72, 100), (56, 100), (56, 92), (48, 92),
             (48, 84), (40, 84), (40, 44), (48, 44), (48, 36), (56, 36)]
    d.polygon(inner, fill=(11, 18, 32, 255))
    d.rectangle([48, 48, 79, 79], fill=GOLD + (255,))
    d.rectangle([48, 48, 79, 55], fill=(255, 210, 138, 255))
    d.rectangle([48, 72, 79, 79], fill=(224, 122, 63, 255))
    d.rectangle([56, 56, 71, 71], fill=(255, 243, 214, 255))
    return base.resize((256, 256), Image.Resampling.NEAREST)


def main() -> None:
    UI_DIR.mkdir(parents=True, exist_ok=True)
    make_arrow().save(UI_DIR / "cursor_arrow.png")
    make_point().save(UI_DIR / "cursor_point.png")
    make_cross().save(UI_DIR / "cursor_cross.png")
    make_ibeam().save(UI_DIR / "cursor_ibeam.png")
    icon = make_icon()
    icon.save(UI_DIR / "icon.png")
    icon.save(UI_DIR / "icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print("Generated cursors and icon in", UI_DIR)


if __name__ == "__main__":
    main()
