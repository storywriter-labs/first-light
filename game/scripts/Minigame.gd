class_name Minigame
extends CanvasLayer
## Tiny overlay minigames. One at a time. Emits done(result: Dictionary).
##  timing: press E when the marker is in the green. {rounds, green, sweep} -> {hits, misses}
##  hold:   hold E to fill.                          {seconds}              -> {}
##  wait:   fills by itself.                         {seconds}              -> {}
##  roast:  gauge rises; E pulls the marshmallow.    {rounds}               -> {golden, pale, burnt}
##  throw:  marker sweeps an arc; E when in the zone.{tries, zone}          -> {hit}

signal done(result: Dictionary)

var kind := ""
var opts := {}
var t := 0.0
var marker := 0.0
var dir := 1.0
var round_i := 0
var result := {}
var panel: PanelContainer
var title: Label
var sub: Label
var bar_bg: ColorRect
var bar_fg: ColorRect
var zone: ColorRect
var mark: ColorRect
var active := false
var cooldown := 0.0
var wobble := 0.0


func _ready() -> void:
	layer = 20
	panel = UI.panel("panel_dark")
	panel.position = Vector2((UI.W - 240) / 2, UI.H - 110)
	panel.size = Vector2(240, 54)
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	panel.add_child(vb)
	title = UI.label("", "sun")
	sub = UI.label("", "paper")
	vb.add_child(title)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(224, 12)
	vb.add_child(bar)
	bar_bg = ColorRect.new()
	bar_bg.color = UI.col("slate_dark")
	bar_bg.size = Vector2(224, 12)
	bar.add_child(bar_bg)
	zone = ColorRect.new()
	zone.color = UI.col("spring")
	zone.size = Vector2(60, 12)
	bar.add_child(zone)
	bar_fg = ColorRect.new()
	bar_fg.color = UI.col("sky")
	bar_fg.size = Vector2(0, 12)
	bar.add_child(bar_fg)
	mark = ColorRect.new()
	mark.color = UI.col("white")
	mark.size = Vector2(3, 16)
	mark.position = Vector2(0, -2)
	bar.add_child(mark)
	vb.add_child(sub)
	visible = false


func start(k: String, o: Dictionary) -> void:
	kind = k
	opts = o
	t = 0.0
	marker = 0.0
	dir = 1.0
	round_i = 0
	cooldown = 0.0
	result = {"hits": 0, "misses": 0, "golden": 0, "pale": 0, "burnt": 0, "hit": false}
	active = true
	visible = true
	zone.visible = false
	bar_fg.size.x = 0
	mark.visible = false
	match kind:
		"timing":
			title.text = o.get("title", "stake %d of %d — E in the green" % [1, int(o["rounds"])])
			zone.visible = true
			mark.visible = true
			_place_zone()
		"hold":
			title.text = o.get("title", "hold E")
		"wait":
			title.text = o.get("title", "wait")
		"roast":
			title.text = "marshmallow %d of %d — E to pull it off" % [1, int(o["rounds"])]
			zone.visible = true
			zone.position.x = 224 * 0.55
			zone.size.x = 224 * 0.3
			mark.visible = true
		"throw":
			title.text = "rope throw — E when the marker is on the branch"
			zone.visible = true
			zone.position.x = 224 * 0.68
			zone.size.x = 224 * float(o.get("zone", 0.14))
			mark.visible = true
	sub.text = o.get("sub", "")


func _place_zone() -> void:
	var g := float(opts.get("green", 0.3))
	var w := 224 * g
	var rng := Game.rng
	zone.size.x = w
	zone.position.x = rng.randf_range(20, 224 - w - 20)


func _process(delta: float) -> void:
	if not active:
		return
	t += delta
	cooldown = max(0.0, cooldown - delta)
	match kind:
		"timing":
			var sweep := float(opts.get("sweep", 1.1))
			marker += dir * delta / sweep
			if marker >= 1.0:
				marker = 1.0
				dir = -1.0
			elif marker <= 0.0:
				marker = 0.0
				dir = 1.0
			mark.position.x = marker * 221
		"hold":
			if Input.is_action_pressed("interact"):
				marker += delta / float(opts.get("seconds", 3.0))
			bar_fg.size.x = clampf(marker, 0, 1) * 224
			if marker >= 1.0:
				_finish()
		"wait":
			marker += delta / float(opts.get("seconds", 5.0))
			bar_fg.size.x = clampf(marker, 0, 1) * 224
			if marker >= 1.0:
				_finish()
		"roast":
			marker += delta / 3.4
			wobble += delta * 12
			mark.position.x = clampf(marker, 0, 1) * 221
			mark.color = UI.col("white") if marker < 0.55 else (UI.col("twine") if marker < 0.85 else UI.col("ink"))
			if marker >= 1.15:
				_roast_round("burnt")
		"throw":
			marker += dir * delta / 0.9
			if marker >= 1.0:
				marker = 1.0
				dir = -1.0
			elif marker <= 0.0:
				marker = 0.0
				dir = 1.0
			mark.position.x = marker * 221


func _unhandled_input(event: InputEvent) -> void:
	if not active or cooldown > 0:
		return
	if event.is_action_pressed("cancel") and kind != "wait":
		active = false
		visible = false
		result["cancelled"] = true
		done.emit(result)
		return
	if not event.is_action_pressed("interact"):
		return
	match kind:
		"timing":
			var x := marker * 221
			var hit := x >= zone.position.x and x <= zone.position.x + zone.size.x
			if hit:
				result["hits"] += 1
			else:
				result["misses"] += 1
			round_i += 1
			sub.text = ("solid." if hit else opts.get("miss_word", "bent.")) + "  %d in, %d bad" % [result["hits"], result["misses"]]
			if round_i >= int(opts["rounds"]):
				cooldown = 0.5
				_finish_later()
			else:
				title.text = "stake %d of %d — E in the green" % [round_i + 1, int(opts["rounds"])]
				_place_zone()
				marker = 0.0
				dir = 1.0
				cooldown = 0.2
		"roast":
			if marker < 0.55:
				_roast_round("pale")
			elif marker < 0.85:
				_roast_round("golden")
			else:
				_roast_round("burnt")
		"throw":
			var x := marker * 221
			var hit := x >= zone.position.x and x <= zone.position.x + zone.size.x
			round_i += 1
			if hit:
				result["hit"] = true
				sub.text = "over the branch. first try." if round_i == 1 else "over the branch."
				cooldown = 0.5
				_finish_later()
			elif round_i >= int(opts.get("tries", 3)):
				sub.text = "the rope is in a bush. that's the hang."
				cooldown = 0.5
				_finish_later()
			else:
				sub.text = ["short.", "over, but it came back.", "hit Marcus."][mini(round_i - 1, 2)]
				marker = 0.0
				dir = 1.0
				cooldown = 0.2


func _roast_round(word: String) -> void:
	result[word] += 1
	round_i += 1
	sub.text = {"pale": "pale. Juno eats it anyway.", "golden": "golden. Juno approves.", "burnt": "on fire. Juno eats it anyway."}[word]
	if round_i >= int(opts["rounds"]):
		cooldown = 0.5
		_finish_later()
	else:
		title.text = "marshmallow %d of %d — E to pull it off" % [round_i + 1, int(opts["rounds"])]
		marker = 0.0
		cooldown = 0.3


func _finish_later() -> void:
	active = false
	await get_tree().create_timer(0.7).timeout
	visible = false
	done.emit(result)


func _finish() -> void:
	active = false
	visible = false
	done.emit(result)
