extends Node2D
## Phase 3: the trip. Three days on a real-time compressed clock.
## The old cards are actions on props; every consequence is a sprite change
## plus a floating "+6 s'mores" tag. No paragraphs anywhere.

const PHASES := ["morning", "afternoon", "dusk", "night"]
## Where the gear sits, in pixels. Everything you can walk up to keeps about
## 45px from its neighbours, so the prompt at the bottom is never a coin toss.
## Offsets from the camp anchor:
const AT_TENT := Vector2(0, -48)
const AT_CANOPY_BAG := Vector2(64, -76)
const AT_CANOPY := Vector2(64, -60)
const AT_CANISTER := Vector2(90, 112)
## from the table anchor — the kitchen is a row along the table's south side:
const AT_FOOD := Vector2(-64, 8)
const AT_LANTERN := Vector2(14, 2)      # drawn lifted onto the tabletop
const AT_STOVE := Vector2(66, 8)
const AT_COOLER := Vector2(114, 8)
const AT_DOG := Vector2(-24, 62)
## from the fire anchor:
const AT_WOOD := Vector2(-40, -34)
const AT_CHAIRS := [Vector2(-42, 46), Vector2(0, 58), Vector2(42, 46)]
const STORE_DX := 44                           # camp-store goods, centre to centre
const STORE_DY := 50
const TAG_RANGE := 180.0                       # name tags show inside this
const BED_DX := 28                             # sleeping bags, centre to centre
const PROMPT_W := 520                          # bottom prompt and top banner
const PROMPT_CPL := (PROMPT_W - 12) / UI.CHAR_W  # characters per line inside them

var map: CampMap
var world: Node2D
var world_mod: CanvasModulate
var cam: Camera2D
var player: Actor
var kid: Actor                      # the guest in the "kid" role, or a stand-in
var grown: Actor                    # the guest in the "adult" role
var pup: Actor                      # the guest in the "dog" role
var absent: Actor                   # parked stand-in for an unfilled role
var KID := ""
var ADULT := ""
var DOG := ""
var KID_N := ""
var ADULT_N := ""
var DOG_N := ""
var bag_of: Dictionary = {}         # guest id -> sleeping-bag prop name
var party: Dictionary = {}
var props: Dictionary = {}          # name -> Node2D with .sheet
var interactables: Array = []       # {name, node, radius, prompt: Callable, act: Callable}
var mg: Minigame
var hud: CanvasLayer
var overlay: CanvasLayer
var night_rect: ColorRect
var rain_rects: Array = []
var stars_rect: TextureRect
var flash_rect: ColorRect
var banner_panel: PanelContainer
var banner_label: Label
var banner_t := 0.0
var prompt1: Label
var prompt2: Label
var faces: Array = []
var clock_label: Label
var phase_fill: ColorRect
var budget_label: Label
var weather_slot: HBoxContainer

# trip state
var phase_t := 0.0
var phase_len := 30.0
var time_scale := 1.0
var carrying := ""
var tent := "packed"
var tent_tier := 0
var tent_node: Node2D
var tent_pos := Vector2.ZERO
var stake_nodes: Array = []
var stake_quality := 1.0
var canopy_up := false
var fire := "cold"
var wood := 0
var gathered_wet := false
var water_today := false
var cooked_today := false
var smores_today := false
var swam_today := false
var store_stock: Array = []
var acts: Array = []                # this site's activity table
var act_done: Dictionary = {}       # id -> true, for once-a-trip things
var act_day: Dictionary = {}        # id -> the day it was last done
var act_running: Dictionary = {}
var act_count: Dictionary = {}      # guest id -> activities enjoyed today
var store_bought: Dictionary = {}
var ranger_today := false
var food_at := "table"
var dog_free := false
var night_beats: Array = []
var beat_i := 0
var sleeping := false
var wildlife: Array = []
var wild_map: Dictionary = {}       # key -> Actor, so timers hold a key not a node
var wild_seq := 0
var surprise_at := -1.0
var surprise_id := ""
var shade_tick := 0.0
var shade_hits := 0
var swarm: Node2D
var swarm_t := 0.0
var swarm_dmg: Dictionary = {}
var bug_tick := 0.0
var busy := false
var near: Dictionary = {}
var ai_t := 0.0
var last_mover: Actor
var raccoon_chased := 0
var departing := false
var stars_tonight := false
var tags_layer: Node2D
var dinner_kind := ""
var hiked_today := false
var fetch_today := false
var todo_panel: PanelContainer
var todo_box: VBoxContainer
var todo_open := false
var frame_count := 0
var name_tags: Array = []           # {node, tag, act?} small labels under things


func _ready() -> void:
	if Game.site.is_empty():
		Game.site = Game.SITES[0]
		Game.gear = ["tent_bud", "pad_foam", "bag_sum", "rations", "stove_can", "cookkit", "mallows", "firewood", "cooler"]
		Game.roll_weather()
	Game.mood_changed.connect(_on_mood)
	Game.banner.connect(_banner)
	_build_world()
	_build_hud()
	_arrive()


# ------------------------------------------------------------------ build

func _build_world() -> void:
	world = Node2D.new()
	world.y_sort_enabled = true
	add_child(world)
	map = CampMap.new()
	map.build(Game.site)
	map.z_index = -10
	world.add_child(map)
	world_mod = CanvasModulate.new()
	world_mod.color = Color.WHITE
	world.add_child(world_mod)
	tags_layer = Node2D.new()
	tags_layer.z_index = 50
	add_child(tags_layer)
	# props from the site
	var h: Dictionary = Game.site["hidden"]
	for t in map.trees:
		var kind: String = t["kind"]
		var n := _prop("tree_%d" % props.size(), kind, "a" if kind == "rock" else "idle", t["pos"])
		if kind != "rock":
			_interactable("tree_%d" % (props.size() - 1), n, 26, _tree_prompt, _tree_act.bind(n))
	if bool(h["fires"]):
		var fr := _prop("fire", "fire_ring", "cold", map.anchors["fire"])
		_interactable("fire", fr, 30, _fire_prompt, _fire_act)
	if Game.site["driveIn"]:
		_prop("table", "picnic_table", "idle", map.anchors["table"])
		_prop("car", "car", "idle", map.anchors["car"])
		_interactable("car", props["car"], 40, _store_prompt.bind("car"), _store_act.bind("car"))
	else:
		# backcountry: a flat rock as the table
		_prop("table", "rock", "a", map.anchors["table"])
	_interactable("table", props["table"], 34, _table_prompt, _table_act)
	if map.anchors.has("spigot"):
		var sp := _prop("spigot", "spigot", "idle", map.anchors["spigot"])
		_interactable("spigot", sp, 24, _water_prompt, _water_act)
		_marker("WATER", map.anchors["spigot"] + Vector2(0, -18))
	if map.anchors.has("toilet"):
		_prop("toilet", "vault_toilet", "idle", map.anchors["toilet"])
	if map.anchors.has("store") and bool(h["store"]):
		var st := _prop("store", "kiosk", "idle", map.anchors["store"])
		_marker("CAMP STORE", map.anchors["store"] + Vector2(0, -64))
		_stock_store(map.anchors["store"])
	if map.anchors.has("neighbor_a"):
		if String(Game.site["id"]) == "lakeshore":
			_prop("rv_a", "rv", "tv", map.anchors["neighbor_a"])
			_prop("rv_b", "rv", "tv", map.anchors["neighbor_b"])
			_prop("gen_a", "generator", "idle", map.anchors["generator_a"])
			_prop("gen_b", "generator", "idle", map.anchors["generator_b"])
		else:
			_prop("nb_tent", "tent2", "pitched", map.anchors["neighbor_a"])
			if map.anchors.has("neighbor_b"):
				_prop("nb_tent2", "tent3", "pitched", map.anchors["neighbor_b"])
	if map.anchors.has("limb_tree"):
		_prop("limb", "dead_limb", "hanging", map.anchors["limb_tree"])
	if map.anchors.has("water") and not map.anchors.has("spigot"):
		var wn := Node2D.new()
		wn.position = map.anchors["water"]
		world.add_child(wn)
		_interactable("water", wn, 34, _water_prompt, _water_act)
		_marker("WATER", map.anchors["water"] + Vector2(0, -6))
	if map.anchors.has("swim") and bool(h["swim"]):
		var sw := Node2D.new()
		sw.position = map.anchors["swim"]
		world.add_child(sw)
		_interactable("swim", sw, 46, _swim_prompt, _swim_act)
		_marker("SWIM", map.anchors["swim"] + Vector2(0, -8))
	# the trail out of camp: a signpost, and three routes off it
	var trail_pos: Vector2 = map.anchors.get("trail", map.anchors["camp"] + Vector2(-180, -140))
	map.anchors["trail"] = trail_pos
	_marker("TRAILHEAD", trail_pos)
	# gear on the ground at camp
	var c: Vector2 = map.anchors["camp"]
	tent_tier = Game.tag("shelter")
	if tent_tier > 0:
		tent_node = _prop("tent", "tent%d" % tent_tier, "packed", c + AT_TENT)
		_interactable("tent", tent_node, 30, _tent_prompt, _tent_act)
	if Game.has("canopy"):
		var cn := _prop("canopy", "canopy", "up", c + AT_CANOPY)
		sheet_of("canopy").visible = false
		var ci := _icon_prop("canopy_packed", "canopy", c + AT_CANOPY_BAG)
		_name_tag(ci, "CANOPY")
		_interactable("canopy_packed", ci, 22, _canopy_prompt, _canopy_act)
	if Game.has("cooler"):
		var co := _prop("cooler", "cooler", "closed", map.anchors["table"] + AT_COOLER)
		_interactable("cooler", co, 26, _cooler_prompt, _cooler_act)
		_name_tag(co, "COOLER")
	if Game.has("bearcan"):
		var bc := _prop("canister", "bear_canister", "idle", c + AT_CANISTER)
		_interactable("canister", bc, 24, _store_prompt.bind("canister"), _store_act.bind("canister"))
		_name_tag(bc, "BEAR CAN")
	if Game.has("hangkit") and map.anchors["hang"].x > 0:
		var hn := Node2D.new()
		hn.position = map.anchors["hang"]
		world.add_child(hn)
		_interactable("hangtree", hn, 40, _hang_prompt, _hang_act)
		var fh := _prop("food_hang", "food_hang", "sway", map.anchors["hang"])
		fh.visible = false
	if Game.stove_ok():
		_place_stove()
	if Game.has("firewood"):
		wood = 3
		_name_tag(_prop("woodpile", "wood_pile", "idle", map.anchors["fire"] + AT_WOOD), "WOOD")
	if Game.has("chairs"):
		for i in 3:
			_prop("chair%d" % i, "camp_chair", "idle", map.anchors["fire"] + AT_CHAIRS[i])
	if Game.has("hammock"):
		if map.trees.size() >= 2:
			_prop("hammock", "hammock", "empty", map.anchors["hammock"])
		else:
			_delay(3.0, func(): _banner("Hammock: needs two trees. There are no trees."))
	if Game.has("lantern"):
		# y-sorted just in front of the table, drawn lifted onto its top
		var ln := _prop("lantern", "lantern", "idle", map.anchors["table"] + AT_LANTERN)
		(ln.get_meta("sheet") as Node2D).position = Vector2(0, -20)
		_name_tag(ln, "LANTERN", -42)
	if Game.tag("food") > 0:
		var fb := _prop("food", "food_bag", "idle", map.anchors["table"] + AT_FOOD)
		_interactable("food", fb, 24, _food_prompt, _food_act)
		_name_tag(fb, "FOOD")
	for i in Game.PARTY.size():
		var sb := _prop("bag%d" % i, "sleeping_bag", ["a", "b", "c"][i % 3], c + AT_TENT + Vector2(i * BED_DX, 30))
		sb.visible = false
		bag_of[String(Game.PARTY[i]["id"])] = "bag%d" % i
	# and one for Patch, who sleeps like everybody else
	var pb := _prop("bag_you", "sleeping_bag", ["a", "b", "c"][Game.PARTY.size() % 3], c + AT_TENT + Vector2(Game.PARTY.size() * BED_DX, 30))
	pb.visible = false
	# actors
	var e: Vector2 = map.anchors["entry"]
	player = Actor.make("you", "you", float(Game.cfg("player_speed", 78)), map)
	player.position = e
	world.add_child(player)
	# the guests: whoever Patch talked into this one
	KID = Game.rid("kid")
	ADULT = Game.rid("adult")
	DOG = Game.rid("dog")
	KID_N = Game.rname("kid")
	ADULT_N = Game.rname("adult")
	DOG_N = Game.rname("dog")
	var offsets := [Vector2(-24, 8), Vector2(26, 6), Vector2(0, 20)]
	for i in Game.PARTY.size():
		var g: Dictionary = Game.PARTY[i]
		var a := Actor.make(String(g["sprite"]), String(g["id"]), float(g.get("speed", 70)), map)
		a.position = e + offsets[i % offsets.size()]
		a.sheet.modulate = Color.html(String(g.get("tint", "#ffffff")))
		if String(g["role"]) == "adult":
			a.idle_anim = "pockets"
		world.add_child(a)
		party[String(g["id"])] = a
	kid = _actor(KID)
	grown = _actor(ADULT)
	pup = _actor(DOG)
	if DOG != "":
		_interactable("dog", pup, 22, _dog_prompt, _dog_act)
	swarm_dmg = {}
	for id in party:
		swarm_dmg[id] = 0
	last_mover = player
	cam = Camera2D.new()
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = CampMap.W * CampMap.T
	cam.limit_bottom = CampMap.H * CampMap.T
	cam.position_smoothing_enabled = false
	player.add_child(cam)
	cam.make_current()
	mg = Minigame.new()
	add_child(mg)
	mg.done.connect(_on_minigame)
	_build_activities()


