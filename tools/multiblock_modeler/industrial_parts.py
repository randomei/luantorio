"""Small reusable industrial details assembled from the primitive library."""

from . import ModelError
from .primitives import box, cylinder


def flange(model, axis, center, depth, outer, inner, material="steel", *, segments=12, face=None):
    cylinder(model, axis, center[axis] - depth / 2, center[axis] + depth / 2,
             (center[(axis + 1) % 3], center[(axis + 2) % 3]), outer,
             material, n=segments, bore=inner, end=face)


def reinforcement_band(model, axis, center, width, radius, material="dark_steel", *, segments=12):
    cylinder(model, axis, center[axis] - width / 2, center[axis] + width / 2,
             (center[(axis + 1) % 3], center[(axis + 2) % 3]), radius,
             material, n=segments, collision=False)


def bolt_head(model, center, radius, height, material="steel", *, axis=1):
    flange(model, axis, center, height, radius, 0, material, segments=6, face=material)


def platform(model, center, width, depth, height, material="dark_steel"):
    x, y, z = center
    box(model, (x - width / 2, y - height / 2, z - depth / 2,
                x + width / 2, y + height / 2, z + depth / 2), material)


def support(model, center, width, depth, height, material="steel"):
    platform(model, center, width, depth, height, material)


def riveted_panel(model, center, width, height, depth, material="panel", *, rivets="steel"):
    x, y, z = center
    box(model, (x - width / 2, y - height / 2, z - depth / 2,
                x + width / 2, y + height / 2, z + depth / 2), material)
    radius = min(width, height) * .045
    for px in (x - width * .39, x + width * .39):
        for py in (y - height * .38, y + height * .38):
            bolt_head(model, (px, py, z - depth / 2), radius, radius * .7, rivets, axis=2)


def ventilation_grille(model, center, width, height, depth, *, bars=5, frame="dark_steel", openings="insulation"):
    x, y, z = center
    box(model, (x - width / 2, y - height / 2, z - depth / 2,
                x + width / 2, y + height / 2, z + depth / 2), openings)
    pitch = height / (bars + 1)
    for i in range(1, bars + 1):
        cy = y - height / 2 + i * pitch
        box(model, (x - width * .44, cy - pitch * .21, z - depth * .65,
                    x + width * .44, cy + pitch * .21, z - depth * .44), frame, collision=False)


def ribbed_housing(model, axis, center, length, radius, *, ribs=4, material="steel", bands="dark_steel"):
    flange(model, axis, center, length, radius, 0, material, face=material)
    for i in range(ribs):
        band = list(center)
        band[axis] += length * ((i + 1) / (ribs + 1) - .5)
        reinforcement_band(model, axis, band, length / (ribs + 1) * .26, radius * 1.08, bands)


def status_indicator(model, center, width, height, depth, material="indicator_off"):
    x, y, z = center
    box(model, (x - width / 2, y - height / 2, z - depth / 2,
                x + width / 2, y + height / 2, z + depth / 2), material, collision=False)


def control_panel(model, center, width, height, depth, *, material="panel", indicator="indicator_off"):
    riveted_panel(model, center, width, height, depth, material)
    x, y, z = center
    status_indicator(model, (x + width * .27, y, z - depth * .55), width * .12, height * .22, depth * .2, indicator)


def electrical_connector(model, axis, center, depth, radius, *, housing="insulation", contact="electrum"):
    flange(model, axis, center, depth, radius, 0, housing, face=contact)


def fluid_connector(model, axis, center, depth, radius, bore, *, material="brass"):
    flange(model, axis, center, depth, radius, bore, material, face=material)


def item_feed_opening(model, center, width, height, depth, *, material="steel", interior="insulation",
                      wall_fraction=.16):
    if not 0 < wall_fraction < .5 or min(width, height, depth) <= 0:
        raise ModelError("feed opening needs positive dimensions and walls thinner than half the opening")
    x, y, z = center
    a, b, d, e = x - width / 2, y - height / 2, x + width / 2, y + height / 2
    c, f = z - depth / 2, z + depth / 2
    side, rim = width * wall_fraction, height * wall_fraction
    box(model, (a, b, c, a + side, e, f), material, interior)
    box(model, (d - side, b, c, d, e, f), material, interior)
    box(model, (a + side, b, c, d - side, b + rim, f), material, interior)
    box(model, (a + side, e - rim, c, d - side, e, f), material, interior)


def item_trough(model, start, end, z, width, lining="steel"):
    """Open sloped deck along X, with a square lip for a belt contact."""
    x0, y0 = start
    x1, y1 = end
    left, right = z - width / 2, z + width / 2
    for a, b, rise, material in (
        (left, right, -.048, lining),
        (left, left + .052, .084, "steel"),
        (right - .052, right, .084, "steel"),
    ):
        p, q, r, s = (x0, y0, a), (x0, y0, b), (x1, y1, b), (x1, y1, a)
        t, u, v, w = (x0, y0 + rise, a), (x0, y0 + rise, b), (x1, y1 + rise, b), (x1, y1 + rise, a)
        for face in ((p, q, r, s), (w, v, u, t), (t, p, s, w), (v, r, q, u), (w, s, r, v), (u, q, p, t)):
            model.face(face if rise < 0 else tuple(reversed(face)), material)
    model.collision((x0, min(y0, y1) - .048, left, x1, max(y0, y1), right))
