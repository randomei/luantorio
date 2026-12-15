"""Formed MV Assembler in controller-relative node coordinates."""

from math import atan2, degrees, hypot

from tools.multiblock_modeler.industrial_parts import (
    electrical_connector, item_feed_opening, status_indicator, ventilation_grille,
)
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, pipe


def chute(context, model, center, width, height, depth, material, angle):
    rim = context.new_model()
    item_feed_opening(rim, (0, 0, 0), width, height, depth,
                      material=material, wall_fraction=.20)
    model.combine(rim.rotated((0, 1, 0), angle).translated(center))


def belt_guide(context, model, left, right, z, width):
    """Match the adjacent conveyor deck and rise to the opening's lip."""
    dx, dy = right[0] - left[0], right[1] - left[1]
    length = hypot(dx, dy)
    guide = context.new_model()
    box(guide, (0, -.048, -width / 2, length, 0, width / 2), "steel")
    model.combine(guide.rotated((0, 0, 1), degrees(atan2(dy, dx))).translated((*left, z)))


def arm_link(context, model, src, dst, z, depth, width, material):
    dx, dy = dst[0] - src[0], dst[1] - src[1]
    length = hypot(dx, dy)
    link = context.new_model()
    link.group = "beveled actuator link"
    beveled_box(link, (-.075, -width / 2, -depth / 2, length + .075, width / 2, depth / 2),
                material, .035)
    model.combine(link.rotated((0, 0, 1), degrees(atan2(dy, dx))).translated((*src, z)))


def build_model(context):
    model = context.new_model()
    model.group = "shared reinforced platform"
    beveled_box(model, (-1.47, -1.02, -.47, 1.47, -.527, 1.47), "dark_steel", .11)
    box(model, (-1.42, -.597, -.423, 1.42, -.495, 1.41), "steel")
    for x in (-1.18, 0, 1.18):
        for z in (-.26, 1.23):
            box(model, (x - .21, -1.457, z - .16, x + .21, -1.003, z + .16), "dark_steel")
        box(model, (x - .17, -.887, -.474, x + .17, -.794, -.447), "hazard", collision=False)

    model.group = "two material intakes"
    chute(context, model, (-1.265, .015, -.045), .62, .39, .47, "feed_blue", 90)
    chute(context, model, (-1.27, .01, .98), .71, .43, .46, "feed_green", 90)
    belt_guide(context, model, (-1.498, -.374), (-1.176, -.139), -.045, .48)
    belt_guide(context, model, (-1.498, -.374), (-1.176, -.157), .98, .56)
    box(model, (-1.29, -.495, -.30, -.71, -.175, .23), "dark_steel")
    box(model, (-1.29, -.495, .66, -.66, -.198, 1.29), "dark_steel")
    box(model, (-1.039, -.19, -.242, -.55, -.13, .154), "steel")
    box(model, (-1.04, -.215, .72, -.55, -.14, 1.24), "steel")
    box(model, (-1.07, .184, -.217, -.964, .235, .132), "feed_blue")
    box(model, (-1.074, .202, .77, -.966, .266, 1.19), "feed_green")

    model.group = "workbench and discharge"
    box(model, (-.48, -.497, -.30, .45, -.21, .53), "dark_steel")
    beveled_box(model, (-.51, -.211, -.331, .61, -.063, .621), "steel", .044)
    box(model, (-.30, -.071, -.17, .41, -.033, .407), "iron")
    beveled_box(model, (.112, -.034, .22, .316, .015, .35), "steel", .011)
    for z in (-.14, .37):
        box(model, (-.22, -.035, z - .033, .34, .017, z + .033), "brass", collision=False)
    chute(context, model, (1.285, -.013, 0), .54, .34, .43, "steel", -90)
    belt_guide(context, model, (1.174, -.145), (1.498, -.374), 0, .39)
    box(model, (.58, -.495, -.25, 1.34, -.168, .25), "dark_steel")
    box(model, (.57, -.17, -.219, 1.07, -.096, .219), "steel")
    for z in (-.229, .229):
        box(model, (.58, -.096, z - .025, 1.083, -.003, z + .025), "hazard")

    model.group = "controller and task light"
    beveled_box(model, (-.37, -.417, -.478, .38, -.058, -.249), "dark_steel", .046)
    box(model, (-.294, -.347, -.498, .275, -.101, -.454), "dark_steel", "panel")
    status_indicator(model, (.312, -.219, -.494), .087, .13, .008, "indicator_on")
    box(model, (-.17, .365, .313, .36, .445, .49), "dark_steel")
    box(model, (-.131, .342, .300, .319, .372, .477), "indicator_on", collision=False)

    model.group = "rear frame and electrical service"
    for x in (-1.32, .26):
        box(model, (x - .103, -.50, 1.151, x + .103, 1.179, 1.385), "dark_steel")
        box(model, (x - .064, .512, 1.137, x + .064, 1.13, 1.153), "steel", collision=False)
    beveled_box(model, (-1.422, 1.047, 1.145, .363, 1.282, 1.398), "steel", .038)
    box(model, (-1.39, 1.018, 1.19, .33, 1.055, 1.335), "hazard", collision=False)
    box(model, (.71, -.497, .694, 1.291, .281, 1.394), "dark_steel")
    electrical_connector(model, 2, (1, 0, 1.413), .174, .173)
    for x in (.805, 1.151):
        box(model, (x, -.242, 1.355, x + .04, .242, 1.441), "steel")
    vent = context.new_model()
    ventilation_grille(vent, (0, 0, 0), .466, .282, .064, bars=4)
    model.combine(vent.rotated((0, 1, 0), 90).translated((1.296, -.144, 1.01)))

    model.group = "robot swivel and lower arm"
    cylinder(model, 1, -.495, .20, (.72, -.75), .206, "dark_steel", n=8, end="steel")
    cylinder(model, 1, .185, .388, (.72, -.75), .267, "robot_orange", n=10, end="iron")
    box(model, (-.94, .36, .328, -.62, .673, .852), "robot_orange")
    shoulder, elbow, wrist = (-.78, .623), (-.54, 1.231), (.218, .899)
    arm_link(context, model, shoulder, elbow, .333, .236, .259, "robot_orange")
    arm_link(context, model, elbow, wrist, .333, .197, .228, "robot_orange")
    for (x, y), radius in ((shoulder, .183), (elbow, .161), (wrist, .116)):
        cylinder(model, 2, .17, .486, (x, y), radius, "steel", n=8, end="dark_steel")
        cylinder(model, 2, .144, .173, (x, y), radius * .44, "brass", n=6,
                 end="brass", collision=False)
    pipe(model, [(-.837, .701, .468), (-.61, 1.19, .469), (-.479, 1.246, .47),
                 (.159, .978, .444)], .021, "insulation", segments=5, bend_steps=2, bend_radius=.055)

    model.group = "tool head and paired gripper"
    cylinder(model, 1, .396, .892, (.338, .215), .069, "steel", n=8, end="iron")
    box(model, (.096, .325, .237, .334, .433, .431), "dark_steel")
    for x in (.099, .286):
        box(model, (x, .184, .261, x + .045, .34, .406), "steel")
        tip_x = x + (.029 if x < .20 else -.034)
        box(model, (tip_x, .178, .275, tip_x + .052, .218, .391), "brass")
    return model
