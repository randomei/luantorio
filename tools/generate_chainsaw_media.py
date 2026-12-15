"""Draw original chainsaw sprites and synthesize a short cutting sound."""

import math
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import wave

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
INK = "#172026"
STEEL = "#758992"
LIGHT = "#c6d6cc"


def chainsaw(tier, casing, face, edge, accent):
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    draw.polygon([(2, 14), (3, 11), (8, 10), (18, 11), (20, 13), (20, 18),
                  (17, 20), (5, 20), (2, 18)], fill=INK)
    draw.polygon([(3, 14), (5, 12), (18, 12), (19, 14), (18, 18), (5, 19), (3, 17)], fill=STEEL)
    draw.line([(4, 14), (7, 13), (17, 13)], fill=LIGHT)
    draw.line([(5, 17), (17, 16)], fill="#465b63")
    for x, y in ((5, 11), (8, 10), (11, 10), (14, 11), (4, 19), (7, 20), (10, 20), (13, 19)):
        draw.line([(x, y), (x + 1, y)], fill=INK)
        draw.point((x, y + (1 if y < 15 else -1)), fill=LIGHT)
    # Rear grip, front wrap handle, and metal drive cover.
    draw.polygon([(24, 11), (29, 11), (31, 14), (31, 20), (29, 22), (25, 22), (25, 19),
                  (28, 19), (28, 15), (24, 15)], fill=INK)
    draw.line([(26, 12), (29, 12), (30, 14), (30, 19)], fill=STEEL)
    draw.polygon([(13, 12), (14, 7), (20, 6), (24, 9), (24, 13), (21, 13), (21, 9),
                  (19, 8), (16, 9), (16, 13)], fill=INK)
    draw.line([(14, 11), (15, 8), (20, 7), (23, 9)], fill=LIGHT)
    draw.polygon([(15, 12), (18, 10), (24, 10), (27, 13), (27, 21), (24, 24),
                  (16, 24), (13, 21), (13, 15)], fill=INK)
    draw.polygon([(15, 14), (18, 11), (24, 11), (26, 13), (26, 20), (23, 23),
                  (16, 23), (14, 20), (14, 16)], fill=casing)
    draw.polygon([(16, 15), (18, 13), (23, 13), (25, 15), (25, 20), (22, 22), (16, 21)], fill=face)
    draw.line([(15, 14), (18, 11), (23, 11)], fill=edge)
    draw.line([(16, 22), (22, 23), (25, 21)], fill="#39484a")
    draw.ellipse((17, 15, 21, 19), fill=STEEL, outline=INK)
    draw.point((19, 17), fill=LIGHT)
    draw.point((24, 14), fill=LIGHT)
    draw.point((24, 20), fill=LIGHT)
    if tier == 1:
        draw.rectangle((22, 16, 24, 18), fill=INK)
        draw.line((22, 18, 23, 18), fill=accent)
        draw.line((16, 25, 20, 25), fill=casing)
    else:
        draw.polygon([(18, 22), (26, 22), (27, 24), (27, 26), (25, 27), (18, 27), (17, 25)], fill=INK)
        draw.rectangle((19, 23, 25, 26), fill="#39484a")
        draw.line((19, 23, 25, 23), fill=edge)
        draw.line((20, 25, 20 + tier, 25), fill=accent)
        draw.rectangle((22, 15, 24, 17), fill=INK)
        draw.point((23, 16), fill=accent)
        if tier == 3:
            draw.line((16, 14, 17, 13), fill=accent)
            draw.line((23, 10, 25, 10), fill=accent)
            draw.line((25, 24, 25, 26), fill=accent)
    return image


