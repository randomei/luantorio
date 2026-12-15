"""Generate native-resolution media for the biofuel machines and containers."""

from pathlib import Path
from random import Random
import sys

from PIL import Image, ImageDraw

DEST = Path(__file__).resolve().parents[1] / "textures"
FUEL = (196, 223, 223)
DARK = (29, 42, 43)
TEAL = (65, 107, 101)
TRIM = (119, 161, 150)
GOLD = (218, 160, 74)


def machine_face(face):
    image = Image.new("RGB", (32, 32), TEAL)
    d = ImageDraw.Draw(image)
    rng = Random(face)
    for _ in range(230):
        x, y = rng.randrange(32), rng.randrange(32)
        d.point((x, y), fill=rng.choice(((64, 101, 94), (73, 113, 106), (78, 121, 112))))
    d.rectangle((0, 0, 31, 31), outline=DARK)
    d.line((1, 1, 30, 1), fill=TRIM)
    d.rectangle((1, 25, 30, 30), fill=DARK)
    for x in (4, 27):
        for y in (4, 27):
            d.point((x, y), fill=TRIM)
    if face in ("front", "active"):
        d.rounded_rectangle((5, 6, 26, 19), radius=2, fill=DARK, outline=TRIM)
        d.rectangle((8, 9, 18, 13), fill=FUEL if face == "active" else (51, 72, 70))
        d.rectangle((21, 10, 23, 12), fill=GOLD)
        d.line((8, 17, 22, 17), fill=TEAL)
        d.rectangle((13, 21, 18, 24), fill=GOLD)
    elif face in ("rear", "top"):
        d.ellipse((6, 6, 25, 25), fill=DARK, outline=TRIM, width=2)
        d.ellipse((10, 10, 21, 21), fill=FUEL if face == "rear" else GOLD)
        d.ellipse((13, 13, 18, 18), fill=DARK)
    elif face in ("left", "right"):
        d.rectangle((6, 8, 25, 23), fill=DARK, outline=TRIM)
        d.polygon([(9,14),(17,14),(17,11),(23,16),(17,21),(17,18),(9,18)], fill=GOLD)
    else:
        for x in range(8, 26, 4):
            d.rectangle((x, 7, x + 1, 19), fill=DARK)
    image.save(DEST / ("luantorio_fluid_filler_" + face + ".png"))


def icon(kind):
    image = Image.new("RGBA", (32, 32))
    d = ImageDraw.Draw(image)
    if kind == "ethanol":
        d.polygon([(17, 2),(24, 11),(27, 21),(24, 27),(19, 30),(12, 29),(6, 23),(7, 17)],
                  fill=TEAL, outline=DARK)
        d.polygon([(17, 5),(22, 12),(24, 21),(21, 26),(15, 27),(9, 22),(11, 16)], fill=FUEL)
        d.line((15, 11, 11, 18, 12, 22), fill=(240, 254, 250), width=2)
    elif kind == "bucket_ethanol":
        d.ellipse((3, 5, 28, 27), outline=TRIM, width=2)
        d.polygon([(4, 12),(28, 12),(24, 28),(8, 28)], fill=TEAL, outline=DARK)
        d.ellipse((4, 8, 28, 16), fill=FUEL, outline=TRIM, width=2)
        d.line((8, 14, 11, 25), fill=TRIM, width=2)
    else:
        d.polygon([(6, 5),(17, 5),(20, 2),(25, 3),(27, 7),(27, 27),(23, 30),(6, 30),(3, 26),(3, 9)],
                  fill=TEAL if kind == "ethanol_canister" else (107, 117, 110), outline=DARK)
        d.rectangle((18, 4, 22, 6), fill=(0, 0, 0, 0), outline=DARK)
        d.line((6, 9, 6, 26, 21, 26), fill=TRIM, width=2)
        d.rectangle((9, 10, 23, 23), fill=DARK)
        d.rectangle((11, 12, 21, 21), fill=FUEL if kind == "ethanol_canister" else (127, 136, 128))
        d.line((13, 14, 19, 19), fill=TEAL, width=2)
    image.save(DEST / ("luantorio_" + kind + ".png"))


def gauge_overlay(name, size, points):
    image = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(image)
    draw.polygon(points, fill=FUEL, outline=DARK)
    start, end = points[0], points[1]
    draw.line(((start[0]+2,start[1]+1),(end[0]-2,end[1]+1)), fill=(237,255,248))
    image.save(DEST / ("luantorio_biofuel_" + name + ".png"))


if __name__ == "__main__":
    for face in ("front", "active", "rear", "top", "left", "right", "side"):
        machine_face(face)
    for kind in ("ethanol","bucket_ethanol","ethanol_canister","empty_fuel_canister"):
        icon(kind)

    gauge_overlay("drill_icon", 128, [(58,67),(80,75),(79,78),(57,70)])
    gauge_overlay("drill_wield", 512, [(211,206),(290,230),(286,241),(208,217)])
    gauge_overlay("drill_held", 512, [(258,218),(334,253),(330,263),(253,228)])
    gauge_overlay("chainsaw", 32, [(18,25),(25,25),(25,27),(18,27)])

    if "--sound" in sys.argv:
        from generate_chainsaw_media import sound

        directory = DEST.parent / "sounds"
        sound(directory / "luantorio_chainsaw_biofuel.ogg", base_hz=68, throttle_hz=64)
        sound(directory / "luantorio_drill_biofuel.ogg", duration=.34, base_hz=107, throttle_hz=69)
