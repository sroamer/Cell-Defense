"""Generate original Blender source and glTF models for Immune Defense."""

import math
import os
import bpy
from mathutils import Vector


ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUTPUT = os.path.join(ROOT, "art", "blender_models")
SOURCE = os.path.join(ROOT, "art", "blender_source")
os.makedirs(OUTPUT, exist_ok=True)
os.makedirs(SOURCE, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.preferences.filepaths.save_version = 0


def material(name, color, metallic=0.0, roughness=0.3, emission=0.0, alpha=1.0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, alpha)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, alpha)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Alpha"].default_value = alpha
    shader.inputs["Emission Color"].default_value = (*color, 1)
    shader.inputs["Emission Strength"].default_value = emission
    if alpha < 1:
        mat.surface_render_method = "DITHERED"
    return mat


M = {
    "dark": material("Midnight armor", (0.025, 0.065, 0.11), 0.75, 0.3),
    "steel": material("Blue titanium", (0.18, 0.32, 0.43), 0.8, 0.25),
    "silver": material("Edge highlights", (0.47, 0.66, 0.74), 0.8, 0.2),
    "cyan": material("Cyan energy", (0.08, 0.75, 1.0), 0.1, 0.2, 1.8),
    "orange": material("Amber energy", (1.0, 0.48, 0.04), 0.1, 0.22, 1.8),
    "blue": material("Phagocyte", (0.04, 0.37, 0.85), 0.16, 0.16),
    "aqua": material("Phagocyte highlights", (0.2, 0.74, 1.0), 0.1, 0.2, 0.35),
    "glass": material("Cell membrane", (0.35, 0.75, 1.0), 0.0, 0.14, 0.15, 0.25),
    "white": material("Eye whites", (0.88, 0.97, 1.0), 0.05, 0.17),
    "black": material("Pupils and mouth", (0.009, 0.018, 0.036), 0.05, 0.2),
    "red": material("Virus red", (0.77, 0.014, 0.05), 0.1, 0.21, 0.06),
    "red_tip": material("Virus spikes", (1.0, 0.13, 0.2), 0.1, 0.2, 0.22),
    "purple": material("Bacteria rose", (0.68, 0.025, 0.28), 0.05, 0.32, 0.05),
    "purple_tip": material("Bacteria spikes", (0.95, 0.13, 0.42), 0.05, 0.3, 0.1),
    "pink": material("Vessel pink", (0.8, 0.06, 0.12), 0.03, 0.3, 0.05),
    "flesh": material("Muscle fibers", (0.68, 0.055, 0.045), 0.02, 0.34, 0.025),
    "fiber": material("Muscle highlights", (1.0, 0.27, 0.18), 0.02, 0.3, 0.06),
    "fiber_dark": material("Deep muscle bundles", (0.43, 0.018, 0.025), 0.02, 0.4),
    "tendon": material("Connective tissue", (0.94, 0.55, 0.43), 0.02, 0.38, 0.04),
    "pad": material("Pad translucent pink", (0.62, 0.25, 0.48), 0.2, 0.22),
    "shield_a": material("Shield face", (0.05, 0.6, 0.22), 0.45, 0.22, 0.15),
    "shield_b": material("Shield facets", (0.015, 0.36, 0.14), 0.5, 0.25, 0.08),
    "shield_rim": material("Shield rim", (0.65, 0.95, 0.72), 0.7, 0.22, 0.35),
}
M["muscle_skin"] = material("Muscle tissue", (0.7, 0.15, 0.17), 0.0, 0.58)
muscle_shader = M["muscle_skin"].node_tree.nodes.get("Principled BSDF")
muscle_colors = M["muscle_skin"].node_tree.nodes.new("ShaderNodeVertexColor")
muscle_colors.layer_name = "MuscleColor"
M["muscle_skin"].node_tree.links.new(muscle_colors.outputs["Color"], muscle_shader.inputs["Base Color"])

collection = None
root = None


def begin(name):
    global collection, root
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    root = bpy.data.objects.new(name, None)
    collection.objects.link(root)


