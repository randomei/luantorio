"""Validate the installed assets independently of the Python model source."""

import json
import shutil
import subprocess

from PIL import Image

from . import ModelError
from .collision import valid_box
from .export import OBJ_TOLERANCE, export_lua, read_obj
from .geometry import sub
from .install import safe_path
from .manifest import read_json, require
from .pattern import rotate
from .pipeline import checksum
from .texture_atlas import Atlas

ANCHOR_TOLERANCE = .002
NO_LUAC = "luac unavailable; generated Lua matched its serializer, syntax check skipped"


def compare_runtime(manifest, path, parts=None):
    expected = manifest.runtime_definition()
    actual = read_json(path)
    if not isinstance(actual, dict):
        raise ModelError(f"{path}: expected an exported runtime definition")
    for key, value in expected.items():
        if actual.get(key) != value:
            raise ModelError(f"{path}: runtime definition mismatch for {manifest.id}.{key}")

    if parts is not None:
        definitions = actual.get("registered_visuals", {})
        for part in parts:
            names = [(part["formed_node"], part["texture"])]
            if "active_node" in part:
                names.append((part["active_node"], part["active_texture"]))
            for name, texture in names:
                visual = definitions.get(name, {})
                for key, value in {
                    "mesh": part["mesh"].rsplit("/", 1)[-1],
                    "texture": texture.rsplit("/", 1)[-1], "collision": [list(b) for b in part["collision"]],
                    "selection": [list(b) for b in part["selection"]], "drop": part["base_node"],
                }.items():
                    if visual.get(key) != value:
                        raise ModelError(f"{path}: runtime visual {name}.{key} differs from generated data")


def preview_position(vertex, part, orientation=0):
    local = rotate(vertex, part["rotation_offset"])
    world = tuple(a + b for a, b in zip(local, part["offset"]))
    return rotate(world, orientation)


def on_triangle(point, vertices, axis):
    i, j = (axis + 1) % 3, (axis + 2) % 3
    a, b, c = vertices
    u, v, p = sub(b, a), sub(c, a), sub(point, a)
    det = u[i] * v[j] - v[i] * u[j]
    if abs(det) < 1e-8:
        return False
    alpha = (p[i] * v[j] - v[i] * p[j]) / det
    beta = (u[i] * p[j] - p[i] * u[j]) / det
    return min(alpha, beta, 1 - alpha - beta) >= -ANCHOR_TOLERANCE


def verify_port(manifest, part, triangles):
    offset = tuple(part["offset"])
    cell = manifest.pattern.members[offset]
    if not cell.port:
        return
    name = cell.port["port_id"]
    for rotation in range(4):
        direction = rotate(cell.direction, rotation)
        position = rotate(offset, rotation)
        axis = next(i for i, d in enumerate(direction) if d)
        boundary = position[axis] + direction[axis] * .5
        port_parts = [[preview_position(v.pos, part, rotation) for v in triangle.corners] for triangle in triangles]
        anchors = manifest.anchors
        if name in anchors:
            anchor = rotate(anchors[name], rotation)
            limit = any(all(abs(vertex[axis] - boundary) < ANCHOR_TOLERANCE for vertex in vertices)
                        and on_triangle(anchor, vertices, axis) for vertices in port_parts)
        else:
            limit = any(abs(vertex[axis] - boundary) < ANCHOR_TOLERANCE
                        for vertices in port_parts for vertex in vertices)
        require(limit, f"port {name} {offset} rotation {rotation}", "connector does not reach its declared outward face")
        direction_local = rotate(direction, -rotation - part["rotation_offset"])
        axis_local = next(i for i, d in enumerate(direction_local) if d)
        edge = 3 + axis_local if direction_local[axis_local] > 0 else axis_local
        require(any(abs(box[edge] - .5 * direction_local[axis_local]) <= .125 for box in part["selection"]),
                f"port {name} {offset}", "selection box is recessed more than 0.125 nodes from the connector")


def verify_textures(root, manifest, atlas):
    for suffix in ["atlas", *(["atlas_active"] if atlas.config.get("active_variant") else []),
                   *(["front"] if atlas.config.get("front_material") else [])]:
        path = safe_path(root, manifest.asset_path("textures", suffix, "png"))
        expected = atlas.config.get("front_size", 32) if suffix == "front" else atlas.size
        with Image.open(path) as image:
            require(image.format == "PNG" and image.size == (expected, expected) and image.mode == "RGB",
                    str(path), f"expected opaque {expected}×{expected} RGB PNG")
            image.verify()


def verify_atlas_uv(atlas, tri, material):
    x, y, w, h = atlas.regions[material]
    minimum = atlas.uv(material, (0, 1))
    maximum = atlas.uv(material, (1, 0))
    if any(not all(lo - OBJ_TOLERANCE <= n <= hi + OBJ_TOLERANCE
                   for lo, n, hi in zip(minimum, corner.uv, maximum)) for corner in tri.corners):
        raise ModelError(f"{tri.source}: UV does not belong to {material} region {(x, y, w, h)}")