func _who() -> String:
	## A guest to hang a line of prose on: the kid if there is one, else the adult.
	return KID_N if KID_N != "" else ADULT_N


func _guest_near(p: Vector2, r: float = 60.0) -> bool:
	for who in party:
		if party[who].position.distance_to(p) < r:
			return true
	return false


func _nearest_guest(p: Vector2) -> Actor:
	var best: Actor = null
	var bd := 1e9
	for who in party:
		var d: float = party[who].position.distance_to(p)
		if d < bd:
			bd = d
			best = party[who]
	return best


func _actor(id: String) -> Actor:
	## The actor for a guest, or a parked stand-in when nobody fills that role.
	## The stand-in is what keeps every "kid.go(...)" in this file safe to call
	## on a trip with no kid: it is invisible, frozen, far off the map, and its
	## id is "", which Game.mood() ignores.
	if id != "" and party.has(id):
		return party[id]
	if absent == null:
		absent = Actor.make("juno", "", 1.0, map)
		absent.visible = false
		absent.frozen = true
		absent.position = Vector2(-9000, -9000)
		world.add_child(absent)
	return absent


func _prop(name: String, sheet: String, state: String, pos: Vector2) -> Node2D:
	var n := Node2D.new()
	n.position = pos
	n.set_meta("kind", sheet)
	var s := Sheet.make(sheet, state)
	n.add_child(s)
	n.set_meta("sheet", s)
	world.add_child(n)
	props[name] = n
	return n


func _icon_prop(name: String, icon: String, pos: Vector2) -> Node2D:
	var n := Node2D.new()
	n.position = pos
	var t := Sprite2D.new()
	t.texture = UI.icon_texture(icon)
	t.scale = Vector2(2, 2)
	t.offset = Vector2(0, -8)
	n.add_child(t)
	n.set_meta("sheet", t)
	world.add_child(n)
	props[name] = n
	return n


func _place_stove() -> void:
	var stv := _prop("stove", "stove_2b" if Game.has("stove_2b") else "stove_can", "idle", map.anchors["table"] + AT_STOVE)
	_interactable("stove", stv, 26, _cook_prompt.bind("stove"), _cook_act)
	_name_tag(stv, "STOVE")


func _stock_store(at: Vector2) -> void:
	## Goods laid out on a counter in front of the kiosk, one icon each, bought
	## the same way everything else in this game is: stand there and press E.
	## Always open — having groceries in the cooler is no reason to go hungry
	## when nobody packed a stove.
	var open_stock := []
	for item in Game.CAMPSTORE:
		if item.has("needs_role") and not Game.has_role(String(item["needs_role"])):
			continue
		if item.has("needs_gear") and not Game.has(String(item["needs_gear"])):
			continue
		open_stock.append(item)
	store_stock = open_stock
	# two ranks in front of the kiosk, a full stride apart in both directions
	# and each with its price under it, so you can walk between the goods and
	# always know which one the prompt is talking about
	var per_row := 5
	for i in open_stock.size():
		var item: Dictionary = open_stock[i]
		var row := i / per_row
		var col := i % per_row
		var in_row := mini(per_row, open_stock.size() - row * per_row)
		var x := at.x + 20 - (in_row - 1) * STORE_DX / 2.0 + col * STORE_DX
		x = clampf(x, 24.0, CampMap.W * CampMap.T - 24.0)
		var pos := Vector2(x, at.y + 66 + row * STORE_DY)
		var n := _icon_prop("cs_%d" % i, String(item["icon"]), pos)
		_interactable("cs_%d" % i, n, 20, _shop_prompt.bind(item), _shop_act.bind(item))
		_name_tag(n, Game.money(int(item["price"])))


func _marker(text: String, pos: Vector2) -> Node2D:
	## A signpost with a readable label, so the places worth walking to can be found.
	var n := Node2D.new()
	n.position = pos
	n.z_index = 20
	var post := ColorRect.new()
	post.color = UI.col("bark")
	post.position = Vector2(-1, -13)
	post.size = Vector2(2, 13)
	n.add_child(post)
	var w := int(UI.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	var bg := ColorRect.new()
	bg.color = UI.col("bark")
	bg.position = Vector2(-w / 2.0 - 3, -25)
	bg.size = Vector2(w + 6, 12)
	n.add_child(bg)
	var l := UI.label(text, "sun")
	l.position = Vector2(-w / 2.0, -24)
	n.add_child(l)
	world.add_child(n)
	return n


func _name_tag(node: Node2D, text: String, dy: float = 5.0, act: Dictionary = {}) -> void:
	## A small plate under (or over) something you can use, so the kitchen is
	## not a guessing game. Only shows when Patch is close, to keep the view clean;
	## an activity's plate only shows while that activity can actually be done.
	var w := int(UI.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	var holder := Node2D.new()
	holder.z_index = 19
	holder.position = Vector2(0, dy)
	var bg := ColorRect.new()
	bg.color = Color(UI.col("ink"), 0.75)
	bg.position = Vector2(-w / 2.0 - 2, 0)
	bg.size = Vector2(w + 4, 11)
	holder.add_child(bg)
	var l := UI.label(text, "paper")
	l.position = Vector2(-w / 2.0, 1)
	holder.add_child(l)
	holder.visible = false
	node.add_child(holder)
	name_tags.append({"node": node, "tag": holder, "act": act})


func _update_tags() -> void:
	for t in name_tags:
		var node: Node2D = t["node"]
		if not is_instance_valid(node):
			continue
		var show: bool = node.position.distance_to(player.position) < TAG_RANGE
		if show and not t["act"].is_empty():
			show = _act_ok(t["act"]) == ""
		t["tag"].visible = show


func sheet_of(name: String) -> Sheet:
	return props[name].get_meta("sheet") as Sheet


func set_state(name: String, state: String) -> void:
	if props.has(name):
		var s: Sheet = props[name].get_meta("sheet")
		s.play(state, true)


func _interactable(name: String, node: Node2D, radius: float, prompt: Callable, act: Callable) -> void:
	interactables.append({"name": name, "node": node, "radius": radius, "prompt": prompt, "act": act})


func _pace(sec: float) -> float:
	## Daytime got longer; the scripted beats inside it spread out to match,
	## so an afternoon's events don't all land in its first half-minute.
	return sec * float(Game.cfg("day_stretch", 1.0))


func _delay(sec: float, cb: Callable) -> void:
	get_tree().create_timer(sec).timeout.connect(cb)


# ------------------------------------------------------------------ hud

func _build_hud() -> void:
	overlay = CanvasLayer.new()
	overlay.layer = 5
	add_child(overlay)
	for i in 2:
		var r := TextureRect.new()
		r.texture = load("res://assets/sprites/rain_%d.png" % i)
		r.stretch_mode = TextureRect.STRETCH_TILE
		r.set_anchors_preset(Control.PRESET_FULL_RECT)
		r.visible = false
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_child(r)
		rain_rects.append(r)
	stars_rect = TextureRect.new()
	stars_rect.texture = load("res://assets/sprites/stars.png")
	stars_rect.stretch_mode = TextureRect.STRETCH_TILE
	stars_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	stars_rect.visible = false
	stars_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(stars_rect)
	night_rect = ColorRect.new()
	night_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	night_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	night_rect.material = ShaderMaterial.new()
	night_rect.material.shader = load("res://shaders/night.gdshader")
	night_rect.material.set_shader_parameter("tint", UI.col("night"))
	overlay.add_child(night_rect)
	flash_rect = ColorRect.new()
	flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash_rect.color = Color(1, 1, 1, 0)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(flash_rect)

	hud = CanvasLayer.new()
	hud.layer = 10
	add_child(hud)
	# face strip
	var strip := UI.panel("panel_dark")
	strip.position = Vector2(4, 4)
	hud.add_child(strip)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	strip.add_child(hb)
	for p in Game.PARTY:
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		var port := UI.portrait(p["portrait"], 2)
		port.modulate = Color.html(String(p.get("tint", "#ffffff")))
		box.add_child(port)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 0)
		vb.custom_minimum_size = Vector2(62, 0)
		vb.add_child(UI.label(p["name"], "sun"))
		var word := UI.label("", "paper")
		vb.add_child(word)
		box.add_child(vb)
		hb.add_child(box)
		faces.append({"id": p["id"], "port": port, "word": word})
	# clock
	var clock := UI.panel("panel_dark")
	# pinned to the top-right corner and grows leftwards, so a long phase name
	# plus a weather icon can never push it off the screen
	clock.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	clock.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	clock.offset_right = -4
	clock.offset_left = -4
	clock.offset_top = 4
	hud.add_child(clock)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 2)
	clock.add_child(cv)
	weather_slot = HBoxContainer.new()
	weather_slot.add_theme_constant_override("separation", 4)
	clock_label = UI.label("", "sun")
	weather_slot.add_child(clock_label)
	cv.add_child(weather_slot)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(120, 4)
	var bg := ColorRect.new()
	bg.color = UI.col("slate_dark")
	bg.size = Vector2(120, 4)
	bar.add_child(bg)
	phase_fill = ColorRect.new()
	phase_fill.color = UI.col("sun")
	phase_fill.size = Vector2(0, 4)
	bar.add_child(phase_fill)
	cv.add_child(bar)
	budget_label = UI.label("", "spring")
	cv.add_child(budget_label)
	# prompt
	var pp := UI.panel("panel")
	pp.position = Vector2((UI.W - PROMPT_W) / 2, UI.H - 34)
	pp.size = Vector2(PROMPT_W, 30)
	pp.clip_contents = true
	hud.add_child(pp)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 0)
	pp.add_child(pv)
	prompt1 = UI.label("", "ink")
	prompt2 = UI.label("", "bark")
	pv.add_child(prompt1)
	pv.add_child(prompt2)
	# banner
	banner_panel = UI.panel("panel_dark")
	banner_panel.position = Vector2((UI.W - PROMPT_W) / 2, 52)
	banner_panel.size = Vector2(PROMPT_W, 26)
	banner_panel.visible = false
	hud.add_child(banner_panel)
	banner_label = UI.label("", "sun", true)
	banner_label.custom_minimum_size = Vector2(PROMPT_W - 12, 0)
	banner_panel.add_child(banner_label)
	# TODAY panel: everything that can be done right now, and where
	todo_panel = UI.panel("panel_dark")
	todo_panel.position = Vector2((UI.W - 420) / 2, 84)
	todo_panel.custom_minimum_size = Vector2(420, 0)
	todo_panel.visible = false
	hud.add_child(todo_panel)
	todo_box = VBoxContainer.new()
	todo_box.add_theme_constant_override("separation", 2)
	todo_panel.add_child(todo_box)
	_refresh_faces()


func _refresh_faces() -> void:
	for f in faces:
		var m := int(Game.moods[f["id"]])
		var at: AtlasTexture = f["port"].texture
		at.region = Rect2(Game.mood_face_index(m) * 32, 0, 32, 32)
		f["word"].text = Game.mood_word(m)
		f["word"].add_theme_color_override("font_color", UI.col("spring" if m >= 65 else ("sun" if m >= 45 else "rose")))
	budget_label.text = Game.money(Game.budget) + " left"


func _banner(text: String) -> void:
	banner_label.text = UI.fit_two_lines(text, PROMPT_CPL)
	banner_panel.visible = true
	banner_t = 4.5


func _prompt(a: String, b: String = "") -> void:
	prompt1.text = UI.fit_px(a, PROMPT_W - 12)
	prompt2.text = UI.fit_px(b, PROMPT_W - 12)


# ------------------------------------------------------------------ mood tags + screenshots

func _on_mood(who: String, delta: int, why: String) -> void:
	_refresh_faces()
	var a: Actor = party.get(who)
	if a == null:
		return
	var tag := Label.new()
	tag.text = ("+%d " % delta if delta > 0 else "%d " % delta) + UI.fit_two_lines(why, 48)
	tag.add_theme_color_override("font_color", UI.col("spring" if delta > 0 else "rose"))
	tag.add_theme_color_override("font_outline_color", UI.col("ink"))
	tag.add_theme_constant_override("outline_size", 2)
	tag.position = a.position + Vector2(-tag.text.length() * 3, -54)
	# keep the whole line on screen: a guest standing at the map's edge still
	# gets a readable tag, and none start underneath the HUD
	var view := Rect2(cam.get_screen_center_position() - Vector2(UI.W, UI.H) / 2.0, Vector2(UI.W, UI.H))
	if view.has_point(a.position):
		var tw_px := tag.text.length() * UI.CHAR_W
		tag.position.x = clampf(tag.position.x, view.position.x + 4, maxf(view.position.x + 4, view.end.x - tw_px - 4))
		tag.position.y = clampf(tag.position.y, view.position.y + 84, view.end.y - 60)
	tags_layer.add_child(tag)
	var tw := create_tween()
	tw.tween_property(tag, "position:y", tag.position.y - 22, 2.4)
	tw.parallel().tween_property(tag, "modulate:a", 0.0, 2.4).set_delay(1.2)
	tw.tween_callback(tag.queue_free)
	if abs(delta) >= int(Game.cfg("big_tag", 6)):
		_capture(who, delta, why)