def attach(obj, name, mat):
    obj.name = name
    for existing in list(obj.users_collection):
        existing.objects.unlink(obj)
    collection.objects.link(obj)
    obj.parent = root
    if mat:
        obj.data.materials.append(mat)
    if obj.type == "MESH":
        for poly in obj.data.polygons:
            poly.use_smooth = True
    return obj


def sphere(name, pos, scale, mat, segments=32, rings=20):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, location=pos)
    obj = bpy.context.object
    obj.scale = scale
    return attach(obj, name, mat)


def cylinder(name, pos, radius, depth, mat, vertices=32, direction=None):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=pos)
    obj = bpy.context.object
    if direction is not None:
        obj.rotation_mode = "QUATERNION"
        obj.rotation_quaternion = Vector(direction).normalized().to_track_quat("Z", "Y")
    bevel = obj.modifiers.new("Soft edges", "BEVEL")
    bevel.width = min(radius * 0.14, depth * 0.15, 0.045)
    bevel.segments = 3
    return attach(obj, name, mat)


def box(name, pos, size, mat, bevel=0.05):
    bpy.ops.mesh.primitive_cube_add(size=1, location=pos)
    obj = bpy.context.object
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    mod = obj.modifiers.new("Rounded armor", "BEVEL")
    mod.width = bevel
    mod.segments = 3
    obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    return attach(obj, name, mat)


def torus(name, pos, radius, thickness, mat, rotation=(0, 0, 0)):
    bpy.ops.mesh.primitive_torus_add(major_segments=40, minor_segments=10,
                                    location=pos, rotation=rotation,
                                    major_radius=radius, minor_radius=thickness)
    return attach(bpy.context.object, name, mat)


def rod(name, start, end, radius, mat):
    start, end = Vector(start), Vector(end)
    return cylinder(name, (start + end) / 2, radius, (end - start).length, mat, 16, end - start)


def tube(name, points, radius, mat):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 2
    curve.bevel_depth = radius
    curve.bevel_resolution = 3
    curve.use_fill_caps = True
    spline = curve.splines.new("POLY")
    spline.points.add(len(points) - 1)
    for p, co in zip(spline.points, points):
        p.co = (*co, 1.0)
    obj = bpy.data.objects.new(name, curve)
    collection.objects.link(obj)
    obj.parent = root
    obj.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.convert(target="MESH")
    return obj


def export(name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in collection.objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = root
    result = bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUTPUT, name + ".glb"),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_materials="EXPORT",
    )
    if "FINISHED" not in result:
        raise RuntimeError("Failed to export " + name)


def make_pad():
    begin("BuildPad")
    box("Cell cross long", (0, 0, 0.025), (0.28, 0.065, 0.018), M["white"], 0.015)
    box("Cell cross short", (0, 0, 0.025), (0.065, 0.28, 0.018), M["white"], 0.015)
    export("build_pad")


def make_base():
    begin("TowerBase")
    cylinder("Armored footing", (0, 0, 0.08), 0.49, 0.16, M["dark"], 8)
    cylinder("Steel tier", (0, 0, 0.19), 0.43, 0.13, M["steel"], 8)
    torus("Energy rim", (0, 0, 0.26), 0.38, 0.026, M["cyan"])
    cylinder("Rotating neck", (0, 0, 0.31), 0.29, 0.16, M["dark"], 16)
    for angle in range(0, 360, 90):
        a = math.radians(angle)
        sphere("Rivet", (0.39 * math.cos(a), 0.39 * math.sin(a), 0.255), (0.04, 0.04, 0.025), M["orange"], 16, 8)
    export("tower_base")


