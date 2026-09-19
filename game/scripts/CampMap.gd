class_name CampMap
extends Node2D
## Assembles one site's tilemap from its hidden attributes, and returns the
## anchor points the camp scene hangs objects on. Tiles: assets/tiles/terrain.json.

const T := 32
## 40 x 24 tiles = 1280 x 768 px, a little over one and a half screens each
## way at the 800 x 450 base resolution. Sites are authored against this size.
const W := 40
const H := 24

var grid: Array = []          # grid[y][x] = tile name
var layer: TileMapLayer
var meta: Dictionary
var anchors: Dictionary = {}  # name -> Vector2 (world px)
var trees: Array = []         # [{kind, pos}]
var flat_rect := Rect2()      # sloped site: the one flat spot (world px)
var blocked: Dictionary = {}  # Vector2i -> true for water / solid tiles
var flood_rect := Rect2i()    # tiles that go under when the creek comes up (hollow)

## Trees keep this far from anything you walk up to. The trailhead and the
## store fan signs and goods out around themselves, so they get more.
const CLEAR := 72.0
const CLEAR_WIDE := 170.0


func build(site: Dictionary) -> void:
	meta = Game._json("res://assets/tiles/terrain.json")
	var tileset := TileSet.new()
	tileset.tile_size = Vector2i(T, T)
	var src := TileSetAtlasSource.new()
	src.texture = load("res://assets/tiles/terrain.png")
	src.texture_region_size = Vector2i(T, T)
	for name in meta["tiles"]:
		var c: Array = meta["tiles"][name]
		src.create_tile(Vector2i(int(c[0]), int(c[1])))
	tileset.add_source(src, 0)
	layer = TileMapLayer.new()
	layer.tile_set = tileset
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(layer)
	grid = []
	for y in H:
		var row := []
		for x in W:
			row.append("dirt")
		grid.append(row)
	match String(site["id"]):
		"millers":
			_millers()
		"hollow":
			_hollow()
		"cedar":
			_cedar()
		"lakeshore":
			_lakeshore()
	for y in H:
		for x in W:
			var c: Array = meta["tiles"][grid[y][x]]
			layer.set_cell(Vector2i(x, y), 0, Vector2i(int(c[0]), int(c[1])))
			if _is_water(grid[y][x]):
				blocked[Vector2i(x, y)] = true


func _is_water(n: String) -> bool:
	return n in ["water", "water_deep", "river", "river_1", "flooded"]


func set_tile(x: int, y: int, name: String) -> void:
	if x < 0 or y < 0 or x >= W or y >= H:
		return
	grid[y][x] = name
	var c: Array = meta["tiles"][name]
	if layer:
		layer.set_cell(Vector2i(x, y), 0, Vector2i(int(c[0]), int(c[1])))
	if _is_water(name):
		blocked[Vector2i(x, y)] = true
	else:
		blocked.erase(Vector2i(x, y))


func tile_at(p: Vector2) -> String:
	var x := int(p.x / T)
	var y := int(p.y / T)
	if x < 0 or y < 0 or x >= W or y >= H:
		return "dirt"
	return grid[y][x]


func is_walkable(p: Vector2) -> bool:
	if p.x < 8 or p.y < 8 or p.x > W * T - 8 or p.y > H * T - 8:
		return false
	return not blocked.has(Vector2i(int(p.x / T), int(p.y / T)))


func px(x: float, y: float) -> Vector2:
	return Vector2(x * T + T / 2.0, y * T + T / 2.0)


func fill(x0: int, y0: int, x1: int, y1: int, names: Array, seed: int = 1) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			if x >= 0 and y >= 0 and x < W and y < H:
				grid[y][x] = names[r.randi_range(0, names.size() - 1)]


