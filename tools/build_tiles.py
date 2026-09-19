"""Terrain tiles, weather overlays, bitmap font and UI panels. PIL only.

    python3 tools/build_tiles.py

Writes:
  game/assets/tiles/terrain.png + terrain.json     32x32 tiles, named
  game/assets/ui/font.png + font.fnt               5x7 bitmap font (BMFont)
  game/assets/ui/panel.png, panel_dark.png         9-slice panels (24x24, 8px border)
  game/assets/ui/polaroid.png                       scrapbook frame (144x112, 128x72 window at 8,8)
  game/assets/ui/weather.png (+ .json)              16x16 forecast icons
  game/assets/ui/attrs.png (+ .json)                16x16 site-attribute chips icons
  game/assets/sprites/rain_0.png, rain_1.png, stars.png, swarm.png, bayer.png, marker.png
Deterministic: seeded RNG, no timestamps.
"""
import os
import sys
import json
import random
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import palette as P  # noqa: E402
from font5x7 import G  # noqa: E402

ROOT = os.path.dirname(HERE)
TILES = os.path.join(ROOT, "game", "assets", "tiles")
UI = os.path.join(ROOT, "game", "assets", "ui")
SPR = os.path.join(ROOT, "game", "assets", "sprites")
for d in (TILES, UI, SPR):
    os.makedirs(d, exist_ok=True)

C = P.PALETTE
T = 32


def col(i, a=255):
    return C[i] + (a,)


def speckle(img, rng, colors, n, box=None):
    """Sprinkle single pixels of the given palette indices."""
    x0, y0, x1, y1 = box or (0, 0, img.width, img.height)
    px = img.load()
    for _ in range(n):
        x, y = rng.randrange(x0, x1), rng.randrange(y0, y1)
        px[x, y] = col(rng.choice(colors))


def dither_fill(img, box, a, b, t):
    """Fill box with an ordered dither between palette a and b at ratio t."""
    px = img.load()
    x0, y0, x1, y1 = box
    for y in range(y0, y1):
        for x in range(x0, x1):
            px[x, y] = col(b if P.BAYER4[y % 4][x % 4] / 16.0 < t else a)


def gradient_v(img, box, stops):
    """Vertical dithered gradient through a list of palette indices."""
    x0, y0, x1, y1 = box
    h = y1 - y0
    px = img.load()
    n = len(stops) - 1
    for y in range(y0, y1):
        f = (y - y0) / max(1, h - 1) * n
        i = min(n - 1, int(f))
        t = f - i
        for x in range(x0, x1):
            px[x, y] = col(stops[i + 1] if P.BAYER4[y % 4][x % 4] / 16.0 < t else stops[i])


# ---------------------------------------------------------------------------
# terrain

def tile_flat(base, flecks, n, seed):
    im = Image.new("RGBA", (T, T), col(base))
    speckle(im, random.Random(seed), flecks, n)
    return im


def tile_grass(seed, base=P.GRASS, lit=P.SPRING, dark=P.PINE):
    im = Image.new("RGBA", (T, T), col(base))
    rng = random.Random(seed)
    px = im.load()
    for _ in range(26):
        x, y = rng.randrange(T), rng.randrange(1, T)
        c = rng.choice([lit, lit, dark])
        px[x, y] = col(c)
        px[x, y - 1] = col(c)
    return im


def tile_gravel(seed):
    im = Image.new("RGBA", (T, T), col(P.RACCOON))
    rng = random.Random(seed)
    px = im.load()
    for _ in range(50):
        x, y = rng.randrange(T - 1), rng.randrange(T - 1)
        c = rng.choice([P.FOG, P.STONE, P.ASH, P.FOG])
        px[x, y] = col(c)
        if rng.random() < 0.5:
            px[x + 1, y] = col(c)
    return im


def tile_bedrock(seed):
    im = Image.new("RGBA", (T, T), col(P.STONE))
    rng = random.Random(seed)
    d = ImageDraw.Draw(im)
    for _ in range(4):
        x, y = rng.randrange(T), rng.randrange(T)
        d.line([(x, y), (x + rng.randrange(-10, 10), y + rng.randrange(-6, 6))], fill=col(P.SLATE_DARK))
    speckle(im, rng, [P.FOG, P.TWINE], 10)
    return im