def make_phagocyte():
    begin("Phagocyte")
    sphere("Cell body", (0, 0, 0.74), (0.37, 0.35, 0.36), M["blue"])
    sphere("Transparent membrane", (0, 0, 0.74), (0.405, 0.39, 0.395), M["glass"])
    torus("Membrane rim", (0, 0, 0.73), 0.39, 0.015, M["aqua"], (math.pi / 2, 0, 0))
    for side in (-1, 1):
        sphere("Pseudopod", (side * 0.35, -0.08, 0.67), (0.16, 0.15, 0.10), M["blue"])
        sphere("Pseudopod tip", (side * 0.43, -0.17, 0.66), (0.09, 0.12, 0.08), M["aqua"])
        sphere("Eye white", (side * 0.145, -0.315, 0.79), (0.105, 0.06, 0.115), M["white"])
        sphere("Pupil", (side * 0.145, -0.367, 0.79), (0.052, 0.025, 0.066), M["black"])
        sphere("Eye glint", (side * 0.13, -0.389, 0.82), (0.022, 0.012, 0.022), M["white"], 16, 10)
        sphere("Foot", (side * 0.18, -0.04, 0.43), (0.1, 0.12, 0.07), M["blue"])
    sphere("Engulfing mouth", (0, -0.349, 0.64), (0.13, 0.025, 0.075), M["black"])
    sphere("Mouth lower lip", (0, -0.368, 0.60), (0.075, 0.012, 0.018), M["aqua"])
    for i in range(7):
        angle = math.tau * i / 7
        sphere("Membrane vesicle", (0.27 * math.cos(angle), 0.11, 0.74 + 0.25 * math.sin(angle)),
               (0.04, 0.035, 0.04), M["aqua"], 16, 10)
    for i in range(9):
        angle = math.pi * (0.12 + 0.76 * i / 8)
        sphere("Membrane fold", (0.3 * math.cos(angle), -0.21, 0.74 + 0.3 * math.sin(angle)),
               (0.04, 0.025, 0.035), M["blue"], 16, 10)
    sphere("Specular highlight", (-0.2, -0.25, 0.98), (0.10, 0.025, 0.045), M["white"])
    export("phagocyte")


def make_turret(freeze):
    begin("FreezeTurret" if freeze else "LaserTurret")
    energy = M["cyan"] if freeze else M["orange"]
    box("Main armor", (0, 0, 0.61), (0.55, 0.48, 0.4), M["steel"], 0.09)
    box("Top plate", (-0.02, 0, 0.86), (0.47, 0.5, 0.10), M["dark"], 0.035)
    for side in (-1, 1):
        box("Side housing", (-0.05, side * 0.25, 0.63), (0.32, 0.08, 0.22), M["dark"], 0.04)
        box("Side lens", (-0.04, side * 0.30, 0.64), (0.14, 0.025, 0.09), M["cyan"], 0.015)
        sphere("Armor bolt", (-0.18, side * 0.3, 0.72), (0.03, 0.018, 0.03), M["silver"], 16, 8)
    cylinder("Barrel housing", (0.39, 0, 0.66), 0.15, 0.55, M["dark"], direction=(1, 0, 0))
    cylinder("Barrel", (0.56, 0, 0.66), 0.105, 0.62, M["steel"], direction=(1, 0, 0))
    for x in (0.38, 0.68, 0.86):
        torus("Barrel ring", (x, 0, 0.66), 0.115, 0.025, energy, (0, math.pi / 2, 0))
    cylinder("Muzzle", (0.89, 0, 0.66), 0.14, 0.11, M["dark"], direction=(1, 0, 0))
    cylinder("Muzzle glow", (0.95, 0, 0.66), 0.08, 0.015, energy, direction=(1, 0, 0))
    sphere("Status lamp", (-0.12, 0, 0.95), (0.1, 0.1, 0.1), M["cyan"])
    if freeze:
        for i in range(6):
            a = math.tau * i / 6
            rod("Snowflake", (0, 0, 1.09), (0.29 * math.cos(a), 0.29 * math.sin(a), 1.09), 0.025, energy)
        sphere("Snowflake core", (0, 0, 1.09), (0.07, 0.07, 0.07), energy, 16, 10)
    export("freeze" if freeze else "laser")


