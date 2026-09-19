"""First Light sprite pipeline.

    blender -b -P tools/render_sprites.py            (Blender binary)
    python3 tools/render_sprites.py                  (pip `bpy` module)

Builds every asset procedurally with bpy primitives, renders each frame at
its final pixel size from one fixed 3/4 orthographic camera (45 deg
elevation), quantizes to tools/palette.py, adds a 1-px ink outline, and
packs frames into game/assets/sprites/<name>.png + <name>.json.

Deterministic: Cycles CPU, 1 sample, zero bounces, delta sun, pixel filter
collapsed to the pixel center. Run it twice, get byte-identical PNGs.

Options (after `--`):  --only NAME[,NAME]   render a subset
                       --out DIR             output dir (default game/assets/sprites)
"""
import bpy
import math
import os
import sys
import json
import zlib
import struct
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette as P  # noqa: E402

ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "game", "assets", "sprites")
PPU = 24.0                      # pixels per world unit at the ground plane
ELEV = math.radians(45)         # camera elevation
COS, SIN = math.cos(ELEV), math.sin(ELEV)

# ---------------------------------------------------------------------------
# tiny PNG writer (no PIL inside Blender)


def write_png(path, rgba):
    h, w, _ = rgba.shape
    raw = b"".join(b"\x00" + rgba[y].tobytes() for y in range(h))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


# ---------------------------------------------------------------------------
# scene


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 1
    sc.cycles.use_adaptive_sampling = False
    sc.cycles.use_denoising = False
    sc.cycles.seed = 0
    sc.cycles.max_bounces = 0
    sc.cycles.diffuse_bounces = 0
    sc.cycles.glossy_bounces = 0
    sc.cycles.transmission_bounces = 0
    sc.cycles.transparent_max_bounces = 0
    sc.cycles.filter_width = 0.01
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.image_settings.color_depth = "8"
    sc.render.image_settings.compression = 0
    sc.render.dither_intensity = 0
    sc.render.resolution_percentage = 100
    sc.render.use_motion_blur = False
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0
    sc.view_settings.gamma = 1
    # world: black. Ambient comes from the material's emission term so the
    # image has no sampling noise at 1 spp.
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0, 0, 0, 1)
    bg.inputs[1].default_value = 0
    sc.world = w
    # camera: 45 deg elevation, looking along +Y (screen-up = world +Y)
    cam_d = bpy.data.cameras.new("Cam")
    cam_d.type = "ORTHO"
    cam = bpy.data.objects.new("Cam", cam_d)
    sc.collection.objects.link(cam)
    cam.rotation_euler = (ELEV, 0, 0)
    sc.camera = cam
    # sun: hard, from front-left-above; delta light => no noise
    sun_d = bpy.data.lights.new("Sun", "SUN")
    sun_d.energy = 2.2
    sun_d.angle = 0
    sun = bpy.data.objects.new("Sun", sun_d)
    sc.collection.objects.link(sun)
    sun.rotation_euler = (math.radians(48.7), 0, math.radians(-28.7))  # from front-left-above
    return sc


def aim(cam, w_px, h_px, aim_z=0.0, yaw=0.0, elev=ELEV):
    """Frame w_px x h_px pixels around world point (0,0,aim_z). yaw rotates
    the camera around Z (the 'Diablo' corner view for static objects)."""
    sc = bpy.context.scene
    sc.render.resolution_x = w_px
    sc.render.resolution_y = h_px
    cam.data.ortho_scale = max(w_px, h_px) / PPU
    d = 40.0
    cam.rotation_euler = (elev, 0, yaw)
    # camera sits back along its own -forward axis from the aim point
    # forward of a camera with euler (elev,0,yaw): rotate (0,0,-1) by X then Z
    fx, fy, fz = 0.0, math.sin(elev), -math.cos(elev)
    fwd = (fx * math.cos(yaw) - fy * math.sin(yaw), fx * math.sin(yaw) + fy * math.cos(yaw), fz)
    cam.location = (-fwd[0] * d, -fwd[1] * d, aim_z - fwd[2] * d)


def pivot_for(w_px, h_px, aim_z):
    """Where world (0,0,0) lands in the frame, in pixels from top-left."""
    return [w_px / 2.0, h_px / 2.0 + aim_z * COS * PPU]


# ---------------------------------------------------------------------------
# materials + primitives

_mats = {}


def mat(idx, emit=0.22):
    key = (idx, emit)
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new("m%d" % idx)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    add = nt.nodes.new("ShaderNodeAddShader")
    dif = nt.nodes.new("ShaderNodeBsdfDiffuse")
    emi = nt.nodes.new("ShaderNodeEmission")
    col = P.rgbf(idx)
    dif.inputs["Color"].default_value = col
    emi.inputs["Color"].default_value = col
    emi.inputs["Strength"].default_value = emit
    nt.links.new(dif.outputs[0], add.inputs[0])
    nt.links.new(emi.outputs[0], add.inputs[1])
    nt.links.new(add.outputs[0], out.inputs[0])
    _mats[key] = m
    return m


def _finish(ob, color, parent, name, emit):
    ob.name = name
    ob.data.materials.append(mat(color, emit))
    for p in ob.data.polygons:
        p.use_smooth = False
    if parent is not None:
        ob.parent = parent
    return ob


def box(name, size=(1, 1, 1), loc=(0, 0, 0), rot=(0, 0, 0), color=P.STONE, parent=None, emit=0.22):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    ob = bpy.context.object
    ob.scale = size
    return _finish(ob, color, parent, name, emit)


def cyl(name, r=0.5, depth=1.0, loc=(0, 0, 0), rot=(0, 0, 0), color=P.STONE, parent=None, verts=8, emit=0.22):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    return _finish(bpy.context.object, color, parent, name, emit)


def cone(name, r1=0.5, r2=0.0, depth=1.0, loc=(0, 0, 0), rot=(0, 0, 0), color=P.STONE, parent=None, verts=8, emit=0.22):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot)
    return _finish(bpy.context.object, color, parent, name, emit)


def ball(name, r=0.5, loc=(0, 0, 0), color=P.STONE, parent=None, seg=8, rings=6, scale=(1, 1, 1), emit=0.22):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=rings, radius=r, location=loc)
    ob = bpy.context.object
    ob.scale = scale
    return _finish(ob, color, parent, name, emit)


def empty(name, loc=(0, 0, 0), parent=None):
    ob = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = loc
    if parent is not None:
        ob.parent = parent
    return ob


def limb(name, r, length, joint, color, parent, verts=6):
    """Cylinder hanging down (-Z) from a joint; object origin at the joint so
    rotation swings it."""
    ob = cyl(name, r=r, depth=length, loc=(0, 0, 0), color=color, parent=None, verts=verts)
    # shift mesh so top is at origin
    for v in ob.data.vertices:
        v.co.z -= length / 2.0
    ob.location = joint
    ob.parent = parent
    return ob


def clear_objects():
    for ob in list(bpy.data.objects):
        if ob.type in ("MESH", "EMPTY"):
            bpy.data.objects.remove(ob, do_unlink=True)
    for m in list(bpy.data.meshes):
        if m.users == 0:
            bpy.data.meshes.remove(m)


# ---------------------------------------------------------------------------
# render + post


def render_frame(tmp):
    sc = bpy.context.scene
    sc.render.filepath = tmp
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(tmp)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(img)
    px = px[::-1]  # blender rows are bottom-up
    return px


def lin_to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(np.clip(c, 0, 1), 1 / 2.4) - 0.055)


PAL = np.array(P.PALETTE, dtype=np.float32)
WEIGHTS = np.array([3.0, 4.0, 2.0], dtype=np.float32)
BAYER = np.array(P.BAYER4, dtype=np.float32)


