"""Generate the quarry's transient geometry and 32×32 logistics sprites."""
from pathlib import Path
from math import cos, sin, tau

from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1]
textures, models = root / "textures", root / "models"


def tile(name, color, accent, label=None):
    im = Image.new("RGBA", (32, 32), color)
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, 31, 31), outline="#161e24", width=2)
    d.rectangle((3, 3, 28, 28), outline="#647681")
    for x in (4, 27):
        for y in (4, 27):
            d.point((x, y), fill="#c6d0cf")
    for i in range(-1, 8):
        x = i * 5
        d.polygon([(x, 21), (x + 2, 21), (x + 6, 28), (x + 4, 28)], fill="#26353e")
    d.rectangle((6, 6, 25, 19), fill="#142027", outline=accent)
    if label:
        d.text((12, 8), label, fill=accent)
    im.save(textures / ("luantorio_" + name + ".png"))


def obj(name, cuboids=(), bit=False):
    lines = ["# Luantorio deterministic quarry visual", "vt 0 0", "vt 1 0", "vt 1 1", "vt 0 1"]
    count = 0

    def add(vertices, faces):
        nonlocal count
        # Entity meshes use render units, ten to a world node.
        lines.extend("v %.5f %.5f %.5f" % tuple(axis * 10 for axis in vertex) for vertex in vertices)
        for face in faces:
            lines.append("f " + " ".join(f"{count + i + 1}/{j+1}" for j, i in enumerate(face)))
        count += len(vertices)

    for x, y, z, X, Y, Z in cuboids:
        add([(x,y,z),(X,y,z),(X,Y,z),(x,Y,z),(x,y,Z),(X,y,Z),(X,Y,Z),(x,Y,Z)],
            [(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)])
    if bit:
        sides = 10
        rings = [(-.54,.07),(-.28,.30),(-.06,.39),(.15,.26),(.30,.39),(.57,.21)]
        data = [(r*cos(i*tau/sides + j*.16),y,r*sin(i*tau/sides+j*.16))
                for j,(y,r) in enumerate(rings) for i in range(sides)]
        faces = [(j*sides+i, (j+1)*sides+i, (j+1)*sides+(i+1)%sides, j*sides+(i+1)%sides)
                 for j in range(len(rings)-1) for i in range(sides)]
        add(data, faces)
    (models / ("luantorio_quarry_" + name + ".obj")).write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    tile("quarry_marker", "#997127", "#ffd56d", "!")
    tile("quarry_marker_bound", "#997127", "#8ee5a8", "!")
    tile("quarry_steel", "#5a666f", "#e7bb55")
    tile("quarry_carriage", "#9d7737", "#ffd66e")
    tile("quarry_bit", "#566772", "#b9d1da")
    tile("filter_splitter_top", "#344c56", "#ffd46e", "Y")
    tile("filter_splitter_left", "#3b626f", "#8fdcea", "A")
    tile("filter_splitter_right", "#675b36", "#f0ca6c", "B")
    tile("filter_splitter_forward", "#4d555b", "#d9e8d7", "^")
    im=Image.new("RGBA",(32,32))
    d=ImageDraw.Draw(im)
    d.polygon([(4,14),(20,2),(27,4),(30,12),(18,28),(11,29),(2,23)],fill="#43535c",outline="#121c23")
    for i in range(3):
        x,y=6+5*i,22-5*i
        d.line([(x-2,y-3),(x+6,y-2),(x+8,y+1),(x+4,y+3)],fill="#9fb4b9",width=2)
    d.line([(19,5),(25,4),(28,10)],fill="#d0d6cf",width=2)
    im.save(textures/"luantorio_industrial_drill_bit.png")
    im=Image.new("RGBA",(8,8))
    ImageDraw.Draw(im).ellipse((1,1,6,6),fill="#ffe079")
    im.save(textures/"luantorio_quarry_boundary.png")
    corners = [(-.50,-.50),(-.50,.50),(.50,-.50),(.50,.50)]
    frame = [(x-.026,-.55,z-.025,x+.026,.53,z+.025) for x,z in corners]
    frame += [(-.52,.40,z-.025,.52,.52,z+.025) for z in (-.50,.50)]
    frame += [(x-.021,.39,-.52,x+.021,.53,.52) for x in (-.50,.50)]
    obj("frame",frame)
    obj("bit",bit=True)
