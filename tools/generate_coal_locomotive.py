"""Generate or check the Coal Locomotive OBJ, atlas and inventory icon."""

import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from tools.generate_biofuel_locomotive import (
    ENTITY_UNITS_PER_NODE, STOCK_HALF_LENGTH, STOCK_HALF_WIDTH, STOCK_ROOF,
    fit_superstructure, locomotive_icon, scale_obj,
)
from tools.multiblock_modeler.export import export_obj, read_obj
from tools.multiblock_modeler.geometry import Model, fan
from tools.multiblock_modeler.mesh_splitter import Triangle
from tools.multiblock_modeler.preview import Scene, VIEWS
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder
from tools.multiblock_modeler.texture_atlas import Atlas, png

ROOT = Path(__file__).resolve().parents[1]
NAME = "luantorio_coal_locomotive"
MESH = f"models/{NAME}.obj"
TEXTURE = f"textures/{NAME}.png"
ICON = f"textures/{NAME}_item.png"
BODY = (-.36, -.25, -.45, .36, .25, .45)
DECK_Y = -.104
DECK = (-STOCK_HALF_WIDTH, DECK_Y, -STOCK_HALF_LENGTH, STOCK_HALF_WIDTH, -.072, STOCK_HALF_LENGTH)
BOILER = (-.305, DECK_Y, -.458, .305, .32, .458)
CHIMNEY = (-.086, .32, .267, .086, STOCK_ROOF, .414)
BODY_BOXES = [BODY, DECK, BOILER, CHIMNEY]
AXLE_Z, WHEEL_Y, WHEEL_RADIUS = .40, -.245, .10
COUPLER_Y = -.127

SURFACES = {
    "oxide": {"color": "#815044", "accent": "#AC7660", "details": ["edges"]},
    "boiler": {"color": "#43565B", "accent": "#68797B", "details": []},
    "smokebox": {"color": "#343C3F", "accent": "#596368", "details": []},
    "coal": {"color": "#26262B", "accent": "#55545C", "details": []},
    "tyre": {"color": "#545354", "accent": "#798184", "details": []},
    "hub": {"color": "#634843", "accent": "#8D6252", "details": ["bands"]},
}


def build_model():
    model = Model()
    # A squat boiler and smokebox sit ahead of the open coal bunker.
    beveled_box(model, (-.355, -.191, -.420, .355, DECK_Y, .420), "dark_steel", .010, edge="steel")
    beveled_box(model, DECK, "oxide", .027, edge="steel")
    upper = Model()
    cylinder(upper, 2, -.203, .253, (0, .018), .150, "boiler", n=20, end="dark_steel")
    cylinder(upper, 2, .247, .373, (0, .018), .154, "smokebox", n=20, end="dark_steel")
    cylinder(upper, 2, .371, .390, (0, .018), .123, "dark_steel", n=16, end="steel")
    cylinder(upper, 2, .389, .404, (0, .018), .038, "brass", n=12, end="brass")
    for z in (-.175, .099, .273):
        cylinder(upper, 2, z - .008, z + .008, (0, .018), .155, "brass", n=20, end="brass")
    cylinder(upper, 1, .146, .229, (.310, 0), .038, "smokebox", n=12, end="dark_steel")
    cylinder(upper, 1, .224, .250, (.310, 0), .064, "dark_steel", n=16, bore=.028)
    cylinder(upper, 1, .161, .197, (-.040, 0), .047, "brass", n=12, end="brass")

    beveled_box(upper, (-.223, DECK_Y, -.413, .223, .003, -.211), "oxide", .012, edge="steel")
    for side in (-1, 1):
        inner, outer = sorted((side * .202, side * .227))
        box(upper, (inner, .003, -.416, outer, .079, -.199), "oxide")
    for z in (-.416, -.220):
        box(upper, (-.202, .003, z, .202, .077, z + .021), "oxide")
    for x, z, top in ((-.145, -.358, .092), (-.053, -.326, .116),
                      (.047, -.365, .098), (.141, -.286, .102)):
        beveled_box(upper, (x - .046, .003, z - .032, x + .042, top, z + .033), "coal", .018)
    box(upper, (-.200, .003, -.393, .200, .039, -.225), "coal")
    model.combine(fit_superstructure(upper, DECK_Y, STOCK_ROOF, 1.32, 1.10))

    for side in (-1, 1):
        inner, outer = sorted((side * .396, side * .430))
        box(model, (-.312, -.166, inner, .312, -.090, outer), "oxide")
        inner, outer = sorted((side * .426, side * .450))
        box(model, (-.082, COUPLER_Y - .024, inner, .082, COUPLER_Y + .024, outer), "dark_steel")
        for x in (-.219, .219):
            cylinder(model, 2, inner, outer, (x, COUPLER_Y), .028, "steel", n=10, end="dark_steel")

    for z in (-AXLE_Z, AXLE_Z):
        cylinder(model, 0, -.283, .283, (WHEEL_Y, z), .029, "dark_steel", n=10, end="steel")
        for side in (-1, 1):
            inner, outer = sorted((side * .249, side * .329))
            cylinder(model, 0, inner, outer, (WHEEL_Y, z), WHEEL_RADIUS, "tyre", n=20, end="dark_steel")
            inner, outer = sorted((side * .327, side * .348))
            cylinder(model, 0, inner, outer, (WHEEL_Y, z), .078, "hub", n=16, end="hub")
    for side in (-1, 1):
        inner, outer = sorted((side * .348, side * .360))
        rod_inner, rod_outer = sorted((side * .348, side * .357))
        box(model, (rod_inner, -.226, -.413, rod_outer, -.201, .413), "steel")
        for z in (-AXLE_Z, AXLE_Z):
            cylinder(model, 0, inner, outer, (-.214, z), .020, "brass", n=12, end="brass")
    return model


