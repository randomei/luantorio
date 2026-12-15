"""Partition controller-relative faces into individual Luanti node meshes."""

from dataclasses import dataclass
from itertools import product
from math import ceil, floor

from . import ModelError
from .geometry import EPSILON, bounds, cross, fan, length, normal, planar_polygons, sub, unit

SEAM_EPSILON = 1e-7


@dataclass(frozen=True)
class Triangle:
    corners: tuple
    material: str
    source: str


def area(corners):
    return sum(length(cross(sub(b.pos, a.pos), sub(c.pos, a.pos))) / 2 for a, b, c in fan(corners))


def clip(corners, axis, boundary, sign):
    result = []
    for a, b in zip(corners[-1:] + corners[:-1], corners):
        v, w = (a.pos[axis] - boundary) * sign, (b.pos[axis] - boundary) * sign
        if (v >= 0) != (w >= 0):
            result.append(a.interpolate(b, v / (v - w), axis, boundary))
        if w >= 0:
            result.append(b)
    return tuple(result)


def candidates(box):
    return product(*(range(ceil(lo - .5 - EPSILON), floor(hi + .5 + EPSILON) + 1)
                     for lo, hi in zip(box[:3], box[3:])))


def owner(polygon, cell, axis, boundary, side, n, physical):
    """Prefer the cell on the back of an oriented coplanar exterior face."""
    if abs(n[axis]) <= .99 or not all(abs(v.pos[axis] - boundary) <= EPSILON for v in polygon):
        return True
    neighbor = list(cell)
    neighbor[axis] -= side
    if tuple(neighbor) not in physical:
        return True
    # Surface-only sheets on an exterior boundary may face inward.
    return cell in physical and n[axis] * side <= .99


def split(model, pattern, material_names):
    meshes = {offset: [] for offset in pattern.members}
    air, ignored = set(pattern.air), set(pattern.ignored)
    envelope = bounds(p for cell in meshes for p in (sub(cell, (.5, .5, .5)),
                                                     tuple(v + .5 for v in cell)))
    for face in model.faces:
        if face.material not in material_names:
            raise ModelError(f"{face.source}: unknown material {face.material!r}")
        if any(not 0 <= t <= 1 for v in face.corners for t in v.uv):
            raise ModelError(f"{face.source}: material UV outside [0,1]")
        face_bounds = bounds(face.points)
        if any(a < b - EPSILON for a, b in zip(face_bounds[:3], envelope[:3])) or any(
                a > b + EPSILON for a, b in zip(face_bounds[3:], envelope[3:])):
            raise ModelError(f"{face.source}: bounds {face_bounds} outside occupied footprint {envelope}")
        if face.cell is not None:
            allowed = pattern.members.get(face.cell)
            if allowed is None or any(abs(v - c) > .5 + EPSILON for p in face.points for v, c in zip(p, face.cell)):
                raise ModelError(f"{face.source}: explicit geometry does not fit physical cell {face.cell}")
        for polygon in planar_polygons(face):
            n = next(n for a, b, c in fan(polygon) if (n := normal(a.pos, b.pos, c.pos)))
            expected, obtained, boundary_vertices = area(polygon), 0, {}
            points = bounds(v.pos for v in polygon)
            for cell in (face.cell,) if face.cell is not None else candidates(points):
                fragment = polygon
                for axis, coord in enumerate(cell):
                    lo, hi = coord - .5, coord + .5
                    if face.cell is None and (not owner(polygon, cell, axis, lo, 1, n, meshes)
                                              or not owner(polygon, cell, axis, hi, -1, n, meshes)):
                        fragment = ()
                        break
                    fragment = clip(clip(fragment, axis, lo, 1), axis, hi, -1)
                for corners in fan(fragment):
                    a, b, c = corners
                    if not normal(a.pos, b.pos, c.pos):
                        continue
                    fragment_area = area(corners)
                    if cell not in meshes:
                        category = "required air" if cell in air else "ignored cell" if cell in ignored else "outside footprint"
                        raise ModelError(f"{face.source}: geometry is in {category} {cell}; bounds {bounds(v.pos for v in corners)}")
                    obtained += fragment_area
                    for v in corners:
                        if not any(abs(abs(p - c) - .5) <= EPSILON for p, c in zip(v.pos, cell)):
                            continue
                        point = tuple(round(p, 8) for p in v.pos)
                        attributes = (*v.uv, *(unit(v.normal) if v.normal else n))
                        prior = boundary_vertices.setdefault(point, attributes)
                        if any(abs(x - y) > SEAM_EPSILON for x, y in zip(prior, attributes)):
                            raise ModelError(f"{face.source}: UV or normal discontinuity across cells at {point}")
                    meshes[cell].append(Triangle(corners, face.material, face.source))
            if abs(obtained - expected) > max(1e-7, expected * 1e-7):
                raise ModelError(f"{face.source}: split area {obtained:.9g} differs from source area {expected:.9g}")
    missing = [cell for cell, triangles in meshes.items() if not triangles]
    if missing:
        raise ModelError(f"occupied cells without visible geometry: {missing}")
    return meshes
