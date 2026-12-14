"""Generates the Forgotten Ruins pixel-art assets for RE:CORE (Part 6).

Outputs (deterministic, fixed seeds):
  assets/tilesets/forgotten_ruins_tileset.png  8 x 3 atlas of 64x64 tiles
  assets/sprites/light_radial.png              256x256 radial light texture

Run from the project root with any Python 3 + Pillow:
  python tools/generate_ruins_assets.py
"""
from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
TILESET_PATH = ROOT / "assets" / "tilesets" / "forgotten_ruins_tileset.png"
LIGHT_PATH = ROOT / "assets" / "sprites" / "light_radial.png"

CELL = 64
COLS = 8
ROWS = 3

# --- Palette: dark blue, grey, violet, teal energy ---------------------------
DARK = (11, 13, 26, 255)
GROUT = (14, 17, 31, 255)
FLOOR_A = (27, 33, 54, 255)
FLOOR_A_HI = (46, 56, 90, 255)
FLOOR_A_LO = (18, 22, 38, 255)
FLOOR_B = (32, 40, 64, 255)
FLOOR_B_HI = (58, 70, 108, 255)
FLOOR_B_LO = (22, 27, 45, 255)
CRACK = (8, 10, 22, 255)
CRACK_HI = (64, 76, 116, 255)
MOSS_D = (28, 76, 78, 255)
MOSS = (48, 132, 122, 255)
MOSS_HI = (92, 204, 186, 255)
TEAL = (79, 224, 208, 255)
TEAL_D = (38, 122, 128, 255)
TEAL_DD = (30, 88, 104, 255)
TEAL_HI = (190, 255, 245, 255)
GOLD = (168, 132, 80, 255)
GOLD_HI = (224, 190, 120, 255)
GOLD_LO = (104, 78, 46, 255)
STONE = (45, 52, 80, 255)
STONE_MID = (66, 76, 110, 255)
STONE_HI = (98, 110, 152, 255)
STONE_TOP = (130, 142, 184, 255)
STONE_LO = (24, 28, 48, 255)
VIOLET = (118, 88, 206, 255)
VIOLET_HI = (166, 134, 246, 255)
VIOLET_LO = (70, 50, 132, 255)
CLAY = (126, 82, 70, 255)
CLAY_HI = (176, 118, 94, 255)
CLAY_LO = (82, 50, 46, 255)
WHITE = (255, 255, 255, 255)

CLEAR = (0, 0, 0, 0)


def new_cell() -> Image.Image:
    return Image.new("RGBA", (CELL, CELL), CLEAR)


def opaque_cell(base: tuple[int, int, int, int]) -> Image.Image:
    return Image.new("RGBA", (CELL, CELL), base)


def block(dst: Image.Image, x: int, y: int, w: int, h: int, color: tuple[int, int, int, int]) -> None:
    if w <= 0 or h <= 0:
        return
    dst.paste(color, (x, y, x + w, y + h))


def px(dst: Image.Image, x: int, y: int, color: tuple[int, int, int, int]) -> None:
    if 0 <= x < CELL and 0 <= y < CELL:
        dst.putpixel((x, y), color)


def line(dst: Image.Image, points: list[tuple[int, int]], color: tuple[int, int, int, int], width: int = 1) -> None:
    draw = ImageDraw.Draw(dst)
    draw.line(points, fill=color, width=width)


def poly(dst: Image.Image, points: list[tuple[int, int]], color: tuple[int, int, int, int]) -> None:
    ImageDraw.Draw(dst).polygon(points, fill=color)


def ellipse(dst: Image.Image, box: tuple[int, int, int, int], color: tuple[int, int, int, int]) -> None:
    ImageDraw.Draw(dst).ellipse(box, fill=color)


def rect_outline(dst: Image.Image, x: int, y: int, w: int, h: int, color: tuple[int, int, int, int], width: int = 1) -> None:
    ImageDraw.Draw(dst).rectangle((x, y, x + w - 1, y + h - 1), outline=color, width=width)


def with_alpha(color: tuple[int, int, int, int], alpha: int) -> tuple[int, int, int, int]:
    return (color[0], color[1], color[2], alpha)


# --- Floor tiles -------------------------------------------------------------

