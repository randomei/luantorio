"""Build the moving locomotive and original inventory art.

From the mod root: python -m tools.generate_biofuel_locomotive
Use --check to compare existing assets and --preview-dir to render the OBJ.
"""

import argparse
from io import BytesIO
from pathlib import Path
from types import SimpleNamespace

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from tools.multiblock_modeler.export import export_obj, read_obj
from tools.multiblock_modeler.geometry import Model, fan
from tools.multiblock_modeler.mesh_splitter import Triangle
from tools.multiblock_modeler.preview import Scene, VIEWS
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder
from tools.multiblock_modeler.texture_atlas import Atlas, png

ROOT = Path(__file__).resolve().parents[1]
ENTITY_UNITS_PER_NODE = 10
MESH = "models/luantorio_biofuel_locomotive.obj"
TEXTURE = "textures/luantorio_biofuel_locomotive.png"
LOCOMOTIVE_ICON = "textures/luantorio_biofuel_locomotive_item.png"
ENGINE_ICON = "textures/luantorio_ethanol_engine.png"
BODY = (-.36, -.21, -.45, .36, .21, .45)
STOCK_HALF_WIDTH, STOCK_HALF_LENGTH, STOCK_ROOF = .453, .47, .385
DECK_Y = -.057
DECK = (-STOCK_HALF_WIDTH, -.069, -STOCK_HALF_LENGTH, STOCK_HALF_WIDTH, -.035, STOCK_HALF_LENGTH)
ENGINE = (-.420, DECK_Y, -.452, .420, .384, .452)
EXHAUST = (-.248, .384, -.275, -.157, .425, -.198)
BODY_BOXES = [BODY, DECK, ENGINE, EXHAUST]
WHEEL_Y, AXLE_Z, WHEEL_RADIUS = -.205, .40, .100
WHEEL = (-.36, -.100, -.100, .36, .100, .100)
COUPLER_Y = -.087


def surfaces():
    return {
        "olive": {"color": "#51744d", "accent": "#94a864", "details": ["edges"]},
        "olive_edge": {"color": "#748950", "accent": "#acb579", "details": []},
        "grille": {"color": "#39474c", "accent": "#a4a994", "details": ["grate"]},
        "marker": {"color": "#9b4535", "accent": "#fa7f52", "details": ["lamp"]},
        "headlight": {"color": "#c89c46", "accent": "#fff0a5", "details": ["lamp"]},
        "cap": {"color": "#437d76", "accent": "#7ac1a3", "details": ["bands"]},
        "tyre": {"color": "#434c50", "accent": "#6e7979", "details": []},
    }


def fit_superstructure(model, base_y, top_y, width_scale, length_scale):
    height_scale = (top_y - base_y) / (model.bounds[4] - base_y)
    return (model.translated((0, -base_y, 0))
            .scaled((width_scale, height_scale, length_scale)).translated((0, base_y, 0)))


def build_model():
    model = Model()
    # The low bed leaves the outboard wheel faces visible below the side skirts.
    beveled_box(model, (-.355, -.155, -.414, .355, DECK_Y, .414), "dark_steel", .012, edge="steel")
    beveled_box(model, DECK, "dark_steel", .025, edge="steel")
    upper = Model()
    beveled_box(upper, (-.260, DECK_Y, -.321, .260, .112, .321), "olive", .024, edge="olive_edge")
    beveled_box(upper, (-.225, .108, -.263, .225, .158, .235), "olive", .016, edge="olive_edge")
    box(upper, (-.191, -.027, .319, .191, .078, .329), "grille", collision=False)
    box(upper, (-.172, -.027, -.329, .172, .075, -.319), "grille", collision=False)
    # Angled ends mark the two coupler points. A red marker distinguishes the rear.
    for side in (-1, 1):
        z_inner, z_outer = sorted((side * .409, side * .439))
        box(model, (-.320, -.126, z_inner, .320, -.064, z_outer), "hazard", collision=False)
        z_inner, z_outer = sorted((side * .435, side * .450))
        box(model, (-.047, COUPLER_Y - .024, z_inner, .047, COUPLER_Y + .024, z_outer),
            "dark_steel", collision=False)
        z_inner, z_outer = sorted((side * .329, side * .352))
        for x in (-.215, .215):
            box(upper, (x - .033, .018, z_inner, x + .033, .062, z_outer),
                "headlight" if side == 1 else "marker", collision=False)
    for side in (-1, 1):
        a, b = sorted((side * .257, side * .276))
        box(upper, (a, -.008, -.208, b, .077, .081), "grille", collision=False)
        for z in (-.182, -.116, -.050, .016, .082, .148, .214):
            a, b = sorted((side * .352, side * .360))
            box(model, (a, -.087, z - .012, b, -.073, z + .012), "steel", collision=False)
    # Exhaust stack and raised filler cap, both tucked onto the top cover.
    cylinder(upper, 1, .155, .196, (-.185, -.133), .026, "dark_steel", n=8,
             end="dark_steel", collision=False)
    cylinder(upper, 1, .194, .210, (-.185, -.133), .032, "steel", n=8,
             bore=.016, collision=False)
    cylinder(upper, 1, .153, .185, (.135, .139), .045, "cap", n=12, end="brass", collision=False)
    # This profile's body origin is .04 nodes lower than the other vehicles.
    model.combine(fit_superstructure(upper, DECK_Y, STOCK_ROOF + .04, 1.52, 1.28))
    for z in (-AXLE_Z, AXLE_Z):
        cylinder(model, 0, -.278, .278, (WHEEL_Y, z), .033, "dark_steel", n=8,
                 end="steel", collision=False)
        for side in (-1, 1):
            first, last = sorted((side * .267, side * .345))
            cylinder(model, 0, first, last, (WHEEL_Y, z), WHEEL_RADIUS, "tyre",
                     n=16, end="dark_steel", collision=False)
            first, last = sorted((side * .343, side * .360))
            cylinder(model, 0, first, last, (WHEEL_Y, z), .053, "steel", n=12,
                     end="steel", collision=False)
    return model


