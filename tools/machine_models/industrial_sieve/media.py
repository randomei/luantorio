"""Regenerate the authored pixel sprites and the synthesized shaker loop."""

from array import array
from math import sin, tau
from pathlib import Path
import random
import subprocess

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[3]
TEXTURES = ROOT / "textures"

PALETTES = {
    "iron": ("#674948", "#a27461", "#e0b19a", "#ffe4ca"),
    "copper": ("#6c483a", "#b46544", "#e98e59", "#ffd08b"),
    "tin": ("#4e6770", "#78a0a9", "#aaddda", "#e8fff3"),
    "gold": ("#72512c", "#b98932", "#ffcb4b", "#fff3ae"),
    "silver": ("#536278", "#8d9fb6", "#c5d5e0", "#f0f8fc"),
    "lead": ("#514563", "#796585", "#af95bd", "#dac6e7"),
    "zinc": ("#4f6059", "#778e74", "#b4c59c", "#e5ecc9"),
}


def ore_sprite(metal, colors):
    shade, base, face, glint = colors
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    # Back layers are drawn first. Each silhouette has separate stone and mineral faces.
    for x, y, w, h in ((4, 17, 9, 8), (9, 9, 11, 12), (18, 12, 9, 10),
                       (21, 20, 8, 8), (6, 21, 10, 8), (12, 16, 12, 12)):
        def points(*coordinates):
            return [(x + int(u * w), y + int(v * h)) for u, v in coordinates]

        draw.polygon(points((0, .61), (.16, .19), (.55, 0), (.95, .19), (1, .61),
                            (.70, .97), (.20, .88)), fill="#31343e")
        draw.polygon(points((.10, .57), (.28, .22), (.55, .08), (.85, .26), (.71, .72), (.29, .78)), fill=shade)
        draw.polygon(points((.26, .32), (.49, .10), (.83, .25), (.70, .57), (.37, .63)), fill=base)
        draw.polygon(points((.28, .31), (.54, .12), (.78, .29), (.53, .42)), fill=face)
        draw.line(points((.52, .14), (.75, .27)), fill=glint)
        draw.point(points((.26, .68)), fill="#818187")
    for x, y in ((5, 27), (24, 10), (27, 24), (10, 29)):
        draw.polygon(((x - 1, y + 1), (x, y - 1), (x + 2, y), (x + 1, y + 1)), fill=shade)
        draw.point((x, y - 1), fill=face)
    image.save(TEXTURES / f"luantorio_crushed_{metal}_ore.png")


def mesh_sprite():
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    def point(u, v):
        return round(2 + 17 * u + 11 * v), round(14 - 11 * u + 14 * v)

    for i in range(1, 9):
        draw.line((point(0, i / 9), point(1, i / 9)), fill="#8da5a2")
        draw.line((point(i / 9, 0), point(i / 9, 1)), fill="#607b80")
    for i in range(1, 9):
        for j in range(1, 9):
            if (i + j) % 2 == 0:
                draw.point(point(i / 9, j / 9), fill="#bacdbe")
    rim = (point(0, 0), point(1, 0), point(1, 1), point(0, 1), point(0, 0))
    draw.line(rim, fill="#192c33", width=3)
    draw.line(rim[:3], fill="#b5c5b6", width=1)
    draw.line(rim[2:], fill="#71888a", width=1)
    for x, y in rim[:4]:
        draw.point((x, y), fill="#edf1d8")
    image.save(TEXTURES / "luantorio_iron_mesh.png")


def bushing_sprite():
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((4, 7, 27, 28), radius=7, fill="#422332")
    draw.ellipse((4, 12, 27, 26), fill="#754033")
    draw.rectangle((6, 12, 24, 21), fill="#985439")
    for x in range(8, 25, 4):
        draw.line((x, 13, x, 22), fill="#c47d4d")
    draw.arc((4, 11, 27, 25), 6, 169, fill="#e69f68", width=2)
    draw.ellipse((4, 4, 27, 17), fill="#c47d4d", outline="#643936", width=1)
    draw.arc((5, 5, 26, 16), 176, 326, fill="#ffc48b", width=2)
    draw.ellipse((10, 7, 22, 14), fill="#422332")
    draw.ellipse((12, 8, 21, 12), fill="#241b25")
    draw.arc((10, 7, 22, 14), 13, 165, fill="#e09262")
    image.save(TEXTURES / "luantorio_bronze_bushing.png")


def dust_sprite():
    image = Image.new("RGBA", (8, 8))
    draw = ImageDraw.Draw(image)
    draw.polygon(((0, 4), (3, 0), (6, 1), (7, 5), (4, 7), (1, 6)), fill="#d2c2a678")
    draw.rectangle((2, 2, 5, 5), fill="#c6af8ccb")
    image.save(TEXTURES / "luantorio_sieve_dust.png")


def motor_loop():
    rate, duration = 22050, 2
    rng = random.Random(812)
    samples = array("h")
    for sample in range(rate * duration):
        t = sample / rate
        shake = (0.5 + 0.5 * sin(tau * 12 * t)) ** 4
        motor = 0.16 * sin(tau * 48 * t) + 0.055 * sin(tau * 96 * t)
        screen = shake * (0.115 * sin(tau * 180 * t) + 0.14 * rng.uniform(-1, 1))
        samples.append(round(32767 * (motor + screen)))
    subprocess.run(
        ["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(rate), "-ac", "1",
         "-i", "-", "-c:a", "libvorbis", "-q:a", "4", ROOT / "sounds/luantorio_sieve_work.ogg"],
        input=samples.tobytes(), check=True,
    )


if __name__ == "__main__":
    for metal, colors in PALETTES.items():
        ore_sprite(metal, colors)
    mesh_sprite()
    bushing_sprite()
    dust_sprite()
    motor_loop()
