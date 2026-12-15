"""Parametric primitives. Dimensions and coordinates are in node units."""

from math import acos, cos, degrees, sin, tan, tau

from . import ModelError
from .geometry import EPSILON, Model, UV, add, cross, dot, length, mul, rotate_axis, sub, unit, valid_vector


def box(model, bounds, material, front=None, *, collision=True):
    a, b, c, d, e, f = bounds
    if not valid_vector(bounds, 6) or any(lo >= hi for lo, hi in zip(bounds, bounds[3:])):
        raise ModelError("box needs finite, increasing bounds")
    source = model.source("box")
    def face(points, surface=material, uv=UV):
        model.face(points, surface, uv, source=source)
    face(((a, b, c), (a, e, c), (d, e, c), (d, b, c)), front or material,
         ((0, 1), (0, 0), (1, 0), (1, 1)))
    face(((d, b, f), (d, e, f), (a, e, f), (a, b, f)))
    face(((a, b, f), (a, e, f), (a, e, c), (a, b, c)))
    face(((d, b, c), (d, e, c), (d, e, f), (d, b, f)))
    face(((a, b, f), (a, b, c), (d, b, c), (d, b, f)))
    face(((a, e, c), (a, e, f), (d, e, f), (d, e, c)))
    if collision:
        model.collision(bounds)


def cylinder(model, axis, first, last, center, radius, material, *, n=12, end=None,
             end_radius=None, bore=0, inner_material="black", smooth=False, collision=True):
    """Cylinder, frustum or hollow tube. Center uses the other axes cyclically."""
    end_radius = radius if end_radius is None else end_radius
    if axis not in (0, 1, 2) or not valid_vector(center, 2) or not valid_vector((first, last, radius, end_radius, bore), 5) or first >= last or not (0 <= bore < min(radius, end_radius)) or not isinstance(n, int) or not 3 <= n <= 256:
        raise ModelError("cylinder needs a principal axis, a positive length/radius, a smaller bore and 3–256 segments")
    a, b = (axis + 1) % 3, (axis + 2) % 3
    source = model.source("cylinder")
    angles = [tau * (i + 0.5) / n for i in range(n)]

    def ring(depth, r):
        result = []
        for angle in angles:
            pos = [0, 0, 0]
            pos[axis], pos[a], pos[b] = depth, center[0] + r * cos(angle), center[1] + r * sin(angle)
            result.append(tuple(pos))
        return result

    start, stop = ring(first, radius), ring(last, end_radius)
    normals = None
    if smooth:
        axial_slope = (radius - end_radius) / (last - first)
        normals = []
        for angle in angles:
            direction = [0, 0, 0]
            direction[axis], direction[a], direction[b] = axial_slope, cos(angle), sin(angle)
            normals.append(unit(direction))
    if bore:
        inner_start, inner_stop = ring(first, bore), ring(last, bore)
    for i in range(n):
        j = (i + 1) % n
        model.face((start[i], start[j], stop[j], stop[i]), material,
                   normals=(normals[i], normals[j], normals[j], normals[i]) if smooth else None, source=source)
        if bore:
            model.face((inner_start[j], inner_start[i], inner_stop[i], inner_stop[j]), inner_material, source=source)
            model.face((start[j], start[i], inner_start[i], inner_start[j]), end or material, source=source)
            model.face((stop[i], stop[j], inner_stop[j], inner_stop[i]), end or material, source=source)
        elif end:
            uvs = [(0.5 + 0.48 * cos(angles[k]), 0.5 + 0.48 * sin(angles[k])) for k in (i, j)]
            p, q = ring(first, 0)[0], ring(last, 0)[0]
            model.face((start[j], start[i], p), end, (*reversed(uvs), (0.5, 0.5)), source=source)
            model.face((stop[i], stop[j], q), end, (*uvs, (0.5, 0.5)), source=source)
    if collision and not bore:
        hint = [0] * 6
        hint[axis], hint[axis + 3] = first, last
        for k, coordinate in zip((a, b), center):
            hint[k], hint[k + 3] = coordinate - max(radius, end_radius), coordinate + max(radius, end_radius)
        model.collision(hint)