def inspect(root, manifest, report, runtime=None):
    """Read the actual OBJ/PNG/Lua files and return computed metrics and warnings."""
    require(report.get("machine") == manifest.id and report.get("asset_prefix") == manifest.prefix,
            manifest.report_path, "does not match the source manifest")
    files, meshes, parts = report["files"], report["meshes"], report["parts"]
    require(isinstance(meshes, dict) and isinstance(parts, list) and len(parts) == len(manifest.variants),
            manifest.report_path, "missing or unexpected member geometry")
    for asset, digest in files.items():
        path = safe_path(root, asset)
        require(path.is_file(), asset, "missing generated file")
        require(checksum(path.read_bytes()) == digest, asset, "generated file checksum mismatch")
    material_names = set()
    for path, meta in meshes.items():
        require(path in files and path.endswith(".obj") and isinstance(meta.get("material_runs"), list), path,
                "missing mesh or material runs")
        for material, count in meta["material_runs"]:
            require(type(count) is int and count > 0, path, "invalid material run length")
            material_names.add(material)
    atlas = Atlas(manifest.raw["texture"], manifest.raw.get("materials", {}), material_names)
    require(json.dumps(report["atlas_regions"], sort_keys=True) == json.dumps(atlas.regions, sort_keys=True),
            manifest.report_path, "atlas layout does not match the material configuration")
    verify_textures(root, manifest, atlas)
    warnings, readback = [], {}
    lua = manifest.raw["export"]["lua_file"]
    allowed_models = {manifest.asset_path("models", variant["mesh"], "obj") for variant in manifest.variants}
    referenced = {lua, *(manifest.asset_path("textures", suffix, "png")
                         for suffix in ("atlas", "atlas_active", "front")
                         if suffix == "atlas" or (suffix == "atlas_active" and atlas.config.get("active_variant"))
                         or (suffix == "front" and atlas.config.get("front_material")))}
    cell_counts, collisions, selections = {}, 0, 0
    for part, expected in zip(parts, manifest.variants):
        offset = tuple(expected["offset"])
        require(all(part.get(key) == value for key, value in expected.items() if key != "mesh")
                and ("active_node" in part) == ("active_node" in expected),
                f"{offset}", "Lua variant identity or rotation differs from manifest")
        mesh = part["mesh"]
        require(mesh in meshes and mesh in allowed_models, f"{offset}", "unknown mesh reference")
        referenced.add(mesh)
        for key in ("collision", "selection"):
            for box in part[key]:
                valid_box(box, f"{offset} {key}", local=True)
        require(part["selection"], f"{offset}", "missing selection boxes")
        require(part["texture"] == manifest.asset_path("textures", "atlas", "png"), f"{offset}", "unknown texture reference")
        if "active_node" in part:
            require(part["active_texture"] == manifest.asset_path("textures", "atlas_active", "png"),
                    f"{offset}", "wrong active texture")
        if mesh not in readback:
            obj = read_obj(safe_path(root, mesh))
            require(not obj.duplicates, mesh, "coincident triangles with the same winding")
            assignment = [material for material, n in meshes[mesh]["material_runs"] for _ in range(n)]
            require(len(assignment) == len(obj.triangles) == meshes[mesh]["triangles"],
                    mesh, "triangle count does not match recorded material assignments")
            for tri, material in zip(obj.triangles, assignment):
                verify_atlas_uv(atlas, tri, material)
            readback[mesh] = obj.triangles
        verify_port(manifest, part, readback[mesh])
        if offset not in cell_counts:
            cell_counts[offset] = len(readback[mesh])
            collisions += len(part["collision"])
            selections += len(part["selection"])
    require(set(files) == referenced, manifest.report_path, "unexpected files or missing references")
    require((root / lua).read_bytes() == export_lua(manifest, parts), lua, "Lua data differs from validated geometry and mappings")
    if luac := shutil.which("luac"):
        result = subprocess.run([luac, "-p", str(root / lua)], capture_output=True, text=True)
        require(result.returncode == 0, lua, result.stderr.strip())
    else:
        warnings.append(NO_LUAC)
    if runtime:
        compare_runtime(manifest, runtime, parts)
    totals = sum(cell_counts.values())
    average = totals / len(cell_counts)
    budget = manifest.raw.get("geometry_budget", {})
    if average > budget.get("target_triangles_per_cell", 150):
        warnings.append(f"average {average:.1f} triangles per cell exceeds the advisory target")
    for point, count in cell_counts.items():
        if count > budget.get("warning_triangles_per_cell", 300):
            warnings.append(f"{point}: {count} triangles exceed the single-cell budget")
    checked = set()
    for part in parts:
        point = tuple(part["offset"])
        if point not in checked and max(len(part["collision"]), len(part["selection"])) > budget.get("warning_boxes_per_cell", 8):
            warnings.append(f"{point}: more nodeboxes than the advisory limit")
        checked.add(point)
    return {
        "machine": manifest.id, "valid": True, "validation": "runtime compared" if runtime else "static",
        "physical_cells": len(cell_counts), "required_air_cells": len(manifest.pattern.air),
        "ignored_cells": len(manifest.pattern.ignored), "checked_cells": manifest.pattern.checked,
        "construction_materials": {" | ".join(nodes): n for nodes, n in manifest.pattern.quantities.items()},
        "mesh_files": len(readback), "formed_mappings": len(parts),
        "active_controller_variants": sum("active_node" in p for p in parts),
        "triangles": totals, "avg_triangles_per_cell": average, "max_triangles_per_cell": max(cell_counts.values()),
        "materials": len(atlas.names), "textures": sum(f.endswith(".png") for f in files),
        "atlas_size": [atlas.size, atlas.size], "texture_file_bytes": sum((root / f).stat().st_size for f in files if f.endswith(".png")),
        "collision_boxes": collisions, "selection_boxes": selections, "warnings": warnings, "errors": [],
    }
