"""Draw the Task 09.6 industrial inventory sprites at their native resolution."""
from pathlib import Path
from math import cos, sin, pi
from random import Random

from PIL import Image, ImageDraw

DEST = Path(__file__).resolve().parents[1] / "textures"
PALETTES = {
    "molybdenum": (113, 144, 156), "cobalt": (157, 136, 148),
    "tungsten": (106, 110, 117), "carbide": (98, 107, 108),
    "steel": (114, 142, 163), "bronze": (178, 135, 80),
}


def sprite(name, kind, metal):
    im = Image.new("RGBA", (32, 32))
    d = ImageDraw.Draw(im)
    rng = Random(name)
    def shade(offset):
        return tuple(max(0, min(255, v + offset)) for v in PALETTES[metal])
    def poly(points, offset=0):
        d.polygon(points, fill=shade(offset), outline=shade(-70))
    def granule(x, y, w, h):
        poly([(x-w,y), (x-w+1,y-h), (x+1,y-h-1), (x+w,y-2), (x+w-1,y+1), (x,y+3)])
        d.line([(x-w+1,y-1),(x-1,y-h),(x+1,y-h)], fill=shade(55))
        d.line([(x+1,y+1),(x+w-1,y-1)], fill=shade(-26))
    if kind == "mineral":
        for x,y in [(5,7),(13,10),(24,6),(22,18),(9,24),(27,27)]:
            granule(x,y,rng.randint(2,4),rng.randint(2,4))
    elif kind in ("lump","crushed"):
        scatter = [(12,19,9,10),(21,20,7,8),(15,12,5,7)] if kind=="lump" else [(8,22,6,5),(21,22,7,5),(14,14,5,5),(24,11,3,3)]
        for x,y,w,h in scatter: granule(x,y,w,h)
    elif kind in ("dust","powder","concentrate"):
        poly([(2,25),(5,21),(11,18),(14,11),(18,9),(22,15),(24,18),(29,21),(30,25),(21,28),(10,28)])
        for _ in range(120):
            x,y=rng.randrange(3,30),rng.randrange(10,28)
            if im.getpixel((x,y))[3]:
                d.point((x,y),fill=shade(rng.randrange(-40,55)))
        if kind=="concentrate":
            for x,y in [(8,22),(14,18),(23,22),(16,13)]:granule(x,y,2,2)
    elif kind in ("ingot","plate","blank"):
        top=10 if kind=="ingot" else 14
        poly([(2,19),(17,top-5),(29,top-2),(30,19),(13,28),(2,25)],-25)
        poly([(2,19),(18,top-5),(29,top-2),(13,22)],35)
        d.line([(3,20),(13,23),(29,14)],fill=shade(53))
        if metal=="steel": d.line([(7,18),(21,9)],fill=shade(77),width=2)
    elif kind in ("rod","shaft","head"):
        poly([(4,23),(22,5),(27,5),(29,10),(10,29),(5,29)],-5)
        d.line([(6,24),(24,6)],fill=shade(65),width=2)
        for x in ([7,20] if kind=="shaft" else [9,14,19,24] if kind=="head" else [23]):
            y=31-x
            poly([(x-3,y-1),(x,y-4),(x+5,y),(x+3,y+3)],25)
        if kind=="head":poly([(18,6),(24,2),(31,2),(30,10),(25,13)],55)
    elif kind in ("gear","bearing"):
        points=[]
        for i in range(48):
            a=i*pi/24
            r=14 if i%4 in (1,2) and kind=="gear" else 11
            points.append((16+r*cos(a),16+r*sin(a)))
        poly(points)
        d.ellipse((6,6,26,26),outline=shade(48),width=2)
        d.ellipse((11,11,21,21),fill=(0,0,0,0),outline=shade(-45),width=2)
        if kind=="bearing":
            for i in range(8):
                x,y=16+8*cos(i*pi/4),16+8*sin(i*pi/4)
                d.ellipse((x-2,y-2,x+2,y+2),fill=(200,158,91),outline=shade(-40))
    elif kind in ("wire","element"):
        for i in range(5):
            x,y=2+i*4,11-i
            d.arc((x,y,x+12,y+15),0,330,fill=shade(-55),width=4)
            d.arc((x,y,x+12,y+14),100,315,fill=shade(55),width=2)
        if kind=="element":
            for x,y in [(4,25),(26,16)]:
                d.rectangle((x-2,y-3,x+3,y+1),fill=(199,182,148),outline=(67,60,54))
    elif kind=="insert":
        poly([(2,24),(11,5),(29,20),(24,27),(4,28)],-20)
        poly([(3,23),(11,5),(29,20)],45)
        d.ellipse((11,14,17,19),fill=shade(-63),outline=shade(12))
    im.save(DEST / ("luantorio_"+name+".png"))


if __name__ == "__main__":
    for mineral,metal in [("molybdenite","molybdenum"),("cobaltite","cobalt"),("wolframite","tungsten")]:
        for name,kind in [("mineral_"+mineral,"mineral"),(mineral+"_lump","lump"),("crushed_"+mineral,"crushed"),(metal+"_concentrate","concentrate"),(metal+"_ingot","ingot")]:
            sprite(name,kind,metal)
    for metal in ("cobalt","tungsten"): sprite(metal+"_dust","dust",metal)
    for part in ("ingot","plate","shaft","gear"): sprite("molybdenum_steel_"+part,part,"steel")
    for name,kind,metal in [
        ("tungsten_carbide_powder","powder","carbide"),("cemented_carbide","blank","carbide"),
        ("tungsten_rod","rod","tungsten"),("tungsten_wire","wire","tungsten"),
        ("carbide_cutting_insert","insert","carbide"),("heavy_duty_bearing","bearing","steel"),
        ("tungsten_heating_element","element","tungsten"),("carbide_drill_head","head","carbide"),
    ]: sprite(name,kind,metal)