def engine_icon():
    sprite = Image.new("RGBA", (32, 32))
    draw = ImageDraw.Draw(sprite)
    outline = "#232c29"
    draw.polygon(((2, 20), (5, 17), (5, 10), (9, 8), (9, 5), (17, 5), (18, 8),
                  (23, 8), (25, 10), (27, 10), (29, 13), (29, 23), (25, 27),
                  (17, 28), (8, 28), (4, 25), (2, 25)), fill=outline)
    draw.polygon(((4, 20), (9, 18), (18, 18), (23, 21), (23, 25), (8, 27), (4, 24)),
                 fill="#515d62")
    draw.polygon(((7, 11), (11, 8), (21, 8), (27, 12), (25, 17), (17, 20), (7, 17)),
                 fill="#9caf77")
    draw.polygon(((7, 12), (17, 14), (17, 23), (8, 21), (7, 18)), fill="#627949")
    draw.polygon(((17, 14), (26, 11), (27, 14), (27, 22), (24, 25), (17, 23)), fill="#486348")
    draw.line(((8, 12), (16, 14), (25, 11)), fill="#b2be87")
    draw.line((8, 22, 16, 24), fill="#829093")
    draw.line((9, 16, 14, 17), fill="#3a523b")
    draw.line((9, 18, 14, 19), fill="#3a523b")
    draw.rectangle((10, 5, 16, 7), fill="#838e89", outline=outline)
    draw.line((11, 6, 15, 6), fill="#aeb9a3")
    draw.rectangle((6, 10, 9, 16), fill="#8e682f", outline=outline)
    draw.line((7, 11, 7, 15), fill="#e2ac59")
    draw.ellipse((17, 14, 27, 24), fill="#364249", outline=outline)
    draw.ellipse((19, 16, 25, 22), fill="#9fa9a2", outline="#526769")
    draw.ellipse((21, 18, 23, 20), fill="#485b58")
    draw.point((22, 18), fill="#cfcd9f")
    draw.point((24, 10), fill="#d5b474")
    draw.point((25, 21), fill="#d5b474")
    return sprite


def scene(root):
    # Reuse the toolkit's actual exported OBJ reader and orthographic rasterizer.
    pattern = SimpleNamespace(members={(0, 0, 0): {}}, air=[], ignored=[])
    part = {"offset": [0, 0, 0], "rotation_offset": 0, "mesh": MESH, "texture": TEXTURE,
            "collision": [*BODY_BOXES, *wheel_boxes()], "selection": BODY_BOXES}
    return Scene(root, SimpleNamespace(pattern=pattern, id="biofuel_locomotive"), {"parts": [part]})


def wheel_boxes():
    return [(WHEEL[0], WHEEL[1] + WHEEL_Y, WHEEL[2] + z,
             WHEEL[3], WHEEL[4] + WHEEL_Y, WHEEL[5] + z) for z in (-AXLE_Z, AXLE_Z)]


