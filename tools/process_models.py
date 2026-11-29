"""Blender batch pipeline: transcode source GLBs in the project root into
Quest-friendly assets for Godot.

Run through tools/process_models.sh (it calls Blender in background mode):

    blender --background --factory-startup --python tools/process_models.py -- <project_root>

For every *.glb / *.gltf / *.fbx / *.obj in the project root whose file name
carries an attribution ("<title>_attribution-<author>_on_<site>.<ext>"), and
every root folder named that way holding a *.gltf (tools/fetch_sources.py
downloads Sketchfab's full-resolution glTF zips into such folders):

* maps   -> assets/maps/<id>.glb  (decimated visual + "-colonly" collision mesh)
* drones -> assets/drones/<drone_id>.glb  (file name contains flycart / fpv / mini)
* pilot  -> assets/pilot/pilot.glb  (file name contains pilot / flyer / person / man)

It also writes assets/credits.json (consumed by the game's credits panel)
and assets/maps/manifest.json (consumed by the map loader).
"""

import json
import math
import os
import re
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

# ---------------------------------------------------------------------------
# Budgets (Quest 3S: Snapdragon XR2 Gen 2, keep frame time low).
# ---------------------------------------------------------------------------
# Maps keep their ORIGINAL geometry and textures by default; performance comes
# from spatial chunking (frustum culling) + Godot's automatic mesh LODs.
# Set "visual_tris" in MAP_OVERRIDES to force decimation for one map.
MAP_VISUAL_TRIS = None
MAP_COLLISION_TRIS = 60_000
# Chunk grid: at most CHUNK_GRID x CHUNK_GRID cells, each at least CHUNK_MIN_SIZE m
# (override per map with "chunk_size").
CHUNK_GRID = 16
CHUNK_MIN_SIZE = 48.0
# Discrete LODs per chunk: LOD0 = original, then these triangle ratios.
# The game swaps them by distance (visibility ranges), see main.gd _apply_quality.
LOD_RATIOS = (0.5, 0.2)
# Before decimating an LOD copy, vertices closer than this (fraction of the
# chunk size) are welded: photogrammetry arrives split into one island per
# texture patch, and collapse decimation shrinks every island on its own,
# leaving the terrain full of holes ("swiss cheese"). Chunk-border and other
# open-edge vertices are then pinned so neighbouring chunks keep meeting.
LOD_WELD_FRACTION = 1e-5
LOD_PIN_GROUP = "lod_pin"
LOD_MIN_TRIS = 400  # smaller chunks only get LOD0
# Map textures: originals up to this size (4096 = ASTC 4x4 ~21 MB with mips on
# Quest), exported as lossy WebP to keep the repo small. Godot re-compresses to
# VRAM formats on import anyway, so WebP's loss is not visible in game.
MAP_TEXTURE_MAX = 4096
MAP_IMAGE_FORMAT = "WEBP"
MAP_IMAGE_QUALITY = 90
DRONE_VISUAL_TRIS = 25_000
DRONE_TEXTURE_MAX = 1024
PILOT_VISUAL_TRIS = 15_000

SOURCE_EXTS = (".glb", ".gltf", ".fbx", ".obj")

# Accepts the common misspelling "attribiution" too.
ATTRIBUTION_RE = re.compile(
    r"^(?P<title>.+?)_attrib\w*?-(?P<author>.+?)_on_(?P<site>[A-Za-z0-9]+)$",
    re.IGNORECASE,
)

DRONE_KEYWORDS = (("flycart", "flycart"), ("mini", "mini5pro"), ("fpv", "dji_fpv"))
PILOT_KEYWORDS = ("pilot", "flyer", "person", "man_", "human", "character")

