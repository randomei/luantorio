"""Stable OBJ export/readback and presentation-only Lua data."""

import json
from dataclasses import dataclass

from . import ModelError
from .geometry import Vertex, dot, normal, unit, valid_vector
from .mesh_splitter import Triangle
from .pattern import rotate

OBJ_TOLERANCE = .00002


def number(value):
    """Match the original five-decimal vertex rounding and five-digit OBJ format."""
    rounded = 0.0 if abs(value) < .000005 else round(value, 5)
    return f"{rounded:.5g}"


def export_obj(triangles, offset, rotation, atlas, header):
    indices = {"v": {}, "vt": {}, "vn": {}}
    faces = []

    def index(kind, values):
        row = tuple(number(v) for v in values)
        return indices[kind].setdefault(row, len(indices[kind]) + 1)

    for tri in triangles:
        face_normal = normal(*(v.pos for v in tri.corners))
        refs = []
        for vertex in reversed(tri.corners):
            local = tuple(v - c for v, c in zip(vertex.pos, offset))
            x, y, z = rotate(local, -rotation)
            n = vertex.normal
            nx, ny, nz = rotate(unit(n) if n is not None else face_normal, -rotation)
            p = index("v", (-x, y, z))
            uv = index("vt", atlas.uv(tri.material, vertex.uv))
            normal_idx = index("vn", (-nx, ny, nz))
            refs.append(f"{p}/{uv}/{normal_idx}")
        faces.append("f " + " ".join(refs))
    lines = [header]
    for tag, rows in indices.items():
        lines.extend(tag + " " + " ".join(row) for row in rows)
    return ("\n".join(lines + faces) + "\n").encode()


@dataclass
class Obj:
    triangles: list
    duplicates: int


def read_obj(path):
    positions, uvs, normals = [], [], []
    triangles, seen, duplicates = [], set(), 0
    data = {"v": (positions, 3), "vt": (uvs, 2), "vn": (normals, 3)}
    with path.open(encoding="utf-8") as file:
        for i, line in enumerate(file, 1):
            parts = line.partition("#")[0].split()
            if not parts:
                continue
            tag, *values = parts
            try:
                if tag in data:
                    rows, count = data[tag]
                    row = tuple(float(v) for v in values)
                    if not valid_vector(row, count):
                        raise ValueError(f"{tag} needs {count} finite components")
                    if tag == "v" and any(abs(v) > .5 + OBJ_TOLERANCE for v in row):
                        raise ValueError("vertex outside its node cell")
                    if tag == "vt" and any(v < 0 or v > 1 for v in row):
                        raise ValueError("UV outside [0,1]")
                    if tag == "vn" and abs(sum(v * v for v in row) - 1) > .0002:
                        raise ValueError("normal has invalid length")
                    rows.append(row)
                elif tag == "f":
                    if len(values) != 3:
                        raise ValueError("expected triangular faces")
                    corners = []
                    for ref in reversed(values):
                        vi, ti, ni = (int(k) for k in ref.split("/"))
                        if not (1 <= vi <= len(positions) and 1 <= ti <= len(uvs) and 1 <= ni <= len(normals)):
                            raise ValueError("face references missing v/vt/vn")
                        x, y, z = positions[vi - 1]
                        a, b, c = normals[ni - 1]
                        corners.append(Vertex((-x, y, z), uvs[ti - 1], (-a, b, c)))
                    winding = normal(*(v.pos for v in corners))
                    if not winding:
                        raise ValueError("degenerate face after OBJ rounding")
                    if any(dot(v.normal, winding) < -.0002 for v in corners):
                        raise ValueError("vertex normal points against face winding")
                    # Coincident opposing faces on intentional box joints have opposite winding.
                    region = tuple(v.pos for v in corners)
                    face_key = min(region[j:] + region[:j] for j in range(3))
                    if face_key in seen:
                        duplicates += 1
                    seen.add(face_key)
                    triangles.append(Triangle(tuple(corners), "", f"{path.name}:{i}"))
                else:
                    raise ValueError(f"unsupported OBJ directive {tag}")
            except (TypeError, ValueError) as error:
                raise ModelError(f"{path}:{i}: {error}") from error
    if not triangles:
        raise ModelError(f"{path}: empty mesh")
    return Obj(triangles, duplicates)


def box_value(value):
    return f"{0 if abs(value) < 1e-12 else value:.9g}"


def local_boxes(boxes, rotation):
    result = []
    for box in boxes:
        corners = [rotate((x, y, z), -rotation) for x in (box[0], box[3])
                   for y in (box[1], box[4]) for z in (box[2], box[5])]
        axes = tuple(zip(*corners))
        local = tuple(min(a) for a in axes) + tuple(max(a) for a in axes)
        result.append(tuple(float(box_value(n)) for n in local))
    return result


def quote(text):
    return json.dumps(text, ensure_ascii=True)


def lua_boxes(items, prefix):
    lines = [prefix + "{"]
    lines.extend(prefix + "    {" + ", ".join(box_value(n) for n in box) + "}," for box in items)
    return lines + [prefix + "}"]


def export_lua(manifest, parts):
    lines = [
        f"-- Generated by tools.multiblock_modeler for {manifest.id} (schema 1).",
        f"-- Source: {manifest.id}/manifest.json.",
        f"-- Regenerate: python -m tools.multiblock_modeler build {manifest.id}",
        "return {",
    ]
    legacy = manifest.raw["export"].get("legacy_layout", False)
    for part in parts:
        x, y, z = part["offset"]
        if legacy:
            mesh = part["mesh"].rsplit("/", 1)[-1].removeprefix(manifest.prefix + "_").removesuffix(".obj")
            lines.append(f'    {{name = {quote(part["formed_node"].split(":")[1].removeprefix(manifest.id + "_"))},'
                         f' mesh = {quote(mesh)}, base = {quote(part["base_node"].split(":")[1])},'
                         f' x = {x}, y = {y}, z = {z}, boxes = {{')
            lines.extend(lua_boxes(part["collision"], "    ")[1:-1])
            lines.append("    }},")
        else:
            lines.append("    {")
            lines.append(f'        offset = {{x = {x}, y = {y}, z = {z}}},')
            for key in ("base_node", "formed_node", "active_node", "mesh", "texture", "active_texture"):
                if key in part:
                    value = part[key].rsplit("/", 1)[-1] if key in {"mesh", "texture", "active_texture"} else part[key]
                    lines.append(f"        {key} = {quote(value)},")
            lines.append(f'        rotation_offset = {part["rotation_offset"]},')
            for key in ("collision", "selection"):
                boxes = lua_boxes(part[key], "        ")
                boxes[0] = f"        {key} = " + boxes[0].lstrip()
                lines.extend(boxes[:-1] + [boxes[-1] + ","])
            lines.append("    },")
    lines.append("    formed_variants = {")
    for p in parts:
        x, y, z = p["offset"]
        values = [f"offset = {{x = {x}, y = {y}, z = {z}}}",
                  f'base_node = {quote(p["base_node"])}', f'formed_node = {quote(p["formed_node"])}',
                  f'rotation_offset = {p["rotation_offset"]}']
        if "active_node" in p:
            values.append(f'active_node = {quote(p["active_node"])}')
        lines.append("        {" + ", ".join(values) + "},")
    return ("\n".join(lines + ["    },", "}", ""])).encode()
