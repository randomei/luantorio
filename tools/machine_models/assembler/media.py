"""Regenerate the original 32 px Assembler icons and positional work loop."""

from math import exp, sin, tau
from pathlib import Path
from random import Random
import struct
import subprocess
import wave
from io import BytesIO

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[3]
INK = "#263239"
SHADOW = "#394e58"
STEEL = "#67828c"
EDGE = "#a9c1ba"
SHINE = "#d9e8d8"
GOLD = "#b17e3e"
ELECTRUM = "#e7bc6c"
COPPER = "#b5623d"
GREEN = "#3e745f"
LIGHT_GREEN = "#7caf80"


def body(draw, x, y, width, height, top=STEEL, front=SHADOW):
    draw.polygon([(x, y + 5), (x + 7, y), (x + width, y),
                  (x + width, y + height), (x + width - 7, y + height + 5),
                  (x, y + height + 5)], fill=front, outline=INK)
    draw.polygon([(x + 1, y + 5), (x + 7, y + 1), (x + width - 1, y + 1),
                  (x + width - 7, y + 6)], fill=top)
    draw.line((x + 1, y + 6, x + width - 7, y + 6, x + width - 1, y + 2), fill=EDGE)
    draw.line((x + width - 7, y + 6, x + width - 7, y + height + 3), fill=INK)


def ring(draw, bounds, fill, highlight, hole, *, offset=2):
    x, y, right, bottom = bounds
    draw.ellipse((x, y + offset, right, bottom + offset), fill=SHADOW, outline=INK)
    draw.ellipse(bounds, fill=fill, outline=INK)
    draw.arc((x + 1, y + 1, right - 1, bottom - 1), 187, 309, fill=highlight, width=2)
    draw.ellipse(hole, fill=(0, 0, 0, 0), outline=INK, width=2)


def shaft(draw, start, end):
    draw.line((*start, *end), fill=INK, width=6)
    draw.line((*start, *end), fill=STEEL, width=4)
    draw.line((start[0] - 1, start[1] - 1, end[0] - 1, end[1] - 1), fill=SHINE, width=1)


def rotor(draw):
    shaft(draw, (5, 23), (26, 8))
    body(draw, 8, 10, 15, 8, EDGE, STEEL)
    draw.line((9, 17, 15, 17, 21, 13), fill=SHINE, width=2)
    draw.line((9, 20, 15, 20, 21, 16), fill=INK)
    shaft(draw, (4, 25), (11, 20))


def stator(draw):
    ring(draw, (4, 5, 27, 24), GOLD, ELECTRUM, (10, 10, 21, 20), offset=3)
    for x, y in ((9, 8), (14, 6), (19, 7), (23, 10), (23, 16), (19, 21), (12, 22), (7, 17)):
        draw.rectangle((x, y, x + 2, y + 2), fill=COPPER)
        draw.point((x, y), fill=ELECTRUM)


def motor(draw):
    body(draw, 5, 5, 23, 17)
    for x in (11, 14, 17):
        draw.line((x, 12, x, 20), fill=INK, width=2)
        draw.line((x + 1, 13, x + 1, 19), fill=STEEL)
    draw.ellipse((4, 11, 12, 24), fill=STEEL, outline=INK)
    shaft(draw, (2, 24), (8, 19))
    draw.rectangle((17, 8, 22, 10), fill=GOLD, outline=INK)
    draw.point((18, 8), fill=ELECTRUM)


def bearing(draw):
    ring(draw, (4, 5, 27, 24), STEEL, SHINE, (9, 9, 22, 20), offset=3)
    for x, y in ((7, 13), (11, 8), (17, 7), (23, 11), (23, 17), (18, 21), (11, 21)):
        draw.ellipse((x, y, x + 3, y + 3), fill=EDGE, outline=SHADOW)
        draw.point((x + 1, y + 1), fill=SHINE)


