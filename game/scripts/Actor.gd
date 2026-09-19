class_name Actor
extends Node2D
## A sprite that walks somewhere. Companions, dog, wildlife, player all use it.

var sheet: Sheet
var speed := 60.0
var target := Vector2.ZERO
var moving := false
var facing := "s"
var id := ""
var walk_prefix := "walk_"
var idle_anim := ""          # if set, used instead of idle_<dir>
var map: CampMap
var on_arrive: Callable
var carry_icon: TextureRect
var wobble := 0.0
var frozen := false


static func make(sheet_name: String, actor_id: String, spd: float, m: CampMap) -> Actor:
	var a := Actor.new()
	a.id = actor_id
	a.speed = spd
	a.map = m
	a.sheet = Sheet.make(sheet_name, "idle_s")
	a.add_child(a.sheet)
	a.y_sort_enabled = true
	return a


func go(p: Vector2, cb: Callable = Callable()) -> void:
	target = p
	moving = true
	on_arrive = cb


func stop() -> void:
	moving = false
	on_arrive = Callable()


func face(p: Vector2) -> void:
	facing = Sheet.dir8(p - position)
	idle()


func idle() -> void:
	if idle_anim != "" and sheet.has_anim(idle_anim):
		sheet.play(idle_anim)
	else:
		sheet.play("idle_" + facing)


func play(a: String) -> void:
	sheet.play(a, true)


func step(delta: float, v: Vector2, prefix: String = "") -> void:
	## Move by a direction vector (player input), respecting the map.
	if frozen:
		return
	if v.length() < 0.01:
		if sheet.anim.begins_with("walk_") or sheet.anim.begins_with("run_"):
			idle()
		return
	var np := position + v.normalized() * speed * delta
	if map and not map.is_walkable(np):
		var nx := Vector2(np.x, position.y)
		var ny := Vector2(position.x, np.y)
		if map.is_walkable(nx):
			np = nx
		elif map.is_walkable(ny):
			np = ny
		else:
			np = position
	position = np
	facing = Sheet.dir8(v)
	var pre := prefix if prefix != "" else walk_prefix
	if not sheet.has_anim(pre + facing):
		pre = "walk_"
	sheet.play(pre + facing)


func _process(delta: float) -> void:
	if frozen or not moving:
		return
	var d := target - position
	if d.length() < 3.0:
		position = target
		moving = false
		idle()
		if on_arrive.is_valid():
			var cb := on_arrive
			on_arrive = Callable()
			cb.call()
		return
	var v := d.normalized()
	var np := position + v * speed * delta
	if map and not map.is_walkable(np):
		# slide around water: try the axis that works, else give up
		var nx := Vector2(np.x, position.y)
		var ny := Vector2(position.x, np.y)
		if map.is_walkable(nx):
			np = nx
		elif map.is_walkable(ny):
			np = ny
		else:
			moving = false
			idle()
			return
	position = np
	facing = Sheet.dir8(v)
	var pre := walk_prefix
	if not sheet.has_anim(pre + facing):
		pre = "walk_"
	sheet.play(pre + facing)


func set_carry(icon_name: String) -> void:
	if carry_icon:
		carry_icon.queue_free()
		carry_icon = null
	if icon_name == "":
		return
	carry_icon = UI.icon(icon_name)
	carry_icon.position = Vector2(-8, -46)
	add_child(carry_icon)