func scatter(kind: String, n: int, x0: int, y0: int, x1: int, y1: int, seed: int, avoid: Rect2) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var tries := 0
	while n > 0 and tries < 400:
		tries += 1
		var x := r.randi_range(x0, x1)
		var y := r.randi_range(y0, y1)
		var p := px(x, y)
		if avoid.has_point(p) or blocked.has(Vector2i(x, y)) or _is_water(grid[y][x]):
			continue
		if not _clear_of_anchors(p):
			continue
		var ok := true
		for t in trees:
			if t["pos"].distance_to(p) < 40:
				ok = false
		if not ok:
			continue
		trees.append({"kind": kind, "pos": p + Vector2(r.randi_range(-8, 8), r.randi_range(-6, 6))})
		n -= 1


func _clear_of_anchors(p: Vector2) -> bool:
	for name in anchors:
		var r := CLEAR_WIDE if name in ["trail", "store", "camp", "swim", "water", "hammock"] else CLEAR
		if anchors[name].distance_to(p) < r:
			return false
	return true


func _common(center: Vector2i) -> void:
	## The camp itself. Camp.gd hangs the gear off these with pixel offsets;
	## table and fire sit five tiles either side of the tent so each has room.
	anchors["camp"] = px(center.x, center.y)
	anchors["fire"] = px(center.x + 5, center.y + 1)
	anchors["table"] = px(center.x - 5, center.y + 2)
	anchors["car"] = px(center.x, center.y + 6)
	anchors["entry"] = px(center.x, center.y + 3)
	anchors["hang"] = px(center.x + 8, center.y - 5)
	anchors["trail"] = px(center.x - 6, 3)
	anchors["hammock"] = anchors["camp"] + Vector2(-300, -30)


func _millers() -> void:
	fill(0, 0, W - 1, H - 1, ["dirt", "dirt", "dirt", "dirt", "dirt", "dirt_1", "grass_dry"], 11)
	fill(0, 0, W - 1, 4, ["grass", "grass_1", "grass_dry"], 12)
	for y in H:
		grid[y][W - 4] = "shore_e"
		for x in range(W - 3, W):
			grid[y][x] = "river" if (x + y) % 2 == 0 else "river_1"
	fill(13, 10, 27, 16, ["dirt", "dirt", "dirt_1"], 13)
	var c := Vector2i(20, 12)
	_common(c)
	anchors["trail"] = px(19, 3)
	anchors["water"] = px(W - 5, 8)
	anchors["swim"] = px(W - 4, 15)
	anchors["spigot"] = px(10, 7)
	anchors["toilet"] = px(30, 4)
	anchors["store"] = px(4, 18)
	anchors["hang"] = px(28, 7)
	anchors["neighbor_a"] = px(4, 5)
	anchors["neighbor_b"] = px(32, 21)
	trees.append({"kind": "tree_round", "pos": px(28, 7)})
	var avoid := Rect2(px(12, 8), Vector2(17 * T, 11 * T))
	scatter("tree_round", 7, 1, 1, W - 6, H - 2, 21, avoid)
	scatter("tree_pine", 4, 1, 1, W - 6, H - 2, 22, avoid)


func _hollow() -> void:
	# slope: light at the top, dark at the bottom; flat gravel bench by the creek
	# Scattered, not a lattice. This used to pick the lighter duff on
	# (x * 7 + y * 3) % 5 == 0, which is a 45-degree sublattice of index 5: fine
	# as grain at 32 px, a diagonal stripe once the booking card's thumbnail
	# squeezes each tile into 8 px. Every other site scatters its ground with a
	# seeded fill(); this one now does too, at the same one-in-five density.
	var duff := RandomNumberGenerator.new()
	duff.seed = 43
	for y in H:
		var shade := 0 if y < 8 else (1 if y < 16 else 2)
		for x in W:
			grid[y][x] = ["duff", "duff_1", "duff_2"][shade] if duff.randi_range(0, 4) != 0 else ["duff", "duff", "duff_1"][shade]
	for y in H:
		grid[y][4] = "creek" if y % 2 == 0 else "creek_1"
		blocked[Vector2i(4, y)] = true
	fill(6, 12, 10, 13, ["gravel", "pad"], 31)
	flat_rect = Rect2(px(6, 12) - Vector2(16, 16), Vector2(5 * T, 2 * T))
	flood_rect = Rect2i(5, 11, 7, 4)
	var c := Vector2i(20, 11)
	_common(c)
	anchors["water"] = px(5, 9)
	anchors["flat"] = px(8, 12) + Vector2(0, 16)
	anchors["limb_tree"] = px(9, 10)
	anchors["hang"] = px(28, 6)
	anchors["wood"] = px(33, 17)
	anchors["entry"] = px(37, 21)
	anchors["hammock"] = px(30, 15)
	trees.append({"kind": "tree_pine", "pos": px(28, 6)})
	trees.append({"kind": "tree_pine", "pos": px(33, 17)})
	var avoid := Rect2(px(12, 7), Vector2(17 * T, 11 * T))
	scatter("tree_pine", 18, 6, 0, W - 1, H - 1, 41, avoid)
	scatter("tree_round", 4, 6, 0, W - 1, H - 1, 42, avoid)
	for i in 4:
		trees.append({"kind": "rock", "pos": px(11 + i * 6, 21) + Vector2(i * 5, 0)})


