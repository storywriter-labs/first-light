extends SceneTree
## Layout check: stands Patch at each place worth looking at and saves a
## screenshot of it, so crowding shows up as a picture rather than arithmetic.
##   xvfb-run godot --path game --script res://scripts/spotshots.gd -- --site cedar --out /tmp/shots
## Shots: <site>_table, _fire, _tent, _store, _trailhead, _water, _swim, _sleep.

var site_id := "cedar"
var out := "."


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--site" and i + 1 < args.size():
			site_id = args[i + 1]
		if args[i] == "--out" and i + 1 < args.size():
			out = args[i + 1]
	await process_frame
	var g = root.get_node("Game")
	g.seed_value = 7
	g.reset()
	for s in g.SITES:
		if s["id"] == site_id:
			g.site = s
	g.gear = ["tent_bud", "pad_foam", "bag_sum", "rations", "stove_can", "cookkit", "mallows", "bugkit",
		"dogline", "hangkit", "cards", "headlamps", "chairs", "lantern", "bearcan", "hammock"]
	if g.site["driveIn"]:
		g.gear += ["cooler", "firewood", "canopy"]
	g.roll_weather()
	g.weather = ["sun", "sun", "sun"]
	g.day = 1
	g.phase = "afternoon"
	var camp: Node = (load("res://scenes/camp.tscn") as PackedScene).instantiate()
	root.add_child(camp)
	current_scene = camp
	for i in 10:
		await process_frame
	var m = camp.map
	var spots := {"table": m.anchors["table"] + Vector2(10, 40), "fire": m.anchors["fire"] + Vector2(0, 30),
		"tent": m.anchors["camp"], "trailhead": m.anchors["trail"] + Vector2(0, 40)}
	for k in ["store", "swim", "water", "spigot"]:
		if m.anchors.has(k) and m.anchors[k].x > 0:
			spots[k] = m.anchors[k] + Vector2(20, 70 if k == "store" else 10)
	for k in spots:
		camp.player.position = spots[k]
		await _shot(k)
	# bedtime: pitch the tent where it lies, skip to night, sleep
	camp.tent = "pitched"
	camp.tent_pos = camp.tent_node.position
	camp.set_state("tent", "pitched")
	camp.player.position = camp.tent_node.position + Vector2(40, 60)
	camp._start_phase("night")
	await create_timer(3.0).timeout
	camp._sleep()
	await create_timer(3.5).timeout
	await _shot("sleep")
	quit(0)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/%s_%s.png" % [out, site_id, name])
