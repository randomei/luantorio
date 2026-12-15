"""Small fixed nodeboxes for geometric collision and pointing."""

from collections import defaultdict

from . import ModelError
from .geometry import EPSILON, bounds
from .manifest import coordinate, fields, integer, mapping, numbers, require, sequence


def valid_box(box, field, local=False):
    box = numbers(box, 6, field)
    require(all(b - a > EPSILON for a, b in zip(box, box[3:])), field, "box must have positive volume")
    require(not local or all(-.5 <= n <= .5 for n in box), field, "box extends beyond its node cell")
    return box


def volumes_by_cell(pieces, volumes):
    result = {offset: [] for offset in pieces}
    for i, volume in enumerate(volumes):
        bbox = valid_box(volume, f"bounds hint {i}")
        for offset in pieces:
            lo = [max(-.5, v - c) for v, c in zip(bbox, offset)]
            hi = [min(.5, v - c) for v, c in zip(bbox[3:], offset)]
            local = tuple(lo + hi)
            if all(b - a > EPSILON for a, b in zip(lo, hi)) and local not in result[offset]:
                result[offset].append(local)
    return result


def selection_from_mesh(offset, triangles):
    by_source = defaultdict(list)
    for triangle in triangles:
        by_source[triangle.source].extend(tuple(v - c for v, c in zip(vertex.pos, offset))
                                         for vertex in triangle.corners)
    boxes = []
    for points in by_source.values():
        extent = list(bounds(points))
        for axis in range(3):
            extent[axis] = max(-.5, extent[axis])
            extent[axis + 3] = min(.5, extent[axis + 3])
            if extent[axis + 3] - extent[axis] < .02:
                extent[axis] = max(-.5, extent[axis] - .02)
                extent[axis + 3] = min(.5, extent[axis + 3] + .02)
        boxes.append(tuple(extent))
    # Simplify large groups of small mechanical details to one selectable envelope.
    if len(boxes) > 8:
        boxes = [bounds(v for box in boxes for v in (box[:3], box[3:]))]
    return boxes


def build(model, manifest, pieces):
    config = mapping(manifest.raw.get("collision", {}), "collision")
    fields(config, "mode overrides", "collision")
    mode = config.get("mode", "hybrid")
    require(mode in ("auto", "manual", "hybrid"), "collision.mode", "expected auto, manual or hybrid")
    overrides = model.collision_overrides + sequence(config.get("overrides", []), "collision.overrides")
    if mode == "auto" and overrides:
        raise ModelError("collision: auto mode does not accept overrides; choose hybrid")
    collision = volumes_by_cell(pieces, model.collision_hints if mode != "manual" else [])
    explicit_selection = volumes_by_cell(pieces, model.selection_hints)
    selection = {offset: explicit_selection[offset] or selection_from_mesh(offset, triangles)
                 for offset, triangles in pieces.items()}
    for index, entry in enumerate(overrides):
        field = f"collision.overrides[{index}]"
        entry = mapping(entry, field)
        fields(entry, "offset operation collision selection index", field)
        offset = coordinate(entry.get("offset"), field + ".offset")
        require(offset in pieces, field, "override must refer to an occupied cell")
        operation = entry.get("operation", "replace")
        require(operation in ("replace", "add", "remove", "adjust"), field, "unknown override operation")
        require("collision" in entry or "selection" in entry, field, "specify collision or selection")
        for key, result in (("collision", collision), ("selection", selection)):
            if key not in entry:
                continue
            boxes = [valid_box(box, field + "." + key, local=True)
                     for box in sequence(entry[key], field + "." + key)]
            if operation == "replace":
                result[offset] = boxes
            elif operation == "add":
                result[offset].extend(boxes)
            else:
                i = integer(entry.get("index"), 0, len(result[offset]) - 1, field + ".index")
                require((operation == "remove" and not boxes) or (operation == "adjust" and len(boxes) == 1),
                        field, "remove takes no boxes and adjust takes one")
                result[offset][i:i + 1] = boxes
    for offset in pieces:
        require(selection[offset], f"selection {offset}", "physical cell has no selection box")
        for box in collision[offset] + selection[offset]:
            valid_box(box, f"nodebox {offset}", local=True)
    return collision, selection
