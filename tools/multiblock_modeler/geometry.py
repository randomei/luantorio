"""Face-corner geometry in controller-relative node units."""

from dataclasses import dataclass, replace
from math import cos, isfinite, radians, sin, sqrt

from . import ModelError

EPSILON = 1e-8
UV = ((0, 0), (1, 0), (1, 1), (0, 1))


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def mul(a, factor):
    return tuple(x * factor for x in a)


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def cross(a, b):
    return tuple(a[i - 2] * b[i - 1] - a[i - 1] * b[i - 2] for i in range(3))


def length(a):
    return sqrt(dot(a, a))


def unit(a):
    magnitude = length(a)
    if magnitude <= EPSILON or not isfinite(magnitude):
        raise ModelError("cannot normalize a zero or nonfinite vector")
    return tuple(v / magnitude for v in a)


def normal(a, b, c):
    n = cross(sub(b, a), sub(c, a))
    magnitude = length(n)
    return tuple(v / magnitude for v in n) if magnitude > EPSILON else None


def bounds(points):
    values = tuple(zip(*points))
    if not values:
        raise ModelError("cannot compute bounds of empty geometry")
    return tuple(min(axis) for axis in values) + tuple(max(axis) for axis in values)


def rotate_axis(p, axis, degrees):
    d = radians(degrees)
    axis = unit(axis)
    return add(add(mul(p, cos(d)), mul(cross(axis, p), sin(d))), mul(axis, dot(axis, p) * (1 - cos(d))))


def valid_vector(value, count):
    return len(value) == count and all(type(n) in (float, int) and isfinite(n) for n in value)


@dataclass(frozen=True)
class Vertex:
    pos: tuple
    uv: tuple
    normal: tuple | None = None

    def interpolate(self, other, t, axis, boundary):
        pos = list(add(self.pos, mul(sub(other.pos, self.pos), t)))
        pos[axis] = boundary
        normal_at_edge = None
        if self.normal is not None:
            normal_at_edge = add(self.normal, mul(sub(other.normal, self.normal), t))
        return Vertex(tuple(pos), add(self.uv, mul(sub(other.uv, self.uv), t)), normal_at_edge)


@dataclass(frozen=True)
class Face:
    corners: tuple
    material: str
    group: str
    source: str
    cell: tuple | None = None

    @property
    def points(self):
        return tuple(v.pos for v in self.corners)


