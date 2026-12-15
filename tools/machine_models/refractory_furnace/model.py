"""Segmented electric muffle furnace with a banded brick chamber and twin chargers."""
from tools.multiblock_modeler.primitives import box, beveled_box, cylinder
from tools.multiblock_modeler.industrial_parts import (
    item_trough, status_indicator, electrical_connector, ventilation_grille,
)


def build_model(context):
    model = context.new_model()
    model.group = "reinforced floating hearth and foundation"
    for x in (-1.12, 0, 1.12):
        box(model, (x-.22, -1.49, -.41, x+.22, -1.24, 2.41), "dark_steel")
    beveled_box(model, (-1.47, -1.29, -.46, 1.47, -.68, 2.46), "steel", .08)
    box(model, (-1.45, -.74, -.44, 1.45, -.50, 2.44), "dark_steel")
    model.group = "brick insulated rectangular chamber and heating banks"
    box(model, (-.41, -.43, .58, .41, .40, 1.42), "refractory")
    beveled_box(model, (-1.22, -.51, -.18, 1.22, 1.01, 2.22), "firebrick", .10)
    beveled_box(model, (-1.30, .98, -.28, 1.30, 1.24, 2.30), "dark_steel", .09)
    for z in (.04, 1.0, 1.96):
        box(model, (-1.27, 1.23, z-.085, 1.27, 1.34, z+.085), "steel")
        for x in (-1.23, 1.23):
            box(model, (x-.06, -.50, z-.085, x+.06, 1.03, z+.085), "steel")
    for x in (-.70, .70):
        for z in (.52, 1.50):
            box(model, (x-.37, 1.232, z-.27, x+.37, 1.30, z+.27), "insulation")
            for dx in (-.22, 0, .22):
                cylinder(model, 2, z-.23, z+.23, (x+dx, 1.32), .064, "coil_copper", n=8)
    model.group = "clamped furnace door with inspection slit and controls"
    beveled_box(model, (-.79, -.48, -.39, .79, .84, -.13), "iron", .065)
    box(model, (-.60, -.33, -.406, .60, .70, -.38), "refractory")
    box(model, (-.43, -.16, -.459, .43, .14, -.40), "dark_steel", "combustion")
    box(model, (-.34, -.46, -.49, .27, -.23, -.40), "dark_steel", "panel")
    status_indicator(model, (.35, -.30, -.48), .12, .09, .02, "indicator_on")
    for x in (-.68, .68):
        for y in (-.22, .53):
            box(model, (x-.10, y-.065, -.45, x+.10, y+.065, -.34), "steel")
    model.group = "powder loading trays and discharge shelf"
    for z, material in ((0, "feed_blue"), (1, "feed_ochre")):
        item_trough(model, (-1.50, -.365), (-1.13, -.20), z, .57, material)
        box(model, (-1.44, -.14, z-.30, -1.18, .04 if z else .23, z+.30), material)
    item_trough(model, (1.14, -.18), (1.50, -.365), 0, .57, "steel")
    model.group = "rear power cabinet with MV contact and louvers"
    beveled_box(model, (.57, -.52, 2.07, 1.40, .79, 2.38), "steel", .055)
    electrical_connector(model, 2, (1, 0, 2.412), .176, .18)
    ventilation_grille(model, (1, .48, 2.39), .57, .30, .06, bars=4)
    return model
