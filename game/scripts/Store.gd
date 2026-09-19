extends Node2D
## Phase 2: the outfitter. Walk the aisles, bump into gear to read it, E to buy.

## The room is laid out top to bottom inside UI.W x UI.H, and nothing overlaps:
##   0..HUD_H        the two-row status bar
##   AISLE_ROWS      six counters, each with its sign hanging above it
##   door_rect       the EXIT mat, fully above the tip panel
##   TIP_Y..UI.H     the two-line tip panel
const HUD_H := 40
const TIP_H := 30
const TIP_Y := UI.H - TIP_H
const SHELF_H := 10                 # counter depth: narrow, so the aisles win
const SHELF_W := 320                # counter length
const SHELF_X := [32, 448]          # left column, right column -> 96px centre aisle
const AISLE_ROWS := [70, 122, 174, 226, 278, 330]   # 42px of clear floor between counters
const ITEM_DX_MAX := 60             # goods are spread along the counter, never packed
const ITEM_DX_MIN := 30

var player: Sheet
var cart: Sheet
var items: Array = []          # {id, pos, node, icon}
var shelves: Array = []        # Rect2
var near: Dictionary = {}
var hud_budget: Label
var hud_pack: Label
var hud_meter_w: Control
var hud_meter_b: Control
var tip1: Label
var tip2: Label
var door_rect := Rect2(UI.W / 2 - 32, 376, 64, 32)
var door_warned := false
## Twelve shelf slots, read left-to-right, top-to-bottom. The empty slot is the
## one beside the door, so the way out stays clear.
var cats: Array = ["Shelter", "Sleep", "Cooking", "Meals", "Food", "Water",
	"Clothing", "Light", "Comfort", "Safety", "", "Misc"]


func _ready() -> void:
	if Game.site.is_empty():
		Game.site = Game.SITES[0]
	_build_room()
	_build_items()
	_build_hud()
	_refresh_items()


func _build_room() -> void:
	var floor_rect := ColorRect.new()
	floor_rect.color = UI.col("twine")
	floor_rect.size = Vector2(UI.W, UI.H)
	add_child(floor_rect)
	# floor boards
	for y in range(0, UI.H, 16):
		var l := ColorRect.new()
		l.color = UI.col("khaki")
		l.position = Vector2(0, y)
		l.size = Vector2(UI.W, 1)
		add_child(l)
	for i in AISLE_ROWS.size():
		var y: int = AISLE_ROWS[i]
		for half in 2:
			var name := String(cats[i * 2 + half])
			if name == "":
				continue
			var x: int = SHELF_X[half]
			var r := Rect2(x, y, SHELF_W, SHELF_H)
			shelves.append(r)
			var p := UI.panel("panel_wood")
			p.position = r.position
			p.size = r.size
			add_child(p)
			_shelf_sign(name.to_upper(), x, y)
	# walls
	for r in [Rect2(0, 0, UI.W, HUD_H + 4), Rect2(0, 0, 8, UI.H), Rect2(UI.W - 8, 0, 8, UI.H), Rect2(0, TIP_Y - 8, UI.W, TIP_H + 8)]:
		var w := ColorRect.new()
		w.color = UI.col("bark")
		w.position = r.position
		w.size = r.size
		add_child(w)
		shelves.append(r)
	# door mat
	var mat := ColorRect.new()
	mat.color = UI.col("red")
	mat.position = door_rect.position
	mat.size = door_rect.size
	add_child(mat)
	var dl := UI.label("EXIT", "white")
	dl.position = door_rect.position + Vector2(20, 11)
	add_child(dl)
	player = Sheet.make("you", "idle_n")
	player.position = Vector2(UI.W / 2, 356)
	add_child(player)
	cart = Sheet.make("cart", "idle")
	cart.position = player.position + Vector2(-16, 8)
	add_child(cart)


func _shelf_sign(txt: String, x: int, y: int) -> void:
	## A hanging aisle sign above each counter. Sits clear of the goods on it.
	var w := int(UI.font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x)
	var bg := ColorRect.new()
	bg.color = UI.col("bark")
	bg.position = Vector2(x, y - 15)
	bg.size = Vector2(w + 8, 12)
	add_child(bg)
	var l := UI.label(txt, "sun")
	l.position = Vector2(x + 4, y - 14)
	add_child(l)