def make_parasite():
    begin("Parasite")
    body = material("Parasite green", (0.22, 0.68, 0.04), 0.05, 0.3, 0.12)
    ridge = material("Parasite ridges", (0.55, 0.95, 0.12), 0.05, 0.3, 0.15)
    for i in range(6):
        t = i / 5
        x = -0.42 + 0.66 * t
        y = 0.09 * math.sin(t * math.tau)
        radius = 0.09 + 0.15 * t
        sphere("Segment", (x, y, 0), (radius * 0.95, radius, radius), body)
        torus("Segment ridge", (x, y, 0), radius * 0.9, 0.022, ridge, (0, math.pi / 2, 0))
    sphere("Head", (0.32, 0, 0.02), (0.24, 0.26, 0.24), body)
    for side in (-1, 1):
        tube("Hook jaw", [(0.45, side * 0.15, -0.06), (0.6, side * 0.19, -0.07), (0.68, side * 0.04, -0.08)],
             0.035, M["white"])
        sphere("Eye", (0.46, side * 0.11, 0.15), (0.075, 0.075, 0.08), M["white"])
        sphere("Pupil", (0.525, side * 0.11, 0.16), (0.03, 0.038, 0.045), M["black"])
    export("parasite")


def make_fungi():
    begin("Fungi")
    cap = material("Fungal amber", (0.95, 0.46, 0.015), 0.05, 0.35, 0.18)
    stem = material("Fungal stem", (0.9, 0.74, 0.42), 0.0, 0.5, 0.05)
    spot = material("Fungal spores", (1.0, 0.92, 0.55), 0.0, 0.3, 0.6)
    for x, y, height, size in ((0, 0, 0.14, 0.33), (-0.27, 0.08, -0.04, 0.19), (0.26, 0.1, -0.02, 0.21)):
        rod("Stalk", (x * 0.4, y * 0.4, -0.28), (x, y, height), size * 0.27, stem)
        sphere("Cap", (x, y, height), (size, size, size * 0.62), cap)
        for i in range(5):
            angle = math.tau * i / 5 + x
            sphere("Cap spot", (x + size * 0.58 * math.cos(angle), y + size * 0.58 * math.sin(angle), height + size * 0.47),
                   (size * 0.14, size * 0.14, size * 0.08), spot, 16, 10)
    for i in range(7):
        angle = math.tau * i / 7
        sphere("Drifting spore", (0.45 * math.cos(angle), 0.45 * math.sin(angle), 0.08 * math.sin(i * 2.0)),
               (0.035, 0.035, 0.035), spot, 16, 10)
    export("fungi")


def make_virus(purple):
    begin("Bacteria" if purple else "Virus")
    body = M["purple"] if purple else M["red"]
    tip = M["purple_tip"] if purple else M["red_tip"]
    sphere("Capsid", (0, 0, 0), (0.46, 0.24, 0.25) if purple else (0.31, 0.31, 0.31), body)
    for i in range(22):
        z = 1.0 - 2.0 * (i + 0.5) / 22
        r = math.sqrt(1 - z * z)
        a = i * 2.399963
        direction = Vector((r * math.cos(a), r * math.sin(a), z))
        if purple:
            start = Vector((direction.x * 0.39, direction.y * 0.2, direction.z * 0.21))
            end = Vector((direction.x * 0.54, direction.y * 0.33, direction.z * 0.34))
            rod("Pilus", start, end, 0.022, body)
            sphere("Pilus tip", end, (0.035, 0.035, 0.035), tip, 16, 10)
        else:
            rod("Spike", direction * 0.25, direction * 0.43, 0.035, body)
            sphere("Spike head", direction * 0.45, (0.067, 0.067, 0.067), tip, 16, 10)
    if not purple:
        for side in (-1, 1):
            sphere("Eye", (side * 0.12, -0.28, 0.09), (0.08, 0.045, 0.09), M["white"])
            sphere("Pupil", (side * 0.12, -0.32, 0.09), (0.04, 0.02, 0.045), M["black"])
            brow = box("Frown", (side * 0.12, -0.30, 0.19), (0.15, 0.03, 0.035), M["black"], 0.012)
            brow.rotation_euler.y = side * 0.23
        sphere("Mouth", (0, -0.29, -0.09), (0.12, 0.025, 0.065), M["black"])
    export("bacteria" if purple else "virus")