def floor_base(rng: random.Random, base, hi, lo, grout=True) -> Image.Image:
    cell = opaque_cell(base)
    # Bevel: lit top / left, shaded bottom / right.
    block(cell, 2, 2, 60, 2, hi)
    block(cell, 2, 2, 2, 60, hi)
    block(cell, 2, 60, 60, 2, lo)
    block(cell, 60, 2, 2, 60, lo)
    if grout:
        block(cell, 0, 0, 64, 2, GROUT)
        block(cell, 0, 62, 64, 2, GROUT)
        block(cell, 0, 0, 2, 64, GROUT)
        block(cell, 62, 0, 2, 64, GROUT)
    # Speckles: small worn patches and chips.
    for _ in range(14):
        x = rng.randint(6, 54)
        y = rng.randint(6, 54)
        tone = rng.choice([hi, lo, base, lo])
        block(cell, x, y, rng.randint(1, 3), 1, tone)
    # A few 2px chips near the edges.
    for _ in range(3):
        x = rng.randint(4, 56)
        y = rng.randint(4, 56)
        px(cell, x, y, lo)
        px(cell, x + 1, y, lo)
    # Corner rivets.
    for cx, cy in ((5, 5), (57, 5), (5, 57), (57, 57)):
        block(cell, cx, cy, 2, 2, lo)
    return cell


def tile_floor_a(rng: random.Random) -> Image.Image:
    return floor_base(rng, FLOOR_A, FLOOR_A_HI, FLOOR_A_LO, grout=True)


def tile_floor_b(rng: random.Random) -> Image.Image:
    return floor_base(rng, FLOOR_B, FLOOR_B_HI, FLOOR_B_LO, grout=True)


def tile_floor_cracked(rng: random.Random) -> Image.Image:
    cell = floor_base(rng, FLOOR_A, FLOOR_A_HI, FLOOR_A_LO, grout=True)
    crack = [(12, 6), (20, 16), (17, 24), (28, 33), (25, 43), (36, 52), (34, 58)]
    line(cell, [(x + 1, y + 1) for x, y in crack], with_alpha(CRACK_HI, 190), 1)
    line(cell, crack, CRACK, 2)
    line(cell, [(20, 16), (30, 13), (40, 19), (48, 17)], CRACK, 1)
    line(cell, [(17, 24), (7, 29)], CRACK, 1)
    line(cell, [(28, 33), (41, 36), (48, 31)], CRACK, 1)
    line(cell, [(25, 43), (14, 48)], CRACK, 1)
    for x, y in ((12, 6), (36, 52), (48, 17), (7, 29), (48, 31), (14, 48)):
        px(cell, x, y, CRACK_HI)
        px(cell, x, y + 1, CRACK)
    return cell