def chain():
    image = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(image)
    points = [(6, 14), (9, 10), (14, 8), (20, 8), (25, 11), (26, 15), (24, 20),
              (20, 23), (14, 24), (8, 22), (5, 18)]
    for i, (x, y) in enumerate(points):
        nx, ny = points[(i + 1) % len(points)]
        draw.line((x, y, nx, ny), width=5, fill=INK)
    for i, (x, y) in enumerate(points):
        nx, ny = points[(i + 1) % len(points)]
        draw.line((x, y, nx, ny), width=3, fill=STEEL if i % 2 else "#98a9af")
        draw.point((x, y), fill=INK)
        draw.point((x, y - 1), fill=LIGHT)
        draw.point((x - 1 if x < 16 else x + 1, y + (2 if y > 16 else -2)), fill="#dbb27a")
    return image


def mode(tree):
    image = Image.new("RGBA", (80, 36))
    draw = ImageDraw.Draw(image)
    draw.rounded_rectangle((1, 1, 78, 34), radius=3, fill="#292d2a", outline="#927650")
    if tree:
        draw.rectangle((38, 18, 42, 29), fill="#a27445")
        draw.polygon([(40, 4), (27, 10), (28, 19), (34, 24), (47, 23), (53, 17), (51, 9)],
                     fill="#4c7849", outline="#192d26")
        draw.polygon([(40, 6), (29, 11), (33, 17), (46, 17), (51, 12)], fill="#82a75c")
        draw.line((35, 29, 46, 29), fill="#e2af6c", width=2)
    else:
        draw.polygon([(40, 6), (53, 12), (53, 24), (40, 30), (27, 24), (27, 12)], fill="#92633c", outline=INK)
        draw.polygon([(40, 6), (53, 12), (40, 19), (27, 12)], fill="#d5ab73", outline=INK)
        draw.line((40, 19, 40, 29), fill=INK)
        draw.line((32, 15, 40, 11, 47, 13), fill="#9c744b")
        draw.line((43, 21, 43, 26), fill="#d2a468")
    return image


def sound(path, *, duration=0.81, base_hz=94, throttle_hz=67):
    rate = 44100
    rng = random.Random(2661)
    phase = slow = fast = 0.0
    frames = bytearray()
    for i in range(round(rate * duration)):
        t = i / rate
        throttle = min(1.0, t * 9) * min(1.0, (duration - t) * 8)
        phase += math.tau * (base_hz + throttle_hz * throttle + 5 * math.sin(math.tau * 12 * t)) / rate
        noise = rng.uniform(-1, 1)
        slow += 0.021 * (noise - slow)
        fast += 0.58 * (noise - fast)
        motor = sum(weight * math.sin(phase * harmonic) for harmonic, weight in
                    ((1, .61), (2, .34), (3, .18), (5, .15), (7, .07), (11, .04)))
        cutter = (fast - slow) * (.36 + .19 * math.sin(3 * phase))
        grit = 0.09 * noise * max(0, math.sin(math.tau * 67 * t))
        level = max(0, min(1, t * 55, (duration - t) * 20)) * (0.25 + 0.75 * throttle)
        signal = level * math.tanh(motor * .74 + cutter + grit) * (0.89 + .11 * math.sin(math.tau * 17 * t))
        frames.extend(struct.pack("<h", int(24000 * signal)))
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory) / "chainsaw.wav"
        with wave.open(str(source), "wb") as sample:
            sample.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            sample.writeframes(frames)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(source), "-c:a", "libvorbis", "-q:a", "4", str(path)],
                       check=True)


def main():
    textures = ROOT / "textures"
    palettes = [
        ("#866943", "#544732", "#d2a56a", "#e8b467"),
        ("#46616a", "#31465a", "#9bafae", "#70d6da"),
        ("#42526a", "#273448", "#aaa2bd", "#e49bf2"),
    ]
    for tier, palette in enumerate(palettes, 1):
        chainsaw(tier, *palette).save(textures / f"luantorio_chainsaw_t{tier}.png")
    chain().save(textures / "luantorio_saw_chain.png")
    mode(False).save(textures / "luantorio_chainsaw_mode_single.png")
    mode(True).save(textures / "luantorio_chainsaw_mode_whole_tree.png")
    sound(ROOT / "sounds/luantorio_chainsaw_work.ogg")


if __name__ == "__main__":
    main()