def quantize(px, dither=3.0, outline=True):
    """float RGBA (linear) -> uint8 RGBA palette-indexed image with outline."""
    h, w, _ = px.shape
    rgb = px[..., :3] * 255.0  # byte PNG pixels come back as raw sRGB values
    a = px[..., 3] > 0.5
    ys, xs = np.mgrid[0:h, 0:w]
    t = (BAYER[ys % 4, xs % 4] / 16.0 - 0.5) * dither
    rgb = np.clip(rgb + t[..., None], 0, 255)
    d = ((rgb[..., None, :] - PAL[None, None, :, :]) ** 2 * WEIGHTS).sum(-1)
    idx = d.argmin(-1)
    out = np.zeros((h, w, 4), dtype=np.uint8)
    out[..., :3] = PAL[idx].astype(np.uint8)
    out[..., 3] = np.where(a, 255, 0).astype(np.uint8)
    if outline:
        pad = np.pad(a, 1)
        near = pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:]
        edge = near & ~a
        out[edge, :3] = np.array(P.PALETTE[P.OUTLINE], dtype=np.uint8)
        out[edge, 3] = 255
    return out


# ---------------------------------------------------------------------------
# sheet packing


class Sheet:
    """Collect frames per animation; pack as a uniform grid: one row per
    animation, columns = frames. Mirrored animations reference another row."""

    def __init__(self, name, w, h, aim_z=0.0, fps=8):
        self.name, self.w, self.h, self.aim_z, self.fps = name, w, h, aim_z, fps
        self.anims = {}     # name -> list of uint8 frames
        self.meta = {}      # name -> dict extra (fps, mirror)
        self.order = []

    def add(self, anim, frame, fps=None, loop=True):
        if anim not in self.anims:
            self.anims[anim] = []
            self.order.append(anim)
            self.meta[anim] = {"fps": fps or self.fps, "loop": loop}
        self.anims[anim].append(frame)

    def mirror(self, anim, of):
        self.order.append(anim)
        self.meta[anim] = {"mirror": of}

    def save(self, outdir):
        rows = [a for a in self.order if a in self.anims]
        cols = max(len(self.anims[a]) for a in rows)
        img = np.zeros((self.h * len(rows), self.w * cols, 4), dtype=np.uint8)
        anims = {}
        for r, a in enumerate(rows):
            for c, f in enumerate(self.anims[a]):
                img[r * self.h:(r + 1) * self.h, c * self.w:(c + 1) * self.w] = f
            anims[a] = {"row": r, "frames": len(self.anims[a]), "fps": self.meta[a]["fps"], "loop": self.meta[a]["loop"]}
        for a in self.order:
            if "mirror" in self.meta[a]:
                anims[a] = dict(anims[self.meta[a]["mirror"]], mirror=True)
        write_png(os.path.join(outdir, self.name + ".png"), img)
        with open(os.path.join(outdir, self.name + ".json"), "w") as f:
            json.dump({"frame_w": self.w, "frame_h": self.h, "cols": cols, "rows": len(rows),
                       "pivot": pivot_for(self.w, self.h, self.aim_z), "anims": anims}, f, indent=1, sort_keys=True)
        print("  wrote %s.png (%dx%d, %d anims)" % (self.name, img.shape[1], img.shape[0], len(anims)))


TMP = os.path.join(ROOT, ".render_tmp.png")


def snap(sheet, anim, yaw=0.0, fps=None, loop=True, dither=3.0):
    """Render the current scene into `sheet` as one frame of `anim`."""
    aim(bpy.context.scene.camera, sheet.w, sheet.h, sheet.aim_z, yaw)
    sheet.add(anim, quantize(render_frame(TMP), dither=dither), fps=fps, loop=loop)


# Screen-facing directions. The character rig faces +Y (screen up) at yaw 0.
# We render the five directions on the left/vertical half and mirror the rest.
DIRS = {"s": math.pi, "sw": math.pi * 0.75, "w": math.pi * 0.5, "nw": math.pi * 0.25, "n": 0.0}
MIRRORS = {"se": "sw", "e": "w", "ne": "nw"}


# ---------------------------------------------------------------------------
# CHARACTERS

class Biped:
    """Boxy person. All parts parented to `root` so yaw rotates the whole rig."""

    def __init__(self, h=1.5, head_r=0.22, shirt=P.LAKE_DEEP, pants=P.SLATE_DARK, skin=P.SKIN,
                 hair=P.BARK, width=0.42, beard=False, hat=None, big_head=False):
        self.h = h
        self.root = empty("root")
        leg = h * 0.45
        torso = h * 0.33
        self.legL = limb("legL", 0.09 * width / 0.42, leg, (-0.1 * width / 0.42, 0, leg), pants, self.root)
        self.legR = limb("legR", 0.09 * width / 0.42, leg, (0.1 * width / 0.42, 0, leg), pants, self.root)
        self.torso = box("torso", (width, width * 0.6, torso), (0, 0, leg + torso / 2), color=shirt, parent=self.root)
        sh = leg + torso * 0.92
        self.armL = limb("armL", 0.07, torso * 0.95, (-width / 2 - 0.06, 0, sh), shirt, self.root)
        self.armR = limb("armR", 0.07, torso * 0.95, (width / 2 + 0.06, 0, sh), shirt, self.root)
        handL = ball("handL", 0.08, (0, 0, -torso * 0.95), color=skin, parent=self.armL, seg=6, rings=4)
        handR = ball("handR", 0.08, (0, 0, -torso * 0.95), color=skin, parent=self.armR, seg=6, rings=4)
        hz = leg + torso + head_r * 0.9
        self.neck = empty("neck", (0, 0, leg + torso), self.root)
        self.head = ball("head", head_r, (0, 0, head_r * 0.9), color=skin, parent=self.neck, seg=8, rings=6,
                         scale=(1, 0.95, 1.1) if not big_head else (1.15, 1.0, 1.15))
        # hair cap / hat
        if hat:
            cyl("hat", head_r * 0.95, head_r * 0.6, (0, 0, head_r * 2.05), color=hat, parent=self.neck)
            cyl("brim", head_r * 1.5, 0.06, (0, 0.12, head_r * 1.8), color=hat, parent=self.neck, verts=10)
        else:
            ball("hair", head_r * 1.04, (0, -head_r * 0.12, head_r * 1.55), color=hair, parent=self.neck,
                 seg=8, rings=6, scale=(1, 1, 0.5))
            box("hairback", (head_r * 1.8, head_r * 0.6, head_r * 1.2), (0, -head_r * 0.75, head_r * 1.0), color=hair, parent=self.neck)
        # face: eyes (front = +Y), the rig faces +Y
        for sx in (-1, 1):
            box("eye", (0.075, 0.04, 0.09), (sx * head_r * 0.36, head_r * 0.95, head_r * 0.95), color=P.INK, parent=self.neck)
        if beard:
            box("beard", (head_r * 1.3, head_r * 0.5, head_r * 0.6), (0, head_r * 0.7, head_r * 0.45), color=hair, parent=self.neck)
        self.hands = (handL, handR)

    def pose(self, legL=0, legR=0, armL=0, armR=0, bob=0.0, lean=0.0, arm_out=0.0, head_tilt=0.0):
        self.legL.rotation_euler = (legL, 0, 0)
        self.legR.rotation_euler = (legR, 0, 0)
        self.armL.rotation_euler = (armL, 0, -arm_out)
        self.armR.rotation_euler = (armR, 0, arm_out)
        self.torso.location.z = self.torso.location.z
        self.root.location.z = bob
        self.root.rotation_euler = (lean, 0, self.root.rotation_euler.z)
        self.neck.rotation_euler = (head_tilt, 0, 0)

    def yaw(self, a):
        self.root.rotation_euler.z = a