def moss_blob(cell: Image.Image, rng: random.Random, cx: int, cy: int, spread: int, count: int) -> None:
    for _ in range(count):
        x = cx + rng.randint(-spread, spread)
        y = cy + rng.randint(-spread // 2 - 1, spread // 2 + 1)
        block(cell, x, y, rng.randint(2, 4), rng.randint(1, 2), rng.choice([MOSS_D, MOSS_D, MOSS]))
    for _ in range(max(2, count // 4)):
        x = cx + rng.randint(-spread, spread)
        y = cy + rng.randint(-spread // 2 - 1, spread // 2 + 1)
        block(cell, x, y, 2, 1, MOSS_HI)


def tile_floor_moss(rng: random.Random) -> Image.Image:
    cell = floor_base(rng, FLOOR_A, FLOOR_A_HI, FLOOR_A_LO, grout=True)
    moss_blob(cell, rng, 8, 54, 8, 12)
    moss_blob(cell, rng, 54, 10, 7, 10)
    moss_blob(cell, rng, 30, 30, 3, 3)
    # Thin creeping tendrils.
    line(cell, [(12, 50), (18, 44), (24, 46), (29, 40)], MOSS_D, 1)
    line(cell, [(50, 12), (44, 18), (40, 16), (36, 22)], MOSS_D, 1)
    return cell


def tile_floor_broken(rng: random.Random) -> Image.Image:
    cell = floor_base(rng, FLOOR_B, FLOOR_B_HI, FLOOR_B_LO, grout=True)
    # Broken-off corner with a dark hole.
    poly(cell, [(40, 63), (43, 49), (50, 47), (52, 42), (63, 40), (63, 63)], DARK)
    poly(cell, [(44, 62), (46, 53), (52, 51), (55, 46), (62, 45), (62, 62)], (7, 8, 17, 255))
    line(cell, [(40, 63), (43, 49), (50, 47), (52, 42), (63, 40)], CRACK_HI, 2)
    # Fallen chunks around the hole.
    for x, y, w, h, c in ((34, 50, 5, 4, STONE), (48, 38, 4, 4, STONE_MID), (55, 36, 5, 3, STONE), (38, 57, 4, 3, STONE_LO)):
        block(cell, x, y, w, h, c)
        block(cell, x, y, w, 1, STONE_HI)
    line(cell, [(34, 36), (38, 42), (36, 46)], CRACK, 2)
    return cell


def tile_floor_rune(rng: random.Random) -> Image.Image:
    cell = floor_base(rng, FLOOR_A, FLOOR_A_HI, FLOOR_A_LO, grout=True)
    cx = cy = 32
    # Engraved outer ring (drawn as two thin circles), inner ring and diamond.
    ring = Image.new("RGBA", (CELL, CELL), CLEAR)
    d = ImageDraw.Draw(ring)
    d.ellipse((cx - 21, cy - 21, cx + 21, cy + 21), outline=TEAL_DD, width=4)
    d.ellipse((cx - 21, cy - 21, cx + 21, cy + 21), outline=TEAL_D, width=2)
    d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), outline=TEAL_DD, width=3)
    d.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), outline=TEAL_D, width=1)
    cell.alpha_composite(ring)
    # Diamond glyph in the centre.
    poly(cell, [(cx, cy - 7), (cx + 7, cy), (cx, cy + 7), (cx - 7, cy)], TEAL_DD)
    poly(cell, [(cx, cy - 4), (cx + 4, cy), (cx, cy + 4), (cx - 4, cy)], TEAL)
    block(cell, cx - 2, cy - 2, 4, 4, TEAL_HI)
    # Cardinal ticks crossing the rings.
    for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0)):
        line(cell, [(cx + dx * 14, cy + dy * 14), (cx + dx * 25, cy + dy * 25)], TEAL_D, 2)
        px(cell, cx + dx * 25, cy + dy * 25, TEAL_HI)
    # Diagonal glyph notches.
    for dx, dy in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        block(cell, cx + dx * 17 - 1, cy + dy * 17 - 1, 3, 3, TEAL_D)
    return cell


def tile_floor_mosaic(rng: random.Random) -> Image.Image:
    cell = floor_base(rng, FLOOR_B, FLOOR_B_HI, FLOOR_B_LO, grout=True)
    # Concentric square inlay with a violet stone centre and muted gold trim.
    rect_outline(cell, 9, 9, 46, 46, STONE_LO, 2)
    rect_outline(cell, 11, 11, 42, 42, GOLD, 1)
    rect_outline(cell, 17, 17, 30, 30, VIOLET_LO, 2)
    rect_outline(cell, 19, 19, 26, 26, VIOLET, 1)
    poly(cell, [(32, 22), (42, 32), (32, 42), (22, 32)], VIOLET_LO)
    poly(cell, [(32, 25), (39, 32), (32, 39), (25, 32)], VIOLET)
    block(cell, 30, 30, 4, 4, VIOLET_HI)
    # Gold corner studs.
    for x, y in ((13, 13), (48, 13), (13, 48), (48, 48)):
        block(cell, x, y, 3, 3, GOLD_HI)
    return cell


def tile_floor_dark(rng: random.Random) -> Image.Image:
    cell = opaque_cell((17, 20, 36, 255))
    block(cell, 2, 2, 60, 2, (32, 36, 62, 255))
    block(cell, 2, 2, 2, 60, (32, 36, 62, 255))
    block(cell, 2, 60, 60, 2, (10, 12, 24, 255))
    block(cell, 60, 2, 2, 60, (10, 12, 24, 255))
    block(cell, 0, 0, 64, 2, GROUT)
    block(cell, 0, 62, 64, 2, GROUT)
    block(cell, 0, 0, 2, 64, GROUT)
    block(cell, 62, 0, 2, 64, GROUT)
    # Faint violet veins.
    veins = [[(8, 18), (18, 24), (22, 34), (34, 38), (40, 48), (52, 52)], [(18, 24), (30, 20), (40, 22)], [(34, 38), (32, 50)]]
    for vein in veins:
        line(cell, vein, (54, 40, 96, 255), 1)
    for x, y in ((8, 18), (22, 34), (40, 48), (52, 52), (40, 22)):
        px(cell, x, y, VIOLET)
    for _ in range(10):
        block(cell, rng.randint(5, 56), rng.randint(5, 56), 2, 1, (24, 28, 48, 255))
    return cell