func _build_items() -> void:
	for ci in cats.size():
		if String(cats[ci]) == "":
			continue
		var row := ci / 2
		var half := ci % 2
		var on_shelf := []
		for g in Game.GEAR:
			if g["cat"] == cats[ci]:
				on_shelf.append(g)
		# spread the goods along the whole counter, so a full shelf is still
		# readable and a thin one doesn't bunch up at one end
		var dx := ITEM_DX_MAX
		if on_shelf.size() > 1:
			dx = clampi(int((SHELF_W - 40) / (on_shelf.size() - 1)), ITEM_DX_MIN, ITEM_DX_MAX)
		var k := 0
		for g in on_shelf:
			var pos := Vector2(SHELF_X[half] + 20 + k * dx, AISLE_ROWS[row] + 5)
			var icon := UI.icon(g.get("icon", g["id"]))
			icon.position = pos - Vector2(8, 8)
			add_child(icon)
			var check := ColorRect.new()
			check.color = UI.col("sun")
			check.size = Vector2(4, 4)
			check.position = pos + Vector2(6, 4)
			check.visible = false
			add_child(check)
			items.append({"id": g["id"], "pos": pos, "icon": icon, "check": check, "gear": g})
			k += 1


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var top := UI.panel("panel_dark")
	top.position = Vector2(0, 0)
	top.size = Vector2(UI.W, HUD_H)
	top.clip_contents = true
	layer.add_child(top)
	# two rows: what you're carrying, then what you know about where you're going
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	top.add_child(rows)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	rows.add_child(hb)
	hb.add_child(UI.label("OUTFITTER", "sun"))
	hud_budget = UI.label("", "sun")
	hb.add_child(hud_budget)
	hud_pack = UI.label("", "paper")
	hb.add_child(hud_pack)
	hud_meter_w = Control.new()
	hud_meter_w.custom_minimum_size = Vector2(60, 6)
	hb.add_child(hud_meter_w)
	hud_meter_b = Control.new()
	hud_meter_b.custom_minimum_size = Vector2(60, 6)
	hb.add_child(hud_meter_b)
	var site_line := HBoxContainer.new()
	site_line.add_theme_constant_override("separation", 3)
	# the PUBLISHED forecast, not the base numbers in sites.json -- the outfitter
	# must show the same three icons the booking card did
	for f in Game.forecast(Game.site):
		site_line.add_child(UI.weather_icon(f["sky"]))
	var rev := Game.revealed()
	var h: Dictionary = Game.site["hidden"]
	var known := []
	if rev.has("terrain"):
		known.append(String(h["terrain"]))
	if rev.has("bugs"):
		known.append("bugs " + String(h["bugs"]))
	known.append("low %d°F" % int(h["lowTemp"]))
	site_line.add_child(UI.label(UI.fit_px(String(Game.site["name"]) + " · " + " · ".join(known), UI.W - 90), "fog"))
	rows.add_child(site_line)
	var bottom := UI.panel("panel")
	bottom.position = Vector2(0, TIP_Y)
	bottom.size = Vector2(UI.W, TIP_H)
	bottom.clip_contents = true
	layer.add_child(bottom)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	bottom.add_child(vb)
	tip1 = UI.label("WASD walk · aisles are signed overhead · bump into gear to read it", "ink")
	tip2 = UI.label("E buys or returns · EXIT at the bottom of the room", "bark")
	vb.add_child(tip1)
	vb.add_child(tip2)


func _refresh_items() -> void:
	hud_budget.text = "budget " + Game.money(Game.budget)
	var cap: Dictionary = Game.site["capacity"]
	var w := Game.pack_weight()
	var b := Game.pack_bulk()
	var hike := "" if Game.site["driveIn"] else " (hike-in: small pack)"
	hud_pack.text = "pack %d/%d lb  %d/%d space%s" % [int(w), int(cap["weight"]), int(b), int(cap["bulk"]), hike]
	for c in hud_meter_w.get_children():
		c.queue_free()
	for c in hud_meter_b.get_children():
		c.queue_free()
	hud_meter_w.add_child(UI.meter(w, float(cap["weight"])))
	hud_meter_b.add_child(UI.meter(b, float(cap["bulk"]), 60, "sky"))
	for it in items:
		var owned: bool = Game.has(it["id"])
		var why := Game.can_afford(it["gear"])
		it["icon"].modulate = Color(1, 1, 1) if owned or why == "" else Color(0.45, 0.45, 0.5)
		it["check"].visible = owned


