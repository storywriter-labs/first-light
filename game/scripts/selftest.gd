extends SceneTree
## Headless smoke test:  godot --headless --path game --script res://scripts/selftest.gd
## 1. compiles every script, 2. instantiates every scene, 3. plays a whole trip
## with a monkey on the keyboard at 8x clock speed (20x by day), 4. checks the scrapbook shows.
## Exit code 0 on success. Also usable with  -- --site hollow --seed 7
## --party <id> plays a pre-made party; --guests wren,priya a hand-built one.

var t := 0.0
var camp: Node
var monkey_t := 0.0
var done := false
var failed := false
var site_id := "cedar"
var party_id := ""
var guest_ids: Array = []
var seed_v := 12345
var start_msec := 0
var max_wall := 600.0
var phase_seen := {}
var shots_dir := ""
var pending_shot := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--site" and i + 1 < args.size():
			site_id = args[i + 1]
		if args[i] == "--seed" and i + 1 < args.size():
			seed_v = int(args[i + 1])
		if args[i] == "--shots" and i + 1 < args.size():
			shots_dir = args[i + 1]
		if args[i] == "--party" and i + 1 < args.size():
			party_id = args[i + 1]
		if args[i] == "--guests" and i + 1 < args.size():
			guest_ids = Array(args[i + 1].split(",", false))
	await process_frame
	print("[selftest] compiling scripts")
	for f in DirAccess.get_files_at("res://scripts"):
		if f.ends_with(".gd"):
			var s = load("res://scripts/" + f)
			if s == null:
				push_error("failed to load " + f)
				failed = true
	print("[selftest] instantiating scenes")
	for sc in ["ranger", "store", "scrapbook"]:
		var ps: PackedScene = load("res://scenes/%s.tscn" % sc)
		_prepare_game()
		var inst := ps.instantiate()
		root.add_child(inst)
		await process_frame
		await process_frame
		if sc == "store":
			for k in 40:
				Input.action_press("move_up")
				await process_frame
			Input.action_release("move_up")
			await process_frame
		await _shot(sc)
		inst.queue_free()
		await process_frame
	print("[selftest] text budget")
	_check_text_budget()
	print("[selftest] party picker")
	await _check_party_picker()
	var who := party_id if party_id != "" else ("default" if guest_ids.is_empty() else ",".join(guest_ids))
	print("[selftest] playing a trip at %s, seed %d, party %s" % [site_id, seed_v, who])
	_prepare_game()
	var cs: PackedScene = load("res://scenes/camp.tscn")
	camp = cs.instantiate()
	root.add_child(camp)
	current_scene = camp
	start_msec = Time.get_ticks_msec()


func _prepare_game() -> void:
	var g = root.get_node("Game")
	g.seed_value = seed_v
	g.reset()
	if party_id != "":
		for pr in g.PARTIES:
			if pr["id"] == party_id:
				g.set_party(pr["guests"])
	elif not guest_ids.is_empty():
		g.set_party(guest_ids)
	for s in g.SITES:
		if s["id"] == site_id:
			g.site = s
	g.budget -= int(g.site["price"]) * 3
	g.info = ["guide", "ranger"]
	g.budget -= 40
	var want := ["tent_bud", "pad_foam", "bag_sum", "rations", "stove_can", "cookkit", "mallows", "firestart", "bugkit", "dogline", "hangkit", "cards", "headlamps", "chairs"]
	if g.site["driveIn"]:
		want += ["cooler", "firewood", "canopy"]
	else:
		want += ["filter"]
	for id in want:
		var gear = g.gear_by_id(id)
		if g.can_afford(gear) == "":
			g.gear.append(id)
			g.budget -= int(gear["price"])
	g.roll_weather()
	g.day = 1
	g.phase = "afternoon"