def make_shield():
    begin("Shield")
    outline = [(-0.4, 0.33), (-0.2, 0.37), (0.0, 0.45), (0.2, 0.37), (0.4, 0.33),
               (0.37, 0.0), (0.24, -0.26), (0.0, -0.47), (-0.24, -0.26), (-0.37, 0.0)]
    count = len(outline)
    edge, dome = 0.045, 0.15
    vertices = [(x, side * edge, z) for side in (-1, 1) for x, z in outline]
    vertices += [(0, -dome, 0), (0, dome, 0)]
    front, back = 2 * count, 2 * count + 1
    faces, colors = [], []
    for i in range(count):
        j = (i + 1) % count
        faces.extend([(front, j, i), (back, count + i, count + j), (i, j, count + j, count + i)])
        colors.extend([i % 2, i % 2, 0])
    mesh = bpy.data.meshes.new("Domed heater shield")
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(M["shield_a"])
    mesh.materials.append(M["shield_b"])
    obj = bpy.data.objects.new("Shield plate", mesh)
    collection.objects.link(obj)
    obj.parent = root
    for face, color in zip(mesh.polygons, colors):
        face.material_index = color
    for i in range(count):
        a, b = outline[i], outline[(i + 1) % count]
        rod("Shield rim", (a[0], 0, a[1]), (b[0], 0, b[1]), 0.05, M["shield_rim"])
        sphere("Rim joint", (a[0], 0, a[1]), (0.05, 0.05, 0.05), M["shield_rim"], 16, 10)
    for side in (-1, 1):
        for x, z in ((0.0, 0.45), (0.0, -0.47), (-0.37, 0.0), (0.37, 0.0)):
            rod("Shield brace", (0, side * dome, 0), (x, side * edge, z), 0.024, M["shield_rim"])
        sphere("Shield boss", (0, side * dome, 0), (0.11, 0.06, 0.11), M["orange"])
    export("shield")


def make_muscle():
    begin("SkeletalMuscle")
    rings, sides = 96, 72
    vertices = []
    for i in range(rings + 1):
        t = i / rings
        x = -1.85 + 4.3 * t
        bend = 0.55 * math.sin(math.pi * t) + 0.12 * math.sin(math.tau * t)
        height = 0.1 * math.sin(math.pi * t)
        radius = 0.22 + 0.78 * math.sin(math.pi * t) ** 0.8
        for j in range(sides):
            angle = math.tau * j / sides
            ridge = 1.0 + 0.018 * math.cos(18 * angle + 1.2 * math.sin(math.pi * t))
            vertices.append((x, bend + radius * ridge * math.cos(angle),
                             height + radius * 0.82 * ridge * math.sin(angle)))
    faces = []
    for i in range(rings):
        for j in range(sides):
            a = i * sides + j
            b = i * sides + (j + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(reversed(range(sides))))
    faces.append(tuple(rings * sides + j for j in range(sides)))
    mesh = bpy.data.meshes.new("Curved fusiform muscle")
    mesh.from_pydata(vertices, [], faces)
    obj = bpy.data.objects.new("Curved muscle bundle", mesh)
    collection.objects.link(obj)
    obj.parent = root
    color_muscle(obj)
    export("muscle")


def color_muscle(obj):
    mesh = obj.data
    mesh.materials.clear()
    mesh.materials.append(M["muscle_skin"])
    colors = mesh.color_attributes.new(name="MuscleColor", type="FLOAT_COLOR", domain="CORNER")
    for polygon in mesh.polygons:
        polygon.use_smooth = True
        for loop_index in polygon.loop_indices:
            p = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            angle = math.atan2(p.z, p.y)
            fibers = 0.5 + 0.18 * math.sin(18 * angle + p.x * 0.7) + 0.08 * math.sin(31 * angle - p.x * 1.4)
            colors.data[loop_index].color = (0.53 + 0.22 * fibers, 0.06 + 0.09 * fibers,
                                             0.07 + 0.08 * fibers, 1.0)


