"""Fermentation vessel, agitator and separate feed, residue and liquid connectors."""

from tools.multiblock_modeler.industrial_parts import (
    electrical_connector, fluid_connector, item_trough, status_indicator,
)
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder, pipe


def build_model(context):
    model = context.new_model()
    model.group = "industrial foundation and vessel supports"
    beveled_box(model, (-1.46, -1.32, -.46, 1.46, -.58, 1.46), "dark_steel", .11)
    box(model, (-1.43, -.65, -.425, 1.43, -.50, 1.425), "vessel")
    for x in (-1.15, 1.15):
        for z in (-.20, 1.20):
            box(model, (x-.17, -1.45, z-.15, x+.17, -1.30, z+.15), "iron")
    for x in (-.50, .41):
        box(model, (x, -.50, .12, x+.085, -.14, .74), "iron")

    model.group = "agitated fermentation vessel"
    center = (.45, -.04)
    cylinder(model, 1, -.468, -.224, center, .239, "steel", n=14, end_radius=.53)
    cylinder(model, 1, -.224, .283, center, .53, "vessel", n=14, smooth=True)
    cylinder(model, 1, .283, .342, center, .53, "steel", n=14, end_radius=.387)
    cylinder(model, 1, .342, .478, center, .19, "dark_steel", n=10, end="copper")
    cylinder(model, 1, -.19, -.126, center, .543, "iron", n=14, collision=False)
    cylinder(model, 1, .202, .257, center, .543, "iron", n=14, collision=False)
    box(model, (-.26, -.095, -.10, .206, .142, -.045), "iron", collision=False)
    box(model, (-.215, -.062, -.107, .158, .098, -.094), "panel", collision=False)

    model.group = "solid charge feed and residue tray"
    item_trough(model, (-1.5, -.35), (-.64, -.20), 0, .48, "steel")
    beveled_box(model, (-1.18, -.286, -.272, -.651, .13, .27), "vessel", .07)
    item_trough(model, (.58, -.20), (1.5, -.35), 0, .46, "residue")
    box(model, (.58, -.49, -.22, 1.11, -.25, .20), "dark_steel")

    model.group = "water supply, purification and ethanol outlet"
    fluid_connector(model, 0, (-1.39, .00, 1.0), .218, .156, .077, material="water_line")
    pipe(model, [(-1.28, 0, 1), (-.79, 0, 1), (-.67, .18, .71), (-.45, .18, .65)],
         .068, "water_line", segments=7, bend_steps=1, bend_radius=.068, smooth=False)
    beveled_box(model, (.66, -.49, .71, 1.22, -.262, 1.32), "dark_steel", .047)
    cylinder(model, 1, -.26, .281, (1.01, .94), .227, "steel", n=10, end="vessel")
    pipe(model, [(.41, .062, .63), (.62, .062, .65), (.72, .169, 1.0), (.85, .169, 1.0)],
         .052, "copper", segments=7, bend_steps=1, bend_radius=.052, smooth=False)
    fluid_connector(model, 0, (1.39, 0, 1), .22, .142, .071, material="brass")
    cylinder(model, 0, 1.10, 1.282, (0, 1), .071, "copper", n=8)

    model.group = "rear power and operator console"
    box(model, (-.223, -.50, 1.16, .226, .226, 1.46), "dark_steel")
    electrical_connector(model, 2, (0, 0, 1.41), .18, .184, contact="copper")
    beveled_box(model, (-.37, -.493, -.475, .37, -.142, -.204), "iron", .055)
    box(model, (-.29, -.419, -.495, .202, -.206, -.464), "steel", "panel", collision=False)
    status_indicator(model, (.274, -.302, -.493), .09, .09, .012, "indicator_on")
    return model
