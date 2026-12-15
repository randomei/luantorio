"""Original Coal Power Plant silhouette, mechanical detail and reviewed nodeboxes."""

from tools.multiblock_modeler.primitives import box, cylinder


def foundation(model, x, z):
    # Small gaps on the skin distinguish individual plates over the continuous frame.
    left, right = (.493 if x == -1 else .5), (.493 if x == 1 else .5)
    front, back = (.493 if z == 0 else .5), (.493 if z == 2 else .5)
    box(model, (x - left, -1.5, z - front, x + right, -1.18, z + back), "slab")
    box(model, (x - .48, -1.18, z - .48, x + .48, -1.07, z + .48), "deck")
    if z in (0, 2):
        rim = z - .5 if z == 0 else z + .46
        box(model, (x - .47, -1.34, rim, x + .47, -1.22, rim + .04), "stripe")
    if x in (-1, 1):
        rim = x - .5 if x == -1 else x + .46
        box(model, (rim, -1.34, z - .45, rim + .04, -1.22, z + .45), "stripe")
    box(model, (x - .27, -1.07, z - .24, x + .27, -.55, z + .24), "iron")
    box(model, (x - .40, -.57, z - .30, x + .40, -.50, z + .30), "steel")
    boxes = [(-.5, -.5, -.5, .5, -.07, .5), (-.27, -.07, -.24, .27, .43, .24),
             (-.40, .43, -.30, .40, .50, .30)]
    model.box_override((x, -1, z), collision=boxes, selection=boxes)


def equipment(model):
    # Coal hopper and control panel on the front of the assembly.
    box(model, (-.46, -.5, -.41, .46, .32, .39), "iron")
    box(model, (-.42, -.14, -.485, .44, .24, -.409), "steel", "panel")
    box(model, (-.35, -.42, -.471, .36, -.16, -.409), "metal", "grate")
    box(model, (-1.38, -.5, -.33, -.54, -.06, .37), "iron")
    box(model, (-1.45, -.28, -.24, -.58, .12, .29), "coal")
    box(model, (-1.50, -.44, -.28, -1.40, -.10, .32), "metal")
    box(model, (-1.46, -.42, -.17, -.66, -.36, .20), "black")
    box(model, (-1.28, .10, -.21, -.64, .16, .26), "brass")
    # Combustion chamber and cylindrical boiler cross both vertical and horizontal seams.
    box(model, (-1.29, -.50, .46, .42, -.10, 1.53), "iron")
    box(model, (-1.18, -.35, .50, .31, .06, 1.52), "brick")
    cylinder(model, 2, .08, .27, (-.47, .63), .50, "iron", end="rib", end_radius=.68)
    cylinder(model, 2, .27, 1.38, (-.47, .63), .68, "boiler", end="iron")
    cylinder(model, 2, 1.38, 1.49, (-.47, .63), .68, "iron", end="boiler", end_radius=.60)
    for z in (.35, .99, 1.31):
        cylinder(model, 2, z, z + .075, (-.47, .63), .714, "brass", n=12, end=None)
    box(model, (-1.32, -.50, 1.31, -.61, -.11, 2.26), "iron")
    box(model, (-1.32, -.43, 1.56, -.62, .46, 2.34), "brick")
    cylinder(model, 1, .34, .58, (2, -1), .34, "iron", n=8, end="iron")
    cylinder(model, 1, .54, 1.38, (2, -1), .25, "metal", bore=.16, n=10)
    cylinder(model, 1, 1.34, 1.48, (2, -1), .33, "black", bore=.16, n=10, end="metal")
    # Feedwater fitting and pump crossbar. Steam pipes remain decorative.
    cylinder(model, 0, -1.50, -1.18, (.04, 2), .21, "brass", n=12, end="water")
    cylinder(model, 0, -1.30, -.27, (.04, 2), .12, "brass", n=10)
    box(model, (-.48, -.50, 1.57, .41, -.15, 2.40), "steel")
    cylinder(model, 1, -.27, .33, (2, -.24), .21, "steel", n=10, end="water")
    cylinder(model, 0, -.99, .99, (.37, 1.2), .106, "brass", n=10, end="brass")
    cylinder(model, 1, .28, .96, (1.20, .04), .106, "brass", n=10, end="brass")
    cylinder(model, 0, -.06, .97, (.93, 1.2), .114, "brass", n=10, end="brass")
    # Generator, turbine body, coupling, and insulated rear MV socket.
    box(model, (.59, -.50, -.39, 1.40, -.31, 1.46), "iron")
    cylinder(model, 2, -.36, .49, (1, .03), .37, "steel", n=12, end="panel")
    for z in (-.22, -.04, .14, .32):
        cylinder(model, 2, z, z + .06, (1, .03), .400, "rib", n=12)
    cylinder(model, 2, .46, .61, (1, .10), .26, "metal", n=12)
    cylinder(model, 2, .52, .70, (1, .22), .32, "iron", n=12, end="metal", end_radius=.46)
    cylinder(model, 2, .70, 1.33, (1, .22), .45, "steel", n=12)
    cylinder(model, 2, .77, .87, (1, .22), .49, "brass", n=12)
    cylinder(model, 2, 1.30, 1.49, (1, .22), .46, "rib", n=12, end="steel", end_radius=.32)
    cylinder(model, 0, .90, 1.36, (.51, 1.18), .15, "metal", n=10, end="rib")
    box(model, (.62, -.50, 1.50, 1.37, -.27, 2.42), "iron")
    cylinder(model, 2, 1.44, 2.44, (1, .01), .145, "black", n=10)
    for z in (1.82, 2.02, 2.22, 2.34):
        cylinder(model, 2, z, z + .075, (1, .01), .24, "insulator", n=10)
    cylinder(model, 2, 2.42, 2.50, (1, 0), .174, "brass", n=12, end="insulator")


