"""Generate a standalone Railway Station mesh, atlas and inventory icon."""

import argparse
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from PIL import Image, ImageChops, ImageFilter

from tools.multiblock_modeler.export import export_obj, read_obj
from tools.multiblock_modeler.geometry import Model, fan
from tools.multiblock_modeler.mesh_splitter import Triangle
from tools.multiblock_modeler.preview import Scene, VIEWS
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder
from tools.multiblock_modeler.texture_atlas import Atlas, png

ROOT = Path(__file__).resolve().parents[1]
COLLISION = (-.47, -.5, -.47, .47, .45, .47)
SELECTION = (-.48, -.5, -.49, .48, .46, .49)
SURFACES = {
    "coal": {"color": "#2a292c", "accent": "#545854", "details": ["grate"]},
    "rail_red": {"color": "#80493b", "accent": "#c28965", "details": ["edges"]},
    "iron_face": {"color": "#59716b", "accent": "#839e8d", "details": ["edges"]},
}


def build_model():
    m = Model()
    beveled_box(m, (-.47, -.5, -.44, .47, -.39, .44), "iron", .025, edge="iron_face")
    beveled_box(m, (-.39, -.39, -.35, .39, -.12, .39), "dark_steel", .025, edge="iron")
    # Open, rear-fed bunker, supported by iron uprights and a deep apron.
    box(m, (-.395, -.12, -.16, .395, .06, .38), "iron")
    for x in (-.406, .347):
        beveled_box(m, (x, .045, -.16, x + .059, .35, .405), "iron_face", .012, edge="iron")
        box(m, (x, -.389, .26, x + .06, .045, .365), "iron_face")
    beveled_box(m, (-.393, .047, -.172, .393, .373, -.095), "iron_face", .015, edge="iron")
    box(m, (-.347, .052, -.095, .347, .19, .407), "coal")
    for x, y, z, width in [(-.25, .234, .096, .075), (-.10, .267, .034, .096),
                            (.08, .231, .123, .085), (.23, .216, .286, .074),
                            (-.19, .205, .308, .084), (.04, .242, .31, .052)]:
        beveled_box(m, (x - width, .152, z - .065, x + width, y, z + .065), "coal", .018)
    # The yellow rear sill and two cheeks align a belt with the bunker.
    beveled_box(m, (-.4, -.015, .38, .4, .078, .47), "hazard", .012, edge="iron")
    for x in (-.41, .322):
        beveled_box(m, (x, .076, .363, x + .088, .31, .467), "dark_steel", .014, edge="iron_face")
    box(m, (-.31, .077, .38, .315, .093, .458), "dark_steel")
    # The front gearbox turns a transverse metering shaft beside the control panel.
    beveled_box(m, (-.378, -.355, -.437, -.042, .146, -.162), "iron_face", .022, edge="iron")
    box(m, (-.334, -.02, -.456, -.085, .097, -.436), "panel")
    for x, material in [(-.289, "indicator_on"), (-.227, "brass"), (-.165, "rail_red")]:
        cylinder(m, 2, -.47, -.455, (x, .032), .019, material, n=8)
    beveled_box(m, (-.33, -.29, -.452, -.093, -.099, -.435), "rail_red", .006, edge="iron")
    for y in (-.252, -.207, -.162):
        box(m, (-.302, y, -.46, -.123, y + .021, -.451), "dark_steel")
    beveled_box(m, (.015, -.325, -.402, .347, -.018, -.16), "dark_steel", .025, edge="iron")
    box(m, (.053, -.285, -.441, .306, -.153, -.397), "black")
    box(m, (.025, -.317, -.47, .335, -.285, -.402), "hazard")
    cylinder(m, 0, .312, .453, (-.084, -.262), .085, "iron_face", end="brass")
    cylinder(m, 0, .452, .47, (-.084, -.262), .034, "dark_steel", n=8, end="brass")
    # Rail-facing guard above the chute and a shallow external service lever.
    beveled_box(m, (.026, .016, -.436, .361, .074, -.17), "iron_face", .012, edge="iron")
    box(m, (.352, -.08, -.334, .43, .146, -.306), "iron")
    cylinder(m, 0, .414, .469, (.146, -.32), .035, "rail_red", n=10)
    return m