def panel(model, center, width, height, material, *, u=(1, 0, 0), v=(0, 1, 0)):
    if width <= 0 or height <= 0 or abs(dot(unit(u), unit(v))) > EPSILON:
        raise ModelError("panel requires positive dimensions and perpendicular axes")
    right, up = mul(unit(u), width / 2), mul(unit(v), height / 2)
    model.face((sub(sub(center, right), up), add(sub(center, up), right),
                add(add(center, right), up), add(sub(center, right), up)), material,
               ((0, 1), (1, 1), (1, 0), (0, 0)), source=model.source("panel"))


def beveled_box(model, bounds, material, bevel, *, edge=None):
    """Box with four beveled vertical corners and flat top and bottom."""
    a, b, c, d, e, f = bounds
    if not 0 < 2 * bevel < min(d - a, f - c) or b >= e:
        raise ModelError("bevel must be positive and smaller than half the box width and depth")
    ring = [(a + bevel, c), (d - bevel, c), (d, c + bevel), (d, f - bevel),
            (d - bevel, f), (a + bevel, f), (a, f - bevel), (a, c + bevel)]
    lower = [(x, b, z) for x, z in ring]
    upper = [(x, e, z) for x, z in ring]
    cap_uv = [((x - a) / (d - a), (z - c) / (f - c)) for x, z in ring]
    source = model.source("beveled box")
    model.face(lower, material, cap_uv, source=source)
    model.face(upper[::-1], material, cap_uv[::-1], source=source)
    for i in range(8):
        j = (i + 1) % 8
        model.face((lower[i], upper[i], upper[j], lower[j]),
                   edge if edge and i % 2 else material, source=source)
    model.collision((a, b, c + bevel, d, e, f - bevel))
    model.collision((a + bevel, b, c, d - bevel, e, f))


def pipe(model, points, radius, material, *, segments=12, bend_steps=4, bend_radius=None, smooth=True):
    """Straight or rounded-elbow pipe swept through the given 3D path."""
    if len(points) < 2 or not 3 <= segments <= 128 or not 1 <= bend_steps <= 32 or radius <= 0:
        raise ModelError("pipe needs two distinct points, a positive radius and valid segment counts")
    directions = [unit(sub(b, a)) for a, b in zip(points, points[1:])]
    bend_radius = bend_radius if bend_radius is not None else 2 * radius
    if bend_radius <= 0:
        raise ModelError("bend radius must be positive")
    path = [(points[0], directions[0])]
    for i, point in enumerate(points[1:-1], 1):
        a, b = directions[i - 1], directions[i]
        turn = acos(max(-1, min(1, dot(a, b))))
        if turn <= EPSILON:
            continue
        if length(cross(a, b)) <= EPSILON:
            raise ModelError("pipe path reverses direction at an elbow")
        axis = unit(cross(a, b))
        # Bound the inset to keep adjacent elbows from crossing.
        inset = min(bend_radius * tan(turn / 2), .45 * length(sub(point, points[i - 1])),
                    .45 * length(sub(points[i + 1], point)))
        r = inset / tan(turn / 2)
        start = sub(point, mul(a, inset))
        center = add(start, mul(cross(axis, a), r))
        for step in range(bend_steps + 1):
            angle = degrees(turn) * step / bend_steps
            path.append((add(center, rotate_axis(sub(start, center), axis, angle)), rotate_axis(a, axis, angle)))
    path.append((points[-1], directions[-1]))

    rings, perpendicular = [], None
    for point, tangent in path:
        if perpendicular is not None:
            perpendicular = sub(perpendicular, mul(tangent, dot(perpendicular, tangent)))
        if perpendicular is None or length(perpendicular) <= EPSILON:
            perpendicular = cross((0, 1, 0) if abs(tangent[1]) < .9 else (1, 0, 0), tangent)
        right = perpendicular = unit(perpendicular)
        up = cross(tangent, right)
        normals = [add(mul(right, cos(tau * i / segments)), mul(up, sin(tau * i / segments))) for i in range(segments)]
        rings.append(([add(point, mul(n, radius)) for n in normals], normals))

    source = model.source("pipe")
    for (first, na), (last, nb) in zip(rings, rings[1:]):
        for i in range(segments):
            j = (i + 1) % segments
            points = (first[i], first[j], last[j], last[i])
            normals = (na[i], na[j], nb[j], nb[i])
            for indices in ((0, 1, 2), (0, 2, 3)):
                model.face(tuple(points[k] for k in indices), material, tuple(UV[k] for k in indices),
                           tuple(normals[k] for k in indices) if smooth else None, source=source)