def plant_boxes(model):
    # Local AABBs approximate solid envelopes without filling open bays or enclosing the chimney.
    parts = {
        (-1, 0, 0): [(-.48, -.50, -.32, .44, .15, .34)],
        (0, 0, 0): [(-.46, -.50, -.47, .46, .32, .38), (-.50, .32, .20, .13, .50, .50)],
        (1, 0, 0): [(-.40, -.50, -.36, .40, .40, .49)],
        (-1, 0, 1): [(-.30, -.50, -.50, .50, -.09, .50), (-.14, -.02, -.50, .50, .50, .49)],
        (0, 0, 1): [(-.50, -.50, -.50, .40, -.09, .50), (-.50, -.02, -.50, .17, .50, .49)],
        (1, 0, 1): [(-.40, -.50, -.50, .40, -.30, .49), (-.40, -.21, -.40, .40, .50, .48)],
        (-1, 0, 2): [(-.31, -.50, -.50, .37, .46, .34), (-.50, -.15, -.17, -.30, .19, .17)],
        (0, 0, 2): [(-.47, -.50, -.42, .39, -.13, .40), (-.42, -.13, -.18, -.05, .32, .18)],
        (1, 0, 2): [(-.36, -.50, -.50, .36, -.27, .41), (-.22, -.20, -.50, .22, .22, .50)],
        (-1, 1, 0): [(0, -.50, -.42, .50, .22, .50), (-.12, -.46, -.20, .05, -.13, .50)],
        (0, 1, 0): [(-.50, -.50, -.42, .14, .22, .50)],
        (-1, 1, 1): [(-.12, -.50, -.50, .50, .12, .48), (.15, .12, -.50, .50, .30, .46)],
        (0, 1, 1): [(-.50, -.50, -.50, .17, .10, .48), (-.50, .10, -.50, -.17, .30, .46),
                    (-.11, -.16, .10, .50, .04, .30)],
        (1, 1, 1): [(-.33, -.50, -.42, .33, .18, .42), (-.50, -.16, .10, .10, .04, .30)],
        (-1, 1, 2): [(-.23, -.50, -.23, .23, .35, .23), (-.31, .35, -.31, .31, .48, .31)],
    }
    for offset, boxes in parts.items():
        model.box_override(offset, collision=boxes, selection=boxes)


def build_model(context):
    model = context.new_model()
    model.group = "foundation"
    for z in range(3):
        for x in (-1, 0, 1):
            foundation(model, x, z)
    model.group = "plant machinery"
    equipment(model)
    plant_boxes(model)
    return model