func _capture(who: String, delta: int, why: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	Game.shots.append({"img": img, "who": who, "delta": delta, "why": why, "day": Game.day, "phase": Game.phase})


# ------------------------------------------------------------------ phases

func _arrive() -> void:
	Game.day = 1
	var h: Dictionary = Game.site["hidden"]
	if not Game.site["driveIn"]:
		_banner("Four miles in, mostly up. %s asked how much farther eleven times." % _who())
		Game.mood(KID, -5, "still a long hike, but with snacks")
		Game.mood(ADULT, -3, "long hike, slower")
		Game.mood(DOG, 4, "a walk is a walk")
	else:
		_banner("You pull in around two. %s" % ("A gravel pad and an RV eight feet away." if Game.site["id"] == "lakeshore" else "Packed dirt, a table, a fire ring."))
	if not Game.has("dogline") and Game.site["driveIn"]:
		_delay(6.0, func(): Game.mood(DOG, -3, "tied to the picnic table"))
	if Game.tag("food") == 0:
		_delay(12.0, func(): _banner("Nobody packed food. There are some bars in the glove box."))
	_delay(5.0, func(): _banner("TAB lists what there is to do here, and where. E does whatever the line at the bottom says."))
	_start_phase("afternoon")


func _start_phase(p: String) -> void:
	Game.phase = p
	phase_t = 0.0
	phase_len = float(Game.cfg("phase_seconds")[p])
	time_scale = 1.0
	_wake()
	sleeping = false
	player.frozen = false
	player.visible = true
	for c in weather_slot.get_children():
		if c != clock_label:
			c.queue_free()
	weather_slot.add_child(UI.weather_icon(Game.today()))
	match p:
		"morning":
			_morning()
		"afternoon":
			_afternoon()
		"dusk":
			_dusk()
		"night":
			_night()
	_assign_spots()


func _end_phase() -> void:
	match Game.phase:
		"afternoon":
			if surprise_id != "" and surprise_at >= 0:
				surprise_at = -1
			_start_phase("dusk")
		"dusk":
			_dinner_fallback()
			_clear_swarm()
			_start_phase("night")
		"night":
			_finish_night()
			Game.day += 1
			if Game.day >= 4:
				_depart()
				return
			_start_phase("morning")
		"morning":
			_start_phase("afternoon")


func _process(delta: float) -> void:
	frame_count += 1
	if banner_t > 0:
		banner_t -= delta
		if banner_t <= 0:
			banner_panel.visible = false
	clock_label.text = "DAY %d · %s" % [Game.day, Game.phase.to_upper()]
	if departing:
		return
	if not (busy or mg.active):
		phase_t += delta * time_scale
	_update_light()
	_ai(delta)
	_tick_phase(delta)
	phase_fill.size.x = clampf(phase_t / phase_len, 0, 1) * 120
	_update_near()
	if phase_t >= phase_len and not busy and not mg.active:
		_end_phase()


func _physics_process(delta: float) -> void:
	if busy or mg.active or sleeping or departing:
		return
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if v.length() > 0:
		last_mover = player
	player.step(delta, v)


# ------------------------------------------------------------------ light + weather

func _update_light() -> void:
	var d := 0.0
	var f := clampf(phase_t / phase_len, 0, 1)
	match Game.phase:
		"morning":
			d = 0.25 * (1.0 - minf(f * 3.0, 1.0))
		"afternoon":
			d = 0.0
		"dusk":
			d = 0.15 + 0.45 * f
		"night":
			d = 0.75 + 0.15 * minf(f * 2.0, 1.0)
	var raining := Game.raining() and Game.phase != "night"
	var storm := Game.today() == "storm"
	world_mod.color = Color(0.72, 0.76, 0.86) if raining else (Color(1, 0.98, 0.9) if Game.phase == "dusk" else Color.WHITE)
	for i in 2:
		rain_rects[i].visible = Game.raining() and ((frame_count / 6) % 2 == i)
	night_rect.material.set_shader_parameter("darkness", d)
	var lights := PackedVector4Array()
	var ct := get_viewport().get_canvas_transform()
	if fire == "lit":
		lights.append(_light(ct, props["fire"].position, 110, 1.0))
	if Game.has("lantern") and Game.phase in ["dusk", "night"]:
		lights.append(_light(ct, props["lantern"].position, 70, 0.9))
	if Game.tag("light") > 0 and Game.phase == "night" and not sleeping:
		lights.append(_light(ct, player.position, 46, 0.8))
	if props.has("rv_a"):
		lights.append(_light(ct, props["rv_a"].position + Vector2(-30, -30), 40, 0.6))
	if stars_tonight and Game.phase == "night":
		lights.append(_light(ct, props["table"].position, 60, 0.3))
	while lights.size() < 6:
		lights.append(Vector4(0, 0, 0, 0))
	night_rect.material.set_shader_parameter("lights", lights)
	night_rect.material.set_shader_parameter("light_count", 6)
	stars_rect.visible = Game.phase == "night" and Game.today() == "sun"
	stars_rect.modulate.a = 0.7 if stars_tonight else 0.35
	if storm and Game.phase in ["afternoon", "dusk", "night"] and Game.rng.randf() < 0.004:
		_flash()


func _light(ct: Transform2D, wp: Vector2, r: float, s: float) -> Vector4:
	var sp := ct * wp
	return Vector4(sp.x, sp.y, r, s)


func _flash() -> void:
	flash_rect.color = Color(1, 1, 1, 0.8)
	var tw := create_tween()
	tw.tween_property(flash_rect, "color:a", 0.0, 0.35)


# ------------------------------------------------------------------ per-phase setup

func _morning() -> void:
	fire = "cold"
	set_state("fire", "cold")
	for w in wildlife:
		if is_instance_valid(w):
			w.queue_free()
	wildlife.clear()
	wild_map.clear()
	stars_tonight = false
	for i in Game.PARTY.size():
		props["bag%d" % i].visible = false
	props["bag_you"].visible = false
	water_today = false
	cooked_today = false
	smores_today = false
	swam_today = false
	hiked_today = false
	fetch_today = false
	ranger_today = false
	shade_hits = 0
	act_count = {}
	surprise_id = ""
	food_at = "table" if food_at in ["tent", "carried"] else food_at
	var h: Dictionary = Game.site["hidden"]
	if Game.has("jugs"):
		water_today = true
	# flood
	if Game.flags.get("campedFlat", false) and Game.weather[Game.day - 2] in ["rain", "storm"] and not Game.flags.get("flooded", false):
		_banner("Four a.m.: the floor is moving. The creek is over its bank.")
		var fr := map.flood_rect
		for y in range(fr.position.y, fr.end.y):
			for x in range(fr.position.x, fr.end.x):
				map.set_tile(x, y, "flooded")
		Game.flags["flooded"] = true
		Game.flags["campedFlat"] = false
		Game.flags["campedSlope"] = true
		Game.flags["wetGear"] = true
		tent = "wet"
		set_state("tent", "wet")
		tent_node.position += Vector2(260, -60)
		tent_pos = tent_node.position
		Game.mood(ADULT, -10, "moved camp at 4am in a flood")
		Game.mood(KID, -8, "woken up at 4am, wet")
		Game.mood(DOG, -4, "confused, wet")
	if Game.flags.get("lostFood", false) and not Game.flags.get("lostFoodMorning", false):
		Game.flags["lostFoodMorning"] = true
		_banner("Morning. The food is gone. %s" % ("Something large dragged the bag forty feet." if Game.flags.get("lostBy") == "bear" else "Wrappers everywhere. Tiny handprints on the cooler."))
		Game.mood(ADULT, -8, "breakfast is regret")
		Game.mood(KID, -6, "no breakfast")
		Game.mood(DOG, -8 if Game.has("dogfood") else -2, "his food was in the bag" if Game.has("dogfood") else "no breakfast, but he had none anyway")
		food_at = "gone"
		if props.has("food"):
			props["food"].visible = false
	if Game.flags.get("wetGear", false) and not Game.flags.get("dryDone_%d" % Game.day, false):
		Game.flags["dryDone_%d" % Game.day] = true
		if Game.today() == "sun":
			_delay(4.0, func():
				Game.mood(ADULT, 4, "dry bags by noon")
				Game.mood(KID, -2, "a morning of hanging things")
				Game.flags["wetGear"] = false
				if tent == "wet":
					tent = "pitched"
					set_state("tent", "pitched"))
		else:
			_delay(4.0, func():
				Game.mood(ADULT, -4, "still damp at noon")
				Game.mood(KID, -3, "a morning of hanging wet things"))
	if Game.day == 3 and bool(h["showers"]):
		_delay(8.0, func():
			_banner("The bathhouse has hot showers. Coin-operated. A line.")
			Game.mood(ADULT, 7, "a hot shower")
			Game.mood(KID, -2, "made to shower on vacation"))
	if Game.day == 3 and Game.stove_ok() and Game.tag("food") >= 3 and not Game.flags.get("lostFood", false):
		_delay(_pace(14.0), func():
			_banner("The two-burner is going. The smell of bacon reaches the next loop.")
			Game.mood(ADULT, 6, "bacon, pancakes, real coffee")
			Game.mood(KID, 6, "pancakes")
			Game.mood(DOG, 5, "bacon ends"))
	if Game.day == 3:
		_delay(2.0, func(): _banner("Last full day."))


func _afternoon() -> void:
	var h: Dictionary = Game.site["hidden"]
	var wx := Game.today()
	if wx in ["rain", "storm"]:
		_delay(2.0, func(): _banner("Rain from lunch on. Steady." if wx == "rain" else "The lake goes from blue to pewter in ten minutes."))
		var rg := Game.tag("raingear")
		_delay(_pace(12.0), func():
			if rg >= 2:
				Game.mood(KID, -3, "wet hike, but dry inside the jacket")
				Game.mood(ADULT, -2, "dry inside the jacket")
			elif rg == 1:
				Game.mood(KID, -7, "the ponchos lasted forty minutes")
				Game.mood(ADULT, -6, "the ponchos lasted forty minutes")
				Game.flags["wetGear"] = true
			else:
				Game.mood(KID, -11, "wet, cold, furious")
				Game.mood(ADULT, -9, "soaked to the skin")
				Game.flags["wetGear"] = true
			Game.mood(DOG, 6, "a wet walk is still a walk"))
		_delay(_pace(26.0), func():
			if Game.has("cards"):
				Game.mood(KID, 5, "six rounds of Uno, won four")
				Game.mood(ADULT, 2, "cards, dry")
			else:
				Game.mood(KID, -10, "a day in a tent with nothing to do")
				Game.mood(ADULT, -6, "a day in a tent listening to a bored child")
			Game.mood(DOG, -5, "kept in a tent"))
		if wx == "storm":
			_delay(_pace(30.0), _storm)
	else:
		if bool(h["swim"]) and not swam_today and Game.day == 1:
			_delay(6.0, _swim)   # day one shows you the water exists; after that it's your call
		elif Game.day > 1:
			_delay(_pace(16.0), _bored)
		if String(h["shade"]) == "none" and wx == "sun":
			shade_tick = 0.0
		if Game.site["id"] == "millers" and wx == "sun" and not Game.flags.get("vaultDone", false):
			Game.flags["vaultDone"] = true
			_delay(_pace(30.0), func():
				_banner("The breeze shifts. The site is downwind of the vault toilet.")
				Game.mood(ADULT, -5, "the smell")
				Game.mood(KID, 3, "more river"))
		if Game.day > 1 and Game.tag("comfort") < 2:
			_delay(_pace(20.0), func(): Game.mood(ADULT, -3, "nowhere to sit but the table"))
		elif Game.day > 1:
			_delay(_pace(20.0), func(): Game.mood(ADULT, 3, "a chair, unfolded"))
	# surprises: one roll per afternoon
	surprise_id = ""
	if Game.rng.randf() < float(Game.cfg("surprise_chance", 0.3)):
		var pool := _surprise_pool()
		if pool.size() > 0:
			surprise_id = pool[Game.rng.randi_range(0, pool.size() - 1)]
			surprise_at = _pace(Game.rng.randf_range(12.0, 30.0))


func _dusk() -> void:
	var h: Dictionary = Game.site["hidden"]
	var bugs := String(h["bugs"])
	if bugs.begins_with("high") or (bugs.begins_with("moderate") and Game.day == 2):
		_delay(3.0, _spawn_swarm)
	if not cooked_today:
		_delay(1.5, func(): _banner("Dusk. Dinner: %s." % _dinner_where()))
	if Game.tag("food") > 0 and food_at == "table" and not Game.flags.get("lostFood", false):
		_delay(9.0, func(): _banner("The food needs to go somewhere before bed. %s" % ("This is bear country." if Game.wildlife_has("bear") else "The raccoons here have hands.")))
	if surprise_id == "neighbors":
		_delay(_pace(14.0), _do_surprise)
	if Game.day == 3 and fire == "lit":
		_delay(_pace(20.0), func():
			Game.mood(KID, 5, "a fire and a story")
			Game.mood(ADULT, 6, "a fire, a chair, a beer")
			Game.mood(DOG, 4, "asleep by the fire"))


func _night() -> void:
	_clear_swarm()
	if carrying == "food":
		_drop_food("table")
	var store := food_at
	if store in ["gone", "carried"] or Game.tag("food") == 0:
		store = "none"
	if not (tent == "pitched" or tent == "wet"):
		store = "none" if store == "tent" else store
	night_beats = Game.resolve_night(store, stake_quality, tent in ["pitched", "wet"])
	beat_i = 0
	raccoon_chased = 0
	# beds
	var base: Vector2 = tent_node.position if tent_node else map.anchors["camp"]
	# one row of bags under the tent, Patch's on the end, centred on the tent
	var beds := Game.PARTY.size() + 1
	for i in beds:
		var b: Node2D = props["bag_you"] if i == beds - 1 else props["bag%d" % i]
		b.position = base + Vector2((i - (beds - 1) / 2.0) * BED_DX, 42)
		b.visible = true
	_to_bed()
	if surprise_id == "stars" or (Game.day == 3 and Game.today() == "sun" and fire != "lit" and String(h_neighbors()).find("very close") < 0):
		stars_tonight = true
		_delay(6.0, _stars_night)
	_delay(2.0, func(): _banner("Night %d. %s Low around %d°F." % [Game.day, "Raining, and going to keep raining." if Game.raining() else ("Clear and still." if Game.today() == "sun" else "Overcast, dry."), int(Game.site["hidden"]["lowTemp"])]))


func _to_bed() -> void:
	for who in party:
		var a: Actor = party[who]
		a.frozen = false
		var anim := "sit" if String(Game.guest(who)["role"]) == "dog" else "sleep"
		a.go(props[bag_of[who]].position, _freeze_as.bind(a, anim))


func _freeze_as(a: Actor, anim: String) -> void:
	a.play(anim)
	a.frozen = true


func _unfreeze(a: Actor) -> void:
	a.frozen = false
	a.idle()


func h_neighbors() -> String:
	return String(Game.site["hidden"]["neighbors"])


func _finish_night() -> void:
	# anything that didn't get to play, plays now
	while beat_i < night_beats.size():
		var b: Dictionary = night_beats[beat_i]
		beat_i += 1
		if String(b["cue"]).find(":") > 0:
			for fx in b["fx"]:
				Game.mood(fx[0], int(fx[1]), fx[2])
		else:
			_apply_beat(b)
	_prune_wildlife()
	for a in wildlife:
		if a.get_meta("state", "done") != "done":
			_resolve_beat(a, false)
	player.visible = true
	for who in party:
		party[who].frozen = false
	sleeping = false
	time_scale = 1.0


func _depart() -> void:
	departing = true
	Game.phase = "morning"
	_banner("Last morning. Everything back in the car, somehow.")
	for who in party:
		party[who].frozen = false
	_delay(4.0, func(): Game.goto("scrapbook"))


# ------------------------------------------------------------------ phase ticks

func _tick_phase(delta: float) -> void:
	var h: Dictionary = Game.site["hidden"]
	match Game.phase:
		"afternoon":
			if surprise_id != "" and surprise_id != "neighbors" and surprise_id != "stars" and surprise_at >= 0 and phase_t >= surprise_at:
				surprise_at = -1
				_do_surprise()
			if String(h["shade"]) == "none" and Game.today() == "sun":
				shade_tick += delta
				if shade_tick > _pace(14.0) and shade_hits < 3:
					shade_tick = 0.0
					shade_hits += 1
					if canopy_up:
						if shade_hits == 1:
							Game.mood(ADULT, 8, "shade, at last")
							Game.mood(DOG, 5, "shade")
							Game.mood(KID, 2, "shade, briefly, then back to the beach")
						shade_hits = 3
					else:
						Game.mood(ADULT, -3 if shade_hits < 3 else -4, "full sun, no shade")
						Game.mood(KID, -1, "sunburned")
						Game.mood(DOG, -3 if shade_hits < 3 else -2, "panting under the picnic table")
		"dusk":
			_tick_swarm(delta)
		"night":
			while beat_i < night_beats.size() and phase_t >= float(night_beats[beat_i]["at"]):
				_apply_beat(night_beats[beat_i])
				beat_i += 1
			_tick_wildlife(delta)


# ------------------------------------------------------------------ companions

func _assign_spots() -> void:
	ai_t = 0.0


func _ai(delta: float) -> void:
	ai_t -= delta
	if ai_t > 0:
		return
	ai_t = 2.5
	if Game.phase == "night":
		return
	# the kid
	if not kid.moving and not kid.frozen:
		if fire == "lit" and _smores_available():
			kid.go(props["fire"].position + Vector2(-22, 12), func(): kid.face(props["fire"].position))
		elif swam_today and Game.phase == "afternoon" and map.anchors.has("swim"):
			pass
		elif props.has("hammock") and Game.phase == "afternoon" and Game.rng.randf() < 0.4:
			kid.go(props["hammock"].position + Vector2(0, 14))
		elif Game.rng.randf() < 0.5:
			kid.go(map.anchors["camp"] + Vector2(Game.rng.randf_range(-90, 90), Game.rng.randf_range(10, 80)))
	# the adult
	if not grown.moving and not grown.frozen:
		if props.has("chair0"):
			var cp: Vector2 = props["chair0"].position + Vector2(0, 2)
			if grown.position.distance_to(cp) > 6:
				grown.go(cp, func(): grown.play("sit"))
		elif Game.rng.randf() < 0.3:
			grown.go(props["table"].position + Vector2(Game.rng.randf_range(-30, 30), -46), func(): grown.play("pockets"))
	# the dog
	if not pup.moving and not pup.frozen:
		if dog_free or Game.has("dogline"):
			var tgt: Vector2 = last_mover.position if dog_free else map.anchors["camp"]
			var rad := 999.0 if dog_free else 80.0
			var goal := tgt + Vector2(Game.rng.randf_range(-26, 26), Game.rng.randf_range(-20, 20))
			if goal.distance_to(map.anchors["camp"]) > rad:
				goal = map.anchors["camp"] + (goal - map.anchors["camp"]).normalized() * rad
			if pup.position.distance_to(goal) > 18:
				pup.walk_prefix = "run_" if dog_free else "walk_"
				pup.go(goal, func(): pup.play("sit") if Game.rng.randf() < 0.5 else pup.idle())
		else:
			var tp: Vector2 = props["table"].position + AT_DOG
			if pup.position.distance_to(tp) > 20:
				pup.go(tp, func(): pup.play("sit"))
			elif Game.rng.randf() < 0.2:
				pup.play("dig")


func _swim(player_led: bool = false) -> void:
	if swam_today or Game.raining():
		return
	swam_today = true
	var sw: Vector2 = map.anchors["swim"]
	if player_led:
		_banner("You go in first. It is colder than anyone is willing to say out loud.")
		Game.mood(ADULT, 5, "went in because you did")
	else:
		var finder := DOG_N if DOG_N != "" else _who()
		_banner(("The beach is fifty feet away and %s is already in it." % _who()) if Game.site["id"] == "lakeshore" else ("%s has located the water without assistance." % finder))
	kid.go(sw + Vector2(-14, -8), func():
		kid.play("cheer")
		kid.frozen = true
		Game.mood(KID, 16 if Game.has("swimkit") else 8, "swimming with goggles and water shoes" if Game.has("swimkit") else "swimming in shorts and sneakers, complaining about rocks")
		_delay(18.0, _unfreeze.bind(kid)))
	pup.frozen = false
	pup.walk_prefix = "run_"
	pup.go(sw + Vector2(16, 0), func():
		pup.play("shake")
		pup.frozen = true
		Game.mood(DOG, 12 if Game.has("dogtoy") else 8, "the floating toy, thrown 40 times" if Game.has("dogtoy") else "in the water, out of the water, in the water")
		_delay(18.0, _unfreeze.bind(pup)))
	_delay(8.0, func():
		if String(Game.site["hidden"]["shade"]) == "none":
			Game.mood(ADULT, -2, "full sun on the beach")
		else:
			Game.mood(ADULT, 4, "sat in the shade, feet in the water"))


func _bored() -> void:
	if Game.phase != "afternoon":
		return
	var idler := _actor(KID if KID != "" else ADULT)
	if props.has("hammock"):
		idler.go(props["hammock"].position + Vector2(0, 16), func():
			set_state("hammock", "occupied")
			idler.visible = false
			Game.mood(KID, 7, "hammock, 40 minutes of it")
			_delay(10.0, func():
				idler.visible = true
				set_state("hammock", "empty")
				Game.mood(ADULT, 6, "hammock, 20 stolen minutes")
				Game.mood(DOG, 2, "tried to get in the hammock")))
	elif Game.has("cards"):
		Game.mood(KID, 5, "won at cards")
		Game.mood(ADULT, 2, "lost at cards, gracefully")
	else:
		_banner("%s has announced boredom twice." % _who())
		Game.mood(KID, -6, "bored")
		_delay(6.0, func():
			var sal := _prop("salamander", "salamander", "idle", kid.position + Vector2(18, 6))
			Game.mood(KID, 1, "walked, found a salamander")
			Game.mood(DOG, 6, "walked, smelled things"))


func _storm() -> void:
	if Game.phase != "afternoon":
		return
	_banner("Wind first, then rain that comes sideways.%s" % (" The canopy becomes a kite." if canopy_up else ""))
	_flash()
	if canopy_up:
		canopy_up = false
		var tree := _nearest_tree(props["canopy"].position)
		props["canopy"].position = tree + Vector2(0, 6)
		set_state("canopy", "in_tree")
		Game.flags["canopyGone"] = true
	var ok := Game.tag("shelter") >= 3 or (Game.tag("shelter") >= 2 and stake_quality >= 0.5)
	if tent in ["pitched", "wet"]:
		if ok:
			Game.mood(KID, 5, "held a tent down in a storm, enormously proud")
		else:
			tent = "wet_collapsed"
			set_state("tent", "wet_collapsed")
			Game.mood(ADULT, -9, "watched the tent collapse")
			Game.mood(KID, -6, "the tent leaked on him specifically")
			Game.flags["wetGear"] = true
	Game.mood(DOG, -8, "thunder, in a car" if Game.site["driveIn"] else "thunder, in a tent")


func _nearest_tree(p: Vector2) -> Vector2:
	var best := p + Vector2(60, -40)
	var bd := 1e9
	for t in map.trees:
		if t["kind"] == "rock":
			continue
		var d: float = t["pos"].distance_to(p)
		if d < bd:
			bd = d
			best = t["pos"]
	return best


# ------------------------------------------------------------------ interaction

func _update_near() -> void:
	_update_tags()
	if busy or mg.active or sleeping or departing:
		return
	var best := {}
	var bd := 1e9
	for it in interactables:
		var node: Node2D = it["node"]
		if not is_instance_valid(node) or not node.visible:
			continue
		var d: float = node.position.distance_to(player.position)
		if d < it["radius"] and d < bd:
			var pr: Array = it["prompt"].call()
			if pr.size() > 0:
				bd = d
				best = it
				best["lines"] = pr
	if swarm and swarm.position.distance_to(player.position) < 30 and Game.has("bugkit"):
		best = {"name": "swarm", "lines": ["E: spray the mosquitoes", ""], "act": _spray}
	if best.is_empty() and carrying != "":
		best = _ground_option()
	near = best
	if best.is_empty():
		_prompt(_idle_hint(), "")
	else:
		_prompt(best["lines"][0], best["lines"][1] if best["lines"].size() > 1 else "")


func _idle_hint() -> String:
	match Game.phase:
		"afternoon":
			if tent == "packed" and tent_node:
				return "the tent is still packed."
			if not water_today:
				return "no water yet today."
			if String(Game.site["hidden"]["shade"]) == "none" and Game.has("canopy") and not canopy_up:
				return "no shade. the canopy is in the pack."
			if bool(Game.site["hidden"]["swim"]) and map.anchors.has("swim") and not swam_today and not Game.raining():
				return "nobody's been in the water yet — the SWIM post. TAB lists the rest."
			if not hiked_today:
				return "three routes leave from the TRAILHEAD post. TAB lists the rest."
		"dusk":
			if not cooked_today and Game.tag("food") > 0:
				return "dinner isn't made: " + _dinner_where() + "."
			if not cooked_today:
				return "nothing to make dinner from."
			if food_at == "table" and Game.tag("food") > 0:
				return "the food is still on the table."
		"night":
			return "E at the tent to sleep." if tent in ["pitched", "wet"] else "no tent to sleep in."
	return "TAB: what there is to do today."


func _ground_option() -> Dictionary:
	match carrying:
		"tent":
			var terr := Game.terrain()
			var here := ""
			if terr == "sloped":
				here = "the flat spot by the creek" if map.flat_rect.has_point(player.position) else "sloped ground"
			return {"name": "ground", "lines": ["E: pitch the tent here", here], "act": _pitch_here}
		"canopy":
			return {"name": "ground", "lines": ["E: put the canopy up here", ""], "act": _canopy_here}
		"food":
			return {"name": "ground", "lines": ["carrying the food bag", "canister / car / cooler / tent / hang tree / table"], "act": func(): pass}
		"wood":
			return {"name": "ground", "lines": ["carrying wood — take it to the fire ring", ""], "act": func(): pass}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("journal"):
		todo_open = not todo_open
		if todo_open:
			_fill_todo()
		todo_panel.visible = todo_open
		return
	if todo_open:
		if event.is_action_pressed("cancel") or event.is_action_pressed("interact"):
			todo_open = false
			todo_panel.visible = false
		return
	if departing or busy or mg.active:
		return
	if sleeping:
		return
	if event.is_action_pressed("interact") and not near.is_empty():
		var act: Callable = near["act"]
		act.call()
		near = {}


# --- tent
func _tent_prompt() -> Array:
	if tent == "packed" and carrying == "":
		return ["E: pick up the tent", Game.gear_by_id(["", "tarp", "tent_bud", "tent_3s"][tent_tier])["name"]]
	if tent in ["pitched", "wet"]:
		if Game.phase == "night":
			return ["E: sleep", "the night plays out at 4x"]
		if carrying == "food":
			return ["E: food in the tent", "so we can keep an eye on it"]
		if tent == "wet":
			return ["the tent is wet through", ""]
		return ["the tent, pitched", "%d of %d stakes hold" % [int(round(stake_quality * _stake_rounds())), _stake_rounds()]]
	if tent in ["collapsed", "wet_collapsed"]:
		return ["E: put the tent back up", ""]
	return []


func _tent_act() -> void:
	if tent == "packed":
		carrying = "tent"
		tent_node.visible = false
		player.set_carry(["", "tarp", "tent_bud", "tent_3s"][tent_tier])
		player.idle_anim = "carry"
	elif tent in ["pitched", "wet"]:
		if Game.phase == "night":
			_sleep()
		elif carrying == "food":
			_drop_food("tent")
	elif tent in ["collapsed", "wet_collapsed"]:
		busy = true
		mg.set_meta("what", "pitch")
		mg.start("timing", {"rounds": _stake_rounds(), "green": _green(), "title": "re-staking — E in the green", "miss_word": _miss_word()})


func _stake_rounds() -> int:
	return [0, 2, 4, 6][tent_tier]


func _green() -> float:
	return float(Game.cfg("stake_green")[Game.terrain()])


func _miss_word() -> String:
	return "bent on rock." if Game.terrain() == "rocky" else "loose."


func _pitch_here() -> void:
	if not map.is_walkable(player.position) or player.position.distance_to(props["fire"].position if props.has("fire") else Vector2(-999, -999)) < 40:
		_banner("Not here.")
		return
	tent_pos = player.position + Vector2(0, -10)
	busy = true
	mg.set_meta("what", "pitch")
	mg.start("timing", {"rounds": _stake_rounds(), "green": _green(), "miss_word": _miss_word(), "sub": "rocky ground: the green is small" if Game.terrain() == "rocky" else ""})


func _finish_pitch(res: Dictionary) -> void:
	busy = false
	if res.get("cancelled", false) and tent == "packed":
		return
	var rounds := _stake_rounds()
	stake_quality = float(res["hits"]) / float(max(rounds, 1))
	carrying = ""
	player.set_carry("")
	player.idle_anim = ""
	tent = "pitched"
	tent_node.position = tent_pos
	tent_node.visible = true
	set_state("tent", "pitched")
	for s in stake_nodes:
		s.queue_free()
	stake_nodes.clear()
	for i in rounds:
		var ok := i < int(res["hits"])
		var ang := TAU * i / rounds
		var sn := _prop("stake%d" % i, "stake", "ok" if ok else "bent", tent_pos + Vector2(cos(ang) * 30, sin(ang) * 18 + 6))
		stake_nodes.append(sn)
	var terr := Game.terrain()
	if terr == "rocky":
		Game.mood(KID, 3, "allowed to hit things with a rock")
		if stake_quality < 0.5:
			Game.flags["weakStakes"] = true
			Game.mood(ADULT, -3, "twenty minutes of hammering")
		else:
			Game.mood(ADULT, 2, "tent is at least standing")
	elif terr == "sloped":
		if map.flat_rect.has_point(tent_pos):
			Game.flags["campedFlat"] = true
			Game.flags["campedSlope"] = false
			Game.mood(KID, 3, "flat spot, creek to throw rocks in")
			Game.mood(ADULT, 2, "flat, at least")
			_delay(3.0, func(): _banner("The dead limb over the flat spot creaks once."))
		else:
			Game.flags["campedSlope"] = true
			_delay(1.2, func():
				var tw := create_tween()
				tw.tween_property(tent_node, "position:y", tent_node.position.y + 26, 1.4)
				for s in stake_nodes:
					tw.parallel().tween_property(s, "position:y", s.position.y + 26, 1.4)
				Game.mood(KID, -2, "keeps sliding into the tent wall")
				Game.mood(ADULT, -2 if Game.tag("pad") >= 3 else -4, "sloped, but the pad grips" if Game.tag("pad") >= 3 else "sloped ground, thin pad, sliding"))
	else:
		if stake_quality >= 0.75:
			Game.mood(ADULT, 3, "an organized camp")
		else:
			Game.mood(ADULT, -2, "a tent pitched in a hurry")
		Game.mood(KID, -2, "an hour of watching adults stake things")
	if props.has("limb") and Game.flags.get("campedFlat", false):
		props["limb"].position = tent_pos + Vector2(10, -30)


# --- canopy
func _canopy_prompt() -> Array:
	if carrying == "" and not canopy_up:
		return ["E: pick up the canopy", "shade. also a sail, in wind."]
	return []


func _canopy_act() -> void:
	carrying = "canopy"
	props["canopy_packed"].visible = false
	player.set_carry("canopy")
	player.idle_anim = "carry"


func _canopy_here() -> void:
	canopy_up = true
	carrying = ""
	player.set_carry("")
	player.idle_anim = ""
	props["canopy"].position = player.position + Vector2(0, -8)
	props["canopy"].visible = true
	sheet_of("canopy").visible = true
	set_state("canopy", "up")
	_banner("Four minutes. The most valuable object you own.")


# --- water
func _water_prompt() -> Array:
	if water_today:
		return ["water: done for today", ""]
	if Game.site["driveIn"]:
		return ["E: fill the bottles", "potable"]
	var f := Game.tag("filter")
	if f >= 2:
		return ["E: filter the creek water", "hold E"]
	if f == 1:
		return ["E: tablets in every bottle", "thirty minutes. tastes like a pool."]
	if Game.stove_ok():
		return ["E: boil it, pot by pot", "burns fuel"]
	return ["E: drink it straight from the creek", "it looks clean"]


func _water_act() -> void:
	if water_today:
		return
	if Game.site["driveIn"]:
		water_today = true
		_banner("Bottles full.")
		return
	var f := Game.tag("filter")
	busy = true
	player.play("pump")
	mg.set_meta("what", "water")
	if f >= 2:
		mg.start("hold", {"seconds": float(Game.cfg("filter_hold_seconds", 3.0)), "title": "hold E — the filter turns a liter in ninety seconds", "sub": "creek to cup"})
	elif f == 1:
		mg.start("wait", {"seconds": float(Game.cfg("tablet_wait_seconds", 5.0)), "title": "tablets. wait.", "sub": "chlorine finish"})
	elif Game.stove_ok():
		mg.start("wait", {"seconds": 4.0, "title": "boiling, pot by pot", "sub": "fuel is going"})
		Game.flags["fuelLow"] = true
	else:
		mg.start("wait", {"seconds": 1.0, "title": "straight from the creek", "sub": "looks clean"})
		Game.flags["untreated"] = true


func _finish_water() -> void:
	busy = false
	player.idle_anim = ""
	player.idle()
	water_today = true
	var f := Game.tag("filter")
	if f >= 2:
		Game.mood(ADULT, 3, "clean, cold creek water")
		Game.mood(KID, 2, "allowed to work the filter")
	elif f == 1:
		Game.mood(ADULT, -3, "water that tastes like a pool")
		Game.mood(KID, -2, "refuses the pool water, drinks it anyway")
	elif Game.stove_ok():
		Game.mood(ADULT, -2, "lukewarm water all day")
		Game.mood(KID, -1, "lukewarm water")
	else:
		_delay(20.0, func():
			Game.mood(ADULT, -8, "drank untreated creek water, spent the night regretting it")
			Game.mood(KID, -4, "\"why does %s keep leaving\"" % ADULT_N))


# --- trees / wood
func _tree_prompt() -> Array:
	if carrying != "" or Game.phase == "night":
		return []
	if not bool(Game.site["hidden"]["fires"]):
		return []
	if wood >= 3:
		return ["enough wood", ""]
	return ["E: gather dead wood", "" if bool(Game.site["hidden"]["gatherWood"]) else "gathering is prohibited here"]


func _tree_act(tree: Node2D) -> void:
	if bool(Game.site["hidden"]["gatherWood"]):
		busy = true
		player.play("hammer")
		mg.start("wait", {"seconds": 1.6, "title": "gathering", "sub": "wet, after rain" if Game.raining() else "dry sticks"})
		mg.set_meta("what", "gather")
		if Game.raining():
			gathered_wet = true
	else:
		if ranger_today:
			_banner("The ranger is still watching.")
			return
		ranger_today = true
		wood += 1
		_ranger_visit()


func _steve_leaves() -> void:
	if not props.has("steve") or not is_instance_valid(props["steve"]):
		return
	var c: Node2D = props["steve"]
	props.erase("steve")
	var sh: Sheet = c.get_meta("sheet")
	sh.play("dart", true)
	var tw := create_tween()
	tw.tween_property(c, "position", c.position + Vector2(120, -40), 1.2)
	tw.finished.connect(c.queue_free)


func _ranger_visit() -> void:
	var r := Actor.make("marcus", "ranger", 70, map)
	r.sheet.modulate = Color(0.7, 1.0, 0.7)
	r.position = map.anchors["entry"] + Vector2(0, 40)
	world.add_child(r)
	props["ranger"] = r
	r.go(player.position + Vector2(20, 10), func():
		_banner("Ranger: no gathering. The wood goes back where it was.")
		wood = max(0, wood - 1)
		Game.mood(KID, -1, "watched the ranger take the sticks")
		if props.has("ranger") and is_instance_valid(props["ranger"]):
			props["ranger"].play("shrug")
		_delay(3.0, _ranger_leaves))


func _ranger_leaves() -> void:
	if not props.has("ranger") or not is_instance_valid(props["ranger"]):
		return
	var r: Actor = props["ranger"]
	props.erase("ranger")
	r.go(map.anchors["entry"] + Vector2(0, 40), r.queue_free)


# --- fire
func _fire_prompt() -> Array:
	if carrying == "wood":
		return ["E: stack the wood", ""]
	if carrying != "":
		return []
	if fire == "cold":
		if wood <= 0:
			return ["the fire ring, cold", "no wood." + (" gather some at the trees." if bool(Game.site["hidden"]["gatherWood"]) else " the store sells bundles.")]
		var wet := (gathered_wet or Game.raining()) and not Game.has("firewood")
		var sub := ("wet wood. " + ("the fire starters will do it" if Game.has("fire") else "no fire starter.")) if wet else "%d wood" % wood
		if Game.phase in ["afternoon", "dusk"] and not cooked_today and Game.tag("food") > 0 and Game.can_cook_on_fire() and not Game.stove_ok():
			sub += " · dinner is cooked on this"
		return ["E: light the fire", sub]
	if fire == "lit":
		if _smores_available() and _guest_near(props["fire"].position):
			return ["E: s'mores. %s insists." % _who(), "ten seconds of stick-turning"]
		if not cooked_today and Game.tag("food") > 0 and Game.can_cook_on_fire() and not Game.flags.get("lostFood", false):
			return ["E: cook on the fire", "hot dogs, on sticks" if not Game.has("cookkit") else "hold E"]
		return ["the fire, going", ""]
	return []


func _fire_act() -> void:
	if carrying == "wood":
		carrying = ""
		player.set_carry("")
		player.idle_anim = ""
		wood = min(3, wood + 1)
		return
	if fire == "cold":
		var wet := (gathered_wet or Game.raining()) and not Game.has("firewood")
		if wet and not Game.has("fire"):
			_banner("The gathered wood is wet and won't catch.")
			Game.mood(KID, -2, "no fire tonight")
			return
		fire = "lit"
		wood -= 1
		set_state("fire", "lit")
		if Game.has("fire") and wet:
			_banner("Fire starters. Wet wood, lit anyway.")
		return
	if fire == "lit":
		if _smores_available() and _guest_near(props["fire"].position):
			_smores()
		elif not cooked_today and Game.tag("food") > 0 and Game.can_cook_on_fire():
			_cook_act()


func _smores_available() -> bool:
	return (Game.has("mallows") or Game.flags.get("boughtMallows", false)) and not smores_today and Game.phase in ["dusk", "night", "afternoon"] and not Game.flags.get("lostFood", false)


func _smores() -> void:
	busy = true
	set_state("fire", "roast")
	var a := _nearest_guest(props["fire"].position)
	if a != null and a.sheet.has_anim("roast"):
		a.play("roast")
	mg.start("roast", {"rounds": 2})
	mg.set_meta("what", "smores")


func _finish_smores(res: Dictionary) -> void:
	busy = false
	smores_today = true
	set_state("fire", "lit")
	for who in party:
		party[who].idle()
	# whoever the fire belongs to tonight: the kid if there is one, else the adult
	var star := KID if KID != "" else ADULT
	if int(res["golden"]) >= 1:
		Game.mood(star, 15, "s'mores, unlimited")
	elif int(res["burnt"]) >= 2:
		Game.mood(star, 8, "s'mores, on fire, eaten anyway")
	else:
		Game.mood(star, 10, "s'mores, pale")
	if star != ADULT:
		Game.mood(ADULT, 8 if dinner_kind == "real" else 1, "dinner after, by firelight" if dinner_kind == "real" else "marshmallows for dinner")
	Game.mood(DOG, 3, "a dropped marshmallow")


# --- cooking
func _cook_prompt(where: String) -> Array:
	if carrying != "":
		return []
	if cooked_today:
		return ["dinner's done", "" if dinner_kind == "" else dinner_kind + ", eaten"] if Game.phase in ["afternoon", "dusk"] else []
	if Game.tag("food") == 0 or Game.flags.get("lostFood", false):
		return ["the stove, nothing to cook on it", "the camp store sells hot dogs" if props.has("store") else ""]
	if Game.flags.get("stoveDead", false):
		return ["the stove is dead", "one can was not enough. the fire, or a cold dinner at the table."]
	if Game.phase == "morning":
		return ["the stove", "dinner is a dusk job"]
	if Game.phase == "night":
		return []
	if Game.phase == "afternoon":
		return ["E: cook dinner now", "early. it'll keep."]
	return ["E: cook dinner", "hold E"]


func _cook_act() -> void:
	if cooked_today or Game.tag("food") == 0 or Game.flags.get("lostFood", false):
		return
	busy = true
	mg.start("hold", {"seconds": 3.0, "title": "hold E — cooking", "sub": "the cooler is full of actual groceries" if Game.tag("food") >= 3 else "ramen and bars"})
	mg.set_meta("what", "cook")


func _finish_cook() -> void:
	busy = false
	cooked_today = true
	var food := Game.tag("food")
	var stove := Game.stove_ok() or fire == "lit"
	if stove and food >= 3:
		dinner_kind = "real"
		Game.mood(ADULT, 12, "hot dinner, an actual steak")
		Game.mood(KID, 6, "corn on the cob")
		Game.mood(DOG, 6 if Game.has("dogfood") else 3, "dinner on time, plus steak fat" if Game.has("dogfood") else "steak fat, no dinner of his own")
	elif stove:
		dinner_kind = "ramen"
		Game.mood(ADULT, 3, "hot food, at least")
		Game.mood(KID, 2, "ramen")
		Game.mood(DOG, 5 if Game.has("dogfood") else -4, "dinner on time" if Game.has("dogfood") else "shared ramen, still hungry")


func _dinner_fallback() -> void:
	if cooked_today:
		return
	cooked_today = true
	var food := Game.tag("food")
	if Game.flags.get("lostFood", false):
		_banner("Dinner is whatever the animals left.")
		Game.mood(ADULT, -6, "crackers and half a jar of peanut butter")
		Game.mood(KID, -4, "crackers for dinner")
		return
	if food >= 1:
		dinner_kind = "cold"
		_banner("Cold dinner. Bars, cheese, whatever doesn't need heat.")
		Game.mood(ADULT, -9, "cold dinner, no stove")
		Game.mood(KID, -4, "cold dinner")
		Game.mood(DOG, 4 if Game.has("dogfood") else -4, "dinner on time" if Game.has("dogfood") else "bar wrappers, still hungry")
	else:
		dinner_kind = "none"
		_banner("Glove-box bars for dinner. This is discussed.")
		Game.mood(ADULT, -14, "three granola bars for dinner")
		Game.mood(KID, -10, "three granola bars for dinner")
		Game.mood(DOG, 3 if Game.has("dogfood") else -8, "the only one with a real dinner" if Game.has("dogfood") else "no dinner at all")


# --- camp store
func _shop_sold_out(item: Dictionary) -> bool:
	if store_bought.has(item["id"]):
		return true
	# a stove or a pot you already own is not on the shelf for you
	var missing := String(item.get("needs_missing", ""))
	if missing == "cookkit" and Game.has("cookkit"):
		return true
	if missing == "stove" and (Game.has("stove_can") or Game.has("stove_2b")):
		return true
	if missing == "bugkit" and Game.has("bugkit"):
		return true
	return false


func _shop_prompt(item: Dictionary) -> Array:
	if carrying != "":
		return []
	var name := String(item["name"])
	if _shop_bought(item):
		return [name + " — bought", String(item["note"])]
	if _shop_sold_out(item):
		return [name, "you have one"]
	var price := int(item["price"])
	if Game.budget < price:
		return ["%s — %s" % [name, Game.money(price)], "can't afford it"]
	return ["E: %s — %s" % [name, Game.money(price)], String(item["note"])]


func _shop_bought(item: Dictionary) -> bool:
	return store_bought.has(item["id"])


func _shop_act(item: Dictionary) -> void:
	var price := int(item["price"])
	if _shop_bought(item) or _shop_sold_out(item) or Game.budget < price:
		return
	store_bought[item["id"]] = true
	Game.budget -= price
	if item.has("grants"):
		Game.grant(String(item["grants"]))
		if String(item["grants"]) == "mallows":
			Game.flags["boughtMallows"] = true
	if item.has("wood"):
		wood = mini(3, wood + int(item["wood"]))
		if not props.has("woodpile"):
			_name_tag(_prop("woodpile", "wood_pile", "idle", map.anchors["fire"] + AT_WOOD), "WOOD")
	# hot dogs put a raided camp back in business; the mood comes at dinner,
	# not at the counter
	if String(item["id"]) == "cs_hotdogs" and Game.flags.get("lostFood", false):
		Game.flags["lostFood"] = false
		food_at = "table"
		if props.has("food"):
			props["food"].visible = true
		_banner("Dinner exists again. It cost more than it should have.")
	if item.has("mood"):
		var why := String(item.get("why", "something from the camp store"))
		for role in item["mood"]:
			Game.mood(Game.rid(String(role)), int(item["mood"][role]), why)
	# a stove bought here still needs something to cook in, and the other way round
	if String(item["id"]) in ["cs_stove", "cs_pot"] and Game.stove_ok() and not props.has("stove"):
		_place_stove()
		_banner("Set up on the table. It is not a good stove.")
	_refresh_faces()
	near = {}


# --- food storage
func _food_prompt() -> Array:
	if carrying != "" or food_at != "table" or Game.flags.get("lostFood", false):
		return []
	return ["E: pick up the food bag", "canister / car / cooler / tent / hang tree, or leave it"]


func _food_act() -> void:
	carrying = "food"
	food_at = "carried"
	props["food"].visible = false
	player.set_carry("rations")
	player.idle_anim = "carry"


func _store_prompt(where: String) -> Array:
	if carrying == "food":
		return {"car": ["E: food in the car, windows up", ""], "canister": ["E: food in the bear canister", "100 feet from the tent"]}[where]
	if where == "car":
		return ["the car", "food is in it" if food_at == "car" else ""]
	return ["the bear canister", "food is in it" if food_at == "canister" else "bear-proof. raccoon-proof, mostly."]


func _store_act(where: String) -> void:
	if carrying == "food":
		_drop_food(where)


func _cooler_prompt() -> Array:
	if carrying == "food":
		return ["E: food in the cooler, on the table", ""]
	var st: String = sheet_of("cooler").anim
	if st == "raided":
		return ["E: strap the cooler shut", "it has a bite in it"]
	return ["the cooler", "food is in it" if food_at == "cooler" else ""]


func _cooler_act() -> void:
	if carrying == "food":
		_drop_food("cooler")
	elif sheet_of("cooler").anim == "raided":
		set_state("cooler", "closed")


func _hang_prompt() -> Array:
	if carrying == "food":
		return ["E: hang the food bag from a branch", "a rope throw"]
	if food_at == "hang":
		return ["the food hang, swinging", ""]
	return []


func _hang_act() -> void:
	busy = true
	mg.start("throw", {"tries": 3, "zone": 0.14})
	mg.set_meta("what", "hang")


func _table_prompt() -> Array:
	if carrying == "food":
		return ["E: leave the food on the table", "it's one night"]
	if carrying != "":
		return []
	if Game.phase == "night" and not Game.flags.get("starsDone", false):
		if Game.raining():
			return ["the table", "nothing to see up there tonight"]
		return ["E: lie on the table and look up", "clear and still" if Game.today() == "sun" else "gaps in the cloud"]
	if Game.phase == "dusk" and not cooked_today and Game.tag("food") > 0 and _cold_dinner_only():
		return ["E: put out a cold dinner", "bars, cheese, whatever doesn't need heat"]
	return []


func _table_act() -> void:
	if carrying == "food":
		_drop_food("table")
		return
	if carrying != "":
		return
	if Game.phase == "night" and not Game.flags.get("starsDone", false) and not Game.raining():
		stars_tonight = true
		_stars_night()
		return
	if Game.phase == "dusk" and not cooked_today and Game.tag("food") > 0 and _cold_dinner_only():
		_dinner_fallback()


func _drop_food(where: String) -> void:
	carrying = ""
	player.set_carry("")
	player.idle_anim = ""
	food_at = where
	if props.has("food_hang"):
		props["food_hang"].visible = where == "hang"
	if props.has("food"):
		props["food"].visible = where == "table"
		props["food"].position = props["table"].position + AT_FOOD
	if where == "tent" and tent_node:
		props["food"].visible = false
	match where:
		"canister":
			_banner("Food in the canister, a hundred feet out.")
		"car":
			_banner("Everything in the car, windows up.")
		"cooler":
			_banner("In the cooler, on the table. Latched.")
		"tent":
			_banner("In the tent, so you can keep an eye on it.")
		"table":
			if Game.phase in ["dusk", "night"]:
				_banner("On the table. It's one night.")


# --- dog
func _dog_prompt() -> Array:
	if carrying != "":
		return []
	if dog_free and not fetch_today and Game.phase in ["afternoon", "dusk"]:
		return ["E: throw the ball for %s" % DOG_N, "waiting all day for this" if Game.has("dogtoy") else "a stick, then. he can't tell."]
	if Game.has("dogline"):
		return ["E: %s" % (("clip %s to the long line" % DOG_N) if dog_free else ("unclip %s" % DOG_N)), "30 ft of freedom" if not dog_free else ""]
	return ["E: %s" % (("tie %s back to the table" % DOG_N) if dog_free else ("untie %s" % DOG_N)), "" if dog_free else "no long line; he'll follow you"]


func _dog_act() -> void:
	if dog_free and not fetch_today and Game.phase in ["afternoon", "dusk"]:
		_fetch()
		return
	dog_free = not dog_free
	pup.frozen = false
	if dog_free:
		pup.play("shake")
	else:
		pup.play("sit")


func _sleep() -> void:
	## Patch walks to the last bag in the row and lies down in it. `sleeping`
	## locks input straight away; the walk itself is a few steps.
	sleeping = true
	time_scale = 4.0
	player.go(props["bag_you"].position, _freeze_as.bind(player, "sleep"))
	_delay(2.5, _tuck_in)
	_banner("Bed.")


func _tuck_in() -> void:
	## If something was in the way of the walk to bed, Patch is put to bed anyway.
	if sleeping and not player.frozen:
		player.stop()
		player.position = props["bag_you"].position
		_freeze_as(player, "sleep")


func _wake() -> void:
	if player.frozen or player.sheet.anim == "sleep":
		player.stop()
		player.frozen = false
		player.idle()


# ------------------------------------------------------------------ minigame results

func _on_minigame(res: Dictionary) -> void:
	var what: String = mg.get_meta("what", "")
	mg.set_meta("what", "")
	if res.get("cancelled", false):
		busy = false
		player.idle_anim = "carry" if carrying != "" else ""
		player.idle()
		if what == "smores":
			set_state("fire", "lit")
			kid.idle()
		if what == "activity":
			_finish_activity(res)
		return
	match what:
		"pitch":
			_finish_pitch(res)
		"gather":
			busy = false
			player.idle()
			wood = min(3, wood + 1)
			_banner("Wood: %d." % wood)
		"cook":
			_finish_cook()
		"smores":
			_finish_smores(res)
		"hang":
			busy = false
			if res["hit"]:
				_drop_food("hang")
				_banner("The bag swings ten feet up. Patience, rewarded.")
			else:
				_drop_food("table")
				props["food"].position = map.anchors["hang"] + Vector2(10, 20)
				_banner("The rope is in a bush. The bag is under the tree.")
		"water":
			_finish_water()
		"activity":
			_finish_activity(res)


# ------------------------------------------------------------------ bugs

func _spawn_swarm() -> void:
	if swarm or Game.phase != "dusk":
		return
	swarm = Node2D.new()
	var s := Sprite2D.new()
	s.texture = load("res://assets/sprites/swarm.png")
	s.hframes = 2
	swarm.add_child(s)
	swarm.set_meta("sprite", s)
	swarm.position = map.anchors["camp"] + Vector2(-200, 90)
	swarm.z_index = 30
	world.add_child(swarm)
	swarm_t = 0.0
	for id in party:
		swarm_dmg[id] = 0
	_banner("Mosquitoes at dusk, as promised." if Game.has("bugkit") else "Mosquitoes at dusk, in a cloud. No spray, no nets.")


func _tick_swarm(delta: float) -> void:
	if not swarm:
		return
	swarm_t += delta
	var s: Sprite2D = swarm.get_meta("sprite")
	s.frame = int(swarm_t * 6) % 2
	# drift to the party centroid
	var c: Vector2 = map.anchors["camp"]
	if party.size() > 0:
		c = Vector2.ZERO
		for who in party:
			c += party[who].position
		c /= float(party.size())
	swarm.position = swarm.position.move_toward(c + Vector2(0, -20), 22 * delta)
	bug_tick += delta
	if bug_tick > 2.2:
		bug_tick = 0.0
		var caps := {"adult": -11, "kid": -6, "dog": -3}
		var lines := {"adult": "eaten alive at dusk, no bug spray", "kid": "forty bites", "dog": "bitten on the nose"}
		for who in party:
			var role := String(Game.guest(who)["role"])
			var a: Actor = party[who]
			if a.position.distance_to(swarm.position) < 44 and swarm_dmg[who] > int(caps.get(role, -6)):
				var d := -2 if role == "adult" else -1
				swarm_dmg[who] += d
				Game.mood(who, d, String(lines.get(role, "forty bites")))


func _spray() -> void:
	if not swarm:
		return
	_clear_swarm()
	_banner("Head nets on; the spray does the rest.")
	near = {}


func _clear_swarm() -> void:
	if swarm:
		swarm.queue_free()
		swarm = null


# ------------------------------------------------------------------ night beats

func _apply_beat(b: Dictionary) -> void:
	var cue: String = b["cue"]
	if cue.find(":") > 0:
		_wildlife_cue(cue, b)
		return
	for fx in b["fx"]:
		Game.mood(fx[0], int(fx[1]), fx[2])
	match cue:
		"tent_leak":
			tent = "wet"
			set_state("tent", "wet")
		"tent_collapse":
			tent = "wet_collapsed"
			set_state("tent", "wet_collapsed")
		"tent_dry":
			pass
		"toss":
			grown.play("toss")
			kid.play("toss")
		"shiver":
			grown.play("toss")
			grown.sheet.fps_scale = 2.0
		"slide":
			for i in Game.PARTY.size():
				var tw := create_tween()
				tw.tween_property(props["bag%d" % i], "position:y", props["bag%d" % i].position.y + 14, 3.0)
			for who in party:
				var a: Actor = party[who]
				create_tween().tween_property(a, "position:y", a.position.y + 14, 3.0)
		"limb":
			_flash()
			if props.has("limb"):
				props["limb"].position = tent_pos + Vector2(6, 8)
				set_state("limb", "fallen")
			tent = "wet_collapsed"
			set_state("tent", "wet_collapsed")
		"dark_walk":
			if not sleeping:
				pass
			grown.frozen = false
			var toilet: Vector2 = props["toilet"].position + Vector2(0, 30) if props.has("toilet") else map.anchors["camp"] + Vector2(120, 60)
			grown.play("walk_n")
			grown.go(toilet, func(): grown.go(props[bag_of.get(ADULT, "bag0")].position, _freeze_as.bind(grown, "sleep")))
		"tv":
			pass
		"flash":
			_flash()
			pup.play("shake")


func _wildlife_cue(cue: String, b: Dictionary) -> void:
	var parts := cue.split(":")
	var kind := parts[0]
	var what := parts[1]
	var a := Actor.make(kind, kind, float(Game.cfg(kind + "_speed", 60)), map)
	a.position = map.anchors["entry"] + Vector2(140, 60) if Game.site["driveIn"] else Vector2(CampMap.W * CampMap.T - 40, 60)
	a.set_meta("beat", b)
	a.set_meta("what", what)
	a.set_meta("work", 0.0)
	a.set_meta("state", "walk")
	_track_wild(a)
	world.add_child(a)
	var target := _food_target(what)
	a.set_meta("target", target)
	a.go(target + Vector2(14, 10), func(): a.set_meta("state", "work"))


func _food_target(what: String) -> Vector2:
	match what:
		"canister":
			return props["canister"].position
		"hang_ok", "hang_fail":
			return map.anchors["hang"]
		"car":
			return props["car"].position + Vector2(0, 30)
		"cooler_open", "cooler_held", "cooler":
			return props["cooler"].position
		"tent":
			return tent_node.position + Vector2(0, 30) if tent_node else map.anchors["camp"]
	return props["table"].position


func _tick_wildlife(delta: float) -> void:
	_prune_wildlife()
	for a in wildlife:
		var st := String(a.get_meta("state", "done"))
		if st == "work":
			var w: float = a.get_meta("work") + delta * time_scale
			a.set_meta("work", w)
			var kind: String = a.id
			var what: String = a.get_meta("what")
			if kind == "raccoon":
				a.play("rummage")
				# the chase: you or a loose dog can scare it off
				var chaser := player.position.distance_to(a.position) < 22 and not sleeping
				if dog_free and pup.position.distance_to(a.position) < 24:
					chaser = true
				if chaser and what in ["cooler_open", "table", "tent", "hang_fail"]:
					raccoon_chased += 1
					a.set_meta("state", "flee")
					a.set_meta("work", 0.0)
					a.walk_prefix = "walk_"
					a.speed = float(Game.cfg("raccoon_speed", 96)) * 1.2
					var away: Vector2 = a.position + (a.position - player.position).normalized() * 160
					a.go(away, func():
						if raccoon_chased >= 2:
							a.queue_free()
						else:
							_delay(4.0, func():
								if is_instance_valid(a):
									a.go(a.get_meta("target") + Vector2(14, 10), func(): a.set_meta("state", "work"))))
					if raccoon_chased >= 2:
						_resolve_beat(a, true)
					continue
			else:
				a.play("sniff")
			if w >= 5.0:
				_resolve_beat(a, false)


func _resolve_beat(a: Actor, saved: bool) -> void:
	if a.get_meta("state") == "done":
		return
	a.set_meta("state", "done")
	var b: Dictionary = a.get_meta("beat")
	var what: String = a.get_meta("what")
	var kind: String = a.id
	if saved:
		Game.flags["lostFood"] = false
		Game.mood(KID, 4, "chased raccoons off at 2am")
		Game.mood(ADULT, -2, "up at 2am chasing raccoons")
		return
	for fx in b["fx"]:
		Game.mood(fx[0], int(fx[1]), fx[2])
	match what:
		"cooler_open":
			set_state("cooler", "raided")
			a.position = props["cooler"].position + Vector2(0, 2)
			a.play("sit_in_cooler")
			a.frozen = true
			if props.has("food"):
				props["food"].visible = false
		"cooler":
			set_state("cooler", "raided")
			a.position = props["cooler"].position + Vector2(0, 26)
			a.play("sit_open_cooler")
			a.frozen = true
			_delay(9.0, _leave_key.bind(int(a.get_meta("wild_key"))))
		"table", "hang_fail":
			if props.has("food"):
				props["food"].visible = false
			if props.has("food_hang"):
				props["food_hang"].visible = false
			_leave(a)
		"tent":
			if kind == "bear":
				a.play("sniff")
				_delay(8.0, _leave_key.bind(int(a.get_meta("wild_key"))))
			else:
				_leave(a)
		"canister":
			a.play("rummage" if kind == "raccoon" else "sniff")
			_delay(4.0, _leave_key.bind(int(a.get_meta("wild_key"))))
		_:
			_leave(a)


func _prune_wildlife() -> void:
	## Animals that have already gone queue_free themselves; an entry left in
	## the list here cannot even be assigned to a typed variable.
	var live := []
	for w in wildlife:
		if is_instance_valid(w):
			live.append(w)
		else:
			wild_map.erase(int(w.get_meta("wild_key", 0)) if is_instance_valid(w) else 0)
	wildlife = live
	for k in wild_map.keys():
		if not is_instance_valid(wild_map[k]):
			wild_map.erase(k)


func _track_wild(a: Actor) -> void:
	wild_seq += 1
	a.set_meta("wild_key", wild_seq)
	wild_map[wild_seq] = a
	wildlife.append(a)


func _leave_key(key: int) -> void:
	## Timers hold this key rather than the animal itself. A lambda that closes
	## over a node logs an engine error the moment that node is freed — which
	## happens routinely when the trip ends mid-countdown — so nothing on a
	## delay is allowed to capture one.
	if not wild_map.has(key):
		return
	var a = wild_map[key]
	wild_map.erase(key)
	_leave(a)


func _leave(a) -> void:
	if a == null or not is_instance_valid(a):
		return
	a.frozen = false
	a.go(Vector2(CampMap.W * CampMap.T - 40, 60), func(): a.queue_free())


# ------------------------------------------------------------------ surprises

func _surprise_pool() -> Array:
	var pool := []
	var h: Dictionary = Game.site["hidden"]
	if Game.has("stove_can") and Game.has("cookkit") and not Game.flags.get("stoveDead", false):
		pool.append("stove")
	if String(h["neighbors"]) != "none" and not Game.flags.get("neighborsDone", false):
		pool.append("neighbors")
	if Game.has("cooler") and not Game.flags.get("lostFood", false) and Game.wildlife_has("raccoon") and not Game.flags.get("raccoonDay", false):
		pool.append("raccoon_day")
	if DOG != "" and not Game.has("dogline") and not Game.flags.get("dogBolted", false):
		pool.append("dog_bolts")
	if Game.tag("food") >= 1 and not Game.flags.get("lostFood", false) and not Game.flags.get("steve", false):
		pool.append("chipmunk")
	if Game.today() == "sun" and h_neighbors().find("very close") < 0 and not Game.flags.get("starsDone", false):
		pool.append("stars")
	if not Game.flags.get("blister", false):
		pool.append("blister")
	return pool


func _do_surprise() -> void:
	match surprise_id:
		"stove":
			Game.flags["stoveDead"] = true
			if props.has("stove"):
				sheet_of("stove").modulate = Color(0.5, 0.5, 0.55)
			_banner("The canister stove sputters and dies mid-boil. \"One can should be enough,\" you said.")
			Game.mood(ADULT, -7, "cold meals from here on" if not Game.fire_possible() else "smoky dinners, slow")
			Game.mood(KID, -3 if not Game.fire_possible() else 4, "cold meals" if not Game.fire_possible() else "allowed to poke the fire")
		"neighbors":
			Game.flags["neighborsDone"] = true
			_banner("Six people, a Bluetooth speaker and a generator arrive next door. It is 9pm.")
			if Game.has("earplugs"):
				Game.mood(ADULT, -1, "earplugs, five dollars, best purchase of the trip")
			else:
				Game.mood(ADULT, -8, "two hours of someone else's playlist")
			Game.mood(KID, -3, "kept awake")
			Game.mood(DOG, -4, "barking at the generator")
			pup.play("shake")
		"raccoon_day":
			Game.flags["raccoonDay"] = true
			var a := Actor.make("raccoon", "raccoon", 96, map)
			a.position = props["cooler"].position + Vector2(0, 2)
			a.play("sit_in_cooler")
			a.frozen = true
			a.set_meta("state", "done")
			a.set_meta("what", "cooler_open")
			_track_wild(a)
			world.add_child(a)
			set_state("cooler", "raided")
			_banner("The cooler lid is up. A raccoon, in daylight, is eating the hot dogs with both hands.")
			if dog_free:
				Game.mood(DOG, 10, "chased a raccoon, finally")
				Game.mood(KID, 6, "the chase")
				Game.mood(ADULT, -4, "lost the hot dogs, and the cooler has a bite in it")
			else:
				Game.mood(KID, 5, "a raccoon in the cooler, in daylight, best thing he's seen")
				Game.mood(ADULT, -6, "lost the hot dogs and the cheese")
				Game.mood(DOG, -3, "was not consulted about the raccoon")
			_delay(12.0, _leave_key.bind(int(a.get_meta("wild_key"))))
		"dog_bolts":
			Game.flags["dogBolted"] = true
			_banner("%s sees a deer and is gone. The leash is still tied to the table." % DOG_N)
			pup.frozen = false
			var was_free := dog_free
			dog_free = true
			pup.walk_prefix = "run_"
			pup.go(Vector2(40, 40), func():
				pup.frozen = true
				pup.visible = false
				_delay(30.0, func():
					pup.visible = true
					pup.frozen = false
					pup.go(map.anchors["camp"], func():
						dog_free = was_free
						Game.mood(DOG, 4, "ran after a deer, glorious, came back")
						Game.mood(ADULT, -6, "forty minutes searching the woods")
						Game.mood(KID, -5, "thought the dog was gone"))))
		"chipmunk":
			Game.flags["steve"] = true
			_prop("steve", "chipmunk", "sit_with_bar", props["table"].position + Vector2(-20, -18))
			_banner("A chipmunk has been living in the snack bag. %s names it Steve." % _who())
			Game.mood(KID, 6, "a chipmunk named Steve")
			Game.mood(ADULT, -3, "lost a bar to a chipmunk named Steve")
			_delay(25.0, _steve_leaves)
		"stars":
			Game.flags["starsDone"] = true
		"blister":
			Game.flags["blister"] = true
			kid.frozen = true
			kid.play("sit")
			_banner("%s goes down hard on %s and opens up a knee. Not serious. Loud." % [_who(), "the bedrock" if Game.terrain() == "rocky" else "a root"])
			if Game.has("firstaid"):
				Game.mood(KID, -1, "a scraped knee, properly bandaged")
				Game.mood(ADULT, 2, "the first aid kit earned its spot")
			else:
				Game.mood(KID, -7, "a scraped knee with a bandana on it, all day")
				Game.mood(ADULT, -3, "improvised first aid")
			_delay(6.0, _unfreeze.bind(kid))


# ------------------------------------------------------------------ activities

func _cold_dinner_only() -> bool:
	## True when nothing in camp can put heat under the food.
	if Game.flags.get("stoveDead", false):
		return not (fire == "lit" and Game.can_cook_on_fire())
	return not Game.stove_ok() and not (fire == "lit" and Game.can_cook_on_fire())


func _dinner_where() -> String:
	## One plain sentence naming where dinner happens tonight, given what got packed.
	if Game.flags.get("lostFood", false):
		return "the food is gone — the camp store, if you can reach it" if props.has("store") else "the food is gone"
	if Game.tag("food") == 0:
		return "nothing was packed to cook" + (" — the camp store sells hot dogs" if props.has("store") else "")
	if Game.stove_ok() and not Game.flags.get("stoveDead", false):
		return "E at the stove, by the table"
	if fire == "lit" and Game.can_cook_on_fire():
		return "E at the fire"
	if Game.can_cook_on_fire() and props.has("fire"):
		return "light the fire, then E at it"
	if props.has("store"):
		return "no stove and nothing to cook in — the camp store sells both"
	return "no way to heat it — E at the table for a cold dinner"


func _swim_prompt() -> Array:
	if carrying != "":
		return []
	if swam_today:
		return ["the water", "everyone's been in once today"]
	if Game.raining():
		return ["the water", "not in this"]
	if Game.phase in ["dusk", "night"]:
		return ["the water", "too dark and too cold now"]
	return ["E: everybody in the water", "%s will not need asking twice" % _who()]


func _swim_act() -> void:
	if swam_today or Game.raining() or Game.phase in ["dusk", "night"]:
		return
	_swim(true)


func _fetch() -> void:
	fetch_today = true
	var away := player.position + Vector2(Game.rng.randf_range(-80, 80), Game.rng.randf_range(-55, 55))
	if not map.is_walkable(away):
		away = map.anchors["camp"]
	pup.frozen = false
	pup.walk_prefix = "run_"
	pup.go(away, func():
		pup.play("dig")
		_delay(1.2, func(): pup.go(player.position + Vector2(12, 12), func(): pup.play("sit"))))
	_banner("%s will do this until one of you gives up. It will not be %s." % [DOG_N, DOG_N])
	Game.mood(DOG, 10 if Game.has("dogtoy") else 7, "the floating toy, forty times" if Game.has("dogtoy") else "a stick, forty times")
	Game.mood(KID, 5, "took over the throwing")



# ------------------------------------------------------------------ activities table
## Everything in data/activities.json becomes one thing in the world you can
## stand next to and press E on. Adding an activity is a data edit; the only
## code that knows about any particular one is the data.

func _build_activities() -> void:
	for a in Game.ACTIVITIES:
		if a.has("only_guest") and not party.has(String(a["only_guest"])):
			continue
		if a.has("needs_role") and not Game.has_role(String(a["needs_role"])):
			continue
		var pos := _act_anchor(a)
		if pos.x < 0:
			continue
		var n := Node2D.new()
		n.position = pos
		world.add_child(n)
		props["act_" + String(a["id"])] = n
		_interactable("act_" + String(a["id"]), n, 22, _act_prompt.bind(a), _act_act.bind(a))
		if a.has("marker"):
			_marker(String(a["marker"]), pos + Vector2(0, -6))
		else:
			_name_tag(n, String(a["title"]).to_upper(), 5.0, a)
		acts.append(a)


func _act_anchor(a: Dictionary) -> Vector2:
	for name in a["anchor"]:
		if not map.anchors.has(name):
			continue
		var base: Vector2 = map.anchors[name]
		if base.x < 0:
			continue
		# the offset as written, else turned a quarter or mirrored: a shoreline
		# runs north-south at one site and east-west at the next, and two spots
		# must never fall back onto the same point
		var off: Array = a.get("off", [0, 0])
		var o := Vector2(float(off[0]), float(off[1]))
		for alt in [o, Vector2(o.y, o.x), Vector2(-o.x, o.y), Vector2(o.y, -o.x), Vector2(-o.y, -o.x)]:
			if _open_line(base, base + alt):
				return base + alt
		return base
	return Vector2(-1, -1)


func _open_line(a: Vector2, b: Vector2) -> bool:
	## True when b can be walked to from a in a straight line — so a spot is
	## never put on the far bank of a creek nobody can cross.
	for i in range(1, 9):
		if not map.is_walkable(a.lerp(b, i / 8.0)):
			return false
	return true


func _act_ok(a: Dictionary) -> String:
	## "" when it can be done right now; otherwise the one-line reason, or
	## "later" when this simply is not the time of day for it.
	var once := String(a.get("once", ""))
	if once == "trip" and act_done.has(a["id"]):
		return "done, once was the idea"
	if once == "day" and int(act_day.get(a["id"], 0)) == Game.day:
		return "done today"
	if a.get("blocks", []).has("hike") and hiked_today:
		return "everyone's legs are done for today"
	if not (Game.phase in a["phases"]):
		return "later"
	if a.has("weather") and not (Game.today() in a["weather"]):
		return "not in this weather"
	for id in a.get("needs", []):
		if not Game.has(String(id)):
			return "nothing here to do it with"
	if a.has("needs_tag"):
		for t in a["needs_tag"]:
			if Game.tag(String(t)) < int(a["needs_tag"][t]):
				return "not without the gear for it"
	if a.get("needs_fire", false) and fire != "lit":
		return "needs the fire going"
	if a.get("needs_tent", false) and not (tent in ["pitched", "wet"]):
		return "needs the tent up first"
	return ""


func _act_prompt(a: Dictionary) -> Array:
	if carrying != "" or busy:
		return []
	var why := _act_ok(a)
	if why == "later":
		return []
	if why != "":
		return [String(a["name"]), why]
	return [String(a["prompt"]), String(a["sub_prompt"])]


func _act_act(a: Dictionary) -> void:
	if _act_ok(a) != "":
		return
	busy = true
	act_running = a
	if a.get("blocks", []).has("hike"):
		hiked_today = true
		player.visible = false
		for who in party:
			var m: Actor = party[who]
			m.stop()
			m.frozen = true
			m.visible = false
	mg.set_meta("what", "activity")
	mg.start(String(a.get("minigame", "wait")), {
		"seconds": float(a.get("seconds", 3.0)),
		"title": String(a["title"]),
		"sub": String(a["sub"]),
	})


func _finish_activity(res: Dictionary) -> void:
	var a := act_running
	act_running = {}
	busy = false
	if a.is_empty():
		return
	var went_out: bool = a.get("blocks", []).has("hike")
	if went_out:
		player.visible = true
		player.idle()
		var i := 0
		for who in party:
			var m: Actor = party[who]
			m.frozen = false
			m.visible = true
			m.position = player.position + Vector2(-22 + i * 22, 16)
			m.idle()
			i += 1
	if res.get("cancelled", false):
		if went_out:
			hiked_today = false
		return
	if String(a.get("once", "")) == "trip":
		act_done[a["id"]] = true
	else:
		act_day[a["id"]] = Game.day
	# out in the weather with nothing to keep it off: the walk still happened,
	# it was just weather the whole way
	if a.get("outdoor", false) and Game.raining() and Game.tag("raingear") == 0:
		_banner("Out and back in the rain, with no jackets. The view was weather.")
		for who in party:
			if String(Game.guest(who)["role"]) == "dog":
				_act_mood(who, 7, "a wet walk is still a walk")
			else:
				_act_mood(who, -6, "soaked through on a walk, no jacket")
		Game.flags["wetGear"] = true
		return
	_banner(String(a["banner"]))
	var whys: Dictionary = a.get("why", {})
	for role in a["mood"]:
		_act_mood(Game.rid(String(role)), int(a["mood"][role]), String(whys.get(role, a["name"])))
	# the ones that ask something of people who did not want to come
	if int(a.get("hard", 0)) > 0:
		for who in party:
			if Game.enthusiasm(who) < 40:
				_act_mood(who, -int(a["hard"]), String(a.get("hard_why", "further than they wanted to go")))
	if a.get("needs_water", false) and not water_today:
		Game.mood(ADULT, -4, "a long walk with nothing to drink")
	if a.get("photo", false):
		_capture(ADULT, int(Game.cfg("big_tag", 6)), "the one where two of you are blinking")


func _act_mood(who: String, delta: int, why: String) -> void:
	## Activities fall off through the day. You cannot buy a good day by volume:
	## the fourth thing you drag everyone to is worth about half the first.
	## Only the good half decays — being marched up a hill still costs full.
	if who == "":
		return
	if delta > 0:
		var n := int(act_count.get(who, 0))
		var fall := float(Game.cfg("activity_falloff", 0.18))
		var floor_f := float(Game.cfg("activity_floor", 0.3))
		delta = maxi(1, int(round(float(delta) * maxf(floor_f, 1.0 - fall * float(n)))))
		act_count[who] = n + 1
	Game.mood(who, delta, why)


func _act_rows() -> Array:
	## The activity half of the TODAY panel: what is on offer and where it is.
	var rows := []
	for a in acts:
		var why := _act_ok(a)
		if why == "later":
			continue
		var node: Node2D = props["act_" + String(a["id"])]
		rows.append({
			"what": String(a["name"]),
			"where": _compass(node.position) if why == "" else why,
			"ok": why == "",
		})
	return rows

# ------------------------------------------------------------------ the TODAY panel

func _compass(p: Vector2) -> String:
	var d := p - player.position
	if d.length() < 52:
		return "right here"
	var words := {"e": "east", "se": "southeast", "s": "south", "sw": "southwest",
		"w": "west", "nw": "northwest", "n": "north", "ne": "northeast"}
	return ("a walk " if d.length() > 280 else "") + String(words[Sheet.dir8(d)]) + " of you"


func _fill_todo() -> void:
	for c in todo_box.get_children():
		todo_box.remove_child(c)
		c.queue_free()
	todo_box.add_child(UI.label("TODAY — DAY %d, %s" % [Game.day, Game.phase.to_upper()], "sun"))
	var rows := _todo_rows()
	if rows.is_empty():
		todo_box.add_child(UI.label("nothing pressing. wander around.", "paper"))
	for r in rows:
		var l := UI.label("%s  —  %s" % [r["what"], r["where"]], "paper" if bool(r.get("ok", true)) else "fog", true)
		l.custom_minimum_size = Vector2(406, 0)
		todo_box.add_child(l)
	todo_box.add_child(UI.label("TAB or E closes this", "fog"))


func _todo_rows() -> Array:
	## What can be done right now, and where to stand to do it.
	var rows := []
	var h: Dictionary = Game.site["hidden"]
	if carrying != "":
		rows.append({"what": "you're carrying the " + carrying, "where": "E where it belongs"})
	if tent_node and tent == "packed":
		rows.append({"what": "pitch the tent", "where": "E at the tent, carry it, E on good ground"})
	elif tent in ["collapsed", "wet_collapsed"]:
		rows.append({"what": "put the tent back up", "where": "E at the tent"})
	if not water_today:
		var wsrc: Vector2 = map.anchors.get("spigot", map.anchors.get("water", map.anchors["camp"]))
		rows.append({"what": "fill the water", "where": "the WATER post, " + _compass(wsrc)})
	if Game.phase in ["afternoon", "dusk"] and not cooked_today:
		rows.append({"what": "make dinner", "where": _dinner_where()})
	if props.has("fire") and Game.phase != "morning":
		if fire == "cold":
			rows.append({"what": "light the fire", "where": ("E at the fire ring" if wood > 0 else "no wood — E at a tree, or buy a bundle"), "ok": wood > 0})
		elif _smores_available():
			rows.append({"what": "s'mores", "where": "E at the fire, with someone nearby"})
	if map.anchors.has("swim") and bool(h["swim"]):
		var swim_where := "everyone's been in today"
		if not swam_today:
			swim_where = "not in this rain" if Game.raining() else ("too dark now" if Game.phase in ["dusk", "night"] else "the SWIM post, " + _compass(map.anchors["swim"]))
		rows.append({"what": "go swimming", "where": swim_where, "ok": not swam_today and not Game.raining() and Game.phase in ["morning", "afternoon"]})
	rows += _act_rows()
	if Game.phase in ["afternoon", "dusk"]:
		if DOG != "":
			rows.append({"what": "throw the ball for %s" % DOG_N, "where": "done for today" if fetch_today else (("E at %s" % DOG_N) if dog_free else ("E at %s to let him off first" % DOG_N)), "ok": not fetch_today})
	if props.has("hammock"):
		rows.append({"what": "the hammock", "where": "strung between the two trees"})
	if Game.phase == "night":
		rows.append({"what": "look at the stars", "where": ("already did" if Game.flags.get("starsDone", false) else ("clouded out" if Game.raining() else "E at the table")), "ok": not Game.flags.get("starsDone", false) and not Game.raining()})
		rows.append({"what": "sleep", "where": "E at the tent" if tent in ["pitched", "wet"] else "no tent to sleep in", "ok": tent in ["pitched", "wet"]})
	if Game.tag("food") > 0 and food_at == "table" and Game.phase in ["dusk", "night"] and not Game.flags.get("lostFood", false):
		rows.append({"what": "put the food away", "where": "E at the food bag, then E at the car / canister / cooler / hang tree"})
	if props.has("store"):
		var left := 0
		for item in store_stock:
			if not _shop_bought(item) and not _shop_sold_out(item):
				left += 1
		rows.append({"what": "the camp store", "where": _compass(map.anchors["store"]) + (" — %d things on the counter" % left if left > 0 else " — nothing left you need"), "ok": left > 0})
	return rows


func _stars_night() -> void:
	Game.flags["starsDone"] = true
	var tp: Vector2 = props["table"].position
	for who in party:
		party[who].frozen = false
	kid.go(tp + Vector2(-10, -6), _freeze_as.bind(kid, "lie_table"))
	grown.go(tp + Vector2(12, -4), _freeze_as.bind(grown, "sleep"))
	pup.go(tp + Vector2(0, 16), _freeze_as.bind(pup, "sit"))
	_banner("No moon. %s is on the table looking straight up." % _who())
	_delay(6.0, func():
		Game.mood(KID, 9, "the whole sky, and nobody said bedtime")
		Game.mood(ADULT, 7, "the Milky Way")
		Game.mood(DOG, 2, "lay on the humans"))
	_delay(16.0, func():
		for who in party:
			party[who].frozen = false
		_to_bed())