def character_sheet(name, spec, size, aim_z, walk_fps, actions):
    """8-dir walk (5 rendered), idle x2, plus named action poses."""
    clear_objects()
    b = Biped(**spec)
    sh = Sheet(name, size, size, aim_z=aim_z, fps=walk_fps)
    swing = math.radians(38)
    for d, yaw in DIRS.items():
        b.yaw(yaw)
        for i in range(4):
            ph = i / 4.0 * 2 * math.pi
            s = math.sin(ph)
            b.pose(legL=swing * s, legR=-swing * s, armL=-swing * 0.7 * s, armR=swing * 0.7 * s,
                   bob=0.04 * abs(math.cos(ph)))
            snap(sh, "walk_" + d)
        b.pose()
        snap(sh, "idle_" + d, fps=2)
        b.pose(bob=0.0, arm_out=math.radians(4), head_tilt=math.radians(3))
        snap(sh, "idle_" + d, fps=2)
    for d, of in MIRRORS.items():
        sh.mirror("walk_" + d, "walk_" + of)
        sh.mirror("idle_" + d, "idle_" + of)
    b.yaw(math.pi)  # actions face the screen
    for anim, frames in actions.items():
        for kw in frames:
            b.pose(**kw)
            snap(sh, anim, fps=4)
    # lie/sleep poses: rig on its back, seen from above-ish
    b.pose(armL=math.radians(-20), armR=math.radians(-20))
    b.root.rotation_euler = (math.radians(-80), 0, math.pi)
    b.root.location = (0, 0.15, 0.2)
    snap(sh, "sleep", fps=1)
    b.root.rotation_euler = (math.radians(-80), math.radians(25), math.pi)
    snap(sh, "toss", fps=3)
    b.root.rotation_euler = (math.radians(-80), math.radians(-25), math.pi)
    snap(sh, "toss", fps=3)
    return sh


CARRY = {"armL": math.radians(-70), "armR": math.radians(-70)}
SIT = {"legL": math.radians(-85), "legR": math.radians(-85), "bob": -0.35, "armL": math.radians(-30), "armR": math.radians(-30)}

CHARACTERS = {
    "you": (dict(h=1.55, head_r=0.22, shirt=P.LAKE_DEEP, pants=P.SLATE_DARK, hair=P.ROPE), 64, 0.7, 8,
            {"carry": [CARRY], "sit": [SIT],
             "hammer": [{"armR": math.radians(-120)}, {"armR": math.radians(-40)}],
             "pump": [{"armL": math.radians(-60), "armR": math.radians(-90), "lean": math.radians(8)},
                      {"armL": math.radians(-90), "armR": math.radians(-60), "lean": math.radians(4)}]}),
    "juno": (dict(h=1.05, head_r=0.24, shirt=P.SUN, pants=P.LAKE, hair=P.INK, big_head=True, width=0.34), 64, 0.5, 12,
             {"carry": [CARRY], "sit": [SIT],
              "roast": [{"armR": math.radians(-80), "armL": math.radians(-20)}, {"armR": math.radians(-75), "armL": math.radians(-20), "bob": 0.02}],
              "cheer": [{"armL": math.radians(-170), "armR": math.radians(-170), "bob": 0.1}, {"armL": math.radians(-150), "armR": math.radians(-150)}],
              "lie_table": [{"armL": math.radians(-160), "armR": math.radians(-160)}]}),
    "marcus": (dict(h=1.85, head_r=0.22, shirt=P.VIOLET, pants=P.OLIVE, hair=P.BARK, beard=True, width=0.46), 64, 0.85, 6,
               {"carry": [CARRY], "sit": [SIT],
                "pockets": [{"armL": math.radians(-25), "armR": math.radians(-25), "arm_out": math.radians(-8)},
                            {"armL": math.radians(-25), "armR": math.radians(-25), "arm_out": math.radians(-8), "bob": 0.01}],
                "shrug": [{"armL": math.radians(-80), "armR": math.radians(-80), "arm_out": math.radians(35)}]}),
}


# ---------------------------------------------------------------------------
# DOG + WILDLIFE (quadrupeds)

class Quad:
    def __init__(self, body=(0.9, 0.42, 0.36), z=0.36, head_r=0.2, color=P.TWINE, dark=P.KHAKI, tail=0.4,
                 ears=True, mask=False, rings=False, snout=True, big=False):
        self.root = empty("root")
        L, W, H = body
        if big:
            self.body = ball("body", 1.0, (0, 0, z + H / 2), color=color, parent=self.root, seg=10, rings=6, scale=(W / 2, L / 2, H / 2))
            ball("rump", 1.0, (0, -L * 0.25, z + H * 0.55), color=color, parent=self.root, seg=8, rings=5, scale=(W / 2 * 0.95, L * 0.3, H * 0.45))
        else:
            self.body = box("body", (W, L, H), (0, 0, z + H / 2), color=color, parent=self.root)
        legl = z
        self.legs = []
        for i, (sx, sy) in enumerate(((-1, 1), (1, 1), (-1, -1), (1, -1))):
            self.legs.append(limb("leg%d" % i, 0.07 if not big else 0.14, legl, (sx * W * 0.35, sy * L * 0.35, legl), dark if not big else color, self.root))
        self.neck = empty("neck", (0, L / 2 + (head_r * 0.5 if big else 0), z + H * (0.7 if big else 0.8)), self.root)
        self.head = ball("head", head_r, (0, head_r * 0.6, head_r * 0.3), color=color, parent=self.neck, seg=8, rings=6)
        if snout:
            box("snout", (head_r * 0.7, head_r * 0.9, head_r * 0.6), (0, head_r * 1.2, 0), color=dark if not mask else color, parent=self.neck)
            ball("nose", head_r * 0.18, (0, head_r * 1.65, head_r * 0.15), color=P.INK, parent=self.neck, seg=6, rings=4)
        if ears:
            for sx in (-1, 1):
                cone("ear", head_r * 0.35, 0, head_r * 0.6, (sx * head_r * 0.7, head_r * 0.3, head_r * 0.9), color=color, parent=self.neck, verts=5)
        if mask:
            box("mask", (head_r * 2.05, head_r * 0.5, head_r * 0.45), (0, head_r * 0.95, head_r * 0.45), color=P.SLATE_DARK, parent=self.neck)
        for sx in (-1, 1):
            box("eye", (0.05, 0.03, 0.05), (sx * head_r * 0.4, head_r * 1.35, head_r * 0.45), color=P.WHITE if mask else P.INK, parent=self.neck)
        self.tail = empty("tail", (0, -L / 2, z + H * 0.8), self.root)
        if tail:
            t = cyl("tailm", 0.06 if not rings else 0.1, tail, (0, -tail / 2, 0), (math.radians(90), 0, 0), color=color, parent=self.tail, verts=6)
            if rings:
                for k in range(3):
                    cyl("ring", 0.105, tail / 7, (0, -tail * (0.2 + k * 0.28), 0), (math.radians(90), 0, 0), color=P.SLATE_DARK, parent=self.tail, verts=6)
        self.L = L

    def pose(self, phase=None, sit=False, dig=False, roll=0.0, head=0.0, tail_up=0.6, stride=40, bob=0.0):
        for i, leg in enumerate(self.legs):
            if phase is None:
                leg.rotation_euler = (0, 0, 0)
            else:
                s = math.sin(phase + (0 if i in (0, 3) else math.pi))
                leg.rotation_euler = (math.radians(stride) * s, 0, 0)
        if sit:
            self.legs[2].rotation_euler = (math.radians(-90), 0, 0)
            self.legs[3].rotation_euler = (math.radians(-90), 0, 0)
            self.root.rotation_euler = (math.radians(25), roll, self.root.rotation_euler.z)
            bob += 0.12
        else:
            self.root.rotation_euler = (0, roll, self.root.rotation_euler.z)
        if dig:
            self.legs[0].rotation_euler = (math.radians(50 if dig == 1 else -20), 0, 0)
            self.legs[1].rotation_euler = (math.radians(-20 if dig == 1 else 50), 0, 0)
            self.root.rotation_euler = (math.radians(-15), 0, self.root.rotation_euler.z)
        self.neck.rotation_euler = (head, 0, 0)
        self.tail.rotation_euler = (math.radians(-90) * (1 - tail_up), 0, 0)
        self.root.location.z = bob

    def yaw(self, a):
        self.root.rotation_euler.z = a


def quad_sheet(name, spec, size, aim_z, fps, extra):
    clear_objects()
    q = Quad(**spec)
    sh = Sheet(name, size, size, aim_z=aim_z, fps=fps)
    for d, yaw in DIRS.items():
        q.yaw(yaw)
        for i in range(4):
            ph = i / 4.0 * 2 * math.pi
            q.pose(phase=ph, bob=0.03 * abs(math.cos(ph)))
            snap(sh, "walk_" + d)
        q.pose()
        snap(sh, "idle_" + d, fps=2)
        q.pose(head=math.radians(8), tail_up=0.75)
        snap(sh, "idle_" + d, fps=2)
    for d, of in MIRRORS.items():
        sh.mirror("walk_" + d, "walk_" + of)
        sh.mirror("idle_" + d, "idle_" + of)
    q.yaw(math.pi)
    extra(q, sh)
    return sh