func _cedar() -> void:
	fill(0, 0, W - 1, H - 1, ["duff", "duff", "duff", "duff", "duff_1"], 51)
	# bedrock under the duff shows through in patches
	var r := RandomNumberGenerator.new()
	r.seed = 52
	for i in 44:
		var x := r.randi_range(1, W - 2)
		var y := r.randi_range(1, H - 4)
		grid[y][x] = "bedrock" if r.randf() < 0.6 else "bedrock_1"
		if r.randf() < 0.5:
			grid[y][mini(x + 1, W - 1)] = "bedrock_1"
	fill(14, 9, 26, 15, ["bedrock", "bedrock_1", "duff_1"], 53)
	for x in W:
		grid[H - 3][x] = "sand"
		grid[H - 2][x] = "shore_s"
		grid[H - 1][x] = "water"
	var c := Vector2i(20, 11)
	_common(c)
	anchors["trail"] = px(15, 3)
	anchors["water"] = px(5, 5)
	anchors["spigot"] = px(5, 5)
	anchors["swim"] = px(32, H - 3)
	anchors["store"] = px(5, 14)
	anchors["hang"] = px(29, 6)
	anchors["neighbor_a"] = px(35, 4)
	trees.append({"kind": "tree_cedar", "pos": px(29, 6)})
	var avoid := Rect2(px(12, 7), Vector2(17 * T, 12 * T))
	scatter("tree_cedar", 16, 0, 0, W - 1, H - 5, 61, avoid)
	scatter("tree_pine", 6, 0, 0, W - 1, H - 5, 62, avoid)
	for p in [px(12, 19), px(27, 19), px(31, 12)]:
		trees.append({"kind": "rock", "pos": p})


func _lakeshore() -> void:
	fill(0, 0, W - 1, H - 1, ["grass_dry", "grass_dry", "grass_dry", "grass_dry", "dirt_1", "gravel"], 71)
	fill(13, 8, 27, 18, ["pad", "gravel"], 72)
	fill(0, 9, 9, 17, ["pad", "gravel"], 73)
	fill(31, 9, 39, 17, ["pad", "gravel"], 74)
	for x in W:
		grid[H - 4][x] = "sand"
		grid[H - 3][x] = "sand"
		grid[H - 2][x] = "shore_s"
		grid[H - 1][x] = "water"
	var c := Vector2i(20, 11)
	_common(c)
	anchors["water"] = px(20, H - 3)
	anchors["swim"] = px(20, H - 3)
	anchors["spigot"] = px(28, 6)
	anchors["store"] = px(5, 3)
	anchors["trail"] = px(18, 3)
	anchors["neighbor_a"] = px(4, 13)
	anchors["neighbor_b"] = px(35, 13)
	anchors["generator_a"] = px(8, 16)
	anchors["generator_b"] = px(31, 16)
	anchors["hang"] = Vector2(-1, -1)  # no trees. none.
