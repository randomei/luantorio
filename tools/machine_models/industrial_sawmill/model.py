"""Horizontal woodworking line with a guarded circular saw and separate scrap outlets."""

from math import cos, pi, sin, tau

from tools.multiblock_modeler.industrial_parts import (
    electrical_connector, item_trough, ribbed_housing, status_indicator, ventilation_grille,
)
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, pipe


def cutting_disk(model):
    teeth = 16
    profile = []
    for tooth in range(teeth):
        # The upper edge is covered by the guard. Use its available detail
        # for the exposed lower teeth and the front face.
        tips = ((0, .368),) if tooth < teeth / 2 else ((0, .344), (.55, .395), (.77, .356))
        for fraction, radius in tips:
            angle = tau * (tooth + fraction) / teeth
            profile.append((.035 + radius * cos(angle), .003 + radius * sin(angle)))
    front, rear = -.062, -.022
    for i, point in enumerate(profile):
        next_point = profile[(i + 1) % len(profile)]
        p = (*point, front)
        q = (*next_point, front)
        r = (*next_point, rear)
        s = (*point, rear)
        model.face((p, q, r, s), "dark_steel")
        model.face((q, p, (.035, .003, front)), "blade")
        model.face((s, r, (.035, .003, rear)), "blade")
    cylinder(model, 2, -.096, .075, (.035, .003), .117, "dark_steel", n=8, end="steel")

    # A three-sided cap leaves the lower portion and the bright cutting edge visible.
    radius, inside = .438, .388
    z0, z1 = -.145, .148
    angles = [pi * i / 10 for i in range(11)]
    for left, right in zip(angles, angles[1:]):
        p = (.035 + radius * cos(left), .003 + radius * sin(left))
        q = (.035 + radius * cos(right), .003 + radius * sin(right))
        a = (.035 + inside * cos(left), .003 + inside * sin(left))
        b = (.035 + inside * cos(right), .003 + inside * sin(right))
        model.face(((*p, z0), (*q, z0), (*q, z1), (*p, z1)), "mill_green")
        model.face(((*p, z0), (*a, z0), (*b, z0), (*q, z0)), "hazard")
        model.face(((*q, z1), (*b, z1), (*a, z1), (*p, z1)), "steel")
    model.collision((-.408, -.375, -.145, .478, .443, .148))


def build_model(context):
    model = context.new_model()
    model.group = "industrial foundation"
    beveled_box(model, (-1.455, -1.31, -.455, 1.455, -.585, 2.455), "dark_steel", .10)
    box(model, (-1.42, -.648, -.418, 1.42, -.50, 2.42), "mill_green")
    for x in (-1.16, 1.16):
        for z in (-.22, .97, 2.21):
            box(model, (x - .17, -1.46, z - .17, x + .17, -1.29, z + .17), "iron")
    box(model, (-.44, -1.01, -.456, .44, -.834, -.438), "hazard", collision=False)

    model.group = "roller bed and line guides"
    box(model, (-1.40, -.499, -.314, 1.39, -.265, .335), "iron")
    for z in (-.288, .287):
        box(model, (-1.42, -.245, z - .035, 1.43, -.101, z + .035), "mill_green")
    for x in (-1.17, -.90, -.63, -.38, .50, .79, 1.08):
        cylinder(model, 2, -.258, .253, (x, -.208), .079, "steel", n=7, end="dark_steel", collision=False)
    item_trough(model, (-1.5, -.365), (-1.235, -.272), 0, .51, "steel")
    item_trough(model, (1.21, -.241), (1.5, -.365), 0, .53, "mill_green")

    model.group = "circular cutting blade and protective guard"
    cutting_disk(model)
    box(model, (-.153, -.499, .166, .473, -.185, .404), "dark_steel")
    for x in (-.42, .42):
        box(model, (x - .047, -.493, .151, x + .044, .111, .258), "mill_green")
    box(model, (-.396, .089, .151, .43, .165, .226), "mill_green")

    model.group = "drive, belt cover and LV input"
    cylinder(model, 2, .073, .62, (.035, .003), .057, "iron", n=8, end="steel")
    ribbed_housing(model, 2, (.057, -.006, .86), .61, .184, ribs=3)
    box(model, (-.277, -.499, .566, .391, -.184, 1.263), "dark_steel")
    for x in (-1.18, -.82):
        box(model, (x - .097, -.499, .73, x + .097, .099, 2.19), "mill_green")
    beveled_box(model, (-1.33, -.238, .83, -.65, .195, 1.81), "steel", .05)
    grille = context.new_model()
    ventilation_grille(grille, (0, 0, 0), .41, .255, .041, bars=4)
    model.combine(grille.rotated((0, 1, 0), 90).translated((-1.322, -.003, 1.24)))
    box(model, (-.26, -.499, 1.865, .31, .264, 2.424), "dark_steel")
    electrical_connector(model, 2, (0, 0, 2.419), .162, .149, contact="copper")

    model.group = "sawdust extraction"
    pipe(model, [(.27, .03, .17), (.49, .03, .41), (.49, -.115, .99), (.83, -.115, .99)],
         .068, "dust_channel", segments=7, bend_steps=2, bend_radius=.105, smooth=False)
    box(model, (.73, -.499, .71, 1.26, -.235, 1.27), "dark_steel")
    box(model, (.70, -.274, .762, 1.01, -.081, 1.218), "dust_channel")
    item_trough(model, (.96, -.231), (1.5, -.365), 1, .49, "dust_channel")

    model.group = "rear bark collection and chute"
    box(model, (-1.335, -.499, 1.84, -.694, -.325, 2.324), "iron")
    box(model, (-.835, -.164, 1.518, .92, -.096, 2.206), "bark_channel")
    for z in (1.507, 2.177):
        box(model, (-.841, -.155, z, .901, .020, z + .067), "steel")
    for x in (-.72, .66):
        box(model, (x, -.499, 1.592, x + .107, -.154, 1.81), "dark_steel")
    box(model, (.822, -.499, 1.734, 1.19, -.249, 2.291), "dark_steel")
    item_trough(model, (.875, -.109), (1.5, -.365), 2, .59, "bark_channel")

    model.group = "front operator console"
    beveled_box(model, (-.341, -.499, -.463, .346, -.176, -.218), "iron", .037)
    box(model, (-.26, -.413, -.497, .25, -.219, -.447), "dark_steel", "panel")
    status_indicator(model, (.286, -.312, -.492), .079, .091, .011, "indicator_on")
    return model