def dog_extra(q, sh):
    q.pose(sit=True)
    snap(sh, "sit", fps=1)
    q.pose(sit=True, head=math.radians(-10))
    snap(sh, "sit", fps=1)
    for k in (1, 2, 1, 2):
        q.pose(dig=k, head=math.radians(35))
        snap(sh, "dig", fps=8)
    for r in (-0.5, 0.5, -0.5, 0.5):
        q.pose(roll=r, head=-r * 0.5)
        snap(sh, "shake", fps=10)
    q.yaw(math.pi * 0.5)
    for i in range(4):
        ph = i / 4.0 * 2 * math.pi
        q.pose(phase=ph, stride=60, bob=0.08 * abs(math.sin(ph)))
        snap(sh, "run_w", fps=14)
    sh.mirror("run_e", "run_w")
    q.yaw(math.pi)
    for i in range(4):
        ph = i / 4.0 * 2 * math.pi
        q.pose(phase=ph, stride=60, bob=0.08 * abs(math.sin(ph)))
        snap(sh, "run_s", fps=14)
    q.yaw(0)
    for i in range(4):
        ph = i / 4.0 * 2 * math.pi
        q.pose(phase=ph, stride=60, bob=0.08 * abs(math.sin(ph)))
        snap(sh, "run_n", fps=14)


def raccoon_extra(q, sh):
    for k in range(4):
        q.pose(head=math.radians(40), bob=0.0)
        q.legs[k % 2].rotation_euler = (math.radians(-40 if k % 2 == 0 else 40), 0, 0)
        snap(sh, "rummage", fps=6)
    # sit-in-cooler: a red cooler around a sitting raccoon
    box("coolerbody", (1.3, 0.9, 0.6), (0, 0, 0.3), color=P.RED)
    box("coolerlid", (1.3, 0.9, 0.12), (0, -0.55, 0.85), (math.radians(-100), 0, 0), color=P.WHITE)
    q.root.location = (0, 0, 0.2)
    q.pose(sit=True, head=math.radians(-15))
    snap(sh, "sit_in_cooler", fps=1)
    q.pose(sit=True, head=math.radians(10))
    snap(sh, "sit_in_cooler", fps=1)


def chipmunk_extra(q, sh):
    for i in range(2):
        ph = i * math.pi
        q.pose(phase=ph, stride=70, bob=0.1)
        snap(sh, "dart", fps=16)
    q.pose(sit=True, head=math.radians(-10))
    box("bar", (0.12, 0.05, 0.3), (0, 0.32, 0.36), (math.radians(20), 0, 0), color=P.TWINE, parent=q.root)
    snap(sh, "sit_with_bar", fps=2)
    q.pose(sit=True, head=math.radians(5))
    snap(sh, "sit_with_bar", fps=2)


def bear_extra(q, sh):
    for k in range(4):
        q.pose(head=math.radians(35 + 10 * (k % 2)), roll=0.06 * (1 if k < 2 else -1))
        snap(sh, "sniff", fps=4)
    # sit-and-open-cooler, the laptop pose
    box("coolerbody", (1.3, 0.9, 0.6), (0, 1.4, 0.3), color=P.RED)
    lid = box("coolerlid", (1.3, 0.9, 0.12), (0, 0.95, 0.4), (math.radians(-30), 0, 0), color=P.WHITE)
    q.pose(sit=True, head=math.radians(30))
    q.legs[0].rotation_euler = (math.radians(-70), 0, 0)
    q.legs[1].rotation_euler = (math.radians(-70), 0, 0)
    snap(sh, "sit_open_cooler", fps=1)
    lid.rotation_euler = (math.radians(-100), 0, 0)
    lid.location = (0, 0.95, 0.8)
    q.pose(sit=True, head=math.radians(45))
    q.legs[0].rotation_euler = (math.radians(-60), 0, 0)
    q.legs[1].rotation_euler = (math.radians(-80), 0, 0)
    snap(sh, "sit_open_cooler", fps=1)


ANIMALS = {
    "biscuit": (dict(body=(0.95, 0.4, 0.4), z=0.42, head_r=0.2, color=P.TWINE, dark=P.KHAKI, tail=0.45), 64, 0.35, 10, dog_extra),
    "raccoon": (dict(body=(0.7, 0.36, 0.32), z=0.2, head_r=0.16, color=P.RACCOON, dark=P.ASH, tail=0.5, mask=True, rings=True), 48, 0.2, 10, raccoon_extra),
    "chipmunk": (dict(body=(0.32, 0.16, 0.16), z=0.08, head_r=0.09, color=P.ROPE, dark=P.BARK, tail=0.25, mask=False), 32, 0.1, 12, chipmunk_extra),
    "bear": (dict(body=(1.9, 1.2, 1.15), z=0.55, head_r=0.36, color=P.BARK, dark=P.BARK, tail=0.0, big=True), 96, 0.9, 5, bear_extra),
}


# ---------------------------------------------------------------------------
# CAMP OBJECTS (static states; render once each at a 45-deg yaw for the corner view)

OBJ_YAW = math.radians(35)


def obj_sheet(name, size, aim_z, states, yaw=OBJ_YAW, fps=1):
    """states: {anim: [builder(), ...]} each builder fills the scene."""
    sh = Sheet(name, size[0], size[1], aim_z=aim_z, fps=fps)
    for anim, frames in states.items():
        for build in frames:
            clear_objects()
            build()
            snap(sh, anim, yaw=yaw)
    return sh


def tent_dome(tier, wet=False, collapsed=False):
    body = {1: P.LAKE, 2: P.SPRING, 3: P.EMBER}[tier]
    if wet:
        body = {1: P.LAKE_DEEP, 2: P.PINE, 3: P.ROPE}[tier]
    if tier == 1:
        # tarp: an A-frame over a ridgeline
        if collapsed:
            box("tarp", (3.2, 2.6, 0.12), (0, 0, 0.1), (0, 0, 0.1), color=body)
            cyl("pole", 0.04, 2.0, (0.8, 0.2, 0.05), (0, math.radians(90), 0.4), color=P.ASH)
            return
        cyl("poleA", 0.04, 1.4, (0, 1.2, 0.7), color=P.ASH)
        cyl("poleB", 0.04, 1.4, (0, -1.2, 0.7), color=P.ASH)
        box("tarpL", (1.9, 3.0, 0.06), (-0.75, 0, 0.75), (0, math.radians(-50), 0), color=body)
        box("tarpR", (1.9, 3.0, 0.06), (0.75, 0, 0.75), (0, math.radians(50), 0), color=body)
        return
    w = 2.8 if tier == 2 else 2.6
    if collapsed:
        ball("blob", 1.0, (0, 0, 0.15), color=body, seg=8, rings=5, scale=(w / 2, w / 2 * 0.9, 0.25))
        cyl("pole", 0.04, 2.6, (0.4, -0.3, 0.15), (0, math.radians(90), 0.8), color=P.ASH)
        return
    ball("dome", 1.0, (0, 0, 0), color=body, seg=10, rings=6, scale=(w / 2, w / 2 * 0.9, 1.1))
    if tier == 3:
        ball("fly", 1.0, (0, 0, 0.02), color=P.ROPE if not wet else P.BARK, seg=10, rings=6, scale=(w / 2 + 0.08, w / 2 * 0.9 + 0.08, 1.12))
        # vestibule
        cone("vest", 0.9, 0.0, 0.9, (0, -w / 2 - 0.2, 0.3), (math.radians(-60), 0, 0), color=P.ROPE if not wet else P.BARK, verts=6)
    else:
        # half fly: a cap only
        ball("fly", 1.0, (0, 0, 0.45), color=P.PINE if not wet else P.SLATE_DARK, seg=10, rings=4, scale=(w / 2 + 0.05, w / 2 * 0.9 + 0.05, 0.68))
    # door: dark triangle on the -Y face
    cone("door", 0.45, 0.0, 0.9, (0, -w / 2 * 0.9 + 0.02, 0.45), (math.radians(-90), 0, 0), color=P.SLATE_DARK, verts=3)