def build_t2():
    m = Model()
    beveled_box(m, (-.47, -.5, -.46, .47, -.40, .46), "iron", .025, edge="iron_face")
    # Keep the rear conveyor throat open and put the coal compartment on
    # the left, sharing the frame with the enclosed tank on the right.
    beveled_box(m, (-.40, -.40, -.34, .04, -.12, .44), "dark_steel", .025)
    box(m, (-.405, -.135, -.29, .045, -.07, .42), "iron")
    for x in (-.406, -.012):
        beveled_box(m, (x, -.075, -.28, x + .057, .18, .425), "iron_face", .010, edge="iron")
    beveled_box(m, (-.349, -.066, -.30, -.011, .20, -.24), "iron", .016, edge="iron_face")
    box(m, (-.349, -.077, .38, -.012, -.018, .465), "hazard")
    for x, z, width, height in [(-.28, -.16, .055, .05), (-.18, -.03, .065, .04),
                                 (-.09, .11, .049, .06), (-.256, .19, .070, .075),
                                 (-.16, .30, .055, .025)]:
        beveled_box(m, (x - width, -.07, z - .061, x + width, height, z + .061),
                    "coal", .014)
    for x in (-.445, .404):
        for z in (-.41, .35):
            beveled_box(m, (x, -.40, z, x + .050, .32, z + .057), "iron_face", .009, edge="iron")
    box(m, (-.44, .269, .346, .455, .325, .406), "iron_face")
    box(m, (-.443, .251, -.372, -.397, .318, .35), "iron_face")
    box(m, (.402, .275, -.362, .455, .322, .35), "iron_face")
    beveled_box(m, (-.39, -.36, -.432, -.03, -.067, -.298), "iron_face", .017, edge="iron")
    box(m, (-.35, -.30, -.449, -.075, -.126, -.431), "panel")
    box(m, (-.151, -.239, -.461, -.099, -.181, -.449), "amber")
    for y in (-.258, -.221, -.184):
        box(m, (-.313, y, -.458, -.185, y + .019, -.449), "black")
    box(m, (-.39, -.094, -.466, -.029, -.037, -.423), "hazard")
    # Cylinder centers are in Z,X order on the vertical axis.
    center = (-.032, .228)
    cylinder(m, 1, -.396, .285, center, .195, "dark_steel", n=10, end="steel")
    cylinder(m, 1, .285, .372, center, .195, "dark_steel", n=10, end_radius=.151)
    cylinder(m, 1, .372, .420, center, .152, "dark_steel", n=10, end="steel")
    for y in (-.268, .205):
        cylinder(m, 1, y, y + .055, center, .203, "steel", n=10, end="iron")
        box(m, (.375, y - .007, -.16, .422, y + .061, -.084), "iron")
    beveled_box(m, (.171, -.216, -.255, .275, .156, -.202), "iron", .011, edge="steel")
    box(m, (.195, -.187, -.266, .251, .127, -.254), "black")
    box(m, (.207, -.170, -.272, .239, .046, -.265), "amber")
    # Recessed bore on local +X, aligned with the centre of the adjacent pipe.
    box(m, (.383, -.139, -.143, .415, .139, .143), "iron")
    cylinder(m, 0, .413, .449, (0, 0), .112, "iron_face", n=10, bore=.062)
    cylinder(m, 0, .446, .50, (0, 0), .120, "brass", n=10, bore=.070)
    return m


