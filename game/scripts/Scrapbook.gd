extends Control
## Phase 4: the album. Real screenshots from the run, a verdict, what's left.

const SHOT_W := 128
const SHOT_H := 72

var guard := 1.5   # ignore the E that ended the trip


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = UI.col("khaki")
	bg.set_anchors_preset(PRESET_FULL_RECT)
	add_child(bg)
	var v := Game.verdict()
	var title := UI.label(v["title"].to_upper(), "white")
	title.position = Vector2(20, 8)
	add_child(title)
	var sub := UI.label(UI.fit_two_lines(v["sub"], 100), "paper")
	sub.position = Vector2(20, 18)
	add_child(sub)
	var e := Game.party_enthusiasm()
	var crowd := UI.label("this crowd: %s (%d)" % [Game.enthusiasm_word(e), e], "sun")
	crowd.position = Vector2(UI.W - 240, 18)
	add_child(crowd)
	var steps := UI.label("4 SCRAPBOOK", "sun")
	steps.position = Vector2(UI.W - 100, 8)
	add_child(steps)
	# photos
	var picks := _pick_shots()
	for i in 4:
		var x := 40 + i * 186
		var frame := TextureRect.new()
		frame.texture = load("res://assets/ui/polaroid.png")
		frame.position = Vector2(x, 34)
		frame.stretch_mode = TextureRect.STRETCH_KEEP
		add_child(frame)
		if i < picks.size():
			var s: Dictionary = picks[i]
			if s.has("img") and s["img"] != null:
				var img: Image = s["img"]
				var small := img.duplicate()
				small.resize(SHOT_W, SHOT_H, Image.INTERPOLATE_NEAREST)
				var tr := TextureRect.new()
				tr.texture = ImageTexture.create_from_image(small)
				tr.position = Vector2(x + 8, 42)
				tr.stretch_mode = TextureRect.STRETCH_KEEP
				add_child(tr)
			else:
				var nl := UI.label("(no photo)", "fog")
				nl.position = Vector2(x + 40, 72)
				add_child(nl)
			var cap := UI.label(UI.fit_two_lines("d%d %s %s%d %s" % [int(s["day"]), s["phase"], "+" if int(s["delta"]) > 0 else "", int(s["delta"]), s["why"]], 20), "ink", true)
			cap.custom_minimum_size = Vector2(130, 0)
			cap.max_lines_visible = 2
			cap.position = Vector2(x + 7, 116)
			add_child(cap)
		else:
			var nl := UI.label("(no photo)", "fog")
			nl.position = Vector2(x + 42, 72)
			add_child(nl)
	# party
	var y := 176
	for p in Game.PARTY:
		var id: String = p["id"]
		var m := int(Game.moods[id])
		var port := UI.portrait(p["portrait"], Game.mood_face_index(m))
		port.modulate = Color.html(String(p.get("tint", "#ffffff")))
		port.position = Vector2(24, y)
		add_child(port)
		var name := UI.label("%s — %s" % [p["name"], Game.mood_word(m)], "white")
		name.position = Vector2(64, y + 4)
		add_child(name)
		var line := UI.label(UI.fit_two_lines(_reaction(id, String(p["role"]), m), (UI.W - 100) / UI.CHAR_W), "paper", true)
		line.custom_minimum_size = Vector2(UI.W - 100, 0)
		line.position = Vector2(64, y + 14)
		add_child(line)
		y += 42
	var money := UI.label("%s left of $%d." % [Game.money(Game.budget), Game.BUDGET], "sun")
	money.position = Vector2(24, UI.H - 78)
	add_child(money)
	var wx := []
	for w in Game.weather:
		wx.append(w)
	var wl := UI.label("%s · weather: %s" % [Game.site["name"], " / ".join(wx)], "paper")
	wl.position = Vector2(24, UI.H - 66)
	add_child(wl)
	var again := UI.label("E: plan another trip", "white")
	again.position = Vector2(24, UI.H - 30)
	add_child(again)


func _pick_shots() -> Array:
	## top three positive moments and the worst one. Falls back to journal
	## entries (no image) when a screenshot didn't happen.
	var src: Array = Game.shots.duplicate()
	if src.is_empty():
		for j in Game.journal:
			src.append({"img": null, "who": j["who"], "delta": j["delta"], "why": j["why"], "day": j["day"], "phase": j["phase"]})
	var pos := src.filter(func(s): return int(s["delta"]) > 0)
	var neg := src.filter(func(s): return int(s["delta"]) < 0)
	pos.sort_custom(func(a, b): return int(a["delta"]) > int(b["delta"]))
	neg.sort_custom(func(a, b): return int(a["delta"]) < int(b["delta"]))
	var out := []
	for i in mini(3, pos.size()):
		out.append(pos[i])
	if neg.size() > 0:
		out.append(neg[0])
	return out


func _reaction(id: String, role: String, m: int) -> String:
	var best := ""
	var worst := ""
	var bd := 0
	var wd := 0
	for j in Game.journal:
		if j["who"] != id:
			continue
		if int(j["delta"]) > bd:
			bd = int(j["delta"])
			best = j["why"]
		if int(j["delta"]) < wd:
			wd = int(j["delta"])
			worst = j["why"]
	match role:
		"kid":
			if m >= 65:
				return "Best part: %s. Worst part: \"leaving.\"" % (best if best != "" else "all of it")
			return "Worst part: %s. Best part: %s." % [worst if worst != "" else "the drive", best if best != "" else "the drive home"]
		"adult":
			if m >= 65:
				return "Would come back. Mentions %s twice on the drive." % (best if best != "" else "the chair")
			return "A longer list. Starts with: %s." % (worst if worst != "" else "the ground")
		_:
			if m >= 65:
				return "Asleep in the back seat before the gate. Smells like %s." % ("the lake" if bool(Game.site["hidden"]["swim"]) else "the fire")
			return "Kept an eye on the door. %s." % (worst.capitalize() if worst != "" else "Unclear what happened")


func _process(delta: float) -> void:
	guard -= delta


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact") and guard <= 0:
		Game.seed_value = 0
		Game.reset()
		Game.goto("ranger")