func _physics_process(delta: float) -> void:
	var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var speed := float(Game.cfg("player_speed", 78))
	if v.length() > 0:
		var np := player.position + v * speed * delta
		var box := Rect2(np.x - 6, np.y - 4, 12, 6)
		var blocked := false
		for r in shelves:
			if r.intersects(box):
				blocked = true
		if blocked:
			# try sliding on one axis
			var nx := Vector2(np.x, player.position.y)
			var ny := Vector2(player.position.x, np.y)
			if not _blocked(nx):
				np = nx
			elif not _blocked(ny):
				np = ny
			else:
				np = player.position
		player.position = np
		player.play("walk_" + Sheet.dir8(v))
	else:
		var a := player.anim
		if a.begins_with("walk_"):
			player.play("idle_" + a.substr(5))
	cart.position = cart.position.lerp(player.position + Vector2(-14, 6), 0.12)
	cart.z_index = 1 if cart.position.y > player.position.y else -1
	_update_near()


func _blocked(p: Vector2) -> bool:
	var box := Rect2(p.x - 6, p.y - 4, 12, 6)
	for r in shelves:
		if r.intersects(box):
			return true
	return false


func _update_near() -> void:
	var best := {}
	var bd := 22.0
	for it in items:
		var d: float = it["pos"].distance_to(player.position + Vector2(0, -6))
		if d < bd:
			bd = d
			best = it
	if door_rect.has_point(player.position):
		best = {"id": "door"}
	if best != near:
		near = best
		door_warned = false
		_show_tip()


func _show_tip() -> void:
	if near.is_empty():
		tip1.text = "WASD walk · aisles are signed overhead · bump into gear to read it"
		tip2.text = "E buys or returns · EXIT at the bottom of the room"
		return
	if near["id"] == "door":
		tip1.text = "EXIT → the trailhead. E to leave."
		tip2.text = _door_reason()
		return
	var g: Dictionary = near["gear"]
	var owned := Game.has(g["id"])
	var why := Game.can_afford(g)
	var tags := []
	for k in g["tags"]:
		tags.append(k if g["tags"][k] is bool else "%s %s" % [k, str(g["tags"][k])])
	tip1.text = UI.fit_px("%s — %s · %s lb · %s space · %s" % [g["name"], Game.money(int(g["price"])), str(g["weight"]), str(g["bulk"]), " ".join(tags)], UI.W - 16)
	var note: String = g["note"]
	if owned:
		tip2.text = "in the cart. E returns it. " + note
	elif why != "":
		tip2.text = why + ". " + note
	else:
		tip2.text = "E to buy. " + note
	tip2.text = UI.fit_px(tip2.text, UI.W - 16)


func _door_reason() -> String:
	var cap: Dictionary = Game.site["capacity"]
	if Game.budget < 0:
		return "you owe money. return something."
	if Game.pack_weight() > float(cap["weight"]) or Game.pack_bulk() > float(cap["bulk"]):
		return "the pack won't close. return something."
	var warn := []
	if Game.tag("shelter") == 0:
		warn.append("no shelter")
	if Game.tag("food") == 0:
		warn.append("no food")
	if not Game.site["driveIn"] and Game.tag("filter") == 0 and not Game.stove_ok():
		warn.append("no way to treat water")
	if warn.size() > 0:
		return ", ".join(warn) + " in the cart. E again anyway."
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("interact") or near.is_empty():
		return
	if near["id"] == "door":
		var cap: Dictionary = Game.site["capacity"]
		if Game.budget < 0 or Game.pack_weight() > float(cap["weight"]) or Game.pack_bulk() > float(cap["bulk"]):
			return
		if _door_reason() != "" and not door_warned:
			door_warned = true
			tip1.text = "sure? E again to leave with the cart as it is."
			return
		Game.roll_weather()
		Game.day = 1
		Game.phase = "afternoon"
		Game.goto("camp")
		return
	var g: Dictionary = near["gear"]
	if Game.has(g["id"]):
		Game.gear.erase(g["id"])
		Game.budget += int(g["price"])
	elif Game.can_afford(g) == "":
		Game.gear.append(g["id"])
		Game.budget -= int(g["price"])
	_refresh_items()
	_show_tip()
