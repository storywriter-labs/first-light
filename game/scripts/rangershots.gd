extends SceneTree
## Layout check for the booking terminal, the twin of spotshots.gd.
##   xvfb-run godot --path game --script res://scripts/rangershots.gd -- --out /tmp/shots
## Shots: <site>_cold (nothing bought), <site>_known (everything bought),
## plus millers_reviews (the sheet) and cedar_counter (the counter lit), and the
## guest sheet: guests_quick (a quick pick), guests_custom (a hand-built party,
## a role row lit), guests_empty (nobody coming), plus the card and counter
## with a hand-built party (card_custom) and with nobody (card_empty).

var out := "."


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			out = args[i + 1]
	await process_frame
	var g = root.get_node("Game")
	g.seed_value = 7
	var scene := (load("res://scenes/ranger.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	current_scene = scene
	for i in 10:
		await process_frame
	for site_i in g.SITES.size():
		var id: String = g.SITES[site_i]["id"]
		g.info = []
		scene.page = site_i
		scene.zone = 0
		scene._refresh()
		await _shot("%s_cold" % id)
		g.info = ["guide", "forum", "ranger"]
		scene._refresh()
		await _shot("%s_known" % id)
	g.info = []
	scene.page = 0
	scene._refresh()
	scene._toggle_reviews()
	await _shot("millers_reviews")
	scene._toggle_reviews()
	scene.page = 2
	scene.zone = 1
	scene.cursor = 2
	scene._refresh()
	await _shot("cedar_counter")

	# the guest sheet
	g.set_party(g.PARTIES[0]["guests"])
	scene._toggle_picker()
	await _shot("guests_quick")
	g.set_party(["wren", "priya"])
	scene.pick_row = 2
	scene._draw_picker()
	await _shot("guests_custom")
	scene._toggle_picker()
	scene.cursor = 0
	scene._refresh()
	await _shot("card_custom")
	g.set_party([])
	scene._toggle_picker()
	scene.pick_row = 3
	scene._draw_picker()
	await _shot("guests_empty")
	scene._toggle_picker()
	scene.cursor = 5
	scene._refresh()
	await _shot("card_empty")
	quit(0)


func _shot(name: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("%s/ranger_%s.png" % [out, name])