def tile_duff(seed, shade=0):
    base = [P.TWINE, P.KHAKI, P.MUD][shade]
    im = Image.new("RGBA", (T, T), col(base))
    rng = random.Random(seed)
    px = im.load()
    for _ in range(40):
        x, y = rng.randrange(T - 2), rng.randrange(T)
        c = rng.choice([P.ROPE, P.KHAKI, P.BARK] if shade < 2 else [P.BARK, P.SLATE_DARK])
        for k in range(3):
            px[x + k, y] = col(c)
    return im


def tile_dirt(seed, shade=0):
    base = [P.ROPE, P.KHAKI, P.MUD][shade]
    im = tile_flat(base, [P.BARK, P.TWINE, P.KHAKI], 40, seed)
    return im


def tile_water(seed, deep=False, moving=False, frame=0):
    base = P.LAKE_DEEP if deep else P.LAKE
    im = Image.new("RGBA", (T, T), col(base))
    rng = random.Random(seed)
    d = ImageDraw.Draw(im)
    for k in range(6):
        y = (k * 6 + frame * 3 + rng.randrange(3)) % T
        x = rng.randrange(T)
        d.line([(x, y), (x + rng.randrange(4, 10), y)], fill=col(P.SKY if not deep else P.LAKE))
    if moving:
        for k in range(3):
            y = (k * 11 + frame * 5) % T
            d.line([(0, y), (T, y)], fill=col(P.SHALLOWS))
    return im


def tile_shore(direction, seed, land=P.TWINE):
    """Water on `direction` side, land on the other, dithered rim of shallows."""
    im = Image.new("RGBA", (T, T), col(land))
    rng = random.Random(seed)
    px = im.load()
    for y in range(T):
        for x in range(T):
            depth = {"n": T - 1 - y, "s": y, "w": T - 1 - x, "e": x}[direction] / (T - 1.0)
            wobble = rng.random() * 0.12
            if depth + wobble > 0.62:
                px[x, y] = col(P.LAKE)
            elif depth + wobble > 0.50:
                px[x, y] = col(P.SHALLOWS)
            elif depth + wobble > 0.42:
                px[x, y] = col(P.SKIN)
    return im


def tile_creek(seed, frame=0):
    im = tile_duff(seed, 0)
    d = ImageDraw.Draw(im)
    d.rectangle([11, 0, 20, T], fill=col(P.LAKE))
    d.rectangle([10, 0, 10, T], fill=col(P.STONE))
    d.rectangle([21, 0, 21, T], fill=col(P.STONE))
    rng = random.Random(seed + frame)
    for k in range(5):
        y = (k * 7 + frame * 4) % T
        d.line([(12 + rng.randrange(3), y), (15 + rng.randrange(4), y)], fill=col(P.SHALLOWS))
    return im


def tile_mud(seed):
    im = Image.new("RGBA", (T, T), col(P.MUD))
    rng = random.Random(seed)
    d = ImageDraw.Draw(im)
    for _ in range(5):
        x, y = rng.randrange(T), rng.randrange(T)
        d.ellipse([x, y, x + rng.randrange(4, 12), y + rng.randrange(2, 5)], fill=col(P.LAKE_DEEP))
    speckle(im, rng, [P.SLATE_DARK, P.BARK], 20)
    return im


def tile_sand(seed):
    return tile_flat(P.SKIN, [P.TWINE, P.WHITE, P.TWINE], 30, seed)