def gearbox(draw):
    body(draw, 4, 6, 24, 16, GOLD, SHADOW)
    draw.rectangle((8, 13, 19, 22), fill=STEEL, outline=INK)
    for x, y in ((9, 14), (18, 14), (9, 21), (18, 21)):
        draw.point((x, y), fill=SHINE)
    draw.ellipse((10, 15, 17, 21), fill=GOLD, outline=INK)
    shaft(draw, (12, 24), (14, 20))
    draw.line((6, 11, 19, 11, 26, 7), fill=ELECTRUM)


def board(draw):
    body(draw, 3, 5, 26, 17, GREEN, GREEN)
    draw.polygon([(6, 12), (25, 8), (25, 20), (17, 24), (6, 24)], fill=GREEN, outline=LIGHT_GREEN)
    for y in (14, 17, 20, 23):
        draw.line((7, y, 13, y, 20, y - 5, 23, y - 5), fill=ELECTRUM)
        draw.point((23, y - 5), fill=SHINE)
        draw.point((7, y), fill=GOLD)


def contacts(draw):
    body(draw, 4, 8, 23, 13, SHADOW, INK)
    for x, y in ((6, 13), (12, 12), (18, 11)):
        draw.line((x, y + 8, x, y, x + 5, y - 3), fill=GOLD, width=3)
        draw.line((x + 1, y + 7, x + 1, y, x + 5, y - 2), fill=ELECTRUM)
        draw.point((x + 1, y + 8), fill=SHINE)


def circuit(draw):
    board(draw)
    draw.polygon([(10, 12), (15, 9), (22, 10), (22, 17), (18, 20), (10, 18)],
                 fill=INK, outline=SHADOW)
    draw.rectangle((11, 12, 18, 16), fill=SHADOW)
    for x in (11, 14, 17):
        draw.line((x, 18, x, 20), fill=EDGE)
    draw.point((13, 13), fill=LIGHT_GREEN)
    draw.point((22, 21), fill="#a3e98e")


def servo(draw):
    body(draw, 4, 7, 22, 15, "#355e66", "#283f49")
    draw.line((8, 14, 8, 23, 9, 23, 9, 14), fill=STEEL)
    draw.rectangle((14, 13, 18, 22), fill=INK, outline=STEEL)
    draw.point((16, 15), fill="#a3e98e")
    draw.line((19, 24, 23, 24, 23, 29, 27, 29), fill=INK, width=2)
    draw.line((19, 24, 23, 24, 23, 28, 27, 28), fill=COPPER)
    draw.ellipse((13, 3, 25, 12), fill=STEEL, outline=INK)
    draw.ellipse((16, 4, 22, 10), fill=GOLD, outline=ELECTRUM)
    draw.line((19, 4, 19, 1, 22, 1), fill=SHINE)


def audio():
    rate, duration = 24000, 4
    rng = Random(141)
    values = []
    noise = 0
    for i in range(rate * duration):
        t = i / rate
        phase = t % .5
        noise = .68 * noise + .32 * rng.uniform(-1, 1)
        motion = sin(tau * phase) ** 2
        click = exp(-48 * phase) * min(1, phase * 950)
        hum = (.04 + .055 * motion) * sin(tau * 95 * t)
        drive = motion * (.045 * sin(tau * (224 * t + .7 * sin(tau * 2 * t))) + .05 * noise)
        latch = click * (.18 * noise + .085 * sin(tau * 454 * phase))
        values.append(round(32767 * (hum + drive + latch)))
    buffer = BytesIO()
    with wave.open(buffer, "wb") as file:
        file.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        file.writeframes(struct.pack(f"<{len(values)}h", *values))
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "wav", "-i", "pipe:0",
                    "-c:a", "libvorbis", "-q:a", "4", "-y", str(ROOT / "sounds/luantorio_assembler_work.ogg")],
                   input=buffer.getvalue(), check=True)


if __name__ == "__main__":
    icons = {
        "rotor": rotor, "stator": stator, "electric_motor": motor, "bearing": bearing, "gearbox": gearbox,
        "printed_circuit_board": board, "contact_module": contacts, "basic_control_circuit": circuit, "servo_motor": servo,
    }
    for name, paint in icons.items():
        image = Image.new("RGBA", (32, 32))
        paint(ImageDraw.Draw(image))
        image.save(ROOT / f"textures/luantorio_{name}.png", optimize=True)
    audio()
