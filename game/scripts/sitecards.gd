extends SceneTree
## Bakes the thumbnail the booking card shows for each site.
##   godot --headless --path game --script res://scripts/sitecards.gd
## Writes game/assets/ui/site_<id>.png (320x192 each) and re-imports them.
##
## It is a site map, not a screenshot: each of CampMap's 40x24 tiles becomes an
## 8x8 block in that tile's dominant colour, sampled straight out of
## terrain.png so the thumbnail can never drift from the tiles. Trees and rocks
## go on as marks, and the camp itself gets a tent, because where your site
## sits relative to the water is most of what the picture is for.

const S := 8            # px per tile in the thumbnail
const OUT := "res://assets/ui/site_%s.png"

var tile_color: Dictionary = {}   # name -> [dominant, second]
var ui: Node        # the autoloads are not resolvable by name from a --script run
var game: Node


func _initialize() -> void:
	await process_frame
	game = root.get_node("Game")
	ui = root.get_node("UI")
	_sample_tiles()
	for site in game.SITES:
		# the camp scene, not CampMap directly: naming the class here would
		# force CampMap.gd to compile against the Game autoload, which a
		# --script run has not registered yet
		game.seed_value = 7
		game.reset()
		game.site = site
		game.gear = ["tent_bud", "pad_foam", "bag_sum", "rations"]
		game.roll_weather()
		game.day = 1
		game.phase = "afternoon"
		var camp: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
		root.add_child(camp)
		current_scene = camp
		for i in 6:
			await process_frame
		var img := _paint(camp.map)
		var path: String = OUT % String(site["id"])
		img.save_png(ProjectSettings.globalize_path(path))
		print("[sitecards] %s  %dx%d" % [path, img.get_width(), img.get_height()])
		camp.queue_free()
		await process_frame
	quit(0)


func _sample_tiles() -> void:
	## The two most common colours of each 32x32 tile. Most common, not average:
	## averaging two palette colours gives a third that is in no ramp and looks
	## like mud. The second one is what the thumbnail speckles with, so an 8px
	## block keeps a little of the grain the 32px tile has.
	var meta: Dictionary = game._json("res://assets/tiles/terrain.json")
	var atlas: Image = (load("res://assets/tiles/terrain.png") as Texture2D).get_image()
	for name in meta["tiles"]:
		var c: Array = meta["tiles"][name]
		var x0 := int(c[0]) * 32
		var y0 := int(c[1]) * 32
		var tally := {}
		for y in 32:
			for x in 32:
				var k := atlas.get_pixel(x0 + x, y0 + y).to_html(false)
				tally[k] = int(tally.get(k, 0)) + 1
		var ranked := tally.keys()
		ranked.sort_custom(func(a, b): return int(tally[a]) > int(tally[b]))
		tile_color[name] = [Color.html(ranked[0]),
			Color.html(ranked[1] if ranked.size() > 1 else ranked[0])]


func _paint(m) -> Image:
	var img := Image.create_empty(int(m.W) * S, int(m.H) * S, false, Image.FORMAT_RGBA8)
	var grain := RandomNumberGenerator.new()
	for ty in int(m.H):
		for tx in int(m.W):
			var pair: Array = tile_color.get(m.grid[ty][tx], [ui.col("mud"), ui.col("mud")])
			img.fill_rect(Rect2i(tx * S, ty * S, S, S), pair[0])
			# a fixed seed per tile: the same site always bakes the same picture
			grain.seed = tx * 977 + ty * 5119
			for i in 9:
				img.set_pixel(tx * S + grain.randi_range(0, S - 1),
					ty * S + grain.randi_range(0, S - 1), pair[1])
	for t in m.trees:
		var p: Vector2 = t["pos"] / float(int(m.T)) * float(S)
		if String(t["kind"]) == "rock":
			_blob(img, p, 3, ui.col("stone"), ui.col("slate_dark"))
		else:
			_conifer(img, p)
	if m.anchors.has("camp"):
		_tent(img, m.anchors["camp"] / float(int(m.T)) * float(S))
	# a hairline frame so the thumbnail reads as a picture and not as the panel
	var edge: Color = ui.col("ash")
	for x in img.get_width():
		img.set_pixel(x, 0, edge)
		img.set_pixel(x, img.get_height() - 1, edge)
	for y in img.get_height():
		img.set_pixel(0, y, edge)
		img.set_pixel(img.get_width() - 1, y, edge)
	return img


func _px(img: Image, x: int, y: int, c: Color) -> void:
	if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
		img.set_pixel(x, y, c)


func _blob(img: Image, p: Vector2, r: int, fill: Color, edge: Color) -> void:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > r * r:
				continue
			var on_edge := dx * dx + dy * dy > (r - 1) * (r - 1)
			_px(img, int(p.x) + dx, int(p.y) + dy, edge if on_edge else fill)


func _conifer(img: Image, p: Vector2) -> void:
	var lit: Color = ui.col("pine_lit")
	var dark: Color = ui.col("slate_dark")
	var x := int(p.x)
	var y := int(p.y)
	for row in 4:
		for dx in range(-row, row + 1):
			_px(img, x + dx, y - 2 + row, lit if dx < 0 else ui.col("pine"))
	for dx in range(-4, 5):
		_px(img, x + dx, y + 2, dark)
	_px(img, x, y + 3, ui.col("bark"))


func _tent(img: Image, p: Vector2) -> void:
	## Where your site is. The one thing on the map the player is looking for,
	## so it gets an outline and sits on top of everything else.
	var x := int(p.x)
	var y := int(p.y)
	var ink: Color = ui.col("ink")
	for row in 7:
		for dx in range(-row, row + 1):
			_px(img, x + dx, y - 4 + row, ink)
	for row in 5:
		for dx in range(-row, row + 1):
			_px(img, x + dx, y - 3 + row, ui.col("sun") if dx < 0 else ui.col("ember"))
	_px(img, x, y - 3, ui.col("white"))
