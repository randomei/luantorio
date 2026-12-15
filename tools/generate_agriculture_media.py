"""Draw the native 32-pixel Luantorio fertilizer icons and soil surfaces."""
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

DEST = Path(__file__).resolve().parents[1] / "textures"
PALETTES = {
    "mulched": ((116, 77, 51), (174, 121, 69), (108, 108, 56)),
    "fertilized": ((84, 55, 39), (145, 103, 63), (139, 128, 62)),
    "enriched": ((67, 55, 52), (125, 108, 75), (174, 178, 138)),
}


def shade(color, delta):
    return tuple(max(0, min(255, channel + delta)) for channel in color)


def soil(tier, state, side=False):
    base, fragments, granules = PALETTES[tier]
    wet = state == "soil_wet"
    base = shade(base, -16 if wet else 0)
    rng = Random(f"{tier}:{state}:{side}")
    image = Image.new("RGB", (32, 32), base)
    draw = ImageDraw.Draw(image)
    for y in range(32):
        for x in range(32):
            if side:
                furrow = (-18 if y < 5 else 0) + (9 if y in (1, 5) else 0)
            elif state != "dirt":
                furrow = (13, 9, 0, -11, -25, -19, -8, 3)[(x + y // 11) % 8]
            else:
                furrow = 0
            draw.point((x, y), fill=shade(base, furrow + rng.choice((-8, -4, 0, 0, 3, 7))))
    for _ in range(37):
        x, y = rng.randrange(32), rng.randrange(32)
        color = shade(base, rng.choice((-14, 11, 17)))
        draw.line((x, y, (x + rng.randint(1, 3)), y - rng.randint(0, 1)), fill=color)
    for _ in range(16 if tier == "mulched" else 10):
        x, y = rng.randrange(1, 30), rng.randrange(1, 31)
        color = shade(fragments, -25 if wet else rng.randint(-13, 6))
        if tier == "mulched":
            draw.line((x - 1, y + 1, x + 2, y - 1), fill=shade(color, -32), width=2)
            draw.line((x - 1, y, x + 2, y - 2), fill=color)
        else:
            draw.point((x, y), fill=color)
    for _ in range(12):
        x, y = rng.randrange(1, 31), rng.randrange(1, 31)
        color = shade(granules, -34 if wet else rng.randint(-23, 8))
        draw.point((x, y), fill=color)
        if tier == "enriched":
            draw.point((x + 1, y + 1), fill=shade(color, -60))
    suffix = "_side" if side else ""
    image.save(DEST / f"luantorio_{tier}_{state}{suffix}.png")


def fertilizer(enriched):
    name = "enriched" if enriched else "organic"
    canvas = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(canvas)
    edge = (39, 43, 42, 255) if enriched else (50, 37, 27, 255)
    cloth = (116, 128, 118, 255) if enriched else (162, 124, 77, 255)
    highlight = (176, 188, 156, 255) if enriched else (205, 164, 104, 255)
    backing = (68, 87, 81, 255) if enriched else (101, 73, 52, 255)
    draw.polygon([(7, 4), (23, 4), (22, 8), (26, 13), (28, 25), (24, 29),
                  (7, 29), (3, 25), (5, 14), (9, 8)], fill=cloth, outline=edge)
    draw.polygon([(24, 13), (27, 25), (24, 28), (11, 28), (20, 25)], fill=backing)
    draw.line((6, 19, 7, 13, 11, 9), fill=highlight)
    draw.line((9, 5, 21, 5), fill=highlight)
    draw.line((10, 8, 21, 8), fill=edge, width=2)
    draw.line((8, 26, 19, 26), fill=edge)
    draw.rectangle((9, 13, 22, 24), fill=backing, outline=edge)
    draw.rectangle((10, 14, 21, 23), fill=highlight)
    if enriched:
        for x, y in ((13, 19), (17, 16), (19, 20)):
            draw.polygon([(x, y - 2), (x + 2, y), (x, y + 2), (x - 2, y)], fill=backing)
            draw.point((x, y - 1), fill=(232, 224, 179))
    else:
        draw.polygon([(12, 21), (12, 17), (16, 16), (20, 15), (19, 19),
                      (16, 21)], fill=(77, 103, 54))
        draw.line((12, 22, 17, 18), fill=(52, 70, 42))
    canvas.save(DEST / f"luantorio_{name}_fertilizer.png")


if __name__ == "__main__":
    for tier in PALETTES:
        for state in ("dirt", "soil", "soil_wet"):
            soil(tier, state)
            if state != "dirt":
                soil(tier, state, side=True)
    fertilizer(False)
    fertilizer(True)