def build_terrain():
    tiles = [
        ("dirt", tile_dirt(1)), ("dirt_1", tile_dirt(2, 1)), ("dirt_2", tile_dirt(3, 2)),
        ("gravel", tile_gravel(4)), ("grass", tile_grass(5)), ("grass_1", tile_grass(6)),
        ("grass_dry", tile_grass(7, P.OLIVE, P.TWINE, P.KHAKI)),
        ("duff", tile_duff(8)), ("duff_1", tile_duff(9, 1)), ("duff_2", tile_duff(10, 2)),
        ("bedrock", tile_bedrock(11)), ("bedrock_1", tile_bedrock(12)),
        ("water", tile_water(13)), ("water_deep", tile_water(14, True)),
        ("river", tile_water(15, False, True, 0)), ("river_1", tile_water(15, False, True, 1)),
        ("shore_n", tile_shore("n", 16)), ("shore_s", tile_shore("s", 17)),
        ("shore_w", tile_shore("w", 18)), ("shore_e", tile_shore("e", 19)),
        ("creek", tile_creek(20, 0)), ("creek_1", tile_creek(20, 1)),
        ("mud", tile_mud(21)), ("flooded", tile_water(22)), ("sand", tile_sand(23)),
        ("pad", tile_gravel(24)),
    ]
    cols = 8
    rows = (len(tiles) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * T, rows * T), (0, 0, 0, 0))
    index = {}
    for i, (name, im) in enumerate(tiles):
        x, y = (i % cols) * T, (i // cols) * T
        sheet.paste(im, (x, y))
        index[name] = [i % cols, i // cols]
    sheet.save(os.path.join(TILES, "terrain.png"))
    with open(os.path.join(TILES, "terrain.json"), "w") as f:
        json.dump({"tile": T, "cols": cols, "tiles": index}, f, indent=1, sort_keys=True)
    print("terrain: %d tiles" % len(tiles))


# ---------------------------------------------------------------------------
# font (BMFont text format; Godot loads it with FontFile.load_bitmap_font)

def build_font():
    chars = list(G.keys())
    cw, ch = 6, 9
    cols = 16
    rows = (len(chars) + cols - 1) // cols
    im = Image.new("RGBA", (cols * cw, rows * ch), (0, 0, 0, 0))
    px = im.load()
    lines = ["info face=\"FirstLight5x7\" size=8 bold=0 italic=0 charset=\"\" unicode=1 stretchH=100 smooth=0 aa=1 padding=0,0,0,0 spacing=0,0 outline=0",
             "common lineHeight=10 base=7 scaleW=%d scaleH=%d pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4" % (im.width, im.height),
             "page id=0 file=\"font.png\"",
             "chars count=%d" % len(chars)]
    for i, chr_ in enumerate(chars):
        x0, y0 = (i % cols) * cw, (i // cols) * ch
        for y, row in enumerate(G[chr_][:8]):
            for x, c in enumerate(row):
                if c == "#":
                    px[x0 + x, y0 + y] = (255, 255, 255, 255)
        code = ord(chr_)
        lines.append("char id=%d x=%d y=%d width=%d height=%d xoffset=0 yoffset=0 xadvance=%d page=0 chnl=15" % (code, x0, y0, cw, ch, cw))
    im.save(os.path.join(UI, "font.png"))
    with open(os.path.join(UI, "font.fnt"), "w") as f:
        f.write("\n".join(lines) + "\n")
    print("font: %d glyphs" % len(chars))


# ---------------------------------------------------------------------------
# UI panels

def panel(fill, edge, light, size=24, name="panel"):
    im = Image.new("RGBA", (size, size), col(fill))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, size - 1, size - 1], outline=col(P.INK))
    d.rectangle([1, 1, size - 2, size - 2], outline=col(edge))
    d.line([(2, 2), (size - 3, 2)], fill=col(light))
    d.line([(2, 2), (2, size - 3)], fill=col(light))
    # notched corners: 90s bevel
    for (x, y) in ((0, 0), (size - 1, 0), (0, size - 1), (size - 1, size - 1)):
        im.putpixel((x, y), (0, 0, 0, 0))
    im.save(os.path.join(UI, name + ".png"))


def polaroid():
    w, h = 144, 112
    im = Image.new("RGBA", (w, h), col(P.WHITE))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, w - 1, h - 1], outline=col(P.INK))
    d.rectangle([1, 1, w - 2, h - 2], outline=col(P.PAPER))
    d.rectangle([7, 7, 7 + 128 + 1, 7 + 72 + 1], fill=col(P.NIGHT))
    im.save(os.path.join(UI, "polaroid.png"))


