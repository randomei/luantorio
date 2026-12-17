"""Generate and validate production freight and passenger minecart assets."""

import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace

from tools.generate_biofuel_locomotive import (
    ENTITY_UNITS_PER_NODE, STOCK_HALF_LENGTH, STOCK_HALF_WIDTH, STOCK_ROOF, locomotive_icon, scale_obj,
)
from tools.multiblock_modeler.export import export_obj, read_obj
from tools.multiblock_modeler.geometry import Model, fan
from tools.multiblock_modeler.mesh_splitter import Triangle
from tools.multiblock_modeler.preview import Scene
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder
from tools.multiblock_modeler.texture_atlas import Atlas, png

ROOT = Path(__file__).resolve().parents[1]
BODY = (-.36, -.25, -.45, .36, .25, .45)
RIM_Y, RIM_BASE_Y, HOPPER_HALF_WIDTH = .325, .295, .432
FREIGHT_HOPPER = (-STOCK_HALF_WIDTH, .02, -STOCK_HALF_LENGTH, STOCK_HALF_WIDTH, RIM_Y, STOCK_HALF_LENGTH)
PASSENGER_BODY = (-.36, -.22, -.45, .36, .22, .45)
PASSENGER_WALLS = (-STOCK_HALF_WIDTH, -.105, -.442, STOCK_HALF_WIDTH, RIM_Y, .499)
PASSENGER_BACKREST = (-.265, RIM_Y, -.37, .265, STOCK_ROOF, -.318)
AXLE_Z, WHEEL_Y, WHEEL_RADIUS = .40, -.245, .10
COUPLER_Y = -.127

PALETTES = {
    1: {"hull": ("#66574F", "#89756A"), "lining": ("#554A45", "#746359"),
        "rim": ("#887163", "#B59B81"), "rib": ("#585052", "#846F65")},
    2: {"hull": ("#3C5964", "#678D96"), "lining": ("#334955", "#59737E"),
        "rim": ("#58747F", "#9CB1B1"), "rib": ("#77664B", "#AB9465")},
}
PASSENGER_PALETTE = {
    "hull": ("#455854", "#7A8A76"),
    "rib": ("#795F40", "#C29A58"),
    "rim": ("#546862", "#899E87"),
    "deck": ("#605042", "#A58463"),
    "cushion": ("#8E3F32", "#BE6A4D"),
    "cushion_seam": ("#522C29", "#985446"),
    "footplate": ("#363A3F", "#6F7978"),
    "cleat": ("#6C736C", "#A8AE97"),
}


def ring(x, y, rear, front=None):
    if front is None:
        front = rear
    return [(-x, y, -rear), (x, y, -rear), (x, y, front), (-x, y, front)]


def hopper(model):
    lower, upper = ring(.221, -.170, .294), ring(HOPPER_HALF_WIDTH, RIM_BASE_Y, .447)
    floor, lip = ring(.197, -.144, .271), ring(.402, RIM_BASE_Y, .419)
    model.face(lower, "hull")
    model.face(floor[::-1], "lining")
    for i in range(4):
        j = (i + 1) % 4
        model.face((lower[i], upper[i], upper[j], lower[j]), "hull")
        model.face((floor[j], lip[j], lip[i], floor[i]), "lining")
        model.face((upper[i], lip[i], lip[j], upper[j]), "rim")
    for side in (-1, 1):
        a, b = sorted((side * .402, side * STOCK_HALF_WIDTH))
        box(model, (a, RIM_BASE_Y, -STOCK_HALF_LENGTH, b, RIM_Y, STOCK_HALF_LENGTH), "rim")
        a, b = sorted((side * .419, side * STOCK_HALF_LENGTH))
        box(model, (-.402, RIM_BASE_Y, a, .402, RIM_Y, b), "rim")


def side_rib(model, side, z, width):
    rings = []
    for y, x in ((-.155, .227), (RIM_BASE_Y - .001, HOPPER_HALF_WIDTH)):
        a, b = sorted((side * (x - .011), side * (x + .019)))
        rings.append([(a, y, z - width), (b, y, z - width), (b, y, z + width), (a, y, z + width)])
    low, high = rings
    model.face(low, "rib")
    model.face(high[::-1], "rim")
    for i in range(4):
        j = (i + 1) % 4
        model.face((low[i], high[i], high[j], low[j]), "rib")


def coupler(model, side):
    start, end = sorted((side * .403, side * .433))
    box(model, (-.278, -.174, start, .278, -.092, end), "hull")
    start, end = sorted((side * .425, side * .450))
    box(model, (-.071, COUPLER_Y - .023, start, .071, COUPLER_Y + .023, end), "dark_steel")
    for x in (-.195, .195):
        cylinder(model, 2, start, end, (x, -.133), .019, "steel", n=8, end="rib")


def wheelsets(model):
    for z in (-AXLE_Z, AXLE_Z):
        cylinder(model, 0, -.286, .286, (WHEEL_Y, z), .029, "dark_steel", n=8, end="steel")
        for side in (-1, 1):
            start, end = sorted((side * .247, side * .330))
            cylinder(model, 0, start, end, (WHEEL_Y, z), WHEEL_RADIUS, "dark_steel", n=16, end="steel")
            start, end = sorted((side * .329, side * .349))
            cylinder(model, 0, start, end, (WHEEL_Y, z), .058, "hull", n=12, end="rib")