# --- Decor objects -----------------------------------------------------------

def tile_column() -> Image.Image:
    cell = new_cell()
    # Outline silhouette.
    rect_outline(cell, 13, 50, 38, 11, DARK, 2)
    rect_outline(cell, 19, 12, 26, 40, DARK, 2)
    rect_outline(cell, 14, 4, 36, 10, DARK, 2)
    # Base / pedestal.
    block(cell, 15, 51, 34, 9, STONE_LO)
    block(cell, 15, 51, 34, 2, STONE_HI)
    block(cell, 17, 55, 30, 1, STONE)
    block(cell, 15, 58, 34, 2, (16, 19, 34, 255))
    block(cell, 16, 52, 3, 7, STONE)
    # Shaft.
    block(cell, 21, 13, 22, 38, STONE)
    block(cell, 21, 13, 5, 38, STONE_HI)
    block(cell, 23, 13, 2, 38, STONE_TOP)
    block(cell, 38, 13, 5, 38, STONE_LO)
    # Fluting.
    for x in (28, 32, 36):
        block(cell, x, 14, 1, 36, STONE_LO)
        block(cell, x + 1, 14, 1, 36, STONE_MID)
    # Capital.
    block(cell, 15, 5, 34, 8, STONE)
    block(cell, 15, 5, 34, 2, STONE_TOP)
    block(cell, 15, 11, 34, 2, STONE_LO)
    for x in (16, 19, 44, 47):
        block(cell, x, 7, 3, 3, STONE_HI)
    block(cell, 29, 6, 6, 3, STONE_MID)
    # Cracks and moss.
    line(cell, [(30, 24), (34, 30), (31, 36)], DARK, 1)
    line(cell, [(34, 30), (39, 31)], DARK, 1)
    block(cell, 22, 47, 5, 3, MOSS_D)
    block(cell, 24, 46, 3, 2, MOSS)
    px(cell, 25, 46, MOSS_HI)
    block(cell, 40, 49, 4, 2, MOSS_D)
    return cell


def tile_broken_column() -> Image.Image:
    cell = new_cell()
    # Base.
    rect_outline(cell, 12, 51, 36, 10, DARK, 2)
    block(cell, 14, 52, 32, 8, STONE_LO)
    block(cell, 14, 52, 32, 2, STONE_HI)
    # Broken shaft: ragged top.
    outline = [(20, 50), (20, 30), (23, 27), (26, 31), (30, 25), (33, 20), (36, 26), (40, 23), (44, 28), (44, 50)]
    poly(cell, outline, STONE)
    line(cell, outline + [outline[0]], DARK, 2)
    block(cell, 22, 31, 4, 19, STONE_HI)
    block(cell, 23, 31, 2, 19, STONE_TOP)
    block(cell, 39, 30, 5, 20, STONE_LO)
    for x in (28, 33, 38):
        block(cell, x, 33, 1, 15, STONE_LO)
    line(cell, [(28, 36), (31, 41), (29, 46)], DARK, 1)
    # Moss on the break.
    block(cell, 32, 21, 4, 2, MOSS_D)
    px(cell, 34, 21, MOSS_HI)
    # Fallen drums.
    rect_outline(cell, 46, 52, 13, 8, DARK, 2)
    block(cell, 48, 54, 9, 4, STONE_MID)
    block(cell, 48, 54, 9, 1, STONE_TOP)
    block(cell, 48, 57, 9, 1, STONE_LO)
    block(cell, 8, 55, 5, 5, DARK)
    block(cell, 9, 56, 3, 3, STONE)
    return cell