# Per-map tweaks (keyed by map id).
#   scale: uniform scale baked into the exported meshes (source units -> metres).
#       Set from real references measured with tools/survey_map.gd; see the
#       "Map scale" section of the README for each map's evidence.
#   spawn: optional [x, y, z] pilot position in Godot coordinates (after scale)
#   spawn_face: optional [x, z] the pilot faces at spawn (else the most open view)
#   visual_dissolve: merge coplanar faces of the visual mesh (voxel art),
#       keeping UV islands and materials intact
# Other keys are copied to the manifest as-is. The game reads:
#   unshaded: photogrammetry with lighting baked into the photos; skips
#       real-time lighting (cheaper, and avoids lighting it twice)
#   surround: "sea" or "ground" plane filling the void around the map
#   facade_detail: procedural window grid (shaders/facade_detail.gdshader)
MAP_OVERRIDES = {
    # Photogrammetry chunks are authored ~100x too large. Coastal village.
    # x0.0115: parked cars measured 3.9 m (real ~4.4) and bays 2.15 m (real ~2.5).
    "eze_village_france": {"scale": 0.0115, "unshaded": True, "surround": "sea"},
    # Voxel model: collapse decimation shatters cubes, so no LOD1/LOD2. A
    # planar dissolve merges each flat run of same-coloured cube faces into
    # one polygon instead, which is lossless for voxel art.
    # Its lighting is baked into the EMISSIVE texture (no base colour), so it
    # renders unshaded with that texture as colour, like Sketchfab shows it.
    # Minecraft build: one block measured 0.30 units, so x3.33 makes 1 block = 1 m.
    "cathedral": {"scale": 3.333, "collision_collapse": False, "collision_voxel": 0.5, "lods": False, "chunk_size": 40.0,
                  "visual_dissolve": True, "surround": "ground", "unshaded": True,
                  # Diorama: start on its ground facing the building, not on the roof.
                  "spawn_low": True},
    # Lower Manhattan (~8 x 11 units). x180: 40 Wall Street's tip at 283 m and
    # Castle Clinton -> Alfred E. Smith Houses at 1.7 km both give x0.72 of 250.
    # Its single 4096 px atlas is ~0.5 px/m, so the game adds procedural
    # window detail (shaders/facade_detail.gdshader). Manhattan is an island.
    "new_york_city_manhattan": {"scale": 180.0, "facade_detail": True, "surround": "sea"},
    # Island in a square lake: open water past the lake's edge hides the square.
    # Only ~200 m across, so distance LODs never kick in: five 120k-tri rocks
    # alone are 600k tris. Decimate the heavy meshes to fit a Quest budget.
    "lakeside_exterior_scene": {"surround": "sea", "visual_tris": 300_000},
    # Photogrammetry (lighting baked into the photos). Small areas pack many
    # triangles where distance LODs never kick in, so they get a budget.
    # Night scan of a district authored as a ~50 m miniature. x12 from street
    # widths and building footprints: ~600 x 700 m, towers up to ~230 m.
    # "night" gives it a night sky in game.
    "osaka_downtown": {"scale": 12.0, "unshaded": True, "surround": "ground", "visual_tris": 350_000,
                       "night": True},
    # From drone video (no real scale). x2.4: parked cars 1.9 units (real 4.4 m),
    # Gruenderzeit storeys 1.27 units (real ~3.2 m).
    "leipzig_industrial_area": {"scale": 2.4, "unshaded": True, "surround": "ground", "visual_tris": 350_000},
    "castle_of_loarre": {"unshaded": True, "surround": "ground", "visual_tris": 450_000},
    # Drone photogrammetry of real buildings with published sizes; scale is
    # set from those (see README "Map scale").
    # x135: church ~60 cm long in source units against 80 m real; nave parapet
    # agrees (32.5 m nave).
    "monastery_of_batalha": {"scale": 135.0, "spawn": [-85.0, 6.33, -35.0], "spawn_face": [-11.0, -13.0], "unshaded": True, "surround": "ground", "visual_tris": 400_000},
    # x0.65: keep + stone base measured 73 units, real 47.5 m.
    "kokura_castle": {"scale": 0.65, "spawn": [10.0, 17.1, -50.0], "spawn_face": [57.0, -54.0], "unshaded": True, "surround": "ground", "visual_tris": 450_000},
}

# Objects we never keep (we render our own sky).
DROP_OBJECT_KEYWORDS = ("skybox", "sky_sphere", "skydome")


def slugify(text):
    text = re.sub(r"[^A-Za-z0-9]+", "_", text).strip("_").lower()
    return re.sub(r"_+", "_", text)


def prettify(text):
    text = re.sub(r"[_\.]+", " ", text)
    text = re.sub(r"\s*-\s*", " - ", text)
    text = re.sub(r"\s+", " ", text).strip(" -")
    return text.title()


def parse_attribution(stem):
    m = ATTRIBUTION_RE.match(stem)
    if not m:
        return None
    return {
        "title": prettify(m.group("title")),
        "author": m.group("author").replace("_", " ").strip(),
        "site": m.group("site").capitalize(),
    }


def classify(stem):
    low = stem.lower()
    for key, drone_id in DRONE_KEYWORDS:
        if key in low:
            return "drone", drone_id
    for key in PILOT_KEYWORDS:
        if key in low:
            return "pilot", "pilot"
    return "map", None


