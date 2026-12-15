"""Orthographic software renderer for the actual exported node assets."""

from math import ceil, floor

from PIL import Image, ImageDraw

from .export import read_obj
from .geometry import add, cross, dot, mul, unit
from .install import safe_path
from .pattern import rotate
from .texture_atlas import png
from .validation import preview_position

VIEWS = {
    "isometric": (-1.25, 1, -1.65), "front": (0, 0, -1), "rear": (0, 0, 1),
    "left": (-1, 0, 0), "right": (1, 0, 0), "top": (0, 1, 0),
}
OVERLAYS = {"cells", "collisions", "selection", "ports", "segments"}
COLORS = {
    "cells": "#76a6be", "air": "#e8ac63", "ignore": "#90a18e", "origin": "#f4e3a8",
    "collisions": "#ef8b79", "selection": "#88c4dc", "ports": "#fac564",
}
SEGMENTS = ["#9ec2ef", "#e7a97b", "#94caa7", "#c5a6df", "#e0ca82", "#c795a5"]


def corners(bounds):
    return [(x, y, z) for x in (bounds[0], bounds[3]) for y in (bounds[1], bounds[4])
            for z in (bounds[2], bounds[5])]


def project(points, facing):
    towards = unit(facing)
    right = unit(cross(towards, (0, 1, 0) if facing != VIEWS["top"] else (0, 0, 1)))
    up = cross(right, towards)
    return [(dot(p, right), dot(p, up), dot(p, towards)) for p in points]


def overlay_box(draw, vertices, color):
    for corner, a in enumerate(vertices):
        for bit in (1, 2, 4):
            if corner & bit == 0:
                b = vertices[corner | bit]
                draw.line((a[:2], b[:2]), fill=color, width=1)


