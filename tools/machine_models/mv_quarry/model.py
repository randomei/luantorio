"""Stationary gantry drive, with service cabin, hoist drum and discharge."""
from tools.multiblock_modeler.primitives import box, beveled_box, cylinder
from tools.multiblock_modeler.industrial_parts import (
    item_trough, electrical_connector, ventilation_grille, status_indicator,
)


def build_model(context):
    model = context.new_model()
    model.group = "deep steel platform and reinforcing frame"
    beveled_box(model, (-2.47,-1.30,-.46,2.47,-.61,2.46), "steel", .085)
    box(model, (-2.44,-.68,-.46,2.44,-.50,2.44), "dark_steel")
    for x in (-2.10,-1.06,0,1.06,2.10):
        box(model, (x-.20,-1.48,-.38,x+.20,-1.25,2.39), "dark_steel")
        box(model, (x-.20,-1.14,-.47,x+.20,-.94,-.44), "hazard", collision=False)

    model.group = "outer drive frame enclosing the empty platform"
    for side in (-1, 1):
        x = side*2.08
        for z in (-.06, .94, 1.96):
            box(model, (x-.22,-.50,z-.25,x+.22,1.23,z+.24), "dark_steel")
            box(model, (x-.24,.51,z-.28,x+.24,.66,z+.27), "quarry_gold")
        box(model, (x-.28,1.13,-.42,x+.28,1.37,2.39), "steel")
    box(model, (-2.34,.73,1.64,2.34,1.26,2.31), "dark_steel")
    box(model, (-2.36,1.15,1.72,2.36,1.36,2.37), "quarry_gold")

    model.group = "front operator station and external rail connections"
    beveled_box(model, (-.47,-.49,-.40,.47,.42,.26), "drive_blue", .063)
    box(model, (-.34,-.03,-.462,.29,.26,-.38), "dark_steel","panel")
    box(model, (-.32,-.34,-.451,.31,-.17,-.38), "dark_steel","combustion")
    status_indicator(model, (.36,.13,-.457), .12,.12,.02,"indicator_on")
    box(model, (-1.47,-.49,-.34,-.56,.20,.32), "dark_steel")
    for x in (-1.84,-1.20):
        box(model, (x-.16,.23,-.495,x+.16,.39,-.18), "quarry_gold")

    model.group = "left gearbox and exposed hoist drum"
    beveled_box(model, (-2.39,-.41,.63,-1.57,.36,1.41), "drive_blue", .065)
    cylinder(model, 2, .70,1.34,(-1.87,.31),.25,"copper",n=12,end="steel")
    for z in (.72,1.27):
        cylinder(model, 2,z,z+.07,(-1.87,.31),.29,"dark_steel",n=12)
    model.group = "right discharge chute with deflector"
    item_trough(model,(1.24,-.08),(2.50,-.365),0,.58,"quarry_gold")
    box(model,(.56,-.49,-.33,1.46,.21,.33),"dark_steel")
    box(model,(.81,.20,-.30,1.40,.32,.27),"steel")

    model.group = "rear power cabinet and motors"
    for x in (-1.,0.,1.):
        beveled_box(model,(x-.37,-.49,1.72,x+.37,.64,2.40),"drive_blue",.055)
        ventilation_grille(model,(x,.35,2.387),.41,.26,.06,bars=3)
    electrical_connector(model,2,(0,0,2.421),.158,.17)
    cylinder(model, 0,-1.55,1.55,(1.24,1.93),.135,"copper",n=10,end="steel")
    return model