def tile_statue() -> Image.Image:
    cell = new_cell()
    # Pedestal.
    rect_outline(cell, 13, 47, 38, 14, DARK, 2)
    block(cell, 15, 48, 34, 12, STONE_LO)
    block(cell, 15, 48, 34, 2, STONE_HI)
    block(cell, 15, 57, 34, 3, (16, 19, 34, 255))
    block(cell, 18, 52, 28, 2, STONE)
    # Sword (held upright on the right side).
    rect_outline(cell, 44, 12, 6, 37, DARK, 1)
    block(cell, 46, 14, 2, 28, STONE_TOP)
    block(cell, 47, 14, 1, 28, STONE_HI)
    block(cell, 43, 40, 8, 2, GOLD)
    block(cell, 45, 42, 4, 4, GOLD_LO)
    # Robed figure: shoulders, hood, missing right chunk.
    robe = [(20, 48), (21, 34), (24, 26), (29, 21), (38, 21), (42, 27), (43, 35), (44, 48)]
    poly(cell, robe, STONE_MID)
    line(cell, robe + [robe[0]], DARK, 2)
    block(cell, 23, 33, 5, 15, STONE_HI)
    block(cell, 25, 32, 2, 16, STONE_TOP)
    block(cell, 38, 32, 5, 16, STONE_LO)
    # Hood.
    ellipse(cell, (25, 10, 43, 28), DARK)
    ellipse(cell, (27, 12, 41, 26), STONE_MID)
    ellipse(cell, (29, 15, 39, 25), (18, 20, 38, 255))
    block(cell, 28, 13, 7, 2, STONE_HI)
    # Glowing eyes inside the hood.
    block(cell, 31, 19, 2, 2, TEAL)
    block(cell, 36, 19, 2, 2, TEAL)
    px(cell, 31, 19, TEAL_HI)
    # Broken shoulder (chunk missing).
    poly(cell, [(20, 48), (21, 34), (24, 27), (27, 31), (25, 40), (26, 48)], STONE)
    line(cell, [(24, 27), (27, 31), (25, 40)], DARK, 1)
    # Cracks and moss.
    line(cell, [(33, 28), (35, 36), (32, 42)], DARK, 1)
    block(cell, 28, 45, 6, 2, MOSS_D)
    block(cell, 30, 44, 3, 2, MOSS)
    px(cell, 31, 44, MOSS_HI)
    block(cell, 16, 55, 5, 2, MOSS_D)
    return cell


def tile_rubble() -> Image.Image:
    cell = new_cell()
    rng = random.Random(606)
    stones = [
        (10, 44, 14, 9), (25, 38, 12, 10), (38, 43, 13, 9), (18, 51, 16, 8),
        (34, 52, 14, 8), (46, 49, 8, 8), (50, 37, 6, 6), (20, 31, 8, 7), (6, 51, 7, 6),
    ]
    for x, y, w, h in stones:
        rect_outline(cell, x - 1, y - 1, w + 2, h + 2, DARK, 1)
    for x, y, w, h in stones:
        block(cell, x, y, w, h, STONE if rng.random() < 0.6 else STONE_MID)
        block(cell, x, y, w, 2, STONE_HI)
        block(cell, x, y + h - 2, w, 2, STONE_LO)
        block(cell, x + w - 2, y + 1, 2, h - 2, STONE_LO)
    # Pebbles and a violet shard.
    for _ in range(10):
        bx, by = rng.randint(8, 54), rng.randint(34, 58)
        block(cell, bx, by, 2, 2, rng.choice([STONE, STONE_HI, STONE_LO]))
    poly(cell, [(55, 55), (58, 50), (60, 56), (57, 60)], VIOLET)
    px(cell, 57, 54, VIOLET_HI)
    block(cell, 22, 46, 3, 2, MOSS)
    return cell