class Scene:
    def __init__(self, root, manifest, inventory):
        self.manifest = manifest
        self.parts, loaded, self.textures = [], {}, {}
        # A casing alternative is the same occupied cell in the preview.
        seen = set()
        for part in inventory["parts"]:
            offset = tuple(part["offset"])
            if offset in seen:
                continue
            seen.add(offset)
            mesh = part["mesh"]
            if mesh not in loaded:
                loaded[mesh] = read_obj(safe_path(root, mesh)).triangles
            for key in ("texture", "active_texture"):
                path = part.get(key)
                if path and path not in self.textures:
                    with Image.open(safe_path(root, path)) as image:
                        self.textures[path] = image.convert("RGB")
            self.parts.append((part, loaded[mesh]))

    def render(self, view, orientation, size, overlay=(), active=False, explode=False):
        towards = VIEWS[view]
        image = Image.new("RGB", (size, size), "#182128")
        pixels = image.load()
        zbuffer = [float("-inf")] * (size * size)

        def shift(point, origin):
            return add(point, mul(origin, .28)) if explode else point

        def transform(part, pos):
            return shift(preview_position(pos, part, orientation), rotate(part["offset"], orientation))

        pattern = self.manifest.pattern
        subject = []
        for offset in (*pattern.members, *pattern.air, *pattern.ignored):
            point = rotate(offset, orientation)
            subject.extend(add(shift(point, point), c) for c in corners((-.5, -.5, -.5, .5, .5, .5)))
        in_camera = project(subject, towards)
        lo_x, hi_x = min(p[0] for p in in_camera), max(p[0] for p in in_camera)
        lo_y, hi_y = min(p[1] for p in in_camera), max(p[1] for p in in_camera)
        scale = .78 * size / max(hi_x - lo_x, hi_y - lo_y)

        def screen(points):
            return [(size / 2 + (x - (lo_x + hi_x) / 2) * scale,
                     size / 2 - (y - (lo_y + hi_y) / 2) * scale, z)
                    for x, y, z in project(points, towards)]

        light_direction = unit((-.43, .85, -.6))
        for part, triangles in self.parts:
            texture = self.textures[part.get("active_texture", part["texture"]) if active else part["texture"]]
            texels = texture.load()
            width, height = texture.size
            for triangle in triangles:
                world = [transform(part, v.pos) for v in triangle.corners]
                a, b, c = screen(world)
                det = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
                # These camera axes use right × up pointing away from the viewer.
                # Pillow flips Y, so an outward face has a positive screen determinant.
                if det <= 1e-8:
                    continue
                normals = [rotate(v.normal, orientation + part["rotation_offset"]) for v in triangle.corners]
                light = min(1.0, .66 + .34 * max(0, sum(dot(n, light_direction) for n in normals) / 3))
                uv = [v.uv for v in triangle.corners]
                du1, du2 = uv[1][0] - uv[0][0], uv[2][0] - uv[0][0]
                dv1, dv2 = uv[1][1] - uv[0][1], uv[2][1] - uv[0][1]
                for y in range(max(0, floor(min(a[1], b[1], c[1]))), min(size, ceil(max(a[1], b[1], c[1])))):
                    dy = y + .5 - a[1]
                    for x in range(max(0, floor(min(a[0], b[0], c[0]))), min(size, ceil(max(a[0], b[0], c[0])))):
                        dx = x + .5 - a[0]
                        f = (dx * (c[1] - a[1]) - dy * (c[0] - a[0])) / det
                        g = ((b[0] - a[0]) * dy - (b[1] - a[1]) * dx) / det
                        if min(f, g, 1 - f - g) < -1e-8:
                            continue
                        depth = a[2] + f * (b[2] - a[2]) + g * (c[2] - a[2])
                        p = y * size + x
                        if depth <= zbuffer[p]:
                            continue
                        zbuffer[p] = depth
                        u, v = uv[0][0] + f * du1 + g * du2, uv[0][1] + f * dv1 + g * dv2
                        color = texels[min(width - 1, max(0, int(u * width))),
                                       min(height - 1, max(0, int((1 - v) * height)))]
                        pixels[x, y] = tuple(int(channel * light) for channel in color)

        draw = ImageDraw.Draw(image)
        legend = []
        if "cells" in overlay or "segments" in overlay:
            for index, offset in enumerate((*pattern.members, *pattern.air, *pattern.ignored)):
                center = rotate(offset, orientation)
                vertices = screen([add(shift(center, center), v) for v in corners((-.5, -.5, -.5, .5, .5, .5))])
                color = (COLORS["air"] if offset in pattern.air else COLORS["ignore"] if offset in pattern.ignored
                         else SEGMENTS[index % len(SEGMENTS)] if "segments" in overlay else COLORS["cells"])
                overlay_box(draw, vertices, color)
            cp = screen([(0, 0, 0)])[0]
            draw.ellipse((cp[0] - 4, cp[1] - 4, cp[0] + 4, cp[1] + 4), fill=COLORS["origin"])
            legend += [("Members", COLORS["cells"]), ("Air", COLORS["air"]), ("Ignored", COLORS["ignore"]),
                       ("Controller origin", COLORS["origin"])]
        for overlay_name, part_key in (("collisions", "collision"), ("selection", "selection")):
            if overlay_name in overlay:
                for part, _ in self.parts:
                    for region in part[part_key]:
                        overlay_box(draw, screen([transform(part, p) for p in corners(region)]), COLORS[overlay_name])
                legend.append(("Collision" if part_key == "collision" else "Selection", COLORS[overlay_name]))
        if "ports" in overlay:
            for offset, cell in pattern.members.items():
                if not cell.port:
                    continue
                direction = rotate(cell.direction, orientation)
                center = shift(rotate(offset, orientation), rotate(offset, orientation))
                a, b = screen([add(center, mul(direction, .25)), add(center, mul(direction, .95))])
                draw.line((a[:2], b[:2]), fill=COLORS["ports"], width=3)
                vx, vy = a[0] - b[0], a[1] - b[1]
                span = (vx * vx + vy * vy) ** .5
                if span > 3:
                    vx, vy = 9 * vx / span, 9 * vy / span
                    draw.polygon([b[:2], (b[0] + vx + vy * .5, b[1] + vy - vx * .5),
                                  (b[0] + vx - vy * .5, b[1] + vy + vx * .5)], fill=COLORS["ports"])
                else:
                    draw.ellipse((b[0] - 3, b[1] - 3, b[0] + 3, b[1] + 3), outline=COLORS["ports"], width=2)
                draw.text((b[0] + 5, b[1] + 4), cell.port["port_id"], fill=COLORS["ports"],
                          stroke_width=2, stroke_fill="#182128")
            legend.append(("External ports", COLORS["ports"]))
        heading = f'{self.manifest.id.replace("_", " ")}  /  {view}  /  facedir {orientation}'
        draw.text((14, 14), heading + ("  /  active" if active else ""), fill="#d9e3eb")
        offset_x = 14
        for name, color in legend:
            if offset_x + draw.textlength(name) + 22 > size:
                break
            draw.rectangle((offset_x, size - 22, offset_x + 6, size - 16), fill=color)
            draw.text((offset_x + 10, size - 26), name, fill="#d9e3eb")
            offset_x += 20 + draw.textlength(name)
        return png(image)