def tent_packed(tier):
    col = {1: P.LAKE, 2: P.SPRING, 3: P.EMBER}[tier]
    cyl("roll", 0.28, 1.5, (0, 0, 0.28), (0, math.radians(90), 0), color=col, verts=8)
    box("strap", (0.1, 0.62, 0.62), (-0.4, 0, 0.28), color=P.INK)
    box("strap2", (0.1, 0.62, 0.62), (0.4, 0, 0.28), color=P.INK)


def tent_states(tier):
    return {"packed": [lambda: tent_packed(tier)],
            "pitched": [lambda: tent_dome(tier)],
            "collapsed": [lambda: tent_dome(tier, collapsed=True)],
            "wet": [lambda: tent_dome(tier, wet=True)],
            "wet_collapsed": [lambda: tent_dome(tier, wet=True, collapsed=True)]}


def canopy_up():
    for sx in (-1, 1):
        for sy in (-1, 1):
            cyl("leg", 0.05, 2.2, (sx * 1.5, sy * 1.5, 1.1), color=P.FOG)
    cone("roof", 2.3, 0.0, 0.9, (0, 0, 2.6), color=P.PINK, verts=4)
    box("edge", (3.3, 3.3, 0.18), (0, 0, 2.2), color=P.PINK)


def canopy_in_tree():
    tree_pine()
    ball("wreck", 1.0, (0.6, 0.1, 2.6), color=P.PINK, seg=6, rings=4, scale=(1.5, 1.0, 0.5))
    cyl("leg", 0.05, 2.0, (1.2, -0.5, 2.3), (0.5, 0.9, 0), color=P.FOG)
    cyl("leg2", 0.05, 2.0, (-0.4, 0.8, 1.6), (0.9, 0.2, 0.7), color=P.FOG)


def picnic_table():
    box("top", (1.0, 2.6, 0.1), (0, 0, 0.78), color=P.KHAKI)
    box("benchL", (0.4, 2.6, 0.08), (-0.85, 0, 0.45), color=P.KHAKI)
    box("benchR", (0.4, 2.6, 0.08), (0.85, 0, 0.45), color=P.KHAKI)
    for sy in (-0.9, 0.9):
        box("legA", (0.08, 0.1, 0.8), (-0.55, sy, 0.4), (0, math.radians(30), 0), color=P.ROPE)
        box("legB", (0.08, 0.1, 0.8), (0.55, sy, 0.4), (0, math.radians(-30), 0), color=P.ROPE)


def fire_ring(state, frame=0):
    for k in range(8):
        a = k / 8.0 * 2 * math.pi
        ball("rock", 0.17, (math.cos(a) * 0.7, math.sin(a) * 0.7, 0.12), color=P.STONE, seg=6, rings=4)
    if state == "cold":
        cyl("ash", 0.5, 0.08, (0, 0, 0.04), color=P.ASH, verts=8)
        return
    cyl("logA", 0.09, 0.9, (0, 0, 0.12), (0, math.radians(90), 0.3), color=P.BARK)
    cyl("logB", 0.09, 0.9, (0, 0, 0.12), (0, math.radians(90), 1.6), color=P.BARK)
    # flames: cones with per-frame jitter
    fl = [(0, 0, 0.75, 0.42), (0.22, 0.1, 0.5, 0.25), (-0.2, -0.12, 0.45, 0.22), (0.05, -0.2, 0.35, 0.18)]
    for i, (x, y, h, r) in enumerate(fl):
        j = ((frame + i) % 4) * 0.08
        cone("flame%d" % i, r, 0.0, h + j, (x + (0.05 if (frame + i) % 2 else -0.05), y, (h + j) / 2 + 0.1), color=P.EMBER if i else P.SUN, verts=5, emit=0.7)
    if state == "roast":
        cyl("stick", 0.03, 1.6, (0.6, -0.9, 0.55), (math.radians(-55), 0, 0.3), color=P.BARK)
        ball("mallow", 0.12, (0.2, -0.28, 0.9), color=P.WHITE, seg=6, rings=4)


def cooler(state):
    box("body", (1.3, 0.9, 0.6), (0, 0, 0.3), color=P.RED)
    box("band", (1.32, 0.92, 0.08), (0, 0, 0.55), color=P.WHITE)
    if state == "closed":
        box("lid", (1.3, 0.9, 0.12), (0, 0, 0.66), color=P.WHITE)
    else:
        box("lid", (1.3, 0.9, 0.12), (0, -0.5, 0.95), (math.radians(-110), 0, 0), color=P.WHITE)
        box("inside", (1.1, 0.7, 0.05), (0, 0, 0.58), color=P.SHALLOWS if state == "open" else P.SLATE_DARK)
        if state == "raided":
            for k, (x, y) in enumerate(((-1.0, 0.3), (0.9, -0.5), (0.4, 0.8), (-0.6, -0.9))):
                box("wrap", (0.3, 0.2, 0.03), (x, y, 0.02), (0, 0, k), color=P.PAPER)


def bear_canister():
    cyl("can", 0.42, 0.9, (0, 0, 0.45), color=P.INDIGO, verts=10)
    cyl("lid", 0.44, 0.08, (0, 0, 0.92), color=P.SLATE_DARK, verts=10)


def food_hang(frame):
    tree_pine()
    sway = 0.18 if frame else -0.18
    cyl("rope", 0.02, 1.6, (1.2 + sway * 0.5, 0.2, 2.6), (sway, 0, 0), color=P.PAPER)
    ball("bag", 0.35, (1.2 + sway, 0.2 + sway, 1.8), color=P.KHAKI, seg=6, rings=5, scale=(1, 1, 1.3))


def food_bag():
    ball("bag", 0.38, (0, 0, 0.38), color=P.KHAKI, seg=6, rings=5, scale=(1, 0.9, 1.1))
    cyl("tie", 0.1, 0.15, (0, 0, 0.8), color=P.PAPER, verts=6)


def car():
    box("lower", (2.0, 4.4, 0.9), (0, 0, 0.7), color=P.LAKE_DEEP)
    box("cabin", (1.8, 2.4, 0.8), (0, -0.2, 1.5), color=P.LAKE_DEEP)
    box("glass", (1.82, 2.2, 0.5), (0, -0.2, 1.55), color=P.SHALLOWS)
    for sx in (-1, 1):
        for sy in (-1.4, 1.4):
            cyl("tire", 0.38, 0.3, (sx * 1.0, sy, 0.38), (0, math.radians(90), 0), color=P.SLATE_DARK)


def water_jug():
    box("jug", (0.9, 0.6, 0.9), (0, 0, 0.45), color=P.LAKE)
    cyl("cap", 0.12, 0.15, (0.3, 0, 0.95), color=P.WHITE, verts=6)


def camp_chair():
    for sx in (-1, 1):
        box("legF", (0.05, 0.05, 0.9), (sx * 0.35, 0.3, 0.45), (math.radians(20), 0, 0), color=P.ASH)
        box("legB", (0.05, 0.05, 1.5), (sx * 0.35, -0.3, 0.75), (math.radians(-20), 0, 0), color=P.ASH)
    box("seat", (0.75, 0.7, 0.06), (0, 0, 0.7), color=P.PINE)
    box("back", (0.75, 0.06, 0.8), (0, -0.35, 1.15), (math.radians(-15), 0, 0), color=P.PINE)


def hammock(occupied):
    for sx in (-1, 1):
        cyl("post", 0.18, 2.2, (sx * 2.2, 0, 1.1), color=P.BARK, verts=7)
        ball("leaves", 0.9, (sx * 2.2, 0, 2.4), color=P.PINE, seg=7, rings=5)
        cyl("rope", 0.02, 1.3, (sx * 1.6, 0, 1.45), (0, math.radians(90 - 20 * sx), 0), color=P.PAPER)
    ball("cloth", 1.0, (0, 0, 1.05), color=P.EMBER, seg=8, rings=4, scale=(1.3, 0.45, 0.25))
    if occupied:
        ball("person", 1.0, (0, 0, 1.2), color=P.OLIVE, seg=8, rings=4, scale=(0.9, 0.35, 0.22))
        ball("headp", 0.2, (1.0, 0, 1.3), color=P.SKIN, seg=6, rings=4)


