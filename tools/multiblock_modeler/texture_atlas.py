"""Deterministic atlas packing and Luanti OBJ UV conversion."""

from io import BytesIO

from PIL import Image

from . import ModelError
from .materials import painted_tiles, palette


def png(image):
    file = BytesIO()
    image.save(file, format="PNG", optimize=True)
    return file.getvalue()


class Atlas:
    def __init__(self, config, overrides, material_names):
        self.size = config.get("atlas_size", 64)
        self.tile = config.get("tile_size", 16)
        self.padding = config.get("padding", 1)
        self.config = config
        self.materials = palette(overrides)
        columns = self.size // self.tile
        preferred = config.get("material_order")
        if preferred is not None and (not isinstance(preferred, list)
                or not all(isinstance(name, str) for name in preferred)
                or len(preferred) != len(set(preferred))):
            raise ModelError("texture.material_order: expected distinct material identifiers")
        self.names = list(preferred) if preferred is not None else sorted(material_names)
        missing = (set(self.names) | set(material_names)) - set(self.materials)
        if missing:
            raise ModelError(f"unknown atlas materials: {', '.join(sorted(missing))}")
        if set(material_names) - set(self.names):
            raise ModelError("texture.material_order does not include every face material")
        if not 1 <= len(self.names) <= columns * columns:
            raise ModelError(f"atlas needs {len(self.names)} regions, capacity is {columns * columns}")
        inset = self.padding
        self.regions = {name: (i % columns * self.tile + inset, i // columns * self.tile + inset,
                              self.tile - 2 * inset, self.tile - 2 * inset)
                        for i, name in enumerate(self.names)}

    def uv(self, material, uv):
        x, y, width, height = self.regions[material]
        u, v = uv
        return (x + .5 + u * (width - 1)) / self.size, 1 - (y + .5 + v * (height - 1)) / self.size

    def render(self, active=False):
        result = Image.new("RGB", (self.size, self.size))
        for index, name in enumerate(self.names):
            x, y, width, height = self.regions[name]
            tile = painted_tiles(*self.materials[name], index, active, small=width < 16)
            tile = tile.resize((width, height), Image.Resampling.NEAREST)
            result.paste(tile, (x, y))
            # Extrude the nearest edge into the border, including the corners.
            p = self.padding
            for dy in range(-p, height + p):
                for dx in range(-p, width + p):
                    if not (0 <= dx < width and 0 <= dy < height):
                        result.putpixel((x + dx, y + dy), tile.getpixel((min(width - 1, max(0, dx)),
                                                                        min(height - 1, max(0, dy)))))
        return result

    def exports(self):
        idle = self.render()
        outputs = {"atlas": png(idle)}
        if self.config.get("active_variant"):
            outputs["atlas_active"] = png(self.render(active=True))
        front = self.config.get("front_material")
        if front:
            if front not in self.regions:
                raise ModelError(f"texture.front_material {front!r} is missing from the atlas")
            x, y, w, h = self.regions[front]
            size = self.config.get("front_size", 32)
            outputs["front"] = png(idle.crop((x, y, x + w, y + h)).resize((size, size), Image.Resampling.NEAREST))
        return outputs