def tile_urn() -> Image.Image:
    cell = new_cell()
    # Shadowed rim / handles.
    rect_outline(cell, 24, 20, 16, 10, DARK, 2)
    line(cell, [(22, 30), (18, 34), (18, 40), (23, 42)], DARK, 3)
    line(cell, [(42, 30), (46, 34), (46, 40), (41, 42)], DARK, 3)
    # Body.
    ellipse(cell, (19, 26, 45, 60), DARK)
    ellipse(cell, (21, 28, 43, 58), CLAY)
    ellipse(cell, (22, 30, 33, 52), CLAY_HI)
    ellipse(cell, (35, 34, 43, 56), CLAY_LO)
    # Neck and rim.
    block(cell, 26, 20, 12, 8, DARK)
    block(cell, 27, 21, 10, 6, CLAY)
    block(cell, 27, 21, 10, 2, CLAY_HI)
    block(cell, 25, 19, 14, 2, CLAY_HI)
    # Decorative bands.
    block(cell, 23, 40, 18, 2, TEAL_D)
    block(cell, 23, 40, 18, 1, TEAL)
    for x in (26, 30, 34, 38):
        block(cell, x, 44, 2, 2, TEAL_D)
    block(cell, 29, 48, 6, 2, VIOLET_LO)
    # Crack.
    line(cell, [(34, 28), (37, 33), (35, 38), (38, 42)], DARK, 1)
    # Base.
    block(cell, 26, 57, 12, 3, CLAY_LO)
    return cell


def tile_brazier() -> Image.Image:
    cell = new_cell()
    # Pedestal.
    rect_outline(cell, 22, 42, 20, 18, DARK, 2)
    block(cell, 24, 43, 16, 16, STONE_LO)
    block(cell, 24, 43, 16, 2, STONE_HI)
    block(cell, 24, 55, 16, 4, (16, 19, 34, 255))
    # Bowl (trapezoid, wide rim).
    poly(cell, [(13, 28), (51, 28), (45, 43), (19, 43)], DARK)
    poly(cell, [(15, 30), (49, 30), (44, 41), (20, 41)], STONE)
    block(cell, 15, 30, 34, 3, STONE_TOP)
    block(cell, 18, 35, 8, 6, STONE_HI)
    block(cell, 40, 34, 7, 7, STONE_LO)
    block(cell, 13, 27, 38, 2, GOLD)
    block(cell, 13, 29, 38, 1, GOLD_LO)
    # Inner embers.
    block(cell, 20, 29, 24, 4, (18, 14, 30, 255))
    block(cell, 23, 29, 18, 2, TEAL_DD)
    # Teal flame: outer, middle, core.
    poly(cell, [(22, 28), (25, 18), (29, 21), (32, 7), (36, 19), (40, 16), (43, 28)], TEAL_D)
    poly(cell, [(25, 28), (27, 20), (30, 23), (32, 12), (35, 22), (38, 19), (41, 28)], TEAL)
    poly(cell, [(29, 28), (31, 22), (32, 17), (34, 23), (36, 28)], TEAL_HI)
    block(cell, 31, 24, 2, 4, WHITE)
    # Sparks.
    for x, y in ((24, 12), (38, 8), (28, 6), (41, 20)):
        px(cell, x, y, TEAL_HI)
    return cell


def tile_rune_stone() -> Image.Image:
    cell = new_cell()
    obelisk = [(24, 56), (21, 22), (27, 8), (37, 8), (43, 22), (40, 56)]
    poly(cell, obelisk, DARK)
    inner = [(26, 54), (23, 23), (28, 10), (36, 10), (41, 23), (38, 54)]
    poly(cell, inner, STONE)
    # Lit left facet, shaded right facet.
    poly(cell, [(26, 54), (23, 23), (28, 10), (32, 10), (30, 23), (32, 54)], STONE_HI)
    poly(cell, [(36, 10), (41, 23), (38, 54), (35, 54), (37, 23), (34, 10)], STONE_LO)
    # Glowing rune: diamond + stem + side marks.
    poly(cell, [(32, 18), (38, 26), (32, 34), (26, 26)], TEAL_DD)
    poly(cell, [(32, 21), (35, 26), (32, 31), (29, 26)], TEAL)
    block(cell, 31, 24, 2, 4, TEAL_HI)
    line(cell, [(32, 35), (32, 46)], TEAL_D, 2)
    line(cell, [(27, 40), (32, 44), (37, 40)], TEAL_D, 1)
    block(cell, 31, 45, 2, 2, TEAL_HI)
    # Broken corner + moss.
    poly(cell, [(37, 9), (43, 22), (41, 24), (38, 16), (35, 11)], CLEAR)
    line(cell, [(30, 40), (34, 45), (33, 50)], DARK, 1)
    block(cell, 25, 52, 6, 3, MOSS_D)
    block(cell, 27, 51, 3, 2, MOSS)
    # Base.
    rect_outline(cell, 21, 54, 24, 7, DARK, 2)
    block(cell, 23, 55, 20, 5, STONE_LO)
    block(cell, 23, 55, 20, 2, STONE_MID)
    block(cell, 16, 58, 6, 3, DARK)
    block(cell, 17, 59, 4, 1, STONE)
    return cell


