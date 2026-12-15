"""Regenerate the original wood-processing sprites and circular saw sound."""

from array import array
from math import cos, sin, tau
from pathlib import Path
import random
import subprocess

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[3]
TEXTURES = ROOT / "textures"


def pile(name, palette, grain):
    outline, base, face, edge = palette
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    draw.polygon(((2, 24), (5, 21), (10, 20), (13, 16), (18, 15), (22, 18),
                  (27, 21), (30, 25), (26, 28), (10, 29), (4, 27)), fill=outline)
    draw.polygon(((4, 24), (8, 21), (12, 21), (14, 17), (18, 16), (22, 19),
                  (27, 22), (28, 25), (25, 27), (10, 28), (5, 26)), fill=base)
    draw.polygon(((7, 23), (12, 21), (15, 17), (18, 17), (22, 20), (27, 23),
                  (21, 25), (11, 25)), fill=face)
    rng = random.Random(grain)
    colors = palette[1:] + (("#67704a", "#b59a68") if name == "mulch" else ())
    for _ in range(124):
        x, y = rng.randrange(3, 29), rng.randrange(15, 28)
        if image.getpixel((x, y))[3]:
            draw.point((x, y), fill=rng.choice(colors))
    for x, y in ((4, 19), (7, 18), (12, 14), (21, 14), (25, 18), (29, 21)):
        draw.point((x, y), fill=edge)
    image.save(TEXTURES / f"luantorio_{name}.png")


def bark_sprite():
    im = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(im)
    for x, y, w, h in ((4, 13, 11, 12), (14, 6, 12, 17), (19, 16, 10, 11), (8, 19, 14, 10)):
        def point(u, v):
            return round(x + u * w), round(y + v * h)

        draw.polygon([point(*p) for p in ((0,.39),(.25,.05),(.58,.14),(.95,0),(1,.56),(.73,1),(.2,.88))],
                     fill="#2c1c19")
        draw.polygon([point(*p) for p in ((.09,.45),(.28,.11),(.60,.23),(.88,.09),(.88,.59),(.68,.87),(.26,.76))],
                     fill="#714331")
        for a, b, color in ((.22, .39, "#a26c48"), (.46, .52, "#513522"), (.66, .72, "#985738")):
            draw.line((point(a, .28), point(b, .51), point(b - .05, .70)), fill=color)
    im.save(TEXTURES / "luantorio_bark.png")


def blade_sprite():
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    outline = []
    for tooth in range(15):
        for fraction, radius in ((0, 11.6), (.55, 14.1), (.78, 12)):
            angle = tau * (tooth + fraction) / 15
            outline.append((round(15 + radius * cos(angle)), round(15 + radius * sin(angle))))
    draw.polygon(outline, fill="#899da3", outline="#233941")
    draw.ellipse((4, 4, 26, 26), outline="#d0dbd6")
    draw.arc((6, 6, 24, 24), 177, 322, fill="#edeee3", width=2)
    draw.arc((6, 6, 24, 24), 16, 164, fill="#637b84", width=2)
    draw.ellipse((11, 11, 19, 19), fill="#73878b", outline="#354b52")
    draw.ellipse((13, 13, 17, 17), fill="#00000000")
    image.save(TEXTURES / "luantorio_circular_saw_blade.png")


def effects():
    image = Image.new("RGBA", (8, 8))
    draw = ImageDraw.Draw(image)
    draw.polygon(((0, 3), (3, 1), (6, 2), (7, 4), (5, 6), (2, 6)), fill="#d2a77888")
    draw.line((2, 3, 5, 4), fill="#f3c98ccc", width=2)
    image.save(TEXTURES / "luantorio_sawmill_dust.png")

    rate = 22050
    rng = random.Random(1903)
    samples = array("h")
    filtered = 0.0
    for i in range(2 * rate):
        t = i / rate
        noise = rng.uniform(-1, 1)
        filtered = .7 * filtered + .3 * noise
        motor = .13 * sin(tau * 94 * t) + .043 * sin(tau * 188 * t)
        tooth_pass = .09 * sin(tau * 822 * t + .18 * sin(tau * 22 * t))
        tooth_pass += .032 * sin(tau * 1644 * t)
        cut = (.04 + .035 * sin(tau * 12 * t)) * (noise - filtered)
        samples.append(round(32767 * (motor + tooth_pass + cut)))
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(rate), "-ac", "1",
         "-i", "-", "-c:a", "libvorbis", "-q:a", "4", ROOT / "sounds/luantorio_sawmill_work.ogg"],
        input=samples.tobytes(), check=True,
    )


if __name__ == "__main__":
    pile("sawdust", ("#49352a", "#9d704b", "#d9ad70", "#f2cd96"), 38)
    pile("mulch", ("#2b251e", "#53402c", "#745836", "#947a53"), 55)
    bark_sprite()
    blade_sprite()
    effects()