def bezier_points(a, b, c, d, steps=48):
    a, b, c, d = (Vector(p) for p in (a, b, c, d))
    return [((1 - t) ** 3 * a + 3 * (1 - t) ** 2 * t * b +
             3 * (1 - t) * t * t * c + t ** 3 * d)
            for t in (i / steps for i in range(steps + 1))]


def make_muscle_network():
    begin("ConnectiveMuscleNetwork")
    branches = [
        [(-7.8, 0, 0), (-5.1, 0, 0), (-2.4, 0, 0), (-0.2, 0, 0)],
        [(-1.2, 0, 0), (-0.1, 0.2, 0), (1.3, 2.8, 0), (3.8, 3.0, 0)],
        [(-1.2, 0, 0), (-0.1, -0.2, 0), (1.3, -2.4, 0), (3.8, -2.7, 0)],
    ]
    for points in branches:
        tube("Tissue branch", bezier_points(*points), 0.52, M["flesh"])
    sphere("Tissue junction", (-1.0, 0, 0), (0.7, 0.7, 0.7), M["flesh"])
    for point in (branches[0][0], branches[1][-1], branches[2][-1]):
        sphere("Tissue end", point, (0.52, 0.52, 0.52), M["flesh"])
    bpy.ops.object.select_all(action="DESELECT")
    pieces = [obj for obj in collection.objects if obj.type == "MESH"]
    for obj in pieces:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = pieces[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = "Joined branching muscle"
    obj.data.remesh_voxel_size = 0.075
    bpy.ops.object.voxel_remesh()
    smooth = obj.modifiers.new("Soft tissue junction", "SMOOTH")
    smooth.factor = 1.2
    smooth.iterations = 6
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    color_muscle(obj)
    export("muscle_network")


def make_vessel_portal():
    begin("VesselPortal")
    torus("Opening rim", (0, 0, 0), 0.73, 0.11, M["flesh"])
    torus("Opening highlight", (0, 0, 0.025), 0.61, 0.035, M["fiber"])
    cylinder("Opening", (0, 0, -0.035), 0.59, 0.035, M["dark"], 48)
    export("vessel_portal")


def make_red_cell():
    begin("RedBloodCell")
    rings = 10
    segments = 32
    vertices = []
    for j in range(rings + 1):
        radius = j / rings
        height = 0.08 + 0.13 * math.sin(math.pi * radius) ** 1.3
        for side in (-1, 1):
            for i in range(segments):
                angle = math.tau * i / segments
                vertices.append((radius * math.cos(angle), radius * math.sin(angle), side * height))
    faces = []
    stride = 2 * segments
    for j in range(rings):
        for side in range(2):
            for i in range(segments):
                a = j * stride + side * segments + i
                b = j * stride + side * segments + (i + 1) % segments
                c = (j + 1) * stride + side * segments + (i + 1) % segments
                d = (j + 1) * stride + side * segments + i
                faces.append((a, b, c, d) if side else (d, c, b, a))
    for i in range(segments):
        a = rings * stride + i
        b = rings * stride + (i + 1) % segments
        faces.append((a, a + segments, rings * stride + segments + (i + 1) % segments, b))
    mesh = bpy.data.meshes.new("Biconcave disc")
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(M["flesh"])
    obj = bpy.data.objects.new("Red cell", mesh)
    collection.objects.link(obj)
    obj.parent = root
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    export("red_blood_cell")


make_pad()
make_base()
make_phagocyte()
make_turret(False)
make_turret(True)
make_virus(False)
make_virus(True)
make_parasite()
make_fungi()
make_shield()
make_muscle()
make_muscle_network()
make_vessel_portal()
make_red_cell()

for index, model_collection in enumerate(bpy.context.scene.collection.children):
    model_root = next(obj for obj in model_collection.objects if obj.type == "EMPTY" and obj.parent is None)
    model_root.location = ((index % 4) * 4.0, (index // 4) * 4.0, 0)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(SOURCE, "blood_vessel_models.blend"))
print("Created Blender source and GLB models in", OUTPUT)