def lantern():
    cyl("base", 0.22, 0.12, (0, 0, 0.06), color=P.SLATE_DARK, verts=8)
    cyl("glass", 0.2, 0.45, (0, 0, 0.35), color=P.SUN, verts=8, emit=0.8)
    cyl("top", 0.24, 0.1, (0, 0, 0.62), color=P.SLATE_DARK, verts=8)
    cyl("handle", 0.02, 0.5, (0, 0, 0.85), (0, math.radians(90), 0), color=P.SLATE_DARK)


def vault_toilet():
    box("hut", (2.0, 2.0, 2.4), (0, 0, 1.2), color=P.OLIVE)
    cone("roof", 1.6, 0.0, 0.6, (0, 0, 2.7), color=P.BARK, verts=4)
    box("door", (0.7, 0.06, 1.7), (0, -1.0, 0.85), color=P.SLATE_DARK)
    cyl("vent", 0.1, 1.2, (0.6, 0.6, 2.9), color=P.ASH, verts=6)


def rv(frame):
    box("body", (2.6, 6.0, 2.4), (0, 0, 1.6), color=P.PAPER)
    box("stripe", (2.62, 6.02, 0.3), (0, 0, 1.3), color=P.ROPE)
    box("cab", (2.6, 1.4, 1.6), (0, 3.4, 1.2), color=P.PAPER)
    box("glass", (2.62, 0.4, 0.8), (0, 4.0, 1.6), color=P.SHALLOWS)
    box("window", (0.06, 1.4, 0.9), (-1.3, -0.5, 1.9), color=P.SHALLOWS if frame == 0 else P.SKY, emit=0.8 if frame else 0.22)
    for sy in (-2.0, 2.4):
        for sx in (-1, 1):
            cyl("tire", 0.42, 0.35, (sx * 1.2, sy, 0.42), (0, math.radians(90), 0), color=P.SLATE_DARK)
    box("awning", (2.4, 3.0, 0.08), (2.4, -0.5, 2.3), color=P.EMBER)


def generator():
    box("gen", (0.9, 0.6, 0.6), (0, 0, 0.3), color=P.RED)
    box("frame", (1.0, 0.7, 0.05), (0, 0, 0.62), color=P.SLATE_DARK)
    cyl("exhaust", 0.06, 0.4, (0.4, 0.3, 0.75), color=P.ASH, verts=6)


def spigot():
    cyl("pipe", 0.07, 1.1, (0, 0, 0.55), color=P.STONE, verts=6)
    box("tap", (0.3, 0.1, 0.1), (0.1, 0, 1.05), color=P.RED)


def stove(kind):
    if kind == "can":
        cyl("canister", 0.32, 0.45, (0, 0, 0.22), color=P.PAPER, verts=8)
        cyl("burner", 0.18, 0.15, (0, 0, 0.55), color=P.ASH, verts=6)
        cyl("pot", 0.36, 0.3, (0, 0, 0.8), color=P.STONE, verts=8)
    else:
        box("stovebox", (1.4, 0.8, 0.3), (0, 0, 0.15), color=P.PINE)
        box("lidb", (1.4, 0.06, 0.6), (0, -0.4, 0.6), color=P.PINE)
        for sx in (-0.35, 0.35):
            cyl("burner", 0.2, 0.05, (sx, 0, 0.33), color=P.SLATE_DARK, verts=8)
        cyl("pot", 0.3, 0.35, (-0.35, 0, 0.55), color=P.STONE, verts=8)


def wood_pile(n=3):
    for k in range(n):
        cyl("log%d" % k, 0.12, 1.1, (0, 0.05 * k, 0.12 + k * 0.2), (0, math.radians(90), 0.15 * k), color=P.BARK)


def stake(bent):
    cyl("stake", 0.035, 0.6, (0, 0, 0.3) if not bent else (0, 0, 0.22), (0, 0, 0) if not bent else (0, math.radians(55), 0), color=P.FOG, verts=5)
    box("head", (0.14, 0.05, 0.05), (0, 0, 0.6) if not bent else (0.25, 0, 0.4), color=P.RED)


def tree_pine(z=0.0):
    cyl("trunk", 0.25, 1.6, (0, 0, 0.8 + z), color=P.BARK, verts=7)
    cone("c1", 1.6, 0.0, 2.2, (0, 0, 2.2 + z), color=P.PINE, verts=7)
    cone("c2", 1.2, 0.0, 1.8, (0, 0, 3.3 + z), color=P.PINE_LIT, verts=7)
    cone("c3", 0.7, 0.0, 1.4, (0, 0, 4.3 + z), color=P.PINE, verts=7)


def tree_round():
    cyl("trunk", 0.28, 2.0, (0, 0, 1.0), color=P.BARK, verts=7)
    ball("c1", 1.7, (0, 0, 3.0), color=P.PINE, seg=8, rings=6)
    ball("c2", 1.1, (0.7, 0.3, 3.9), color=P.PINE_LIT, seg=7, rings=5)
    ball("c3", 0.9, (-0.8, -0.2, 3.6), color=P.PINE_LIT, seg=7, rings=5)


def tree_cedar():
    cyl("trunk", 0.35, 1.2, (0, 0, 0.6), color=P.ROPE, verts=7)
    for k in range(5):
        cone("c%d" % k, 1.7 - k * 0.28, 0.0, 1.3, (0, 0, 1.4 + k * 0.85), color=P.PINE if k % 2 else P.PINE_LIT, verts=8)


def dead_tree_limb():
    # standing dead pine with one big limb hanging over the flat spot
    cyl("trunk", 0.3, 4.6, (0, 0, 2.3), color=P.ASH, verts=7)
    cyl("limb", 0.14, 3.0, (1.3, -0.3, 3.4), (0.2, math.radians(70), 0), color=P.ASH, verts=6)
    cyl("stub", 0.1, 1.0, (-0.6, 0.4, 2.8), (0.3, math.radians(-60), 0), color=P.ASH, verts=6)


def limb_fallen():
    tent_dome(2, collapsed=True)
    cyl("limb", 0.14, 3.2, (0.2, 0.1, 0.5), (0.15, math.radians(80), 0.5), color=P.ASH, verts=6)
    cyl("twig", 0.06, 1.0, (0.8, 0.2, 0.7), (0.6, math.radians(30), 0.4), color=P.ASH, verts=5)


def rock(k):
    if k == 0:
        ball("r", 0.7, (0, 0, 0.3), color=P.STONE, seg=6, rings=4, scale=(1.2, 0.9, 0.6))
    else:
        ball("r", 0.5, (0.2, 0, 0.25), color=P.STONE, seg=5, rings=3, scale=(1, 0.8, 0.7))
        ball("r2", 0.35, (-0.4, 0.2, 0.2), color=P.ASH, seg=5, rings=3)


def salamander():
    ball("body", 0.1, (0, 0, 0.06), color=P.EMBER, seg=6, rings=4, scale=(1, 3.2, 0.7))
    ball("head", 0.09, (0, 0.36, 0.07), color=P.EMBER, seg=6, rings=4)
    for sx in (-1, 1):
        for sy in (-0.15, 0.2):
            box("leg", (0.16, 0.04, 0.04), (sx * 0.12, sy, 0.04), color=P.EMBER)
    for k in range(3):
        ball("spot", 0.03, (0.03 * (k - 1), 0.1 * k - 0.1, 0.13), color=P.INK, seg=4, rings=3)


def kiosk():
    box("hut", (2.4, 2.0, 2.2), (0, 0, 1.1), color=P.PAPER)
    cone("roof", 1.9, 0.0, 0.7, (0, 0, 2.55), color=P.RED, verts=4)
    box("window", (1.4, 0.06, 0.8), (0, -1.0, 1.3), color=P.SLATE_DARK)
    box("counter", (1.6, 0.4, 0.1), (0, -1.15, 0.9), color=P.KHAKI)
    box("sign", (1.8, 0.08, 0.4), (0, -1.05, 2.1), color=P.SUN)
    box("awning", (2.0, 1.0, 0.06), (0, -1.5, 1.9), (math.radians(15), 0, 0), color=P.RED)


