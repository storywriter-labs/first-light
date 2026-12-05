"""The First Light palette. Single source of truth.

32 colors, based on DawnBringer's DB32 ramps (a public, freely used
pixel-art palette) with a few values nudged for the outdoors.

Used by tools/render_sprites.py (inside Blender) and tools/build_tiles.py
(PIL). Both art scripts also write game/data/palette.json so Godot's UI reads
the same numbers. Nothing else defines a color anywhere.

No third-party imports here: this file must import inside Blender's
bundled Python.
"""

PALETTE = [
    # idx  rgb                 name           use
    (0x00, 0x00, 0x00),  # 0  ink            outlines, text
    (0x22, 0x20, 0x34),  # 1  night          night overlay, deep shadow
    (0x45, 0x28, 0x3c),  # 2  plum-dark      shadow on red/purple things
    (0x66, 0x39, 0x31),  # 3  bark           tree trunks, bear
    (0x8f, 0x56, 0x3b),  # 4  rope           rope, chipmunk, wood
    (0xdf, 0x71, 0x26),  # 5  ember          fire, orange gear
    (0xd9, 0xa0, 0x66),  # 6  twine          duff, sand, lit wood
    (0xee, 0xc3, 0x9a),  # 7  skin           skin, pale sand
    (0xfb, 0xf2, 0x36),  # 8  sun            fire core, Juno's shirt
    (0x99, 0xe5, 0x50),  # 9  spring         lit grass
    (0x6a, 0xbe, 0x30),  # 10 grass          grass
    (0x37, 0x94, 0x6e),  # 11 pine-lit       tree canopy lit
    (0x4b, 0x69, 0x2f),  # 12 pine           tree canopy
    (0x52, 0x4b, 0x24),  # 13 mud            mud, wet duff
    (0x32, 0x3c, 0x39),  # 14 slate-dark     bedrock shadow, dark cloth
    (0x3f, 0x3f, 0x74),  # 15 indigo         night tint, tent shadow
    (0x30, 0x60, 0x82),  # 16 lake-deep      deep water, You's shirt
    (0x5b, 0x6e, 0xe1),  # 17 lake           water, tarp
    (0x63, 0x9b, 0xff),  # 18 sky            shallow water, sky
    (0x5f, 0xcd, 0xe4),  # 19 shallows       river edge, ice
    (0xcb, 0xdb, 0xfc),  # 20 paper          panels, polaroid border
    (0xff, 0xff, 0xff),  # 21 white          highlights, stars
    (0x9b, 0xad, 0xb7),  # 22 fog            rain streaks, gravel lit
    (0x84, 0x7e, 0x87),  # 23 raccoon        raccoon, gravel
    (0x69, 0x6a, 0x6a),  # 24 stone          rocks, bedrock
    (0x59, 0x56, 0x52),  # 25 ash            cold fire ring, car tires
    (0x76, 0x42, 0x8a),  # 26 violet         storm sky, Marcus's flannel
    (0xac, 0x32, 0x32),  # 27 red            cooler, warnings
    (0xd9, 0x57, 0x63),  # 28 rose           mood-bad, marshmallow burnt
    (0xd7, 0x7b, 0xba),  # 29 pink           mood face blush, canopy
    (0x8f, 0x97, 0x4a),  # 30 olive          Marcus's pants, canvas
    (0x8a, 0x6f, 0x30),  # 31 khaki          packs, picnic table
]

# Named indices so scripts don't sprinkle magic numbers.
INK, NIGHT, PLUM_DARK, BARK, ROPE, EMBER, TWINE, SKIN, SUN, SPRING, GRASS, \
    PINE_LIT, PINE, MUD, SLATE_DARK, INDIGO, LAKE_DEEP, LAKE, SKY, SHALLOWS, \
    PAPER, WHITE, FOG, RACCOON, STONE, ASH, VIOLET, RED, ROSE, PINK, OLIVE, \
    KHAKI = range(32)

OUTLINE = INK


def rgb(i):
    """Palette index -> (r, g, b) 0..255."""
    return PALETTE[i]


def rgbf(i):
    """Palette index -> (r, g, b, 1.0) floats, linear-ish for Blender."""
    r, g, b = PALETTE[i]
    return (srgb_to_linear(r / 255), srgb_to_linear(g / 255), srgb_to_linear(b / 255), 1.0)


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hexes():
    return ["#%02x%02x%02x" % c for c in PALETTE]


# 4x4 Bayer matrix, 0..15
BAYER4 = [
    [0, 8, 2, 10],
    [12, 4, 14, 6],
    [3, 11, 1, 9],
    [15, 7, 13, 5],
]


def nearest(r, g, b):
    """Nearest palette index by weighted RGB distance. Pure python, fine for tools."""
    best, bd = 0, 1e18
    for i, (pr, pg, pb) in enumerate(PALETTE):
        d = 3 * (r - pr) ** 2 + 4 * (g - pg) ** 2 + 2 * (b - pb) ** 2
        if d < bd:
            best, bd = i, d
    return best


def quantize_pixel(x, y, r, g, b, dither=12):
    """Ordered-dither quantize one pixel. Returns palette index."""
    t = (BAYER4[y % 4][x % 4] / 16.0 - 0.5) * dither
    return nearest(min(255, max(0, r + t)), min(255, max(0, g + t)), min(255, max(0, b + t)))


def write_json(path):
    import json
    with open(path, "w") as f:
        json.dump({"colors": hexes(), "names": [
            "ink", "night", "plum_dark", "bark", "rope", "ember", "twine", "skin",
            "sun", "spring", "grass", "pine_lit", "pine", "mud", "slate_dark", "indigo",
            "lake_deep", "lake", "sky", "shallows", "paper", "white", "fog", "raccoon",
            "stone", "ash", "violet", "red", "rose", "pink", "olive", "khaki"]}, f, indent=1)


if __name__ == "__main__":
    import sys
    write_json(sys.argv[1] if len(sys.argv) > 1 else "game/data/palette.json")
