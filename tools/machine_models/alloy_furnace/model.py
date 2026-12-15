"""Compact LV induction furnace with two separate feed assemblies."""

from tools.multiblock_modeler.industrial_parts import (
    electrical_connector, item_feed_opening, item_trough, status_indicator, ventilation_grille,
)
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, pipe


def port_housing(context, model, z, y, width, height, depth, material):
    rim = context.new_model()
    item_feed_opening(rim, (0, 0, 0), width, height, depth, material=material)
    model.combine(rim.rotated((0, 1, 0), 90).translated((-1.5 + depth / 2, y, z)))


def build_model(context):
    model = context.new_model()
    model.group = "metal platform and refractory plinth"
    beveled_box(model, (-1.463, -1.32, -.462, 1.463, -.569, 1.462), "dark_steel", .096)
    box(model, (-1.416, -.649, -.425, 1.416, -.5, 1.419), "steel")
    for x in (-1.16, 0, 1.16):
        for z in (-.23, 1.20):
            box(model, (x - .17, -1.46, z - .155, x + .17, -1.29, z + .155), "iron")
    box(model, (-.41, -.988, -.463, .41, -.817, -.448), "hazard", collision=False)

    model.group = "central crucible and induction rings"
    axis = (.576, .026)  # vertical cylinder takes its center in Z, X order
    cylinder(model, 1, -.499, -.337, axis, .614, "dark_steel", n=14, end="steel")
    cylinder(model, 1, -.341, .245, axis, .546, "firebrick", n=14, end="refractory")
    for low, high in ((-.277, -.220), (-.141, -.083), (-.003, .055)):
        # The refractory body occludes the inner surface of each winding.
        cylinder(model, 1, low, high, axis, .592, "coil_copper", n=12, end="copper", collision=False)
    cylinder(model, 1, .185, .241, axis, .590, "dark_steel", n=12, end="steel", collision=False)
    cylinder(model, 1, .241, .332, axis, .571, "steel", n=14, end="iron", end_radius=.455)
    cylinder(model, 1, .329, .390, axis, .401, "refractory", n=12, end="firebrick", end_radius=.350)
    box(model, (.486, .366, -.138, .670, .455, .189), "iron")
    box(model, (.494, .429, -.105, .653, .483, .153), "steel")
    for x in (.184, .958):
        box(model, (x - .051, -.499, -.139, x + .051, .188, .194), "dark_steel")

    model.group = "separate left charge inlets"
    box(model, (-1.396, -.497, -.259, -.685, -.184, .264), "dark_steel")
    item_trough(model, (-1.50, -.365), (-.960, -.112), 0, .50, "feed_blue")
    port_housing(context, model, 0, .008, .62, .365, .295, "feed_blue")
    box(model, (-1.176, -.137, -.229, -.911, .170, .225), "feed_blue")
    box(model, (-1.045, -.117, -.191, -.526, -.054, .181), "steel")
    box(model, (-1.346, -.499, .731, -.700, -.223, 1.307), "dark_steel")
    item_trough(model, (-1.5, -.365), (-.896, -.241), 1, .47, "iron")
    port_housing(context, model, 1, -.036, .58, .347, .253, "feed_ochre")
    beveled_box(model, (-1.239, -.214, .720, -.640, .290, 1.313), "feed_ochre", .058)
    box(model, (-.658, -.174, .836, -.451, -.017, 1.174), "steel")
    box(model, (-1.101, .278, .833, -.799, .329, 1.196), "hazard")
    for z in (.762, 1.265):
        box(model, (-1.126, -.456, z, -.691, -.318, z + .033), "steel")

    model.group = "casting table and cooled discharge"
    box(model, (.81, -.499, -.279, 1.358, -.268, .313), "dark_steel")
    box(model, (.932, -.270, -.234, 1.347, -.158, .244), "iron")
    item_trough(model, (.990, -.176), (1.500, -.365), 0, .54, "steel")
    for z in (-.212, .203):
        box(model, (.912, -.189, z, 1.341, -.035, z + .04), "feed_blue")
    box(model, (.928, -.042, -.247, 1.070, .048, .248), "steel")
    box(model, (.966, .045, -.211, 1.021, .065, .218), "hazard", collision=False)

    model.group = "rear LV cabinet and winding connections"
    beveled_box(model, (.713, -.499, .710, 1.364, .277, 1.432), "dark_steel", .060)
    electrical_connector(model, 2, (1, 0, 1.412), .176, .154, contact="copper")
    vent = context.new_model()
    ventilation_grille(vent, (0, 0, 0), .434, .227, .065, bars=3)
    model.combine(vent.rotated((0, 1, 0), -90).translated((1.355, -.105, 1.06)))
    box(model, (.784, .209, .891, 1.299, .291, 1.342), "iron")
    box(model, (.836, .288, .994, 1.197, .309, 1.23), "hazard")
    pipe(model, [(.552, -.173, 1.078), (.552, -.173, 1.308), (.779, -.173, 1.308)],
         .040, "copper", segments=6, bend_steps=2, bend_radius=.084, smooth=False)

    model.group = "inspection window and operator console"
    beveled_box(model, (-.374, -.183, -.174, .386, .173, .066), "iron", .051)
    box(model, (-.276, -.103, -.185, .283, .121, -.168), "dark_steel", "combustion")
    box(model, (-.322, .124, -.204, .333, .172, -.141), "steel")
    box(model, (-.324, -.168, -.206, .332, -.123, -.136), "steel")
    beveled_box(model, (-.345, -.498, -.461, .351, -.198, -.200), "iron", .048)
    box(model, (-.274, -.426, -.496, .253, -.226, -.447), "dark_steel", "panel")
    status_indicator(model, (.278, -.318, -.491), .083, .096, .015, "indicator_on")
    return model
