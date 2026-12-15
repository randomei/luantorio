"""Shared industrial material palette and deterministic pixel-art tiles."""

import random

from PIL import Image, ImageColor, ImageDraw

from . import ModelError

# Color, highlight, and optional combinations of decorative surface details.
PALETTE = {
    "steel": ("#536d75", "#8eaba8", ["edges"]),
    "dark_steel": ("#343f48", "#6a7a84", ["edges"]),
    "iron": ("#343e42", "#647474", ["edges"]),
    "brass": ("#9b682a", "#e7bb67", ["bands"]),
    "copper": ("#914832", "#d79973", ["contacts"]),
    "electrum": ("#ac874a", "#f7de8f", ["contacts"]),
    "refractory": ("#50382e", "#8c5a40", ["brick"]),
    "insulation": ("#1e2b30", "#44565a", []),
    "black": ("#1e2b30", "#44565a", []),
    "glass": ("#29535b", "#9dcecf", ["edges"]),
    "panel": ("#203839", "#849382", ["edges", "panel"]),
    "indicator_off": ("#344b45", "#83958f", ["lamp"]),
    "indicator_on": ("#657a3f", "#ffd66b", ["lamp"]),
    "combustion": ("#212626", "#655344", ["grate"]),
    "hazard": ("#b58a3d", "#e4bd5e", ["stripe"]),
}
STYLES = {"edges", "bands", "brick", "stripe", "panel", "grate", "contacts", "lamp", "wire_mesh"}


def palette(overrides):
    if not isinstance(overrides, dict):
        raise ModelError("materials: expected an object keyed by material ID")
    materials = dict(PALETTE)
    for name, spec in overrides.items():
        if not isinstance(spec, dict) or set(spec) - {"color", "accent", "details"}:
            raise ModelError(f"materials.{name}: expected color, accent and details")
        color, accent, details = spec.get("color"), spec.get("accent"), spec.get("details", [])
        if not isinstance(details, list) or not all(isinstance(d, str) and d in STYLES for d in details):
            raise ModelError(f"materials.{name}.details: unknown tile effect")
        try:
            if len(ImageColor.getrgb(color)) != 3 or len(ImageColor.getrgb(accent)) != 3:
                raise ValueError("use opaque RGB colors")
        except (ValueError, TypeError, AttributeError) as error:
            raise ModelError(f"materials.{name}: invalid color or accent") from error
        materials[name] = color, accent, details
    return materials


def painted_tiles(color, accent, details, index, active, *, small=False):
    tile = Image.new("RGB", (16, 16), color)
    d = ImageDraw.Draw(tile)
    rng = random.Random(72 + index)
    for _ in range(110):
        x, y = rng.randrange(16), rng.randrange(16)
        tint = rng.randrange(-8, 8)
        d.point((x, y), tuple(max(0, min(255, v + tint)) for v in tile.getpixel((x, y))))
    if "edges" in details:
        d.line((1, 1, 14, 1, 14, 14), fill=accent)
        d.line((1, 14, 1, 2), fill="#26353b")
        for x, y in ((2, 2), (13, 2), (2, 13), (13, 13)):
            d.point((x, y), fill=accent)
    if "bands" in details:
        d.line((0, 2, 15, 2), fill=accent)
        d.line((0, 12, 15, 12), fill="#614225" if color == "#9b682a" else "#33454a")
    if "brick" in details:
        for y in (1, 6, 11):
            d.line((0, y, 15, y), fill="#332824")
            d.line((0, y + 1, 15, y + 1), fill=accent)
            for x in range(3 if y % 2 else 1, 16, 5):
                d.line((x, y + 2, x, min(y + 5, 15)), fill="#332824")
    if "stripe" in details:
        for y in range(16):
            for x in range(16):
                if (x + y) % 8 < 4:
                    d.point((x, y), fill="#343638")
    if "panel" in details:
        d.rectangle((3, 5, 11, 10), fill="#172729", outline="#83958f")
        d.line((4, 8, 6, 8, 7, 6, 8, 9, 10, 7), fill="#75c5b6")
        light = "#ffd66b" if active else "#a87e4c"
        if small:
            d.rectangle((12, 6, 14, 8), fill=light)
        else:
            d.point((13, 7), fill=light)
    if "grate" in details:
        d.rectangle((3, 4, 12, 11), fill="#172125")
        for row in (5, 7, 9):
            d.line((4, row, 11, row), fill=accent)
    if "grate" in details and active and color == "#212626":
        for y, glow in [(5, "#a54421"), (7, "#f17c2a"), (9, "#ffbd55")]:
            d.line((4, y, 11, y), fill=glow)
    if "contacts" in details:
        for x in (4, 8, 12):
            d.line((x, 4, x, 12), fill=accent, width=2)
    if "wire_mesh" in details:
        for offset in range(0, 16, 3):
            d.line((offset, 0, offset, 15), fill=accent)
            d.line((0, offset, 15, offset), fill=accent)
            for other in range(0, 16, 3):
                if (offset // 3 + other // 3) % 2:
                    d.point((offset, other), fill=color)
    if "lamp" in details:
        d.rectangle((4, 4, 11, 11), fill=accent if active else color, outline=accent)
    return tile