func _check_party_picker() -> void:
	## Drives the ranger station's guest sheet with real input, then checks every
	## kid x adult x dog combination against the one-guest-per-role rule.
	var g = root.get_node("Game")
	g.seed_value = seed_v
	var ranger: Node = (load("res://scenes/ranger.tscn") as PackedScene).instantiate()
	root.add_child(ranger)
	await process_frame
	await process_frame
	var press := func(action: String) -> void:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = true
		ranger._unhandled_input(ev)
	# walk the counter to GUESTS and open the sheet
	press.call("move_down")
	for i in 5:
		press.call("move_left")
	if ranger.SLOTS[ranger.cursor] != "guests":
		_fail("picker: counter did not reach GUESTS")
	press.call("interact")
	if not ranger.picker_open:
		_fail("picker: GUESTS did not open the guest sheet")
	# quick picks: every pre-made party, by id, in order
	for i in g.PARTIES.size():
		press.call("move_right")
		var pr: Dictionary = g.PARTIES[(i + 1) % g.PARTIES.size()]
		var want: Array = pr["guests"].duplicate()
		var got: Array = g.party_ids()
		want.sort()
		got.sort()
		if g.party_id != pr["id"] or want != got:
			_fail("picker: quick pick %s gave %s (%s)" % [pr["id"], str(got), g.party_id])
	# each role row cycles nobody + every guest of that role and comes home
	for ri in g.ROLES.size():
		press.call("move_down")
		var role: String = g.ROLES[ri]
		var start: String = g.rid(role)
		var n: int = g.role_options(role).size()
		for k in n:
			press.call("move_right")
			_check_slots(g, "cycling " + role)
		if g.rid(role) != start:
			_fail("picker: %s row did not cycle back to %s" % [role, start])
	# every combination through the same entry point the sheet uses
	for kid in g.role_options("kid"):
		for adult in g.role_options("adult"):
			for dog in g.role_options("dog"):
				g.set_party([])
				g.set_role("kid", kid)
				g.set_role("adult", adult)
				g.set_role("dog", dog)
				_check_slots(g, "%s/%s/%s" % [kid, adult, dog])
				var want := 0
				for x in [kid, adult, dog]:
					if x != "":
						want += 1
				if g.PARTY.size() != want:
					_fail("picker: %s/%s/%s gave %d guests" % [kid, adult, dog, g.PARTY.size()])
	# a second guest of a filled role is refused, not stacked
	g.set_party(["juno", "wren", "marcus"])
	if g.rid("kid") != "juno" or g.PARTY.size() != 2:
		_fail("picker: a second kid was let in")
	# nobody coming: the sheet says so, and BOOK IT refuses
	g.set_party([])
	press.call("interact")
	if ranger.picker_open:
		_fail("picker: E did not close the guest sheet")
	ranger.cursor = ranger.SLOTS.find("book")
	ranger._activate()
	if not g.site.is_empty():
		_fail("picker: booked a trip with nobody on it")
	ranger.queue_free()
	await process_frame
	print("[selftest] party picker %s" % ("FAILED" if failed else "ok"))


func _check_slots(g, ctx: String) -> void:
	var seen := {}
	for guest in g.PARTY:
		var r: String = guest["role"]
		if seen.has(r):
			_fail("picker: two %ss at %s" % [r, ctx])
		seen[r] = true
		if g.rid(r) != guest["id"]:
			_fail("picker: %s slot disagrees with the party at %s" % [r, ctx])
	if g.party_id != g.matching_party():
		_fail("picker: party_id %s is stale at %s" % [g.party_id, ctx])


func _fail(msg: String) -> void:
	push_error(msg)
	failed = true


func _check_text_budget() -> void:
	## Every string in data/*.json must fit in two lines of the widest label (100 chars).
	var worst := 0
	for path in ["res://data/sites.json", "res://data/gear.json", "res://data/party.json", "res://data/verdicts.json"]:
		var f := FileAccess.open(path, FileAccess.READ)
		var txt := f.get_as_text()
		var re := RegEx.new()
		re.compile("\"([^\"\\\\]|\\\\.){201,}\"")
		for m in re.search_all(txt):
			push_error("string over two lines in %s: %s" % [path, m.get_string().substr(0, 60)])
			failed = true
		worst = max(worst, txt.length())
	print("[selftest] text budget ok")


