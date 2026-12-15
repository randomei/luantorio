"""Pack the animated left halves of drill renders into three two-row atlases.

python tools/pack_drill_spin.py /path/to/blender/spin/renders
"""
import sys
from pathlib import Path

from PIL import Image

root = Path(__file__).resolve().parents[1]
frames = Path(sys.argv[1])
for tier in (1, 2, 3):
    prefix = f"luantorio_drill_t{tier}"
    sheet = Image.new("RGBA", (256 * 3, 512 * 2))
    for frame in range(6):
        with Image.open(frames / f"{prefix}_spin{frame}.png") as image:
            if image.mode != "RGBA" or image.size != (512, 512):
                raise ValueError(f"{prefix} frame {frame} must be 512×512 RGBA")
            sheet.paste(image.crop((0, 0, 256, 512)), (256 * (frame % 3), 512 * (frame // 3)))
    sheet.save(root / "textures" / f"{prefix}_spin.png", optimize=True)
