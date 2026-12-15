"""Generate drill tunnel cards and the compact HUD's cross-section cells."""

from pathlib import Path

from PIL import Image, ImageDraw


TEXTURES = Path(__file__).resolve().parents[1] / "textures"
ACCENT = "#efb954"

for direction, primary_row, rise in (("horizontal", 1, 0), ("up", 2, -8), ("down", 0, 8)):
    for width in (2, 3):
        image = Image.new("RGBA", (90, 34))
        draw = ImageDraw.Draw(image)
        for row in range(3):
            for column in range(width):
                x, y = 12 + column * 9, 4 + row * 9
                target = row == primary_row and column == width - 2
                draw.rectangle((x, y, x + 7, y + 7), fill=ACCENT if target else "#869ca0", outline="#17272c")
                draw.line((x + 1, y + 1, x + 6, y + 1), fill="#ffe1a0" if target else "#b8c6ca")
        route = (43, 19, 53, 19 + rise)
        draw.line(route, fill=ACCENT, width=2)
        draw.polygon(((57, 19 + rise), (51, 15 + rise), (51, 23 + rise)), fill=ACCENT)
        draw.text((64, 13), f"{width}x3", fill="#e1e9e9")
        image.save(TEXTURES / f"luantorio_drill_mode_tunnel_{direction}_t{width}.png")

for name, fill, border in (
    ("clear", "#49865c", "#a4dbad"),
    ("blocked", "#813c3d", "#e69083"),
    ("short", "#8c6827", "#f4ce79"),
    ("empty", "#2b373d", "#68767e"),
):
    image = Image.new("RGBA", (18, 18))
    draw = ImageDraw.Draw(image)
    draw.rectangle((1, 1, 16, 16), fill=fill, outline=border)
    image.save(TEXTURES / f"luantorio_drill_preview_{name}.png")

image = Image.new("RGBA", (18, 18))
draw = ImageDraw.Draw(image)
draw.rectangle((0, 0, 17, 17), outline="#f7e6bd")
draw.line((6, 8, 11, 8), fill="#f7e6bd")
draw.line((8, 6, 8, 11), fill="#f7e6bd")
image.save(TEXTURES / "luantorio_drill_preview_target.png")
