"""Render the drill icons, wield textures and two-handed poses with Blender 5.

blender --background --factory-startup -noaudio --threads 8 --python tools/render_drill_wield.py

Optional arguments after -- are an output directory, tier numbers, --held-only,
and --spin.
Use --spin with a temporary output directory and pack_drill_spin.py for the
activation frame textures.
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

ROOT = Path(__file__).resolve().parents[1]
TAU = math.tau


def linear(hex_color):
    values = (int(hex_color[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return (*(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in values), 1)


def material(name, color, metallic=0.0, roughness=.4, grain=0.0, emission=0.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = linear(color)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    link = mat.node_tree.links.new
    shader = nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    if emission:
        shader.inputs["Emission Color"].default_value = mat.diffuse_color
        shader.inputs["Emission Strength"].default_value = emission
    if grain:
        coords = nodes.new("ShaderNodeTexCoord")
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 110
        noise.inputs["Detail"].default_value = 2
        link(coords.outputs["Object"], noise.inputs["Vector"])
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = .009
        link(noise.outputs["Fac"], bump.inputs["Height"])
        link(bump.outputs["Normal"], shader.inputs["Normal"])
    return mat


def bevel(obj, width, segments=3):
    if width:
        edge = obj.modifiers.new("Machined bevels", "BEVEL")
        edge.width = width
        edge.segments = segments
        edge.harden_normals = True
        normal = obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
        normal.keep_sharp = True
    return obj


def box(name, pos, size, mat, edge=.03, rotation=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    obj = bpy.context.object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.rotation_euler.x = rotation
    obj.data.materials.append(mat)
    return bevel(obj, edge)


def make_mesh(name, vertices, faces, mat):
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    data.materials.append(mat)
    return obj


def plate(name, outline, y, depth, mat, edge=.045):
    vertices = [(x, side, z) for side in (y - depth / 2, y + depth / 2) for x, z in outline]
    n = len(outline)
    faces = [tuple(range(n)), tuple(reversed(range(n, 2 * n)))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((j, i, i + n, j + n))
    return bevel(make_mesh(name, vertices, faces, mat), edge)


def loop_frame(name, outer, inner, depth, mat):
    rings = [(outer, -depth / 2), (inner, -depth / 2), (outer, depth / 2), (inner, depth / 2)]
    vertices = [(x, y, z) for outline, y in rings for x, z in outline]
    n = len(outer)
    faces = []
    for i in range(n):
        j = (i + 1) % n
        faces.extend(((i, j, j + n, i + n), (i + 2*n, i + 3*n, j + 3*n, j + 2*n),
                      (j, i, i + 2*n, j + 2*n), (i + n, j + n, j + 3*n, i + 3*n)))
    return bevel(make_mesh(name, vertices, faces, mat), .051)


def lathe(name, profile, mat, sides=48):
    vertices = []
    for x, radius in profile:
        for i in range(sides):
            angle = TAU * i / sides
            vertices.append((x, radius * math.cos(angle), .04 + radius * math.sin(angle)))
    faces = []
    for row in range(len(profile) - 1):
        for i in range(sides):
            j = (i + 1) % sides
            faces.append((row * sides + i, row * sides + j, (row + 1) * sides + j, (row + 1) * sides + i))
    faces.extend((tuple(reversed(range(sides))), tuple(range(len(vertices) - sides, len(vertices)))))
    obj = make_mesh(name, vertices, faces, mat)
    for face in list(obj.data.polygons)[:-2]:
        face.use_smooth = True
    return obj


def tube(name, points, radius, mat):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.bevel_depth = radius
    curve.bevel_resolution = 4
    path = curve.splines.new("BEZIER")
    path.bezier_points.add(len(points) - 1)
    for node, pos in zip(path.bezier_points, points):
        node.co = pos
        node.handle_left_type = "AUTO"
        node.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(mat)


def padding(name, position, size, rotation, mat):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, location=position)
    obj = bpy.context.object
    obj.name = name
    obj.scale = size
    obj.rotation_euler = rotation
    obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth = True
    return obj


def sleeve(name, wrist, end, mat, trim, accent):
    wrist, end = Vector(wrist), Vector(end)
    direction = (end - wrist).normalized()
    lateral = direction.cross(Vector((0, 0, 1))).normalized()
    vertical = direction.cross(lateral)

    def section(part, profile, material, folded):
        sides = 24
        vertices = []
        for i, (distance, radius) in enumerate(profile):
            center = wrist.lerp(end, distance)
            for step in range(sides):
                angle = TAU * step / sides
                fold = 1 + .079 * math.sin(angle * 4 + i * .8) if folded else 1
                normal = lateral * math.cos(angle) + vertical * math.sin(angle) * .81
                vertices.append(center + normal * radius * fold)
        faces = []
        for ring in range(len(profile) - 1):
            for step in range(sides):
                a = ring * sides + step
                b = ring * sides + (step + 1) % sides
                faces.append((a, b, b + sides, a + sides))
        faces.append(tuple(reversed(range(sides))))
        faces.append(tuple(range(len(vertices) - sides, len(vertices))))
        obj = make_mesh(name + " " + part, vertices, faces, material)
        for face in list(obj.data.polygons)[:-2]:
            face.use_smooth = True

    section("workwear", [(.045, .30), (.103, .34), (.151, .457), (.194, .432), (.24, .50),
                         (.35, .555), (.49, .532), (.62, .641), (.81, .70), (1, .78)], mat, True)
    section("protective cuff", [(-.035, .28), (-.015, .366), (.078, .407), (.116, .368)], trim, False)
    section("cuff trim", [(.025, .391), (.033, .415), (.06, .428), (.068, .404)], accent, False)


def fastener(x, y, z, metal, dark, width=.061):
    bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=width, depth=.027, end_fill_type="NGON",
                                        rotation=(math.pi / 2, 0, 0), location=(x, y, z))
    obj = bpy.context.object
    obj.name = "Recessed fastener"
    obj.data.materials.append(metal)
    bevel(obj, .005, 2)
    box("Fastener slot", (x, y - .014, z), (width * 1.28, .004, .012), dark, .001)


def side_text(text, pos, size, mat):
    font = bpy.data.curves.new(text, "FONT")
    font.body = text
    font.size = size
    font.extrude = .00035
    font.space_character = 1.11
    obj = bpy.data.objects.new(text, font)
    bpy.context.collection.objects.link(obj)
    obj.location = pos
    obj.rotation_euler.x = math.pi / 2
    font.materials.append(mat)


def cutter(tier, metal, edge, core, dark, accent):
    length = (1.64, 1.82, 1.96)[tier - 1]
    end = -1.37
    tip = end - length
    root_radius = (.229, .241, .252)[tier - 1]
    parts = [lathe("Hardened spindle", [(tip, .018), (tip + .16, root_radius * .65),
                                      (tip + .36, root_radius), (end, root_radius)], core)]
    for start in range(2):
        vertices = []
        steps = 156
        for i in range(steps + 1):
            t = i / steps
            theta = start * math.pi + TAU * (1.26 * t + .052)
            scale = min(1.0, .13 + t * 5.2, 1.45 - (t ** 10) * .66)
            low = root_radius * scale * .88
            high = (root_radius + .19 + .025 * tier) * scale
            for rad, offset in ((low, -.49), (high, -.21), (high * .965, .06), (low * 1.04, .56)):
                a = theta + offset
                vertices.append((tip + length * t, rad * math.cos(a), .04 + rad * math.sin(a)))
        faces = [(3, 2, 1, 0)]
        for i in range(steps):
            for j in range(4):
                k = (j + 1) % 4
                faces.append((4 * i + j, 4 * (i + 1) + j, 4 * (i + 1) + k, 4 * i + k))
        faces.append(tuple(range(steps * 4, steps * 4 + 4)))
        flute = make_mesh("Two-start cutting flute", vertices, faces, metal)
        flute.data.materials.append(edge)
        flute.data.materials.append(dark)
        for face in list(flute.data.polygons)[1:-1]:
            side = (face.index - 1) % 4
            face.material_index = 1 if side == 1 else (2 if side == 3 else 0)
            face.use_smooth = side != 1
        bevel(flute, .009, 2)
        parts.append(flute)
    if tier == 3:
        for i in range(5):
            angle = i * TAU / 5 + .32
            parts.append(box("Brazed carbide insert",
                             (tip + .26, .21 * math.cos(angle), .04 + .21 * math.sin(angle)),
                             (.26, .078, .104), accent, .015, angle - math.pi / 2))
    return parts


def collar(tier, dark, steel, accent):
    radius = (.43, .47, .51)[tier - 1]
    lathe("Chuck sleeve", [(-1.59, radius * .70), (-1.53, radius * .88), (-1.36, radius),
                          (-1.09, radius), (-1.03, radius * .84)], dark, 40)
    for x, width in ((-1.49, .063), (-1.13, .074)):
        lathe("Chamfered collar", [(x - width / 2, radius * .88), (x, radius * 1.014),
                                  (x + width / 2, radius * .95)], steel, 40)
    for i in range(20):
        angle = TAU * i / 20
        box("Chuck knurl", (-1.31, radius * math.cos(angle), .04 + radius * math.sin(angle)),
            (.19, .034, .056), steel, .008, angle)
    r = radius * 1.06
    lathe("Drive marker ring", [(-1.1, r * .93), (-1.068, r), (-.99, r), (-.97, r * .93)], accent)


def grip_loop(back, width, tier, housing, steel, rubber, accent, signal):
    outline = [(-.29, -.36), (-.10, -.58), (.62, -.60), (.91, -.39),
               (.98, .29), (.81, .53), (.49, .56), (-.15, .31)]
    aperture = [(.15, -.22), (.26, -.34), (.55, -.34), (.66, -.22),
                (.71, .14), (.59, .28), (.46, .28), (.17, .15)]
    loop_frame("D-shaped rear grip", [(back + x, z) for x, z in outline],
               [(back + x, z) for x, z in aperture], width * .89, accent if tier == 1 else housing)
    plate("Rear rubber grip",
          [(back + .65, -.36), (back + .88, -.39), (back + .99, -.19), (back + .99, .27),
           (back + .76, .23), (back + .71, .08)], 0, width * .94, rubber, .048)
    for i in range(5):
        box("Grip chevron", (back + .906, -width * .465, -.31 + i * .112),
            (.123, .042, .035), rubber, .015)
    if tier == 2:
        box("Amber top bumper", (back + .73, 0, .408), (.37, width * .93, .238), accent, .081)
        box("Amber heel bumper", (back + .66, 0, -.49), (.37, width * .94, .22), accent, .066)
        box("Drive trigger", (back + .135, -.016, -.104), (.091, width * .62, .31), accent, .038)
    elif tier == 3:
        plate("Titanium grip brace",
              [(back - .18, -.40), (back + .015, -.53), (back + .28, -.53), (back + .16, -.38),
               (back + .18, .24), (back + .34, .44), (back + .11, .38), (back - .10, .23)],
              -width * .42, .22, steel, .049)
        box("Heel grip status", (back + .67, -width * .454, -.45), (.112, .042, .043), signal, .016)
        box("Top grip status", (back + .54, -.11, .526), (.32, .121, .048), signal, .018)


def hands(tier, back, width, accent, signal):
    glove = material("Glove leather", "252B32", .03, .52, .23)
    seams = material("Glove seams", "343942", .05, .58, .11)
    armor = material("Knuckle protection", "343842", .07, .42, .14)
    cloth = material("Ripstop workwear", "57595A", .03, .73, .27)
    trim = accent if tier < 3 else armor
    cuff = accent if tier < 3 else signal

    left = (-.80, -width * .58, -.37)
    padding("Left supporting palm", left, (.37, .255, .33), (.20, -.37, .06), glove)
    for i in range(4):
        x = -.96 + i * .130
        tube("Curled support finger", [(x, -.50, -.36), (x, -.31, -.53), (x + .044, -.08, -.55)],
             .077 - .004 * i, glove)
    tube("Left thumb against the drive housing",
         [(-.91, -.61, -.34), (-1.096, -.54, -.12), (-1.03, -.43, .105)], .108, glove)
    tube("Left thumb seam", [(-.98, -.684, -.30), (-1.106, -.63, -.14), (-1.083, -.524, .004)], .010, seams)
    box("Left wrist armor", (-.66, -.688, -.463), (.29, .080, .27), trim, .072, -.23)
    sleeve("Left", (-.64, -.77, -.58), (.56, -4.21, -4.30), cloth, glove, cuff)

    right = (back + .96, -width * .36, -.095)
    padding("Right gripping palm", right, (.292, .304, .318), (-.11, .24, -.13), glove)
    for i in range(4):
        z = .109 - .127 * i
        tube("Trigger-hand finger", [(back + .89, -.448, z), (back + .705, -.393, z + .01),
                                    (back + .611, -.230, z - .027), (back + .693, -.081, z - .065)],
             .079 - i * .004, glove)
        if i < 3:
            tube("Curved finger stitching", [(back + .833, -.486, z + .059),
                                             (back + .711, -.450, z + .056),
                                             (back + .644, -.363, z + .045)], .009, seams)
    tube("Thumb wrapped over rear grip", [(back + .969, -.41, -.002), (back + .852, -.456, .217),
                                         (back + .683, -.39, .219)], .106, glove)
    padding("Right hand impact pad", (back + 1.032, -.555, -.101),
            (.189, .058, .196), (.13, -.23, -.22), trim)
    sleeve("Right", (back + 1.07, -.60, -.302), (back + 3.14, -2.46, -3.25), cloth, glove, cuff)


def drill(tier, held):
    housing = material("Powder coat", ("716960", "304757", "283744")[tier - 1], .56, .34, .18)
    panels = material("Machined side plates", ("BEB3A1", "A1ACB2", "A9B7BA")[tier - 1], .72, .32, .13)
    accent = material("Tier accent", ("E3A147", "F0791D", "40CAA9")[tier - 1], .45, .31, .12)
    accent_dark = material("Anodized recess trim", ("946334", "BD5321", "236C69")[tier - 1], .7, .33)
    signal = material("Instrument lenses", ("FFC35C", "FFB653", "68F5DB")[tier - 1], .17, .24, emission=.38)
    steel = material("Tool steel", "64727C", .87, .29, .13)
    edge = material("Ground cutting surface", "CEDADD", .80, .24)
    black = material("Graphite insert", "202933", .23, .42, .15)
    rubber = material("Grip rubber", "151C22", .07, .59, .25)
    copper = material("Copper tubing", "BF7045", .78, .29, .15)
    cutter_parts = cutter(tier, steel, edge, housing, black, accent)
    collar(tier, black, steel, accent)

    w = (.79, .91, 1.01)[tier - 1]
    back = (1.63, 1.83, 2.00)[tier - 1]
    top = (.48, .54, .58)[tier - 1]
    plate("Gear and motor housing",
          [(-1.10, -.35), (-.77, -.59), (back - .18, -.56), (back, -.31),
           (back, top - .18), (back - .25, top), (-.74, top), (-1.08, .30)],
          0, w, housing, .102)
    plate("Gearbox saddle",
          [(-1.10, -.35), (-.79, -.52), (-.48, -.45), (-.48, .45), (-.75, .52), (-1.10, .31)],
          0, w + .10, panels, .077)
    plate("Lower housing seam", [(-.72, -.51), (back - .21, -.54), (back - .02, -.36),
                                 (back - .20, -.27), (-.60, -.33)], 0, w + .016, black, .025)

    grip_loop(back, w, tier, black, panels, rubber, accent, signal)

    for sign in (-1, 1):
        y = sign * (w / 2 + .031)
        plate("Chamfered armor panel",
              [(-.49, -.20), (-.28, -.36), (back - .47, -.36), (back - .22, -.12),
               (back - .27, top - .16), (.27, top - .09), (.06, top - .22), (-.30, top - .20)],
              y, .122, panels, .052)
        plate("Color inlay",
              [(-.42, -.25), (-.25, -.37), (back - .46, -.37), (back - .32, -.23),
               (.17, -.23), (.04, -.14), (-.33, -.14)],
              y + sign * .07, .029, accent, .013)
        fastener(-.78, y + sign * .027, .27, steel, black)
        fastener(-.78, y + sign * .027, -.29, steel, black)
        fastener(back - .42, y + sign * .064, -.12, steel, black)
        for i in range(4 if tier < 3 else 5):
            x = .43 + .15 * i
            plate("Recessed cooling slot", [(x, .06), (x + .092, .06), (x + .052, .31), (x - .043, .31)],
                  y + sign * .067, .026, black, .012)
    side_text("T" + str(tier), (-.22, -w / 2 - .105, -.075), .29, black)

    if tier == 1:
        box("Hopper collar", (.78, 0, .51), (1.02, .71, .18), accent, .069)
        box("Coal tray", (.79, 0, .60), (.79, .52, .16), rubber, .062)
        for x, y, z, size in ((.57, -.09, .69, .18), (.74, .16, .69, .16), (.88, -.12, .72, .23),
                              (1.05, .06, .69, .18), (.68, .01, .77, .14)):
            bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=size, location=(x, y, z))
            lump = bpy.context.object
            lump.name = "Faceted coal loading"
            lump.scale = (1.0, .83, .72)
            lump.rotation_euler.z = x * 2.4
            lump.data.materials.append(black)
        tube("Copper heat circuit", [(-.57, -.46, -.37), (-.29, -.59, -.59), (.01, -.61, -.59),
                                     (.28, -.58, -.52), (.43, -.45, -.37)], .058, copper)
    else:
        battery = 1.09 if tier == 2 else 1.24
        bx = back - .53
        box("Top-mounted removable battery", (bx, 0, top + .117), (battery, .72, .365), black, .106)
        box("Battery latch and contact rail", (bx, 0, top + .265), (.74, .53, .096), accent_dark, .027)
        for i in range(5):
            box("Battery cooling rail", (bx - .30 + .15 * i, 0, top + .318),
                (.074, .53, .057), signal if tier == 3 else panels, .014)
        if tier == 2:
            for i in range(3):
                box("Battery meter cell", (bx - .18 + i * .145, -.358, top + .12),
                    (.081, .023, .076), signal, .014)
        else:
            for i in range(2):
                box("Battery status bar", (bx + battery * .487, -.056, top + .07 + i * .109),
                    (.035, .39, .052), signal, .015)
            box("Battery locking screw housing", (bx + .31, -.349, top + .105),
                (.198, .099, .173), panels, .035)
            fastener(bx + .313, -.402, top + .107, steel, black, .048)
        for i in range(4):
            x = -.23 + i * .135
            box("Upper cooling slot", (x, -.18, top + .005), (.079, .29, .026), black, .012)
        if tier == 2:
            tube("Steel return tube", [(-.41, -.57, -.31), (-.15, -.63, -.53),
                                       (.55, -.65, -.57), (1.13, -.59, -.53), (1.35, -.48, -.37)], .058, steel)

    if tier == 3:
        plate("Titanium recoil brace",
              [(-.51, -.51), (.10, -.75), (1.39, -.75), (1.80, -.50), (1.80, -.37), (1.52, -.41),
               (1.27, -.57), (.18, -.58), (-.34, -.39)],
              -.42, .16, panels, .037)
        tube("Power bus shell", [(-.27, -.60, -.53), (.08, -.64, -.62), (.77, -.64, -.62),
                                 (1.38, -.63, -.57), (1.66, -.53, -.43)], .064, black)
        tube("Teal power bus", [(-.24, -.644, -.53), (.08, -.682, -.62), (.77, -.682, -.62),
                                (1.38, -.671, -.57), (1.63, -.565, -.44)], .031, signal)
        for i in range(3):
            box("Rear status light", (back - .22, -.568, -.18 + .105 * i),
                (.086, .039, .044), signal, .013)
    if held:
        hands(tier, back, w, accent, signal)
    return cutter_parts


def aim(obj, point, roll=0):
    direction = Vector(point) - obj.location
    rotation = direction.to_track_quat("-Z", "Y")
    obj.rotation_euler = (rotation @ Quaternion((0, 0, 1), roll)).to_euler()


def softbox(name, pos, target, power, size, color, height=None):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = power
    data.shape = "RECTANGLE"
    data.size = size
    data.size_y = height if height is not None else size
    data.color = color
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = pos
    aim(obj, target)


def render(tier, output, spin, held):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    cutter_parts = drill(tier, held)
    scene = bpy.context.scene
    cam = bpy.data.cameras.new("Wield view")
    camera = bpy.data.objects.new("Wield view", cam)
    bpy.context.collection.objects.link(camera)
    if held:
        camera.location = (5.10, -5.70, 2.67)
        aim(camera, (.52, -.65, -.26), math.radians(17))
        cam.type = "PERSP"
        cam.lens = 45
        cam.shift_x = -.024
        cam.shift_y = -.037
    else:
        camera.location = (2.30, -8.7, 3.6)
        aim(camera, (-.13, 0, .03), math.radians(14))
        cam.type = "ORTHO"
        cam.ortho_scale = 6.64 + (tier - 1) * .18
    scene.camera = camera

    softbox("Large key", (-3.8, -4.5, 6), (-.45, 0, -.25), 1020, 5.4, (1, .95, .88), 4.2)
    softbox("Cool edge", (-2.0, 3.5, 3.1), (-.6, 0, 0), 1120, 5.7, (.72, .88, 1), 2.4)
    softbox("Warm grip reflection", (3.3, -3.1, 1.1), (.6, 0, -.45), 430, 2.7, (1, .81, .61), 4.7)
    softbox("Front fill", (-3.3, -3.0, -1.4), (-1.0, 0, -.37), 200, 3.1, (.76, .9, 1))
    scene.world.use_nodes = True
    scene.world.node_tree.nodes.get("Background").inputs["Strength"].default_value = .75
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.render.resolution_x = scene.render.resolution_y = 512
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    if not spin:
        filename = f"luantorio_drill_t{tier}"
        if not held:
            scene.render.resolution_percentage = 25
            scene.render.filepath = str(output / f"{filename}.png")
            bpy.ops.render.render(write_still=True)
            scene.render.resolution_percentage = 100
            # Place the tool-only image in Luanti's native lower-right wield pose.
            cam.ortho_scale *= 1.12
            cam.shift_x = .058
            cam.shift_y = -.11
        scene.render.filepath = str(output / (filename + ("_held.png" if held else "_wield.png")))
        bpy.ops.render.render(write_still=True)
        return

    rotor = bpy.data.objects.new("Auger rotation axis", None)
    bpy.context.collection.objects.link(rotor)
    rotor.location.z = .04
    bpy.context.view_layer.update()
    for part in cutter_parts:
        world_transform = part.matrix_world.copy()
        part.parent = rotor
        part.matrix_world = world_transform
    for i in range(6):
        rotor.rotation_euler.x = math.radians(15 + i * 60)
        scene.render.filepath = str(output / f"luantorio_drill_t{tier}_spin{i}.png")
        bpy.ops.render.render(write_still=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    spin = "--spin" in args
    if spin:
        args.remove("--spin")
    held_only = "--held-only" in args
    if held_only:
        args.remove("--held-only")
    output = Path(args[0]).resolve() if args else ROOT / "textures"
    tiers = [int(arg) for arg in args[1:]] or [1, 2, 3]
    if any(tier not in (1, 2, 3) for tier in tiers):
        raise SystemExit("Available tiers are 1, 2, and 3.")
    output.mkdir(parents=True, exist_ok=True)
    for tier in tiers:
        if not spin and not held_only:
            render(tier, output, False, False)
        render(tier, output, spin, True)


if __name__ == "__main__":
    main()
