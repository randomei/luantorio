"""Generate drill head and mode sprites, station tiles, and the short drill sound."""

import math
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import wave

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
OUTLINE = "#22242a"


def sprite():
    image = Image.new("RGBA", (32, 32))
    return image, ImageDraw.Draw(image)


def save(image, name):
    image.save(ROOT / "textures" / f"luantorio_{name}.png")


def head(draw, offset, palette):
    x, y = offset
    edge, face, shade, accent = palette

    def points(coords):
        return [(x + a, y + b) for a, b in coords]

    draw.polygon(points([(0, 0), (6, 1), (12, 4), (19, 9), (19, 15), (14, 17), (8, 12), (3, 5)]),
                 fill=OUTLINE)
    draw.polygon(points([(2, 1), (8, 3), (14, 6), (18, 10), (18, 14), (14, 15), (8, 11)]),
                 fill=shade)
    draw.polygon(points([(2, 1), (9, 3), (14, 6), (16, 8), (13, 9), (6, 6)]), fill=edge)
    draw.polygon(points([(6, 4), (9, 5), (10, 9), (8, 10), (6, 8)]), fill=face)
    draw.polygon(points([(11, 6), (14, 7), (15, 11), (12, 13), (11, 11)]), fill=face)
    draw.line(points([(5, 3), (7, 5), (7, 7)]), fill=accent)
    draw.line(points([(10, 5), (12, 7), (12, 9)]), fill=accent)
    draw.line(points([(14, 8), (16, 10), (16, 12)]), fill=accent)
    draw.line(points([(15, 14), (17, 13), (17, 10)]), fill=edge)


PALETTES = [
    ("#c5c6bb", "#92958c", "#575e62", "#deded2"),
    ("#bdd0d9", "#728d9e", "#425762", "#d0e1e9"),
    ("#9fb5bd", "#607886", "#374a5a", "#78ecdf"),
]
for material, palette in zip(("iron", "steel", "diamond"), PALETTES):
    image, draw = sprite()
    draw.polygon([(18, 13), (25, 16), (29, 21), (28, 26), (24, 29), (19, 27), (15, 22)],
                 fill=OUTLINE)
    draw.polygon([(18, 15), (24, 17), (28, 21), (27, 25), (24, 27), (20, 26), (17, 22)], fill=palette[2])
    draw.line([(24, 17), (27, 21), (26, 24), (24, 26)], fill=palette[0], width=2)
    draw.line([(25, 18), (28, 21), (27, 24)], fill=palette[1])
    head(draw, (3, 4), palette)
    save(image, material + "_drill_head")

for mode, u_offsets, v_offsets in [
    ("1x1", [0], [0]), ("1x3", [0], [-1, 0, 1]), ("2x3", [0, 1], [-1, 0, 1]),
    ("3x2", [-1, 0, 1], [-1, 0]), ("3x3", [-1, 0, 1], [-1, 0, 1]),
]:
    image, draw = sprite()
    for u in (-1, 0, 1):
        for v in (-1, 0, 1):
            x, y = 5 + (u + 1) * 8, 5 + (1 - v) * 8
            selected = u in u_offsets and v in v_offsets
            color = "#efb954" if u == v == 0 else ("#9daaaa" if selected else "#333c43")
            draw.rectangle((x, y, x + 5, y + 5), fill=color, outline="#1c252d")
            if selected:
                draw.line([(x + 1, y + 1), (x + 4, y + 1)], fill="#ffd68a" if u == v == 0 else "#d2dedc")
    save(image, "drill_mode_" + mode)


def station_case():
    image, draw = sprite()
    draw.rectangle((0, 0, 31, 31), fill="#333d43")
    draw.rectangle((1, 1, 30, 30), fill="#58646b", outline="#69767c")
    draw.rectangle((3, 3, 28, 28), fill="#434f56", outline="#232d33")
    draw.line([(4, 27), (4, 4), (27, 4)], fill="#829097")
    for x, y in ((2, 2), (28, 2), (2, 28), (28, 28)):
        draw.rectangle((x, y, x + 1, y + 1), fill="#a2a9a4")
    for x in range(6, 27, 4):
        draw.line([(x, 23), (x, 26)], fill="#2c373e", width=2)
        draw.point((x, 26), fill="#707c82")
    return image, draw


image, draw = station_case()
draw.rectangle((8, 7, 23, 19), fill="#313b42", outline="#748086")
draw.line([(11, 9), (20, 9)], fill="#8d7a55")
draw.line([(11, 17), (20, 17)], fill="#1e282c")
save(image, "charging_station_case")
image, draw = station_case()
draw.polygon([(7, 8), (11, 5), (23, 5), (26, 9), (26, 23), (22, 26), (9, 26), (6, 22)],
             fill="#27353d", outline="#181f25")
draw.line([(7, 20), (7, 10), (11, 6), (22, 6)], fill="#a7b3b0")
draw.rectangle((12, 9, 20, 23), fill="#3c484f", outline="#131c20")
for x in (10, 22):
    draw.rectangle((x, 10, x + 1, 22), fill="#bb8741")
    draw.line([(x, 10), (x, 20)], fill="#dfb568")
save(image, "charging_station_top")
for working in (False, True):
    image, draw = station_case()
    draw.rectangle((5, 6, 26, 21), fill="#242b2e", outline="#151c20")
    draw.line([(5, 21), (26, 21), (26, 7)], fill="#798889")
    for x in (7, 22):
        draw.rectangle((x, 8, x + 2, 19), fill="#ac773f")
        draw.line([(x, 8), (x, 17)], fill="#e1af5c")
    draw.rectangle((11, 9, 20, 17), fill="#1a302f", outline="#41504d")
    draw.polygon([(16, 10), (13, 14), (15, 14), (14, 17), (18, 13), (16, 13)],
                 fill="#9af4c9" if working else "#7c9f92")
    for x in (12, 15, 18):
        draw.rectangle((x, 24, x + 1, 25), fill="#6fe5b4" if working else "#475e59")
    save(image, "charging_station_front" + ("_active" if working else ""))

# Blend a short gearbox spin-up with filtered cutting noise and a decaying mechanical chatter.
with tempfile.TemporaryDirectory() as temp:
    wav = Path(temp) / "drill.wav"
    rate = 24000
    rng = random.Random(1901)
    noise = phase = 0.0
    frames = bytearray()
    for i in range(round(0.31 * rate)):
        t = i / rate
        phase += math.tau * (122 + 134 * (1 - math.exp(-32 * t))) / rate
        grit = rng.uniform(-1, 1)
        noise = 0.61 * noise + 0.39 * grit
        envelope = min(1.0, t * 95) * max(0.0, 1 - t / 0.31) ** 1.65
        chatter = 0.62 + 0.38 * math.sin(math.tau * 36 * t) ** 2
        motor = 0.35 * math.sin(phase) + 0.17 * math.sin(2 * phase) + 0.11 * math.sin(5 * phase)
        sample = envelope * (motor + (noise + 0.24 * grit) * chatter)
        frames.extend(struct.pack("<h", round(max(-1, min(1, sample)) * 24576)))
    with wave.open(str(wav), "wb") as stream:
        stream.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        stream.writeframes(frames)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "5",
                    str(ROOT / "sounds" / "luantorio_drill_work.ogg")], check=True)