# --- Row 2 overlays ----------------------------------------------------------

def overlay_cracks() -> Image.Image:
    cell = new_cell()
    cracks = [[(6, 40), (16, 34), (20, 24), (30, 20), (38, 10)], [(16, 34), (26, 38), (34, 48)], [(30, 20), (42, 24), (52, 18)]]
    for crack in cracks:
        line(cell, crack, with_alpha(CRACK, 235), 2)
        line(cell, [(x + 1, y + 1) for x, y in crack], with_alpha(CRACK_HI, 150), 1)
    return cell


def overlay_rubble() -> Image.Image:
    cell = new_cell()
    rng = random.Random(77)
    for _ in range(12):
        x, y = rng.randint(10, 48), rng.randint(30, 54)
        w, h = rng.randint(3, 6), rng.randint(2, 4)
        block(cell, x, y, w, h, STONE_LO)
        block(cell, x, y, w, 1, STONE_MID)
    return cell


def overlay_rune_overlay() -> Image.Image:
    cell = new_cell()
    cx = cy = 32
    ring = Image.new("RGBA", (CELL, CELL), CLEAR)
    d = ImageDraw.Draw(ring)
    d.ellipse((cx - 23, cy - 23, cx + 23, cy + 23), outline=with_alpha(TEAL, 150), width=2)
    d.ellipse((cx - 15, cy - 15, cx + 15, cy + 15), outline=with_alpha(TEAL, 90), width=1)
    cell.alpha_composite(ring)
    for i in range(8):
        a = i * math.tau / 8
        x = int(round(cx + math.cos(a) * 19))
        y = int(round(cy + math.sin(a) * 19))
        block(cell, x - 1, y - 1, 2, 2, with_alpha(TEAL_HI, 190))
    return cell


# --- Atlas assembly ------------------------------------------------------------

def build_atlas() -> None:
    rng = random.Random(2025)
    cells: dict[tuple[int, int], Image.Image] = {
        # Row 0: floors.
        (0, 0): tile_floor_a(rng),
        (1, 0): tile_floor_b(rng),
        (2, 0): tile_floor_cracked(rng),
        (3, 0): tile_floor_moss(rng),
        (4, 0): tile_floor_broken(rng),
        (5, 0): tile_floor_rune(rng),
        (6, 0): tile_floor_mosaic(rng),
        (7, 0): tile_floor_dark(rng),
        # Row 1: decor objects.
        (0, 1): tile_column(),
        (1, 1): tile_broken_column(),
        (2, 1): tile_statue(),
        (3, 1): tile_rubble(),
        (4, 1): tile_urn(),
        (5, 1): tile_brazier(),
        (6, 1): tile_rune_stone(),
        (7, 1): tile_floor_a(random.Random(909)),  # spare floor variant
        # Row 2: overlays.
        (0, 2): overlay_cracks(),
        (1, 2): overlay_rubble(),
        (2, 2): overlay_rune_overlay(),
    }
    sheet = Image.new("RGBA", (COLS * CELL, ROWS * CELL), CLEAR)
    for (cx, cy), cell in cells.items():
        sheet.paste(cell, (cx * CELL, cy * CELL))
    TILESET_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(TILESET_PATH)
    print(f"Saved {TILESET_PATH.relative_to(ROOT)} ({sheet.width}x{sheet.height}, {len(cells)} tiles)")


def build_light() -> None:
    size = 256
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    pixels = img.load()
    half = (size - 1) / 2.0
    for y in range(size):
        for x in range(size):
            dx = (x - half) / half
            dy = (y - half) / half
            dist = min(1.0, math.sqrt(dx * dx + dy * dy))
            falloff = (1.0 - dist) ** 2.0
            alpha = int(round(255 * falloff))
            pixels[x, y] = (255, 255, 255, alpha)
    LIGHT_PATH.parent.mkdir(parents=True, exist_ok=True)
    img.save(LIGHT_PATH)
    print(f"Saved {LIGHT_PATH.relative_to(ROOT)} ({size}x{size})")


if __name__ == "__main__":
    build_atlas()
    build_light()