def cart():
    box("basket", (1.0, 1.4, 0.7), (0, 0, 0.75), color=P.FOG)
    box("inner", (0.86, 1.26, 0.6), (0, 0, 0.82), color=P.RACCOON)
    cyl("handle", 0.04, 1.1, (0, -0.8, 1.25), (0, math.radians(90), 0), color=P.RED)
    for sx in (-1, 1):
        for sy in (-1, 1):
            cyl("wheel", 0.12, 0.08, (sx * 0.42, sy * 0.55, 0.12), (0, math.radians(90), 0), color=P.SLATE_DARK, verts=6)


def sleeping_bag(col):
    ball("bag", 1.0, (0, 0, 0.16), color=col, seg=8, rings=4, scale=(0.45, 1.0, 0.18))


OBJECTS = {
    # name: (frame size, aim_z, states)
    "tent1": ((96, 96), 0.5, tent_states(1)),
    "tent2": ((96, 96), 0.6, tent_states(2)),
    "tent3": ((96, 96), 0.6, tent_states(3)),
    "canopy": ((128, 128), 1.6, {"up": [canopy_up], "in_tree": [canopy_in_tree]}),
    "picnic_table": ((80, 64), 0.4, {"idle": [picnic_table]}),
    "fire_ring": ((48, 48), 0.3, {"cold": [lambda: fire_ring("cold")],
                                  "lit": [lambda f=f: fire_ring("lit", f) for f in range(4)],
                                  "roast": [lambda f=f: fire_ring("roast", f) for f in range(4)]}),
    "cooler": ((48, 48), 0.4, {"closed": [lambda: cooler("closed")], "open": [lambda: cooler("open")], "raided": [lambda: cooler("raided")]}),
    "bear_canister": ((32, 32), 0.45, {"idle": [bear_canister]}),
    "food_hang": ((128, 128), 2.0, {"sway": [lambda: food_hang(0), lambda: food_hang(1)]}),
    "food_bag": ((32, 32), 0.4, {"idle": [food_bag]}),
    "car": ((128, 112), 0.9, {"idle": [car]}),
    "water_jug": ((32, 32), 0.4, {"idle": [water_jug]}),
    "camp_chair": ((40, 40), 0.6, {"idle": [camp_chair]}),
    "hammock": ((128, 96), 1.4, {"empty": [lambda: hammock(False)], "occupied": [lambda: hammock(True)]}),
    "lantern": ((32, 32), 0.4, {"idle": [lantern]}),
    "vault_toilet": ((96, 96), 1.4, {"idle": [vault_toilet]}),
    "rv": ((192, 128), 1.2, {"tv": [lambda: rv(0), lambda: rv(1)]}),
    "generator": ((32, 32), 0.3, {"idle": [generator]}),
    "spigot": ((32, 32), 0.5, {"idle": [spigot]}),
    "stove_can": ((32, 32), 0.4, {"idle": [lambda: stove("can")]}),
    "stove_2b": ((48, 48), 0.4, {"idle": [lambda: stove("2b")]}),
    "wood_pile": ((40, 40), 0.3, {"idle": [wood_pile]}),
    "stake": ((16, 16), 0.3, {"ok": [lambda: stake(False)], "bent": [lambda: stake(True)]}),
    "tree_pine": ((96, 128), 2.2, {"idle": [tree_pine]}),
    "tree_round": ((112, 128), 2.4, {"idle": [tree_round]}),
    "tree_cedar": ((96, 128), 2.6, {"idle": [tree_cedar]}),
    "dead_limb": ((128, 128), 2.2, {"hanging": [dead_tree_limb], "fallen": [limb_fallen]}),
    "rock": ((32, 32), 0.3, {"a": [lambda: rock(0)], "b": [lambda: rock(1)]}),
    "salamander": ((16, 16), 0.05, {"idle": [salamander]}),
    "cart": ((40, 48), 0.6, {"idle": [cart]}),
    "kiosk": ((96, 96), 1.3, {"idle": [kiosk]}),
    "sleeping_bag": ((40, 40), 0.1, {"a": [lambda: sleeping_bag(P.LAKE_DEEP)], "b": [lambda: sleeping_bag(P.RED)], "c": [lambda: sleeping_bag(P.PINE)]}),
}


# ---------------------------------------------------------------------------
# PORTRAITS: head close-up, five expressions (delighted -> miserable)

def portrait_sheet(name, spec):
    sh = Sheet("portrait_" + name, 32, 32, aim_z=0.0, fps=1)
    for k in range(5):
        clear_objects()
        if name == "biscuit":
            q = Quad(**ANIMALS["biscuit"][0])
            q.yaw(math.pi)
            q.pose(head=math.radians(-15 + k * 12), tail_up=1.0 - k * 0.22)
            # tongue out when happy, ears down when sad
            if k <= 1:
                box("tongue", (0.08, 0.14, 0.03), (0, 0.5, 0.16), color=P.ROSE, parent=q.neck)
            q.root.location.y = q.L / 2 + 0.12  # head sits at world y=0 after the yaw
            head_z = 0.42 + 0.4 * 0.8 + 0.2 * 0.3
            sh.aim_z = head_z
            aim(bpy.context.scene.camera, 32, 32, head_z, 0.0, elev=math.radians(78))
            bpy.context.scene.camera.data.ortho_scale = 1.3
        else:
            b = Biped(**spec)
            b.yaw(math.pi)
            # expression via mouth box + brows
            mouth_curve = [0.25, 0.12, 0.0, -0.12, -0.25][k]
            hr = spec.get("head_r", 0.22)
            for sx in (-1, 1):
                box("mouth", (hr * 0.35, 0.03, 0.05), (sx * hr * 0.22, hr * 1.0, hr * 0.25 + mouth_curve * hr * 0.6 * 0.5),
                    (0, sx * mouth_curve * 1.6, 0), color=P.INK, parent=b.neck)
                box("brow", (hr * 0.45, 0.03, 0.05), (sx * hr * 0.35, hr * 0.98, hr * 1.3),
                    (0, -sx * mouth_curve * 1.2, 0), color=P.INK, parent=b.neck)
            if k == 0:
                for sx in (-1, 1):
                    box("blush", (hr * 0.3, 0.02, 0.15), (sx * hr * 0.6, hr * 0.98, hr * 0.5), color=P.PINK, parent=b.neck)
            head_z = b.neck.location.z + hr * 0.9
            sh.aim_z = head_z
            aim(bpy.context.scene.camera, 32, 32, head_z, 0.0, elev=math.radians(80))
            bpy.context.scene.camera.data.ortho_scale = hr * 3.6
        sh.add("mood", quantize(render_frame(TMP), dither=6))
    return sh


# ---------------------------------------------------------------------------
# GEAR ICONS: 16x16, the object rendered tiny. One builder per silhouette.

