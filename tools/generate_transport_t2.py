"""Generate the T2 transport skins for the existing belt UVs and lift nodeboxes."""

from pathlib import Path
from random import Random

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1] / "textures"
OUTLINE = "#152129"
STEEL_DARK = "#344851"
STEEL = "#56737b"
STEEL_LIT = "#a8c1bd"
BRONZE = "#956228"
BRASS = "#e9ab4e"
BRASS_LIT = "#ffe09a"
BELT = "#222b31"
TREAD = "#3c4b50"


def patterned(color):
    image = Image.new("RGB", (32, 32), color)
    rng = Random(87)
    for y in range(32):
        for x in range(32):
            tint = rng.randrange(-8, 9)
            image.putpixel((x, y), tuple(max(0, min(255, c + tint)) for c in image.getpixel((x, y))))
    return image


def save(name, image):
    image.save(ROOT / f"luantorio_{name}.png", optimize=True)


def animation(name, frames):
    sheet = Image.new("RGB", (32, 32 * len(frames)))
    for i, frame in enumerate(frames):
        sheet.paste(frame, (0, i * 32))
    save(name, sheet)


def belt_top(frame):
    image = patterned(BELT)
    draw = ImageDraw.Draw(image)
    for y in range(-16, 32, 16):
        phase = frame * 4 + y
        draw.line((5, phase, 16, phase + 4, 26, phase), fill=TREAD, width=3)
        draw.line((12, phase + 3, 16, phase + 5, 20, phase + 3), fill="#81855e", width=1)
    for left, right in ((0, 4), (27, 31)):
        draw.rectangle((left, 0, right, 31), fill=STEEL_DARK)
        for y in (0, 8, 16, 24):
            draw.rectangle((left + 1, y + 1, right - 1, y + 5), fill=BRONZE)
            draw.line((left, y + 1, right, y + 1), fill=BRASS_LIT)
            draw.line((left + 1, y + 2, right - 1, y + 2), fill=BRASS)
        draw.line((right if left == 0 else left, 0, right if left == 0 else left, 31), fill=OUTLINE)
    return image


def chassis(bottom):
    image = patterned(STEEL_DARK)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 31, 31), outline=OUTLINE, width=2)
    draw.rectangle((3, 4, 28, 27), outline=STEEL, width=2)
    draw.rectangle((6, 8, 25, 23), fill=BELT, outline=OUTLINE)
    for y in (9, 14, 19, 24):
        draw.line((7, y, 24, y), fill=STEEL if bottom else BRONZE, width=2)
        draw.line((8, y, 23, y), fill=STEEL_LIT if bottom else BRASS)
    for x in (4, 27):
        for y in (6, 25):
            draw.rectangle((x, y, x + 1, y + 1), fill=STEEL_LIT)
    return image


def lift_frame(port=False):
    image = patterned(STEEL_DARK)
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, 31, 31), outline=OUTLINE, width=2)
    draw.rectangle((3, 3, 28, 28), outline=STEEL, width=2)
    draw.line((4, 5, 4, 25), fill=STEEL_LIT)
    draw.line((27, 5, 27, 25), fill=STEEL_LIT)
    for y in (3, 26):
        draw.rectangle((7, y, 24, y + 2), fill=BRONZE)
        for x in range(7, 24, 6):
            draw.line((x, y, x + 2, y + 2), fill=BRASS, width=2)
    if port:
        draw.rectangle((8, 8, 23, 24), fill=BRASS, outline=BRASS_LIT, width=2)
        draw.rectangle((10, 10, 21, 21), fill=OUTLINE)
        draw.line((10, 23, 21, 23), fill=STEEL_LIT)
    else:
        draw.rectangle((8, 7, 23, 24), fill=BELT, outline=STEEL)
        for y in (10, 14, 18, 22):
            draw.line((10, y, 21, y), fill=STEEL_DARK, width=2)
    return image


def lift_shaft(frame):
    image = patterned(OUTLINE)
    draw = ImageDraw.Draw(image)
    for x in (3, 23):
        draw.rectangle((x, 0, x + 5, 31), fill=STEEL_DARK)
        draw.line((x + 1, 0, x + 1, 31), fill=STEEL_LIT, width=2)
        for y in (0, 8, 16, 24):
            draw.rectangle((x + 1, y, x + 5, y + 2), fill=BRONZE)
            draw.line((x + 1, y, x + 5, y), fill=BRASS)
    for y in range(-16, 48, 16):
        pos = y - frame * 4
        draw.line((11, pos + 4, 16, pos, 20, pos + 4), fill=BRASS, width=2)
        draw.line((13, pos + 4, 16, pos + 1, 18, pos + 3), fill=BRASS_LIT)
    return image


if __name__ == "__main__":
    animation("conveyor_t2_top_animated", [belt_top(frame) for frame in range(4)])
    save("conveyor_t2_side", chassis(False))
    save("conveyor_t2_bottom", chassis(True))
    save("lift_t2_cap", lift_frame())
    save("lift_t2_port", lift_frame(port=True))
    animation("lift_t2_shaft_animated", [lift_shaft(frame) for frame in range(4)])