def weather_icons():
    names = ["sun", "partly", "cloud", "rain", "storm"]
    im = Image.new("RGBA", (16 * len(names), 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    def sun(x):
        d.ellipse([x + 4, 4, x + 11, 11], fill=col(P.SUN), outline=col(P.EMBER))
        for (a, b) in ((x + 7, 1), (x + 7, 14), (x + 1, 7), (x + 14, 7), (x + 2, 2), (x + 13, 2), (x + 2, 13), (x + 13, 13)):
            d.point((a, b), fill=col(P.SUN))

    def cloud(x, shade=P.WHITE):
        d.ellipse([x + 2, 6, x + 9, 13], fill=col(shade), outline=col(P.FOG))
        d.ellipse([x + 6, 3, x + 14, 12], fill=col(shade), outline=col(P.FOG))
        d.rectangle([x + 4, 9, x + 12, 13], fill=col(shade))
        d.line([(x + 3, 13), (x + 13, 13)], fill=col(P.FOG))
    sun(0)
    sun(16)
    cloud(16)
    cloud(32, P.FOG)
    cloud(48, P.FOG)
    for k in range(3):
        d.line([(48 + 4 + k * 3, 14), (48 + 3 + k * 3, 15)], fill=col(P.SKY))
    cloud(64, P.VIOLET)
    d.line([(64 + 8, 11), (64 + 6, 14), (64 + 9, 13), (64 + 7, 16)], fill=col(P.SUN))
    im.save(os.path.join(UI, "weather.png"))
    with open(os.path.join(UI, "weather.json"), "w") as f:
        json.dump({"size": 16, "icons": {n: i for i, n in enumerate(names)}}, f)


# ---------------------------------------------------------------------------
# attribute glyphs: the 16x16 icons the ranger-station chips are built from

def glyph(d, ch, x, y, c):
    """Stamp one 5x7 font glyph straight onto an image. Used by the ? icon."""
    rows = G.get(ch)
    if not rows:
        return
    for gy, row in enumerate(rows):
        for gx, p in enumerate(row):
            if p == "#":
                d.point((x + gx, y + gy), fill=col(c))


def attr_icons():
    """One row of 16x16 site-attribute glyphs, indexed by name in attrs.json.

    These are the chips on the booking card: ground, shade, bugs, neighbors,
    wildlife, water, swim, fire, store, showers, cold, hazard, and the grey
    '?' that stands in for anything the player has not paid to find out.
    """
    names = ["flat", "sloped", "rocky", "shade", "bugs", "neighbors", "bear",
             "raccoon", "water", "swim", "fire", "store", "showers", "cold",
             "hazard", "unknown", "pack", "car"]
    im = Image.new("RGBA", (16 * len(names), 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    def flat(x):
        d.rectangle([x + 1, 9, x + 14, 13], fill=col(P.TWINE), outline=col(P.BARK))
        d.line([(x + 2, 11), (x + 13, 11)], fill=col(P.MUD))
        d.line([(x + 8, 3), (x + 8, 9)], fill=col(P.ASH))
        d.point((x + 8, 2), fill=col(P.WHITE))

    def sloped(x):
        d.polygon([(x + 1, 5), (x + 14, 11), (x + 14, 14), (x + 1, 14)],
                  fill=col(P.TWINE), outline=col(P.BARK))
        d.line([(x + 2, 8), (x + 13, 13)], fill=col(P.MUD))
        d.line([(x + 6, 2), (x + 6, 8)], fill=col(P.ASH))
        d.point((x + 6, 1), fill=col(P.WHITE))

    def rocky(x):
        d.rectangle([x + 1, 10, x + 14, 14], fill=col(P.TWINE), outline=col(P.BARK))
        d.polygon([(x + 2, 11), (x + 6, 5), (x + 11, 11)],
                  fill=col(P.STONE), outline=col(P.SLATE_DARK))
        d.line([(x + 4, 9), (x + 6, 7)], fill=col(P.FOG))
        d.line([(x + 12, 3), (x + 12, 7)], fill=col(P.ASH))   # stake, bent on the rock
        d.line([(x + 12, 7), (x + 14, 9)], fill=col(P.ASH))

    def shade(x):
        d.polygon([(x + 8, 0), (x + 4, 6), (x + 12, 6)], fill=col(P.PINE), outline=col(P.SLATE_DARK))
        d.polygon([(x + 8, 4), (x + 2, 12), (x + 14, 12)], fill=col(P.PINE), outline=col(P.SLATE_DARK))
        d.line([(x + 8, 1), (x + 6, 5)], fill=col(P.PINE_LIT))
        d.line([(x + 8, 5), (x + 5, 11)], fill=col(P.PINE_LIT))
        d.rectangle([x + 7, 12, x + 8, 15], fill=col(P.BARK))

    def bugs(x):
        # a swarm reads at 16px; one anatomically correct mosquito does not
        for (a, b) in ((2, 3), (9, 1), (5, 8), (11, 9), (3, 13)):
            d.rectangle([x + a, b, x + a + 1, b + 1], fill=col(P.NIGHT))
            d.point((x + a - 1, b - 1), fill=col(P.FOG))
            d.point((x + a + 2, b - 1), fill=col(P.FOG))
        for (a, b, c2, e) in ((12, 4, 14, 3), (7, 11, 9, 12), (6, 5, 8, 4)):
            d.line([(x + a, b), (x + c2, e)], fill=col(P.ASH))

    def neighbors(x):
        d.line([(x + 0, 14), (x + 15, 14)], fill=col(P.BARK))
        d.polygon([(x + 0, 13), (x + 7, 13), (x + 4, 5)], fill=col(P.OLIVE), outline=col(P.INK))
        d.polygon([(x + 8, 13), (x + 15, 13), (x + 12, 7)], fill=col(P.KHAKI), outline=col(P.INK))
        d.line([(x + 4, 6), (x + 4, 12)], fill=col(P.PINE))

    def bear(x):
        for ex in (2, 9):
            d.ellipse([x + ex, 0, x + ex + 4, 4], fill=col(P.BARK), outline=col(P.INK))
        d.ellipse([x + 2, 3, x + 13, 14], fill=col(P.BARK), outline=col(P.INK))
        d.ellipse([x + 5, 8, x + 10, 13], fill=col(P.ROPE))
        d.point((x + 5, 7), fill=col(P.INK))
        d.point((x + 10, 7), fill=col(P.INK))
        d.line([(x + 7, 10), (x + 8, 10)], fill=col(P.INK))

    def raccoon(x):
        d.polygon([(x + 2, 5), (x + 4, 0), (x + 7, 4)], fill=col(P.RACCOON), outline=col(P.INK))
        d.polygon([(x + 13, 5), (x + 11, 0), (x + 8, 4)], fill=col(P.RACCOON), outline=col(P.INK))
        d.ellipse([x + 2, 3, x + 13, 14], fill=col(P.RACCOON), outline=col(P.INK))
        d.rectangle([x + 3, 6, x + 12, 9], fill=col(P.NIGHT))
        d.point((x + 5, 7), fill=col(P.WHITE))
        d.point((x + 10, 7), fill=col(P.WHITE))
        d.ellipse([x + 6, 9, x + 9, 13], fill=col(P.PAPER))
        d.point((x + 7, 11), fill=col(P.INK))

    def water(x):
        d.polygon([(x + 8, 1), (x + 3, 9), (x + 13, 9)], fill=col(P.LAKE), outline=col(P.LAKE_DEEP))
        d.ellipse([x + 3, 6, x + 13, 14], fill=col(P.LAKE), outline=col(P.LAKE_DEEP))
        d.line([(x + 5, 10), (x + 5, 12)], fill=col(P.SHALLOWS))

    def swim(x):
        for (yy, c2) in ((9, P.LAKE), (12, P.SHALLOWS), (15, P.LAKE)):
            d.line([(x + 0, yy), (x + 3, yy - 2), (x + 6, yy), (x + 9, yy - 2),
                    (x + 12, yy), (x + 15, yy - 2)], fill=col(c2))
        d.line([(x + 8, 4), (x + 12, 1)], fill=col(P.SKIN))       # arm, 2px
        d.line([(x + 8, 5), (x + 12, 2)], fill=col(P.SKIN))
        d.ellipse([x + 3, 1, x + 8, 6], fill=col(P.SKIN), outline=col(P.INK))
        d.point((x + 6, 3), fill=col(P.INK))
        d.line([(x + 4, 6), (x + 2, 8)], fill=col(P.SKIN))

    def fire(x):
        d.line([(x + 1, 14), (x + 14, 14)], fill=col(P.BARK))
        d.polygon([(x + 8, 1), (x + 4, 8), (x + 5, 13), (x + 11, 13), (x + 12, 8)],
                  fill=col(P.EMBER), outline=col(P.INK))
        d.polygon([(x + 8, 6), (x + 6, 12), (x + 10, 12)], fill=col(P.SUN))

    def store(x):
        d.rectangle([x + 2, 6, x + 13, 14], fill=col(P.KHAKI), outline=col(P.INK))
        d.polygon([(x + 0, 6), (x + 15, 6), (x + 13, 2), (x + 2, 2)],
                  fill=col(P.RED), outline=col(P.INK))
        for sx in (5, 9, 12):
            d.line([(x + sx, 3), (x + sx - 1, 5)], fill=col(P.PAPER))
        d.rectangle([x + 3, 9, x + 12, 10], fill=col(P.PAPER))

    def showers(x):
        d.line([(x + 8, 0), (x + 13, 0)], fill=col(P.ASH))
        d.line([(x + 8, 0), (x + 8, 3)], fill=col(P.ASH))
        d.polygon([(x + 3, 3), (x + 13, 3), (x + 11, 6), (x + 5, 6)],
                  fill=col(P.FOG), outline=col(P.INK))
        for (a, b) in ((5, 9), (8, 10), (11, 9), (6, 13), (10, 13), (8, 15)):
            d.point((x + a, b), fill=col(P.SKY))

    def cold(x):
        d.rectangle([x + 6, 1, x + 9, 10], fill=col(P.PAPER), outline=col(P.INK))
        d.ellipse([x + 4, 9, x + 11, 15], fill=col(P.PAPER), outline=col(P.INK))
        d.ellipse([x + 6, 11, x + 9, 14], fill=col(P.SKY))
        d.rectangle([x + 7, 6, x + 8, 11], fill=col(P.SKY))
        d.point((x + 10, 3), fill=col(P.INK))
        d.point((x + 10, 6), fill=col(P.INK))

    def hazard(x):
        d.polygon([(x + 8, 0), (x + 15, 14), (x + 1, 14)], fill=col(P.SUN), outline=col(P.INK))
        d.rectangle([x + 7, 5, x + 8, 10], fill=col(P.INK))
        d.rectangle([x + 7, 11, x + 8, 12], fill=col(P.INK))

    def unknown(x):
        d.rectangle([x + 2, 2, x + 13, 13], fill=col(P.SLATE_DARK), outline=col(P.ASH))
        glyph(d, "?", x + 5, 4, P.FOG)

    def pack(x):
        d.line([(x + 4, 5), (x + 2, 9)], fill=col(P.BARK))
        d.line([(x + 11, 5), (x + 13, 9)], fill=col(P.BARK))
        d.arc([x + 6, 0, x + 9, 4], 180, 360, fill=col(P.BARK))
        d.rectangle([x + 4, 3, x + 11, 14], fill=col(P.KHAKI), outline=col(P.INK))
        d.rectangle([x + 4, 3, x + 11, 6], fill=col(P.MUD), outline=col(P.INK))
        d.rectangle([x + 6, 9, x + 9, 12], fill=col(P.BARK))

    def car(x):
        d.polygon([(x + 4, 8), (x + 11, 8), (x + 9, 3), (x + 6, 3)],
                  fill=col(P.SKY), outline=col(P.INK))
        d.rectangle([x + 1, 8, x + 14, 12], fill=col(P.LAKE_DEEP), outline=col(P.INK))
        d.ellipse([x + 2, 11, x + 5, 14], fill=col(P.NIGHT), outline=col(P.INK))
        d.ellipse([x + 10, 11, x + 13, 14], fill=col(P.NIGHT), outline=col(P.INK))
        d.point((x + 13, 9), fill=col(P.SUN))

    draw_fns = {"flat": flat, "sloped": sloped, "rocky": rocky, "shade": shade,
                "bugs": bugs, "neighbors": neighbors, "bear": bear, "raccoon": raccoon,
                "water": water, "swim": swim, "fire": fire, "store": store,
                "showers": showers, "cold": cold, "hazard": hazard,
                "unknown": unknown, "pack": pack, "car": car}
    for i, n in enumerate(names):
        draw_fns[n](16 * i)
    im.save(os.path.join(UI, "attrs.png"))
    with open(os.path.join(UI, "attrs.json"), "w") as f:
        json.dump({"size": 16, "icons": {n: i for i, n in enumerate(names)}}, f)


# ---------------------------------------------------------------------------
# overlays

def rain():
    rng = random.Random(77)
    for f in range(2):
        im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        for _ in range(40):
            x, y = rng.randrange(2, 62), rng.randrange(58)
            d.line([(x, y), (x - 1, y + 5)], fill=col(P.FOG, 200))
        im.save(os.path.join(SPR, "rain_%d.png" % f))


def stars():
    im = Image.new("RGBA", (256, 128), (0, 0, 0, 0))
    rng = random.Random(9)
    px = im.load()
    for _ in range(90):
        x, y = rng.randrange(256), rng.randrange(128)
        px[x, y] = col(rng.choice([P.WHITE, P.PAPER, P.FOG]))
    for _ in range(6):
        x, y = rng.randrange(1, 255), rng.randrange(1, 127)
        for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
            px[x + dx, y + dy] = col(P.WHITE)
    im.save(os.path.join(SPR, "stars.png"))


def swarm():
    im = Image.new("RGBA", (96, 32), (0, 0, 0, 0))
    rng = random.Random(3)
    px = im.load()
    for f in range(2):
        for _ in range(60):
            x, y = int(rng.gauss(24, 8)), int(rng.gauss(16, 5))
            x = max(1, min(46, x)) + f * 48
            y = max(1, min(30, y))
            px[x, y] = col(P.INK)
            if rng.random() < 0.4:
                px[x + 1, y] = col(P.SLATE_DARK)
    im.save(os.path.join(SPR, "swarm.png"))


def bayer():
    im = Image.new("L", (4, 4))
    for y in range(4):
        for x in range(4):
            im.putpixel((x, y), int(P.BAYER4[y][x] * 16))
    im.save(os.path.join(SPR, "bayer.png"))


def marker():
    """Timing-bar marker + prompt arrow + selection cursor."""
    im = Image.new("RGBA", (48, 16), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(4, 0), (8, 0), (6, 4)], fill=col(P.INK))          # marker tip
    d.polygon([(16, 0), (24, 0), (20, 6)], fill=col(P.SUN), outline=col(P.INK))  # down arrow
    d.polygon([(32, 4), (32, 12), (38, 8)], fill=col(P.SUN), outline=col(P.INK))  # right arrow
    im.save(os.path.join(SPR, "marker.png"))


def mood_meter():
    """Empty and full meter segments, 4x6."""
    im = Image.new("RGBA", (16, 8), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 7, 7], fill=col(P.SLATE_DARK), outline=col(P.INK))
    d.rectangle([8, 0, 15, 7], fill=col(P.SPRING), outline=col(P.INK))
    im.save(os.path.join(UI, "meter.png"))


def app_icon():
    im = Image.new("RGBA", (64, 64), col(P.NIGHT))
    d = ImageDraw.Draw(im)
    d.polygon([(32, 14), (8, 50), (56, 50)], fill=col(P.EMBER), outline=col(P.INK))
    d.polygon([(32, 26), (24, 50), (40, 50)], fill=col(P.SLATE_DARK))
    for (x, y) in ((10, 8), (50, 6), (20, 20), (44, 16), (56, 30)):
        im.putpixel((x, y), col(P.WHITE))
    im.save(os.path.join(ROOT, "game", "icon.png"))


if __name__ == "__main__":
    app_icon()
    build_terrain()
    build_font()
    panel(P.PAPER, P.FOG, P.WHITE, name="panel")
    panel(P.NIGHT, P.INDIGO, P.SLATE_DARK, name="panel_dark")
    panel(P.KHAKI, P.BARK, P.TWINE, name="panel_wood")
    polaroid()
    weather_icons()
    attr_icons()
    rain()
    stars()
    swarm()
    bayer()
    marker()
    mood_meter()
    P.write_json(os.path.join(ROOT, "game", "data", "palette.json"))
    print("done")
