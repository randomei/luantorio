"""Dry shaker with a tilted screen and separate lower and rear outlets."""

from math import atan2, cos, degrees, hypot, sin, tau

from tools.multiblock_modeler.industrial_parts import electrical_connector, ribbed_housing, status_indicator
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, pipe


def chute(model, first, last, z, width, lining):
    """Open trough between the machine and the adjacent conveyor deck."""
    x0, y0 = first
    x1, y1 = last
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


def hopper(model):
    lower = [(-1.16, -.09, -.12), (-.68, -.09, -.12), (-.68, -.09, .24), (-1.16, -.09, .24)]
    upper = [(-1.38, .44, -.31), (-.50, .44, -.31), (-.50, .44, .36), (-1.38, .44, .36)]
    inner = [(x + dx, y, z + dz) for (x, y, z), (dx, dz) in
             zip(upper, ((.05, .05), (-.05, .05), (-.05, -.05), (.05, -.05)))]
    for i in range(4):
        j = (i + 1) % 4
        model.face((lower[i], upper[i], upper[j], lower[j]), "steel")
        model.face((upper[i], inner[i], inner[j], upper[j]), "gravel_ochre")
        model.face((lower[j], inner[j], inner[i], lower[i]), "dark_steel")
    model.face(tuple(reversed(lower)), "insulation")
    model.collision((-.99, -.23, -.15, -.64, -.09, .22))


def spring(model, x, z):
    points = []
    for i in range(11):
        turn = i / 10
        angle = turn * 2 * tau
        points.append((x + .072 * cos(angle), -.339 + .215 * turn, z + .072 * sin(angle)))
    pipe(model, points, .015, "steel", segments=3, bend_steps=1, bend_radius=.020, smooth=False)
    box(model, (x - .095, -.355, z - .095, x + .095, -.324, z + .095), "dark_steel")
    box(model, (x - .095, -.133, z - .095, x + .095, -.102, z + .095), "dark_steel")


def build_model(context):
    model = context.new_model()
    model.group = "low shared chassis"
    beveled_box(model, (-1.45, -1.32, -.455, 1.45, -.61, 1.455), "dark_steel", .095)
    box(model, (-1.42, -.655, -.418, 1.42, -.5, 1.418), "steel")
    for x in (-1.17, 1.17):
        for z in (-.24, 1.24):
            box(model, (x - .18, -1.47, z - .17, x + .18, -1.30, z + .17), "iron")
    box(model, (-.44, -.98, -.455, .44, -.81, -.440), "hazard", collision=False)

    model.group = "left intake and hopper"
    hopper(model)
    chute(model, (-1.5, -.365), (-1.05, -.176), 0, .48, "iron")
    box(model, (-1.15, -.499, -.237, -.70, -.21, .26), "dark_steel")
    box(model, (-.72, -.168, -.151, -.395, -.093, .25), "gravel_ochre")

    model.group = "sprung separator and fine material pan"
    for x in (-.43, .64):
        for z in (.12, 1.00):
            box(model, (x - .115, -.499, z - .11, x + .115, -.355, z + .11), "steel")
            spring(model, x, z)
    box(model, (-.56, -.135, .001, .81, -.092, 1.24), "dark_steel")
    screen = context.new_model()
    length = hypot(1.17, .24)
    box(screen, (-.59, -.055, 0, .80, 0, length), "woven_screen")
    for x in (-.61, .77):
        box(screen, (x, -.064, -.015, x + .07, .082, length + .015), "product_teal")
    for z in (.015, .408, .803, 1.17):
        box(screen, (-.565, .004, z, .77, .027, z + .041), "steel", collision=False)
    model.combine(screen.rotated((1, 0, 0), degrees(atan2(.24, 1.17))).translated((0, .355, -.022)))

    model.group = "parallel fine and coarse chutes"
    box(model, (.68, -.499, -.265, 1.18, -.25, .263), "dark_steel")
    box(model, (.69, -.24, -.25, .918, -.105, .241), "product_teal")
    chute(model, (.86, -.181), (1.5, -.365), 0, .58, "product_teal")
    box(model, (.687, -.499, .71, 1.221, -.278, 1.29), "dark_steel")
    box(model, (.615, -.165, .826, .946, .115, 1.228), "gravel_ochre")
    chute(model, (.88, -.051), (1.5, -.365), 1, .61, "gravel_ochre")

    model.group = "rear motor and copper connection"
    box(model, (-1.348, -.499, .72, -.725, -.275, 1.412), "iron")
    ribbed_housing(model, 2, (-1.04, -.081, .98), .74, .171, ribs=3)
    cylinder(model, 0, -1.027, -.43, (-.079, .85), .062, "iron", n=8, end="steel")
    cylinder(model, 0, -.78, -.586, (-.136, .85), .164, "gravel_ochre", n=10, end="iron")
    box(model, (-.24, -.499, 1.095, .24, .219, 1.424), "dark_steel")
    electrical_connector(model, 2, (0, 0, 1.418), .164, .158, contact="copper")

    model.group = "controller and status lamp"
    beveled_box(model, (-.361, -.498, -.466, .367, -.167, -.119), "iron", .039)
    box(model, (-.289, -.427, -.494, .275, -.206, -.454), "dark_steel", "panel")
    status_indicator(model, (.297, -.300, -.491), .078, .105, .014, "indicator_on")
    return model