def icon_builders():
    def roll(col):
        return lambda: (cyl("r", 0.3, 1.2, (0, 0, 0.3), (0, math.radians(90), 0), color=col, verts=8),
                        box("s", (0.1, 0.66, 0.66), (0, 0, 0.3), color=P.INK))

    def bag(col):
        return lambda: (ball("b", 0.5, (0, 0, 0.5), color=col, seg=7, rings=5, scale=(1, 0.8, 1.2)), cyl("t", 0.14, 0.2, (0, 0, 1.1), color=P.PAPER, verts=6))

    def bx(col, size=(1.0, 0.7, 0.6)):
        return lambda: box("b", size, (0, 0, size[2] / 2), color=col)

    def can(col, r=0.32, h=0.9):
        return lambda: cyl("c", r, h, (0, 0, h / 2), color=col, verts=8)

    def dome(col):
        return lambda: ball("d", 0.7, (0, 0, 0), color=col, seg=8, rings=5, scale=(1, 0.9, 0.8))

    def pad(col):
        return lambda: box("p", (0.6, 1.4, 0.15), (0, 0, 0.08), color=col)

    def bottle(col):
        return lambda: (cyl("b", 0.2, 0.9, (0, 0, 0.45), color=col, verts=7), cyl("c", 0.1, 0.15, (0, 0, 0.95), color=P.WHITE, verts=6))

    def shirt(col):
        return lambda: (box("t", (0.7, 0.3, 0.8), (0, 0, 0.5), color=col), box("a", (1.3, 0.3, 0.3), (0, 0, 0.75), color=col))

    def stick(col):
        return lambda: (cyl("s", 0.05, 1.2, (0, 0, 0.6), (0.3, 0, 0), color=P.BARK), ball("m", 0.2, (0, -0.15, 1.15), color=col, seg=6, rings=4))

    def rope():
        return lambda: (cyl("r", 0.5, 0.35, (0, 0, 0.18), color=P.TWINE, verts=10), cyl("h", 0.25, 0.4, (0, 0, 0.18), color=P.TWINE, verts=8))

    def cards():
        return lambda: (box("c", (0.6, 0.85, 0.08), (0, 0, 0.04), color=P.WHITE), box("c2", (0.6, 0.85, 0.08), (0.15, 0.1, 0.13), (0, 0, 0.3), color=P.RED))

    def chair():
        return camp_chair

    def bowl():
        return lambda: (cyl("b", 0.45, 0.25, (0, 0, 0.12), color=P.LAKE, verts=8), box("k", (0.5, 0.35, 0.6), (0.4, 0.3, 0.3), color=P.ROPE))

    def plugs():
        return lambda: (ball("a", 0.2, (-0.25, 0, 0.2), color=P.EMBER, seg=6, rings=4), ball("b", 0.2, (0.25, 0, 0.2), color=P.EMBER, seg=6, rings=4))

    def hammock_icon():
        return lambda: ball("c", 1.0, (0, 0, 0.5), color=P.EMBER, seg=8, rings=4, scale=(0.9, 0.35, 0.2))

    return {
        "tarp": roll(P.LAKE), "tent_bud": dome(P.SPRING), "tent_3s": dome(P.EMBER), "footprint": pad(P.SLATE_DARK),
        "canopy": lambda: cone("c", 0.9, 0.0, 0.5, (0, 0, 0.6), color=P.PINK, verts=4),
        "pad_foam": pad(P.LAKE), "pad_air": pad(P.EMBER), "cot": lambda: (box("c", (0.7, 1.4, 0.1), (0, 0, 0.35), color=P.PINE), box("l", (0.6, 1.2, 0.3), (0, 0, 0.15), color=P.ASH)),
        "bag_sum": roll(P.SKY), "bag_3s": roll(P.RED), "pillows": lambda: ball("p", 0.5, (0, 0, 0.25), color=P.WHITE, seg=6, rings=4, scale=(1.1, 0.8, 0.5)),
        "blanket": lambda: box("b", (0.9, 0.9, 0.3), (0, 0, 0.15), color=P.PLUM_DARK),
        "stove_can": can(P.PAPER, 0.3, 0.7), "stove_2b": bx(P.PINE, (1.2, 0.7, 0.35)), "cookkit": lambda: cyl("p", 0.42, 0.4, (0, 0, 0.2), color=P.STONE, verts=8),
        "firewood": lambda: wood_pile(3), "firestart": lambda: box("l", (0.3, 0.15, 0.5), (0, 0, 0.25), color=P.EMBER),
        "rations": bx(P.TWINE, (0.8, 0.5, 0.9)), "cooler": lambda: cooler("closed"), "mallows": stick(P.WHITE), "dogfood": bowl(),
        "filter": bottle(P.LAKE), "tabs": lambda: cyl("t", 0.22, 0.5, (0, 0, 0.25), color=P.WHITE, verts=6), "jugs": water_jug,
        "rainjackets": shirt(P.SUN), "ponchos": shirt(P.SHALLOWS), "layers": shirt(P.VIOLET),
        "headlamps": lambda: (cyl("h", 0.3, 0.25, (0, 0, 0.3), (math.radians(90), 0, 0), color=P.SLATE_DARK, verts=8), cyl("g", 0.2, 0.1, (0, -0.15, 0.3), (math.radians(90), 0, 0), color=P.SUN, verts=8, emit=0.8)),
        "lantern": lantern, "chairs": chair(), "hammock": hammock_icon(), "bugkit": bottle(P.SPRING), "earplugs": plugs(),
        "firstaid": lambda: (box("k", (0.9, 0.6, 0.5), (0, 0, 0.25), color=P.WHITE), box("x", (0.4, 0.62, 0.12), (0, 0, 0.3), color=P.RED), box("x2", (0.12, 0.62, 0.4), (0, 0, 0.3), color=P.RED)),
        "bearcan": bear_canister, "hangkit": rope(), "cards": cards(),
        "swimkit": lambda: (cyl("r", 0.5, 0.25, (0, 0, 0.12), color=P.EMBER, verts=10), cyl("h", 0.25, 0.3, (0, 0, 0.12), color=P.EMBER, verts=8)),
        "dogline": lambda: (cyl("r", 0.4, 0.3, (0, 0, 0.15), color=P.RED, verts=10), cyl("h", 0.2, 0.35, (0, 0, 0.15), color=P.RED, verts=8), cyl("st", 0.04, 0.9, (0.5, 0, 0.45), color=P.FOG, verts=5)),
        "dogtoy": lambda: ball("t", 0.4, (0, 0, 0.4), color=P.EMBER, seg=7, rings=5),
        # a few UI icons that share the pipeline
        "guidebook": lambda: box("b", (0.8, 1.0, 0.25), (0, 0, 0.12), color=P.PINE),
        "binder": lambda: (box("b", (0.9, 1.0, 0.3), (0, 0, 0.15), color=P.WHITE), box("s", (0.1, 1.02, 0.32), (-0.42, 0, 0.15), color=P.SLATE_DARK)),
        "phone": lambda: (box("b", (0.5, 0.3, 0.9), (0, 0, 0.45), color=P.RED), cyl("h", 0.1, 0.8, (0, -0.15, 0.95), (0, math.radians(90), 0), color=P.SLATE_DARK, verts=6)),
        "money": lambda: box("m", (1.1, 0.5, 0.1), (0, 0, 0.05), color=P.SPRING),
        "water": lambda: ball("w", 0.45, (0, 0, 0.3), color=P.LAKE, seg=7, rings=5, scale=(1.2, 1.2, 0.5)),
    }


def icon_sheet():
    sh = Sheet("icons", 16, 16, aim_z=0.35, fps=1)
    names = []
    for name, build in icon_builders().items():
        clear_objects()
        build()
        aim(bpy.context.scene.camera, 16, 16, 0.35, OBJ_YAW)
        bpy.context.scene.camera.data.ortho_scale = 1.6
        sh.add(name, quantize(render_frame(TMP), dither=0))
        names.append(name)
    return sh


# ---------------------------------------------------------------------------

def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = None
    out = OUT
    i = 0
    while i < len(argv):
        if argv[i] == "--only":
            only = set(argv[i + 1].split(","))
            i += 2
        elif argv[i] == "--out":
            out = argv[i + 1]
            i += 2
        else:
            i += 1
    os.makedirs(out, exist_ok=True)
    reset_scene()
    P.write_json(os.path.join(ROOT, "game", "data", "palette.json"))

    def want(n):
        return only is None or n in only

    for name, (spec, size, aim_z, fps, actions) in CHARACTERS.items():
        if want(name):
            print("character", name)
            character_sheet(name, spec, size, aim_z, fps, actions).save(out)
    for name, (spec, size, aim_z, fps, extra) in ANIMALS.items():
        if want(name):
            print("animal", name)
            quad_sheet(name, spec, size, aim_z, fps, extra).save(out)
    for name, (size, aim_z, states) in OBJECTS.items():
        if want(name):
            print("object", name)
            obj_sheet(name, size, aim_z, states).save(out)
    for name, (spec, *_rest) in CHARACTERS.items():
        if want("portrait_" + name) or want("portraits"):
            print("portrait", name)
            portrait_sheet(name, spec).save(out)
    if want("portrait_biscuit") or want("portraits"):
        print("portrait biscuit")
        portrait_sheet("biscuit", {}).save(out)
    if want("icons"):
        print("icons")
        icon_sheet().save(out)
    if os.path.exists(TMP):
        os.remove(TMP)
    print("done")


if __name__ == "__main__":
    main()
