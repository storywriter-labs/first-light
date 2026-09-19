class_name Sheet
extends Sprite2D
## A Sprite2D driven by a render_sprites.py atlas (png + json).

var meta: Dictionary = {}
var anims: Dictionary = {}
var anim: String = ""
var frame_i: int = 0
var t: float = 0.0
var playing: bool = true
var fps_scale: float = 1.0
var finished: bool = false
var sheet_name: String = ""


static func make(name: String, first: String = "") -> Sheet:
	var s := Sheet.new()
	s.setup(name)
	if first != "":
		s.play(first)
	return s


func setup(name: String) -> void:
	sheet_name = name
	texture = load("res://assets/sprites/%s.png" % name)
	meta = Game._json("res://assets/sprites/%s.json" % name)
	anims = meta["anims"]
	hframes = int(meta["cols"])
	vframes = int(meta["rows"])
	var fw := float(meta["frame_w"])
	var fh := float(meta["frame_h"])
	var pv: Array = meta["pivot"]
	offset = Vector2(fw / 2.0 - float(pv[0]), fh / 2.0 - float(pv[1]))
	centered = true
	texture_filter = TEXTURE_FILTER_NEAREST


func has_anim(a: String) -> bool:
	return anims.has(a)


func play(a: String, restart: bool = false) -> void:
	if not anims.has(a):
		return
	if a == anim and not restart:
		return
	anim = a
	frame_i = 0
	t = 0.0
	finished = false
	playing = true
	flip_h = bool(anims[a].get("mirror", false))
	_apply()


func set_frame_of(a: String, i: int) -> void:
	anim = a
	frame_i = i
	playing = false
	flip_h = bool(anims[a].get("mirror", false))
	_apply()


func _apply() -> void:
	if anim == "":
		return
	var a: Dictionary = anims[anim]
	frame = int(a["row"]) * hframes + frame_i


func _process(delta: float) -> void:
	if not playing or anim == "":
		return
	var a: Dictionary = anims[anim]
	var n := int(a["frames"])
	if n <= 1:
		return
	t += delta * float(a["fps"]) * fps_scale
	if t >= 1.0:
		t -= 1.0
		frame_i += 1
		if frame_i >= n:
			if bool(a.get("loop", true)):
				frame_i = 0
			else:
				frame_i = n - 1
				finished = true
		_apply()


static func dir8(v: Vector2) -> String:
	if v.length() < 0.01:
		return "s"
	var a := rad_to_deg(atan2(v.y, v.x))  # screen: +y down
	a = fmod(a + 360.0 + 22.5, 360.0)
	var i := int(a / 45.0)
	return ["e", "se", "s", "sw", "w", "nw", "n", "ne"][i]