# ---------------------------------------------------------------------------
# Blender helpers
# ---------------------------------------------------------------------------
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_model(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    # Sketchfab exports often carry cameras and lights we do not want, and
    # sky domes (found by object OR material name, e.g. "Sphere" + "skydome").
    for obj in list(bpy.context.scene.objects):
        names = [obj.name.lower()]
        if obj.type == "MESH":
            names += [m.name.lower() for m in obj.data.materials if m]
        if obj.type in {"CAMERA", "LIGHT"} or any(k in n for n in names for k in DROP_OBJECT_KEYWORDS):
            bpy.data.objects.remove(obj, do_unlink=True)
    # Drop empty meshes (points / lines only).
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH" and len(obj.data.polygons) == 0:
            bpy.data.objects.remove(obj, do_unlink=True)


def apply_root_scale(factor):
    if abs(factor - 1.0) < 1e-9:
        return
    scale = Matrix.Scale(factor, 4)
    for obj in bpy.context.scene.objects:
        if obj.parent is None:
            obj.matrix_world = scale @ obj.matrix_world
    bpy.context.view_layer.update()


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def tri_count(obj):
    return sum(max(len(p.vertices) - 2, 0) for p in obj.data.polygons)


def apply_decimate(obj, ratio, pin_group=None):
    """Collapse-decimate one object in place (keeps UVs/materials).
    pin_group: vertex group whose vertices (weight 1) are kept in place."""
    if ratio >= 0.999:
        return
    if obj.data.users > 1:
        obj.data = obj.data.copy()
    mod = obj.modifiers.new("decimate", "DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = max(ratio, 0.01)
    mod.use_collapse_triangulate = True
    if pin_group and pin_group in obj.vertex_groups:
        # Decimate treats low weights as expensive to collapse; inverted, the
        # pinned vertices (weight 1) become the ones it avoids.
        mod.vertex_group = pin_group
        mod.invert_vertex_group = True
        mod.vertex_group_factor = 1000.0
    depsgraph = bpy.context.evaluated_depsgraph_get()
    evaluated = obj.evaluated_get(depsgraph)
    new_mesh = bpy.data.meshes.new_from_object(evaluated)
    old = obj.data
    obj.modifiers.remove(mod)
    obj.data = new_mesh
    if old.users == 0:
        bpy.data.meshes.remove(old)


def weld_and_pin(obj, dist, group_name):
    """Weld duplicate vertices (UV / normal splits keep their per-corner data)
    and put every vertex on an open edge (chunk borders, real holes) in a
    vertex group so decimation leaves the outline alone. Returns
    (vertices welded, vertices pinned)."""
    if obj.data.users > 1:
        obj.data = obj.data.copy()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    before = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    welded = before - len(bm.verts)
    bm.verts.ensure_lookup_table()
    pinned = [v.index for v in bm.verts if any(e.is_boundary for e in v.link_edges)]
    bm.to_mesh(obj.data)
    bm.free()
    group = obj.vertex_groups.get(group_name) or obj.vertex_groups.new(name=group_name)
    if pinned:
        group.add(pinned, 1.0, "REPLACE")
    return welded, len(pinned)


def merge_by_distance(obj, dist):
    if obj.data.users > 1:
        obj.data = obj.data.copy()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=dist)
    bm.to_mesh(obj.data)
    bm.free()


def apply_planar_dissolve(obj, angle_deg=1.0, delimit=None):
    """Lossless-ish: merge coplanar faces (great for voxel / boxy buildings).
    delimit={"UV", "MATERIAL"} keeps faces with different texture regions apart."""
    if obj.data.users > 1:
        obj.data = obj.data.copy()
    mod = obj.modifiers.new("planar", "DECIMATE")
    mod.decimate_type = "DISSOLVE"
    mod.angle_limit = math.radians(angle_deg)
    mod.use_dissolve_boundaries = False
    if delimit:
        mod.delimit = set(delimit)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    new_mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph))
    old = obj.data
    obj.modifiers.remove(mod)
    obj.data = new_mesh
    if old.users == 0:
        bpy.data.meshes.remove(old)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()


def bake_world_transforms(objects):
    """Move every object's world transform into its mesh data."""
    for obj in objects:
        mw = obj.matrix_world.copy()
        if obj.data.users > 1:
            obj.data = obj.data.copy()
        obj.parent = None
        obj.data.transform(mw)
        obj.matrix_world = Matrix.Identity(4)
    # Empties (old parents) are no longer needed.
    for obj in list(bpy.context.scene.objects):
        if obj.type == "EMPTY":
            bpy.data.objects.remove(obj, do_unlink=True)