func _process(delta: float) -> bool:
	if done:
		return true
	var g = root.get_node("Game")
	if current_scene != null and current_scene.name == "Scrapbook":
		print("[selftest] scrapbook reached. verdict: %s" % g.verdict()["title"])
		print("[selftest] journal entries: %d, shots: %d" % [g.journal.size(), g.shots.size()])
		await _shot("scrapbook")
		_finish()
		return true
	if camp == null or not is_instance_valid(camp):
		return false
	var wall := (Time.get_ticks_msec() - start_msec) / 1000.0
	if wall > max_wall:
		push_error("trip did not finish in %d s: busy=%s mg=%s sleeping=%s phase=%s t=%.1f/%.1f departing=%s kind=%s round=%d marker=%.2f what=%s carrying=%s" % [int(max_wall), camp.busy, camp.mg.active, camp.sleeping, g.phase, camp.phase_t, camp.phase_len, camp.departing, camp.mg.kind, camp.mg.round_i, camp.mg.marker, str(camp.mg.get_meta("what", "?")), camp.carrying])
		failed = true
		_finish()
		return true
	if not phase_seen.has(g.phase + str(g.day)):
		phase_seen[g.phase + str(g.day)] = true
		print("[selftest] day %d %s  moods=%s  budget=%d" % [g.day, g.phase, str(g.moods), g.budget])
		pending_shot = "camp_d%d_%s" % [g.day, g.phase]
		_delayed_shot(pending_shot, 0.6 if g.phase != "night" else 2.5)
		if g.phase == "night":
			_delayed_shot(pending_shot + "_late", 3.5)
		if g.phase == "dusk":
			_delayed_shot(pending_shot + "_late", 3.0)
	if camp.get("departing") == true:
		return false
	# the whole trip at 8x, but the monkey keeps working
	if camp.get("sleeping") == false and not camp.get("busy") and not camp.mg.active:
		# daytime is 2.5x longer than night now; run it faster so a trip still
		# takes the monkey about the same wall-clock time
		camp.time_scale = 8.0 if g.phase == "night" else 20.0
	monkey_t += delta
	if monkey_t > 0.35:
		monkey_t = 0.0
		_monkey()
	return false


func _monkey() -> void:
	if camp.mg.active:
		# finish whatever minigame is up; a competent monkey waits for the green
		Input.action_press("interact")
		var m = camp.mg
		var x: float = m.marker * 221
		var in_zone: bool = x >= m.zone.position.x and x <= m.zone.position.x + m.zone.size.x
		if m.kind in ["timing", "throw"] and not in_zone and m.t < 6.0:
			return
		if m.kind == "roast" and m.marker < 0.6:
			return
		var ev := InputEventAction.new()
		ev.action = "interact"
		ev.pressed = true
		camp.mg._unhandled_input(ev)
		return
	Input.action_release("interact")
	if camp.busy:
		return
	var g = root.get_node("Game")
	var inter: Array = camp.interactables
	if inter.is_empty():
		return
	# prefer the things the phase wants
	var want := ""
	match g.phase:
		"afternoon":
			if camp.tent == "packed":
				want = "tent"
			elif camp.carrying == "canopy":
				want = ""
			elif not camp.water_today:
				want = "spigot" if camp.props.has("spigot") else "water"
		"dusk":
			if camp.carrying == "food":
				want = "cooler" if camp.props.has("cooler") else "table"
			elif camp.food_at == "table" and g.rng.randf() < 0.5:
				want = "food"
			elif camp.fire == "cold" and camp.wood > 0:
				want = "fire"
		"night":
			if camp.phase_t > 6.0:
				want = "tent"
	var pick: Dictionary = inter[g.rng.randi_range(0, inter.size() - 1)]
	if want != "":
		for it in inter:
			if it["name"] == want:
				pick = it
	var node: Node2D = pick["node"]
	if not is_instance_valid(node):
		return
	camp.player.position = node.position + Vector2(8, 10)
	camp._update_near()
	if camp.near.is_empty() and camp.carrying != "":
		camp.player.position = camp.map.anchors["camp"] + Vector2(g.rng.randf_range(-40, 40), g.rng.randf_range(-30, 30))
		camp._update_near()
	if not camp.near.is_empty():
		var ev := InputEventAction.new()
		ev.action = "interact"
		ev.pressed = true
		camp._unhandled_input(ev)


func _delayed_shot(name: String, sec: float) -> void:
	if shots_dir == "":
		return
	await create_timer(sec).timeout
	await _shot(name)


func _shot(name: String) -> void:
	if shots_dir == "":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png("%s/%s.png" % [shots_dir, name])


func _finish() -> void:
	done = true
	print("[selftest] %s" % ("FAILED" if failed else "OK"))
	quit(1 if failed else 0)
