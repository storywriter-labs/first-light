# First Light

A camping game about the part before the camping. This is v2, the Godot
build; see **History** at the bottom for how it got here.

You are Patch, who plans other people's camping trips. Pick who is coming
and where they are going at the ranger station, walk the outfitter's aisles,
then run a campsite in real time for three compressed days while people who
wanted to be there to wildly different degrees have opinions. Ends in a
scrapbook made of screenshots of your own run.

The guests are the difficulty. A seven-year-old who is in favour of all of
it and an aunt who has camped every summer since 1974 will forgive a leaking
tent; a twelve-year-old with a handheld and a colleague who came for a
weekend off will not. Same site, same weather, different trip.

Mid-90s PC look: 800×450 shown at 2× in a 1600×900 window, integer-scaled, nearest-neighbour, 32 colours,
5×7 bitmap font, every sprite pre-rendered in Blender from procedural
geometry and quantized to the palette. No hand-drawn or downloaded assets.

## Run it

Needs Godot 4.7 — `project.godot` declares 4.7 features, and that is what
the game is developed and tested against — and, to re-render the art,
Blender 4.2+ (or the `bpy` pip module) plus Python 3 with Pillow.

From the repo root (Windows; on Linux swap `\` for `/`):

    python tools\build_tiles.py                     # flat UI art (PIL)
    blender -b -P tools\render_sprites.py           # sprites, portraits, icons
    godot --headless --path game --script res://scripts/sitecards.gd   # site thumbnails
    godot --path game                               # play
    godot --headless --path game --script res://scripts/selftest.gd    # self-test
    mkdir build
    godot --headless --path game --export-release "Windows Desktop" ../build/first-light.exe

The export writes a single `build\first-light.exe` with the game embedded. The
`build` folder must exist first; Godot will not create it. On a fresh checkout,
run `godot --headless --path game --import` once before exporting.

Exporting needs the Godot 4.7 export templates, which come from the same
release as the editor. Either use the editor's **Editor → Manage Export
Templates → Download and Install**, or download
`Godot_v4.7-stable_export_templates.tpz` from the 4.7-stable GitHub release
(it is a zip) and unpack its `templates/` folder into
`%APPDATA%\Godot\export_templates\4.7.stable\`
(`~/.local/share/godot/export_templates/4.7.stable/` on Linux). Only
`version.txt` and the `windows_*_x86_64*.exe` files are needed for the
Windows build. The `Linux` preset in `game/export_presets.cfg` works the same
way with `--export-release "Linux" ../build/first-light.x86_64`.

Godot's project manager also opens `game/project.godot` directly.

The self-test takes `-- --site <id> --seed <n> --party <id> --shots <dir>`, so
a change can be played against every party and every site before it ships;
`--guests wren,priya` plays a hand-built party instead of `--party`.
All 20 party × site combinations pass on 4.7.stable with a clean log. Grep the
output for `ERROR` as well as checking the exit code — a passing run can still
be logging engine errors.
If `blender` isn't on the PATH, `python tools\render_sprites.py` works with
`pip install bpy`.

The generated art is checked in, so the game runs and exports without Blender.

## Controls

WASD / arrows walk. E interacts, buys, confirms, presses in minigames. Tab
opens TODAY — everything that can be done right now and where to stand for
it; Tab or E closes it. Esc backs out of a minigame. F1 toggles the
scanline shader (off by default). Keyboard only; that's the whole input
surface.

Places worth walking to carry a signpost in the world: WATER, SWIM,
TRAILHEAD and the three routes off it (SHORT, SUMMIT, FALLS), FISHING,
CAMP STORE, RANGER TALK. The idle prompt line at the bottom names the next
obvious thing, and at dusk it names where dinner gets made.

## The four phases

1. **Ranger station.** A booking terminal: four listings, paged with
   left/right. Down drops to the counter and left/right walks it: Guests,
   Reviews, guidebook ($40), trip-report binder ($15), phone the ranger
   (free), Book it. Bought information stamps onto the card. Booking deducts
   three nights. Guests opens the guest sheet: one row of quick picks (the
   five pre-made parties in `game/data/party.json`) and one row each for the
   kid, adult and dog slot, each cycling nobody and every guest of that role.
   The card names who is coming and how much talking into it each of them
   took. A trip needs at least one guest.
2. **Outfitter.** A top-down store, eleven signed aisles over six rows:
   Shelter, Sleep, Cooking, Meals, Food, Water, Clothing, Light, Comfort,
   Safety, Misc. Bump into an item to read it (price, weight, space, tags,
   one dry line). E buys, E again returns. Goods spread themselves along
   each counter, so a full shelf stays readable. The cart follows you. Pack meters and budget sit in the top bar; hike-in sites
   shrink the pack and say so. Unaffordable or unpackable items are greyed.
   The door lists what's missing and asks once.
3. **The trip.** Day 1 starts on arrival (afternoon); days 2–3 are
   morning / afternoon / dusk / night. About 8½ minutes at the default
   clock (`game/data/config.json`). Tasks are props: pick up the tent and
   pitch it where you stand (a timing minigame per stake; small green on
   bedrock; pitch on the slope and it slides), fetch water (filter = hold,
   tablets = wait, nothing = a night of regret), gather or stack wood, light
   the fire (wet wood needs the fire starter), cook (hold), s'mores when
   Juno turns up at a lit fire (stick-turning), carry the food bag to the
   canister / car / cooler / tent / hang tree (rope throw) / or leave it,
   spray the dusk swarm if you bought spray, unclip the dog and throw
   something for him, swim, and anything in the activity table below. At night,
   E on the picnic table lies everyone down under the stars, and
   E on the tent sleeps at 4× and the night plays out: leaks, cold, the
   ground, raccoons and bears going for wherever the food is. You can
   run at raccoons; they're faster; Biscuit helps if he's off the line.
   Bears are furniture with a face.
4. **Scrapbook.** Four polaroids — real screenshots grabbed at the three
   biggest positive mood tags and the worst negative one — each with a
   two-line caption, a portrait and one line per companion, the verdict
   headline, and what's left of the $1000.

**The camp store** is a stocked counter in front of the kiosk, open all
three days, one of each item per trip: hot dogs, marshmallows, a firewood
bundle, ice, dog biscuits, bad coffee, and — at a markup that is the whole
joke — a pot and a camp stove, for the trip where nobody packed either.
Anything bought there joins the pack as ordinary gear, so every rule
downstream picks it up without a special case. Hot dogs cook on a stick;
everything else still wants a pot.

**Activities** live in `game/data/activities.json`, one entry per thing to
do, and each becomes something in the world you stand next to and press E
on. An entry names its anchor and offset, which phases and weather it wants,
what gear it needs, whether it is once a day or once a trip, and what it
does to each role's mood. Sixteen ship: three trail routes, fishing and
skipping rocks at the water, cards, a photo, the journal, birds at first
light, ghost stories and Nan's songs at the fire, a fort in the tent and a
walk out in the rain on wet days, a night walk and moths on a sheet after
dark, and the evening ranger talk. Adding one is a data edit — no code knows
about any particular activity.

Activities fall off through the day: the fourth thing you drag everyone to
is worth about half the first. Only the good half decays. Being marched up
a hill still costs full, and costs reluctant guests extra.

Every consequence is a floating tag over the character's head: `+15
s'mores, unlimited`, `−9 bedrock through a foam pad`. That's the entire
explanation system. No in-game string is longer than two lines; the
self-test fails on any data string that would be.

## Rules carried over from v1

`game/data/sites.json` and `verdicts.json` are the v1 tables verbatim, and
`gear.json` keeps v1's entries with new ones added. Budget $1000.

Satisfaction is the weighted mood sum, now by **role** rather than by name —
kid 0.4, adult 0.4, dog 0.2, normalised so a party of two scores on the same
scale as a party of three — and still shown only as the verdict tier. Every
mood change routes through the role slot, so nothing in the rules names a
guest: `Game.rid("kid")` answers who is standing in that slot this trip, and
returns `""` when nobody is, which `Game.mood()` ignores. That is what lets a
party arrive without a dog.

**Enthusiasm** is the one new number. Each guest carries 0-100, and every
consequence is scaled by it before it lands: a keen guest gains more from the
good and minds the bad less, a reluctant one the reverse, ±30% at the
extremes (`enthusiasm_swing` in config). Starting moods come from the roster.

Nights resolve shelter-vs-rain, bag-vs-low-temp,
pad-vs-terrain and storage-vs-wildlife with v1's numbers and probabilities
(`Game.resolve_night`). Weather rolls from the forecast at departure.
Surprises roll at 30% per afternoon. No death, no gore, animals never
attack.

## Art pipeline

`tools/palette.py` is the only place a colour is defined. Both art scripts
also write it to `game/data/palette.json` for the UI.

`tools/render_sprites.py` (run inside Blender) builds every asset from
primitives — boxes, cylinders, cones, low-poly spheres — parented to an
empty so a whole rig can be yawed. Characters are eight-direction (five
rendered, three mirrored in the atlas JSON), four-frame walks, two-frame
idles, plus a few action poses. Everything is rendered from one fixed
orthographic camera at 45° elevation; static objects are yawed 35° for the
corner view; the ground grid in Godot stays axis-aligned so tiles are square.

Rendering is Cycles CPU at one sample, zero bounces, a delta sun and the
pixel filter collapsed to the pixel centre. That is deterministic, works
headless with no GPU, and gives no anti-aliasing — the point. Ambient light
comes from an emission term in the material rather than the world so there
is no sampling noise. Frames render straight at their final size (64 px for
a person, 96 for a tent, 128 for a tree); nothing is rendered big and
downscaled. Post-processing in numpy: quantize to the palette with a light
4×4 Bayer dither, then a one-pixel ink outline on every silhouette. Frames
pack into a uniform grid per sheet with a JSON atlas: frame size, pivot
(where the object touches the ground), row per animation, frame count,
fps, loop, mirror.

Portraits are the same rigs shot from the front with mouth and brow boxes
bent five ways. Gear icons are the same builders rendered into 16 px.

`tools/build_tiles.py` (PIL only) makes the 32 px terrain tiles, the 5×7
font sheet + BMFont `.fnt` (glyphs are data in `tools/font5x7.py`), the
9-slice panels, the polaroid frame, forecast icons, the 16 px site-attribute
glyphs the booking card's chips are built from (`attr_icons()`), the rain /
stars / swarm overlays and the Bayer texture.

One piece of art is baked by the game rather than by a tool:
`game/scripts/sitecards.gd` renders the 320×192 site thumbnail the booking
card shows, straight from the `CampMap` each site is played on, so the picture
cannot drift from the place. It needs Godot, not Blender or PIL:

    godot --headless --path game --script res://scripts/sitecards.gd

Re-run it after changing a site's layout in `CampMap.gd`. The night overlay is a shader
(`game/shaders/night.gdshader`) that dithers a blue-black over the screen
with cut-outs around the fire, lantern, headlamp and RV window.

Running the art scripts twice gives byte-identical PNGs.

## What's tunable

- `game/data/config.json`: seconds per phase, walk speed, stake green-zone
  size per terrain, surprise chance, the tag size that triggers a
  scrapbook photo, scanlines default, `enthusiasm_swing`, and the activity
  falloff curve.
- `game/data/party.json`: Patch, the guest roster (role, enthusiasm, speed,
  sprite, tint, starting mood) and the pre-made parties offered at the
  ranger station.
- `game/data/activities.json`: everything there is to do in camp.
- `game/data/campstore.json`: what the camp store stocks and what it costs.
- `tools/palette.py`: the palette. Re-run both art scripts.
- `tools/render_sprites.py`: `PPU` (pixels per world unit, 24), sun angle
  and strength in `reset_scene`, dither amount in `quantize`, every
  asset's size and states in `CHARACTERS` / `ANIMALS` / `OBJECTS`.
  `--only name,name` re-renders a subset.
- `game/scripts/CampMap.gd`: the four site layouts (tile fills, anchors,
  tree scatter).
- `game/scripts/Game.gd`: `resolve_night` is the v1 night table.
- `game/scripts/Camp.gd`: the afternoon/dusk/morning scripts, the
  surprise pool, mood numbers for actions.

## Architecture

`docs/architecture.md` is the companion to this file: how the game is put
together and why, with separate sections for v1 and v2, what carried over
between them, and the conventions worth knowing before changing `Camp.gd`.

## Layout

    tools/palette.py            32 colours, single source of truth
    tools/font5x7.py            glyph bitmaps
    tools/render_sprites.py     blender -b -P → game/assets/sprites/*.png + *.json
    tools/build_tiles.py        PIL: tiles, font, panels, overlays, chip glyphs, icon
    game/project.godot
    docs/architecture.md        how it is put together, v1 and v2
    CHANGELOG.md                what changed, per release
    game/data/*.json            sites, gear, verdicts (v1 verbatim), party
                                (Patch + roster + parties), activities,
                                campstore, config, palette
    game/scenes/{ranger,store,camp,scrapbook}.tscn
    game/scripts/               Game (state+rules), UI (theme), Sheet (atlas sprite),
                                Actor, CampMap, Minigame, Ranger, Store, Camp, Scrapbook, selftest
                                spotshots / rangershots (layout screenshots),
                                sitecards (bakes the booking card's thumbnails)
    game/shaders/               night dither, optional scanlines
    game/export_presets.cfg     Windows Desktop and Linux export presets

## Known limits / future phases

Not built, by design: multi-trip campaign and gear wear, resale,
ultralight vs car-camp playstyles, a route/map layer, save/load, sound
beyond nothing at all, controller support. Also thin: companion AI is a
few timers, the slope is shading plus a sliding tent rather than a skewed
world, the "lie on the table for the stars" pose reuses the sleep frame.

Waiting on an art pass: the six guests added to the roster reuse the three
existing character rigs with a palette tint, and 14 gear items
borrow the nearest existing 16px icon. Both are one-line fields in the data
(`sprite` / `tint`, and `icon`) that stop being needed the moment
`render_sprites.py` grows rigs and icons for them. A party holds at most one
guest per role.

## History

**The idea.** A camping game. The design work that started it mapped the
competitive landscape and found the gap: plenty of games model being outdoors,
almost none model *getting ready to go* — the part where the trip is actually
won or lost. Oregon Trail and Minecraft were the two poles, and the tension
between them — an authored run with consequences you can reason about, versus
an open system you can live in — was flagged early as the unresolved question.
It still is. Both versions of First Light lean hard toward Oregon Trail.

**v1 — the text prototype.** A single-file React app, hooks only, no backend,
no persistence, no UI libraries. It established the loop this game still runs:
pick a campsite on incomplete information, where buying better information
competes with the gear budget → shop and pack → three nights of situation
cards, roughly 70% telegraphed consequence to 30% surprise → a scrapbook
ending. It also established the constraints that have never changed: $1000,
three nights, a party of three with conflicting preferences whose aggregate
mood is the score; the score is never shown as a number; no death and no gore,
with wildlife as a logistics problem rather than combat; a dry observational
tone throughout.

The verdict on it was that the logic was right and there was far too much text.
It read rather than played. That single judgement is the reason for the
two-line budget the self-test still enforces on every string in the game.

**v2 — the Godot build.** The same rules, played instead of read. "90s PC
pixelated glory" as the brief: 800×450 (originally 640×360), integer-scaled, 32 colours, every
sprite pre-rendered in Blender from procedural geometry, no hand-drawn or
downloaded art anywhere. Four phases — ranger terminal, walkable gear store,
real-time three-day camp with minigames, screenshot scrapbook. v1's data tables
were carried over verbatim and most of them still are.

**Sept 2026 — playtest fixes.** Playing it turned up three complaints: the
outfitter's aisles were too tight to walk and its counters were unlabelled; it
was not clear how dinner got made; and the other things to do were hard to
find. The TODAY panel on Tab, the signposts in the world, and the dinner line
in the idle prompt are the answers to the second and third.

**Sept 2026 — Patch and the guests.** The largest change since v2 started. The
player became Patch, whose job is planning good trips for other people, and the
party stopped being three fixed characters: guests now come from a roster, fill
role slots, and carry an enthusiasm rating that scales every consequence, which
makes the guest list the difficulty setting. Alongside it: the food shelves
grew, the camp store became a stocked counter that is always open, the
activities became a data table with sixteen entries, and the outfitter was
rebuilt as eleven signed aisles over six rows — the answer to the first
complaint. Two long-standing crashes in the wildlife code were fixed on the
way through.

**Still open.** The Oregon Trail / Minecraft question. v2 is firmly authored,
and the multi-trip campaign listed under future phases is where the systems-y
pull would come back — persistent kit and wear, resale, and playstyles that
diverge instead of one tuned run.

## Screens

`docs/screens/` has captures from the self-test's monkey run (ranger,
store, camp at day/dusk/rainy night, scrapbook), so you can see the target
look before running anything.