def build_freight(tier):
    model = Model()
    beveled_box(model, (-.299, -.214, -.410, .299, -.170, .410), "dark_steel", .019, edge="steel")
    hopper(model)
    for side in (-1, 1):
        for z in ((-.210, .210) if tier == 1 else (-.265, 0, .265)):
            side_rib(model, side, z, .023 if tier == 1 else .030)
        coupler(model, side)
    wheelsets(model)
    return model


def build_passenger():
    model = Model()
    beveled_box(model, (-.309, -.214, -.426, .309, -.105, .426), "dark_steel", .021, edge="steel")
    lower, flare = ring(.291, -.151, .423, .445), ring(.345, -.105, .433, .489)
    shoulder, upper = ring(.451, -.028, .439, .496), ring(STOCK_HALF_WIDTH, RIM_Y, .442, .499)
    floor = ring(.274, -.105, .406, .468)
    inner_shoulder, lip = ring(.432, -.028, .417, .478), ring(.432, RIM_Y, .426, .485)
    model.face(lower, "hull")
    model.face(floor[::-1], "deck")
    for rings, material in (
        ((lower, flare, shoulder, upper), "hull"),
        ((lip, inner_shoulder, floor), "hull"),
        ((upper, lip), "rim"),
    ):
        for a, b in zip(rings, rings[1:]):
            for i in range(4):
                j = (i + 1) % 4
                model.face((a[i], b[i], b[j], a[j]), material)
    for side in (-1, 1):
        coupler(model, side)

    # MTG's horizontal sitting pose rests on the low cushion and recessed tread.
    beveled_box(model, (-.254, -.137, -.326, .254, -.106, -.073), "hull", .008, edge="steel")
    beveled_box(model, (-.247, -.116, -.323, .247, -.096, -.075), "cushion", .006, edge="cushion_seam")
    beveled_box(model, (-.265, -.08, -.37, .265, STOCK_ROOF, -.318), "hull", .013, edge="steel")
    beveled_box(model, (-.245, -.064, -.318, .245, .318, -.31), "cushion", .003, edge="cushion_seam")
    beveled_box(model, (-.258, -.105, .015, .258, -.1, .46), "footplate", .002, edge="steel")
    for z in (.074, .174, .274, .374, .446):
        box(model, (-.225, -.1, z - .006, .225, -.097, z + .006), "cleat")
    wheelsets(model)
    return model


def stage_assets(root, name, model, palette, body_bounds):
    mesh_path, tex_path = f"models/{name}.obj", f"textures/{name}.png"
    surfaces = {key: {"color": main, "accent": accent, "details": ["edges"]}
                for key, (main, accent) in palette.items()}
    atlas = Atlas({"atlas_size": 128, "tile_size": 24, "padding": 2}, surfaces,
                  {face.material for face in model.faces})
    triangles = [Triangle(corners, face.material, face.source)
                 for face in model.faces for corners in fan(face.corners)]
    exported = export_obj(triangles, (0, 0, 0), 0, atlas,
                          "# Generated by python -m tools.generate_minecarts\n# Entity units: 10 per node")
    mesh = scale_obj(exported, ENTITY_UNITS_PER_NODE)
    texture = png(atlas.render())
    for path in (root / mesh_path, root / tex_path):
        path.parent.mkdir(parents=True, exist_ok=True)
    (root / mesh_path).write_bytes(scale_obj(mesh, 1 / ENTITY_UNITS_PER_NODE))
    (root / tex_path).write_bytes(texture)
    wheel_boxes = [(-.36, WHEEL_Y - WHEEL_RADIUS, z - WHEEL_RADIUS, .36, WHEEL_Y + WHEEL_RADIUS, z + WHEEL_RADIUS)
                   for z in (-AXLE_Z, AXLE_Z)]
    bounds = [*body_bounds, *wheel_boxes]
    decoded = read_obj(root / mesh_path)
    if decoded.duplicates:
        raise ValueError(f"{name}: {decoded.duplicates} duplicate triangles")
    for triangle in decoded.triangles:
        for corner in triangle.corners:
            if not any(all(lo - .00002 <= value <= hi + .00002
                           for value, lo, hi in zip(corner.pos, limits, limits[3:])) for limits in bounds):
                raise ValueError(f"{name}: vertex outside clearance envelope {corner.pos}")
    pattern = SimpleNamespace(members={(0, 0, 0): {}}, air=[], ignored=[])
    part = {"offset": [0, 0, 0], "rotation_offset": 0, "mesh": mesh_path, "texture": tex_path,
            "collision": bounds, "selection": [BODY]}
    icon = locomotive_icon(Scene(root, SimpleNamespace(pattern=pattern, id=name), {"parts": [part]}))
    print(f"{name}: validated {len(decoded.triangles)} triangles against body and axle bounds")
    return {mesh_path: mesh, tex_path: texture, f"textures/{name}_item.png": png(icon)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as stage:
        wagons = [(f"luantorio_minecart_t{tier}", build_freight(tier), PALETTES[tier],
                   [BODY, FREIGHT_HOPPER]) for tier in (1, 2)]
        wagons.append(("luantorio_passenger_minecart", build_passenger(), PASSENGER_PALETTE,
                       [PASSENGER_BODY, PASSENGER_WALLS, PASSENGER_BACKREST]))
        for wagon in wagons:
            for name, data in stage_assets(Path(stage), *wagon).items():
                destination = ROOT / name
                if args.check:
                    if destination.read_bytes() != data:
                        raise SystemExit(f"Generated asset differs: {name}")
                else:
                    destination.write_bytes(data)


if __name__ == "__main__":
    main()