class Model:
    def __init__(self):
        self.faces = []
        self.collision_hints = []
        self.selection_hints = []
        self.collision_overrides = []
        self.group = "model"
        self.part_index = 0

    def source(self, name):
        self.part_index += 1
        return f"{self.group}/{name} {self.part_index}"

    def face(self, points, material, uv=None, normals=None, *, source=None):
        uv = uv if uv is not None else UV[:len(points)]
        normals = normals if normals is not None else [None] * len(points)
        source = source or self.source("face")
        if len(points) < 3 or len(points) != len(uv) or len(points) != len(normals):
            raise ModelError(f"{source}: supply at least three points and one UV and normal per corner")
        vertices = []
        for point, uv_at_corner, n in zip(points, uv, normals):
            if not valid_vector(point, 3) or not valid_vector(uv_at_corner, 2):
                raise ModelError(f"{source}: nonfinite position or UV")
            if n is not None and not valid_vector(n, 3):
                raise ModelError(f"{source}: nonfinite normal")
            vertices.append(Vertex(tuple(point), tuple(uv_at_corner), unit(n) if n is not None else None))
        if any(v.normal is None for v in vertices) and any(v.normal is not None for v in vertices):
            raise ModelError(f"{source}: normals must be present on every corner or omitted")
        self.faces.append(Face(tuple(vertices), material, self.group, source))

    def combine(self, model):
        part = self.source("part")
        self.faces.extend(replace(face, source=f"{part}/{face.source}") for face in model.faces)
        self.collision_hints.extend(model.collision_hints)
        self.selection_hints.extend(model.selection_hints)
        self.collision_overrides.extend(model.collision_overrides)
        return self

    def explicit_cell(self, offset, local_model):
        """Add a model authored in cell-centered coordinates."""
        shifted = local_model.translated(offset)
        shifted.faces = [replace(face, cell=tuple(offset)) for face in shifted.faces]
        return self.combine(shifted)

    def collision(self, volume):
        self.collision_hints.append(tuple(volume))

    def selection(self, volume):
        self.selection_hints.append(tuple(volume))

    def box_override(self, offset, *, collision=None, selection=None):
        entry = {"offset": list(offset), "operation": "replace"}
        if collision is not None:
            entry["collision"] = list(collision)
        if selection is not None:
            entry["selection"] = list(selection)
        self.collision_overrides.append(entry)

    def transformed(self, transform, transform_normal, flip=False):
        result = Model()
        result.group = self.group
        result.part_index = self.part_index
        for face in self.faces:
            if face.cell is not None:
                raise ModelError("transform an explicit cell's local model before assembling it")
            corners = [Vertex(transform(v.pos), v.uv, unit(transform_normal(v.normal)) if v.normal else None)
                       for v in face.corners]
            result.faces.append(replace(face, corners=tuple(reversed(corners)) if flip else tuple(corners)))
        for key in ("collision_hints", "selection_hints"):
            for box in getattr(self, key):
                corners = [(x, y, z) for x in (box[0], box[3]) for y in (box[1], box[4])
                           for z in (box[2], box[5])]
                getattr(result, key).append(bounds(transform(p) for p in corners))
        if self.collision_overrides:
            raise ModelError("apply cell collision overrides after model transforms")
        return result

    def translated(self, offset):
        return self.transformed(lambda p: add(p, offset), lambda n: n)

    def rotated(self, axis, degrees):
        return self.transformed(lambda p: rotate_axis(p, axis, degrees), lambda n: rotate_axis(n, axis, degrees))

    def scaled(self, factors):
        if not valid_vector(factors, 3) or any(abs(v) <= EPSILON for v in factors):
            raise ModelError("scale needs three finite, nonzero factors")
        return self.transformed(lambda p: tuple(x * f for x, f in zip(p, factors)),
                                lambda n: tuple(x / f for x, f in zip(n, factors)),
                                flip=sum(f < 0 for f in factors) % 2 == 1)

    @property
    def bounds(self):
        return bounds(p for face in self.faces for p in face.points)


def fan(corners):
    return [(corners[0], corners[i], corners[i + 1]) for i in range(1, len(corners) - 1)]


def planar_polygons(face):
    """Keep convex polygons intact for clipping. Ear-clip a planar concave polygon."""
    corners = face.corners
    face_normal = next((n for a, b, c in fan(corners) if (n := normal(a.pos, b.pos, c.pos))), None)
    if face_normal is None:
        raise ModelError(f"{face.source}: degenerate face")
    if any(abs(dot(sub(v.pos, corners[0].pos), face_normal)) > EPSILON for v in corners):
        raise ModelError(f"{face.source}: nonplanar face; triangulate it in the source")

    def turn(a, b, c):
        return dot(cross(sub(b.pos, a.pos), sub(c.pos, b.pos)), face_normal)

    def around(poly, i):
        return poly[i - 1], poly[i], poly[(i + 1) % len(poly)]

    # A concave polygon can start at a concave corner. Determine its winding
    # from the signed area of the whole planar polygon.
    signed_area = sum(turn(a, b, c) for a, b, c in fan(corners))
    if signed_area < 0:
        face_normal = mul(face_normal, -1)

    if all(turn(*around(corners, i)) >= -EPSILON for i in range(len(corners))):
        return [corners]

    remaining, triangles = list(corners), []
    while len(remaining) > 3:
        for i in range(len(remaining)):
            a, b, c = around(remaining, i)
            if turn(a, b, c) > EPSILON and not any(
                    turn(a, b, p) >= -EPSILON and turn(b, c, p) >= -EPSILON and turn(c, a, p) >= -EPSILON
                    for p in remaining if p is not a and p is not b and p is not c):
                triangles.append((a, b, c))
                del remaining[i]
                break
        else:
            raise ModelError(f"{face.source}: cannot triangulate polygon; check winding and self-intersection")
    triangles.append(tuple(remaining))
    return triangles
