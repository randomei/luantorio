"""Keep the universal connector pixels and replace their casing background."""

import argparse
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageChops


TEXTURES = Path(__file__).resolve().parents[1] / "textures"
PORTS = {
    "coal_input": "item_input_port",
    "coke_output": "item_output_port",
    "creosote_output": "fluid_output_port",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare assets with a fresh render")
    args = parser.parse_args()
    industrial = Image.open(TEXTURES / "luantorio_industrial_casing.png").convert("RGBA")
    refractory = Image.open(TEXTURES / "luantorio_refractory_casing.png").convert("RGBA")
    if industrial.size != refractory.size:
        raise ValueError("Port and casing art must share one pixel scale")
    for role, name in PORTS.items():
        port = Image.open(TEXTURES / f"luantorio_{name}.png")
        if port.size != industrial.size:
            raise ValueError(f"{name} does not match the casing resolution")
        rgba = port.convert("RGBA")
        red, green, blue, alpha = ImageChops.difference(industrial, rgba).split()
        mask = ImageChops.lighter(ImageChops.lighter(red, green), ImageChops.lighter(blue, alpha))
        mask = mask.point(lambda value: 255 if value else 0)
        if not mask.getbbox() or mask.getbbox() == (0, 0, *industrial.size):
            raise ValueError(f"{name} no longer shares the Industrial Casing background")
        result = Image.composite(rgba, refractory, mask).convert(port.mode)
        buffer = BytesIO()
        result.save(buffer, format="PNG")
        target = TEXTURES / f"luantorio_coke_oven_{role}.png"
        if args.check:
            if target.read_bytes() != buffer.getvalue():
                raise SystemExit(f"Out-of-date Coke Oven port asset: {target}")
        else:
            target.write_bytes(buffer.getvalue())


if __name__ == "__main__":
    main()