def chunk_visuals(objects, asset_id, cell_size=None, make_lods=True):
    """Split the map into a horizontal grid of chunks (faces binned by centre).
    Geometry, UVs, normals and materials are copied untouched, so quality is
    identical to the source; chunks enable culling and per-chunk LOD."""
    bake_world_transforms(objects)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    mesh = joined.data
    xs = [v.co.x for v in mesh.vertices]
    ys = [v.co.y for v in mesh.vertices]
    min_x, min_y = min(xs), min(ys)
    extent = max(max(xs) - min_x, max(ys) - min_y, 0.001)
    cell = cell_size or max(extent / CHUNK_GRID, CHUNK_MIN_SIZE)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    cells = {}
    for face in bm.faces:
        c = face.calc_center_median()
        key = (int((c.x - min_x) // cell), int((c.y - min_y) // cell))
        cells.setdefault(key, set()).add(face.index)
    chunks = []
    for key, keep in sorted(cells.items()):
        part = bm.copy()
        part.faces.ensure_lookup_table()
        drop = [f for f in part.faces if f.index not in keep]
        bmesh.ops.delete(part, geom=drop, context="FACES")
        name = f"{asset_id}_chunk_{key[0]}_{key[1]}_lod0"
        chunk_mesh = bpy.data.meshes.new(name)
        part.to_mesh(chunk_mesh)
        part.free()
        for mat in mesh.materials:
            chunk_mesh.materials.append(mat)
        # Origin at the chunk centre so distance-based LOD / visibility
        # ranges in Godot are measured per chunk, not from the map origin.
        verts = chunk_mesh.vertices
        lo = Vector((min(v.co.x for v in verts), min(v.co.y for v in verts), min(v.co.z for v in verts)))
        hi = Vector((max(v.co.x for v in verts), max(v.co.y for v in verts), max(v.co.z for v in verts)))
        centre = (lo + hi) * 0.5
        chunk_mesh.transform(Matrix.Translation(-centre))
        obj = bpy.data.objects.new(name, chunk_mesh)
        obj.location = centre
        bpy.context.scene.collection.objects.link(obj)
        chunks.append(obj)
    bm.free()
    bpy.data.objects.remove(joined, do_unlink=True)
    lod_count = 0
    if make_lods:
        for obj in chunks:
            if tri_count(obj) < LOD_MIN_TRIS:
                continue
            for level, ratio in enumerate(LOD_RATIOS, start=1):
                lod = obj.copy()
                lod.data = obj.data.copy()
                lod.name = obj.name[:-1] + str(level)
                lod.data.name = lod.name
                bpy.context.scene.collection.objects.link(lod)
                weld_and_pin(lod, cell * LOD_WELD_FRACTION, LOD_PIN_GROUP)
                apply_decimate(lod, ratio, LOD_PIN_GROUP)
                lod.vertex_groups.clear()
                lod_count += 1
    print(f"   chunks: {len(chunks)} ({cell:.0f} m cells), LOD meshes: {lod_count}")
    return chunks, cell


DECIMATE_MIN_OBJECT_TRIS = 20_000


def decimate_to_budget(objects, budget):
    """Collapse-decimate only the heavy meshes (>= DECIMATE_MIN_OBJECT_TRIS)
    so the total meets the budget; small meshes such as alpha-card grass or
    leaves would be ruined by decimation and cost little anyway."""
    total = sum(tri_count(o) for o in objects)
    if budget is None or total <= budget or total == 0:
        return total, total
    big = [o for o in objects if tri_count(o) >= DECIMATE_MIN_OBJECT_TRIS]
    big_total = sum(tri_count(o) for o in big)
    small_total = total - big_total
    if big_total == 0:
        return total, total
    ratio = max(budget - small_total, big_total * 0.05) / big_total
    for obj in big:
        apply_decimate(obj, ratio)
    return total, sum(tri_count(o) for o in objects)


def build_collision(objects, name, budget, collapse=True, voxel=0.0):
    """Merge all meshes (world space) into one material-less collision mesh."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    bm = bmesh.new()
    for obj in objects:
        evaluated = obj.evaluated_get(depsgraph)
        tmp = evaluated.to_mesh()
        tmp_bm = bmesh.new()
        tmp_bm.from_mesh(tmp)
        tmp_bm.transform(obj.matrix_world)
        tmp_mesh = bpy.data.meshes.new("_tmp")
        tmp_bm.to_mesh(tmp_mesh)
        tmp_bm.free()
        evaluated.to_mesh_clear()
        bm.from_mesh(tmp_mesh)
        bpy.data.meshes.remove(tmp_mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.01)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.clear()
    # UV seams / colour attributes block edge collapses; collision needs none.
    while mesh.uv_layers:
        mesh.uv_layers.remove(mesh.uv_layers[0])
    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    col = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(col)
    before = tri_count(col)
    if voxel > 0.0:
        # Rebuild as a clean voxel surface (ideal for blocky / voxel art).
        mod = col.modifiers.new("remesh", "REMESH")
        mod.mode = "BLOCKS"
        mod.octree_depth = max(1, math.ceil(math.log2(max(col.dimensions) / voxel)))
        mod.use_remove_disconnected = False
        depsgraph = bpy.context.evaluated_depsgraph_get()
        remeshed = bpy.data.meshes.new_from_object(col.evaluated_get(depsgraph))
        col.modifiers.remove(mod)
        old = col.data
        col.data = remeshed
        bpy.data.meshes.remove(old)
        print(f"   voxel remesh ({voxel} m): {before} -> {tri_count(col)}")
    if tri_count(col) > budget:
        apply_planar_dissolve(col)
        print(f"   planar dissolve: {before} -> {tri_count(col)}")
    for _ in range(4 if collapse else 0):
        current = tri_count(col)
        if current <= budget * 1.05:
            break
        apply_decimate(col, budget / current)
    return col, before, tri_count(col)


def downscale_textures(max_size):
    for img in bpy.data.images:
        if img.size[0] == 0 or img.size[1] == 0:
            continue
        w, h = img.size
        biggest = max(w, h)
        if biggest <= max_size:
            continue
        factor = max_size / biggest
        img.scale(max(1, int(w * factor)), max(1, int(h * factor)))


def world_bounds(objects):
    lo = [math.inf] * 3
    hi = [-math.inf] * 3
    for obj in objects:
        for corner in obj.bound_box:
            world = obj.matrix_world @ Vector(corner)
            for i in range(3):
                lo[i] = min(lo[i], world[i])
                hi[i] = max(hi[i], world[i])
    # Blender is Z-up; glTF/Godot are Y-up (x, z, -y).
    return {
        "min": [lo[0], lo[2], -hi[1]],
        "max": [hi[0], hi[2], -lo[1]],
    }


def export_glb(path, image_format="AUTO", image_quality=100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        export_apply=True,
        export_image_format=image_format,
        export_draco_mesh_compression_enable=False,  # Godot cannot read Draco
        export_image_quality=image_quality,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )


def find_sources(root):
    """[(display_name, path_to_import)] for attributed files and folders in root."""
    out = []
    for name in sorted(os.listdir(root)):
        path = os.path.join(root, name)
        if os.path.isfile(path) and name.lower().endswith(SOURCE_EXTS):
            out.append((name, path))
        elif os.path.isdir(path) and parse_attribution(name):
            gltfs = sorted(f for f in os.listdir(path) if f.lower().endswith((".gltf", ".glb")))
            if gltfs:
                out.append((name, os.path.join(path, gltfs[0])))
    return out


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
def process(root, only=None):
    assets = os.path.join(root, "assets")
    credits = []
    maps = []
    found = find_sources(root)
    paths = dict(found)
    source_info = {}
    sources_json = os.path.join(root, "tools", "sources.json")
    if os.path.exists(sources_json):
        with open(sources_json, encoding="utf-8") as fh:
            source_info = {os.path.splitext(e["file"])[0]: e for e in json.load(fh)}
    sources = [name for name, _ in found]
    previous = {}
    credits_path = os.path.join(assets, "credits.json")
    manifest_path = os.path.join(assets, "maps", "manifest.json")
    if only:
        # Partial run: keep entries of models we are not reprocessing.
        for path, key in ((credits_path, "credits"), (manifest_path, "maps")):
            if os.path.exists(path):
                with open(path, encoding="utf-8") as fh:
                    previous[key] = json.load(fh)
        # Comma-separated filters: "osaka,skatepark" reprocesses both.
        filters = [s.strip().lower() for s in only.split(",") if s.strip()]
        sources = [f for f in sources if any(s in f.lower() for s in filters)]
        done = set(sources)
        credits = [c for c in previous.get("credits", []) if c.get("source_file") not in done]
        keep_ids = {c["id"] for c in credits if c.get("kind") == "map"}
        maps = [m for m in previous.get("maps", []) if m.get("id") in keep_ids]
    for filename in sources:
        stem = filename if os.path.isdir(os.path.join(root, filename)) else os.path.splitext(filename)[0]
        attribution = parse_attribution(stem)
        if attribution is None:
            print(f"[skip] {filename}: no attribution in file name")
            continue
        kind, asset_id = classify(stem)
        if kind == "map":
            asset_id = slugify(attribution["title"])
        print(f"[{kind}] {filename} -> {asset_id}")

        reset_scene()
        import_model(paths[filename])
        objects = mesh_objects()

        if kind == "map":
            overrides = MAP_OVERRIDES.get(asset_id, {})
            apply_root_scale(float(overrides.get("scale", 1.0)))
            if overrides.get("visual_dissolve"):
                start = sum(tri_count(o) for o in objects)
                for obj in objects:
                    # Exported voxel faces do not share vertices, so every edge is a
                    # boundary and nothing could merge. Weld first; UVs live on
                    # face corners, so they survive, and real UV seams remain.
                    merge_by_distance(obj, 0.0005)
                    apply_planar_dissolve(obj, delimit={"UV", "MATERIAL"})
                print(f"   visual planar dissolve: {start} -> {sum(tri_count(o) for o in objects)}")
            downscale_textures(MAP_TEXTURE_MAX)
            before, after = decimate_to_budget(objects, overrides.get("visual_tris", MAP_VISUAL_TRIS))
            objects, cell = chunk_visuals(
                objects, asset_id, overrides.get("chunk_size"), bool(overrides.get("lods", True)))
            col, cb, ca = build_collision(
                objects, f"{asset_id}_collision-colonly", MAP_COLLISION_TRIS,
                collapse=bool(overrides.get("collision_collapse", True)),
                voxel=float(overrides.get("collision_voxel", 0.0)))
            bounds = world_bounds(objects)
            out = os.path.join(assets, "maps", f"{asset_id}.glb")
            export_glb(out, MAP_IMAGE_FORMAT, MAP_IMAGE_QUALITY)
            print(f"   visual tris {before} -> {after}, collision tris {cb} -> {ca}")
            entry = {
                "id": asset_id,
                "title": attribution["title"],
                "scene": f"res://assets/maps/{asset_id}.glb",
                "bounds": bounds,
                "visual_tris": after,
                "collision_tris": ca,
                "chunks": len(objects),
                "chunk_size": cell,
                "lods": bool(overrides.get("lods", True)),
            }
            entry.update({k: v for k, v in overrides.items()
                          if k not in ("scale", "visual_tris", "collision_collapse", "collision_voxel",
                                       "lods", "chunk_size", "visual_dissolve")})
            maps.append(entry)
        else:
            budget = DRONE_VISUAL_TRIS if kind == "drone" else PILOT_VISUAL_TRIS
            before, after = decimate_to_budget(objects, budget)
            downscale_textures(DRONE_TEXTURE_MAX)
            sub = "drones" if kind == "drone" else "pilot"
            out = os.path.join(assets, sub, f"{asset_id}.glb")
            export_glb(out)
            print(f"   visual tris {before} -> {after}")

        credit = {
            "kind": kind,
            "id": asset_id,
            "title": attribution["title"],
            "author": attribution["author"],
            "site": attribution["site"],
            "source_file": filename,
        }
        # Licence and link from tools/sources.json (written by hand per model).
        info = source_info.get(stem)
        if info:
            credit.update({"license": info.get("license", ""), "url": info.get("url", "")})
        credits.append(credit)

    os.makedirs(os.path.join(assets, "maps"), exist_ok=True)
    order = {f: i for i, f in enumerate(sorted(os.listdir(root)))}
    credits.sort(key=lambda c: order.get(c.get("source_file"), 0))
    maps.sort(key=lambda m: m["id"])
    with open(credits_path, "w", encoding="utf-8") as fh:
        json.dump(credits, fh, indent=2)
    with open(manifest_path, "w", encoding="utf-8") as fh:
        json.dump(maps, fh, indent=2)
    print(f"done: {len(maps)} maps, {len(credits)} credited models")


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    # Optional 2nd argument: only reprocess source files containing this text.
    process(os.path.abspath(args[0] if args else os.getcwd()), args[1] if len(args) > 1 else None)