def inventory_icon(scene, yaw=0):
    rendered = Image.open(BytesIO(scene.render("isometric", yaw, 320)))
    mask = ImageChops.difference(rendered, Image.new("RGB", rendered.size, "#182128"))
    rendered.putalpha(mask.convert("L").point(lambda value: 255 if value else 0))
    rendered = rendered.crop(rendered.getbbox())
    rendered.thumbnail((29, 29), Image.Resampling.NEAREST)
    icon = Image.new("RGBA", (32, 32))
    icon.paste(rendered, ((32 - rendered.width) // 2, (32 - rendered.height) // 2))
    outline = Image.new("RGBA", icon.size, "#202b2b")
    outline.putalpha(icon.getchannel("A").filter(ImageFilter.MaxFilter(3)))
    return Image.alpha_composite(outline, icon)


def stage(output, tier):
    name = f"luantorio_railway_station_t{tier}"
    mesh_path, texture_path, icon_path = f"models/{name}.obj", f"textures/{name}.png", f"textures/{name}_item.png"
    model = build_t2() if tier == 2 else build_model()
    surfaces = SURFACES | {"amber": {"color": "#a65f21", "accent": "#ecb450", "details": ["edges"]}}
    atlas = Atlas({"atlas_size": 128, "tile_size": 24, "padding": 2}, surfaces,
                  {face.material for face in model.faces})
    triangles = [Triangle(corners, face.material, face.source)
                 for face in model.faces for corners in fan(face.corners)]
    mesh = export_obj(triangles, (0, 0, 0), 0, atlas, "# Generated by python -m tools.generate_railway_station")
    texture = png(atlas.render())
    for path, data in [(mesh_path, mesh), (texture_path, texture)]:
        (output / path).parent.mkdir(exist_ok=True)
        (output / path).write_bytes(data)
    decoded = read_obj(output / mesh_path)
    collision = COLLISION if tier == 1 else (*COLLISION[:3], .50, *COLLISION[4:])
    selection = SELECTION if tier == 1 else (*SELECTION[:3], .50, *SELECTION[4:])
    if decoded.duplicates:
        raise ValueError(f"{decoded.duplicates} duplicate exported triangles")
    for triangle in decoded.triangles:
        for corner in triangle.corners:
            if not all(lo - .00002 <= value <= hi + .00002
                       for value, lo, hi in zip(corner.pos, collision, collision[3:])):
                raise ValueError(f"station vertex outside its collision bounds {corner.pos}")
    pattern = SimpleNamespace(members={(0, 0, 0): {}}, air=[], ignored=[])
    part = {"offset": (0, 0, 0), "rotation_offset": 0, "mesh": mesh_path, "texture": texture_path,
            "collision": [collision], "selection": [selection]}
    scene = Scene(output, SimpleNamespace(pattern=pattern, id=name), {"parts": [part]})
    icon = inventory_icon(scene, int(tier == 2))
    assert icon.size == (32, 32) and icon.getchannel("A").getextrema() == (0, 255)
    print(f"Validated {len(decoded.triangles)} triangles inside one node and the 32×32 inventory icon.")
    return {mesh_path: mesh, texture_path: texture, icon_path: png(icon)}, scene


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare generated assets with installed files")
    parser.add_argument("--tier", type=int, choices=(1, 2), default=1)
    parser.add_argument("--output", type=Path, default=ROOT)
    parser.add_argument("--preview-dir", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="luantorio-station-") as temp:
        assets, scene = stage(Path(temp), args.tier)
        if args.preview_dir:
            args.preview_dir.mkdir(exist_ok=True, parents=True)
            for view in VIEWS:
                (args.preview_dir / f"{view}.png").write_bytes(scene.render(view, 0, 320))
            for yaw in range(4):
                (args.preview_dir / f"bounds-{yaw}.png").write_bytes(scene.render(
                    "isometric", yaw, 320, overlay={"cells", "collisions", "selection"}))
            if args.tier == 2:
                (args.preview_dir / "front-right.png").write_bytes(scene.render("isometric", 1, 480))
        for relative, asset in assets.items():
            path = args.output / relative
            if args.check:
                if path.read_bytes() != asset:
                    raise SystemExit(f"asset differs from generated output {relative}")
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(asset)


if __name__ == "__main__":
    main()
