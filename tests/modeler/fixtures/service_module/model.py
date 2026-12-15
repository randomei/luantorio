"""A four-cell service bay with a hollow-looking supply connector."""

from tools.multiblock_modeler.geometry import Model
from tools.multiblock_modeler.industrial_parts import control_panel, electrical_connector
from tools.multiblock_modeler.primitives import beveled_box, box, cylinder


def build_model(context):
    model = context.new_model()
    model.group = "frame"
    box(model, (-.44, -.5, -.34, 2.32, -.3, .34), "dark_steel")
    box(model, (-.36, -.46, .38, .36, -.34, 1.41), "steel")
    beveled_box(model, (-.36, -.27, -.25, .36, .34, .27), "steel", .04, edge="brass")
    control_panel(model, (0, .04, -.273), .58, .34, .055)
    beveled_box(model, (-.31, -.34, .6, .31, .3, 1.34), "dark_steel", .07)
    cylinder(model, 0, .39, 1.64, (.04, 0), .21, "steel", end="brass", smooth=True)
    model.group = "supply adapter"
    port = Model()
    beveled_box(port, (-.35, -.30, -.27, .33, .28, .27), "dark_steel", .05)
    electrical_connector(port, 0, (.39, .02, 0), .22, .185, housing="dark_steel", contact="electrum")
    model.explicit_cell((2, 0, 0), port)
    return model