def locomotive_icon(preview):
    rendered = Image.open(BytesIO(preview.render("isometric", 2, 320))).crop((0, 34, 320, 320))
    diff = ImageChops.difference(rendered, Image.new("RGB", rendered.size, "#182128"))
    rendered.putalpha(diff.convert("L").point(lambda x: 255 if x else 0))
    rendered = rendered.crop(rendered.getbbox())
    rendered.thumbnail((29, 27), Image.Resampling.NEAREST)
    icon = Image.new("RGBA", (32, 32))
    offset = ((32 - rendered.width) // 2, (32 - rendered.height) // 2)
    icon.paste(rendered, offset)
    alpha = icon.getchannel("A").filter(ImageFilter.MaxFilter(3))
    outline = Image.new("RGBA", icon.size, "#202b2b")
    outline.putalpha(alpha)
    return Image.alpha_composite(outline, icon)


def verify(root):
    actual = read_obj(root / MESH)
    if actual.duplicates:
        raise ValueError(f"{actual.duplicates} duplicate exported triangles")
    all_boxes = [*BODY_BOXES, *wheel_boxes()]
    for triangle in actual.triangles:
        for corner in triangle.corners:
            if not any(all(lo - .00002 <= p <= hi + .00002
                           for p, lo, hi in zip(corner.pos, limits, limits[3:])) for limits in all_boxes):
                raise ValueError(f"{triangle.source} vertex outside verified production bounds {corner.pos}")
    for relative in (LOCOMOTIVE_ICON, ENGINE_ICON):
        with Image.open(root / relative) as icon:
            if icon.mode != "RGBA" or icon.size != (32, 32) or icon.getchannel("A").getextrema() != (0, 255):
                raise ValueError(f"invalid inventory sprite {relative}")
    print(f"Asset validation passed. {len(actual.triangles)} triangles within body and axle bounds, "
          "32×32 RGBA inventory sprites")


def scale_obj(data, factor):
    # Entity OBJs use engine coordinates. The toolkit reads node-local
    # coordinates, so decode the exported file before checking it.
    lines = []
    for line in data.decode().splitlines():
        if line.startswith("v "):
            line = "v " + " ".join(f"{float(value) * factor:.6g}" for value in line.split()[1:])
        lines.append(line)
    return ("\n".join(lines) + "\n").encode()


def build(root):
    for directory in ("models", "textures"):
        (root / directory).mkdir(exist_ok=True, parents=True)
    model = build_model()
    atlas = Atlas({"atlas_size": 128, "tile_size": 24, "padding": 2}, surfaces(),
                  {face.material for face in model.faces})
    triangles = [Triangle(corners, face.material, face.source)
                 for face in model.faces for corners in fan(face.corners)]
    (root / MESH).write_bytes(export_obj(triangles, (0, 0, 0), 0, atlas,
            "# Generated by python -m tools.generate_biofuel_locomotive\n# Entity units: 10 per node"))
    (root / TEXTURE).write_bytes(png(atlas.render()))
    (root / LOCOMOTIVE_ICON).write_bytes(png(locomotive_icon(scene(root))))
    (root / ENGINE_ICON).write_bytes(png(engine_icon()))


def main():
    from tempfile import TemporaryDirectory

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare a clean build with the installed assets")
    parser.add_argument("--preview-dir", type=Path, help="render the exported mesh into a disposable directory")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="luantorio-locomotive-assets-") as temp:
        stage = Path(temp)
        build(stage)
        assets = {path: (stage / path).read_bytes() for path in (MESH, TEXTURE, LOCOMOTIVE_ICON, ENGINE_ICON)}
        assets[MESH] = scale_obj(assets[MESH], ENTITY_UNITS_PER_NODE)
        (stage / MESH).write_bytes(scale_obj(assets[MESH], 1 / ENTITY_UNITS_PER_NODE))
        verify(stage)
        for relative, asset in assets.items():
            if args.check:
                if (ROOT / relative).read_bytes() != asset:
                    raise SystemExit(f"asset differs from generated output {relative}")
            else:
                (ROOT / relative).write_bytes(asset)
        if args.preview_dir:
            args.preview_dir.mkdir(exist_ok=True, parents=True)
            preview = scene(stage)
            for view in VIEWS:
                (args.preview_dir / f"{view}.png").write_bytes(preview.render(view, 0, 320))
            for yaw in range(4):
                (args.preview_dir / f"isometric-bounds-{yaw}.png").write_bytes(
                    preview.render("isometric", yaw, 320, overlay={"collisions", "selection"}))


if __name__ == "__main__":
    main()