def stage_assets(root):
    model = build_model()
    atlas = Atlas({"atlas_size": 128, "tile_size": 24, "padding": 2}, SURFACES,
                  {face.material for face in model.faces})
    triangles = [Triangle(corners, face.material, face.source)
                 for face in model.faces for corners in fan(face.corners)]
    exported = export_obj(triangles, (0, 0, 0), 0, atlas,
                          "# Generated by python -m tools.generate_coal_locomotive\n# Entity units: 10 per node")
    mesh = scale_obj(exported, ENTITY_UNITS_PER_NODE)
    texture = png(atlas.render())
    for path in (root / MESH, root / TEXTURE):
        path.parent.mkdir(parents=True, exist_ok=True)
    (root / MESH).write_bytes(scale_obj(mesh, 1 / ENTITY_UNITS_PER_NODE))
    (root / TEXTURE).write_bytes(texture)
    wheel_boxes = [(-.36, WHEEL_Y - WHEEL_RADIUS, z - WHEEL_RADIUS, .36, WHEEL_Y + WHEEL_RADIUS, z + WHEEL_RADIUS)
                   for z in (-AXLE_Z, AXLE_Z)]
    bounds = [*BODY_BOXES, *wheel_boxes]
    decoded = read_obj(root / MESH)
    if decoded.duplicates:
        raise ValueError(f"{decoded.duplicates} duplicate exported triangles")
    for triangle in decoded.triangles:
        for corner in triangle.corners:
            if not any(all(lo - .00002 <= p <= hi + .00002
                           for p, lo, hi in zip(corner.pos, limits, limits[3:])) for limits in bounds):
                raise ValueError(f"{triangle.source} vertex outside body and axle bounds {corner.pos}")
    pattern = SimpleNamespace(members={(0, 0, 0): {}}, air=[], ignored=[])
    part = {"offset": [0, 0, 0], "rotation_offset": 0, "mesh": MESH, "texture": TEXTURE,
            "collision": bounds, "selection": BODY_BOXES}
    preview = Scene(root, SimpleNamespace(pattern=pattern, id=NAME), {"parts": [part]})
    icon = locomotive_icon(preview)
    assert icon.size == (32, 32) and icon.getchannel("A").getextrema() == (0, 255)
    print(f"Asset validation passed. {len(decoded.triangles)} triangles inside body and axle bounds.")
    return {MESH: mesh, TEXTURE: texture, ICON: png(icon)}, preview


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare a clean build with the installed assets")
    parser.add_argument("--preview-dir", type=Path, help="render the exported mesh and bounds")
    args = parser.parse_args()
    with TemporaryDirectory(prefix="luantorio-coal-locomotive-") as temp:
        assets, preview = stage_assets(Path(temp))
        for relative, asset in assets.items():
            path = ROOT / relative
            if args.check:
                if path.read_bytes() != asset:
                    raise SystemExit(f"asset differs from generated output {relative}")
            else:
                path.write_bytes(asset)
        if args.preview_dir:
            args.preview_dir.mkdir(exist_ok=True, parents=True)
            for view in VIEWS:
                (args.preview_dir / f"{view}.png").write_bytes(preview.render(view, 0, 384))
            for yaw in range(4):
                (args.preview_dir / f"isometric-bounds-{yaw}.png").write_bytes(
                    preview.render("isometric", yaw, 384, overlay={"collisions", "selection"}))


if __name__ == "__main__":
    main()
