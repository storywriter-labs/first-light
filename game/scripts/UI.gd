extends Node
## Autoload "UI": bitmap font, palette colors, panel styleboxes, small widget helpers.

## The game's base resolution. project.godot renders this at 2x into a
## 1600x900 window. Every screen lays itself out from these, never from literals.
const W := 800
const H := 450
const CHAR_W := 6            # the bitmap font is monospaced, at the base size
const FONT_SIZE := 8         # the size font.fnt is drawn at
const BIG := 16              # the only other size that stays crisp: an exact 2x

var font: FontFile
var theme: Theme
var palette: Array = []      # Color list, index = tools/palette.py index
var names: Dictionary = {}   # name -> index
var icons_tex: Texture2D
var icons_meta: Dictionary = {}
var weather_tex: Texture2D
var weather_meta: Dictionary = {}
var attrs_tex: Texture2D
var attrs_meta: Dictionary = {}
var scanlines: bool = false
var _scan_layer: CanvasLayer


func _ready() -> void:
	var pj = Game._json("res://data/palette.json")
	for i in pj["colors"].size():
		palette.append(Color.html(pj["colors"][i]))
		names[pj["names"][i]] = i
	# the imported resource, not load_bitmap_font(): an export ships only the
	# imported copy of font.fnt, so parsing the raw file fails outside the editor.
	font = load("res://assets/ui/font.fnt")
	# a bitmap font renders only at the size it was drawn unless told otherwise;
	# INTEGER_ONLY lets a label ask for BIG (16) and get an exact, crisp 2x.
	font.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_INTEGER_ONLY
	theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = 8
	theme.set_stylebox("panel", "Panel", panel_box("panel"))
	theme.set_stylebox("panel", "PanelContainer", panel_box("panel"))
	theme.set_color("font_color", "Label", col("ink"))
	get_window().theme = theme
	icons_tex = load("res://assets/sprites/icons.png")
	icons_meta = Game._json("res://assets/sprites/icons.json")
	weather_tex = load("res://assets/ui/weather.png")
	weather_meta = Game._json("res://assets/ui/weather.json")
	attrs_tex = load("res://assets/ui/attrs.png")
	attrs_meta = Game._json("res://assets/ui/attrs.json")
	scanlines = bool(Game.cfg("scanlines", false))
	_scan_layer = CanvasLayer.new()
	_scan_layer.layer = 100
	add_child(_scan_layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = ShaderMaterial.new()
	rect.material.shader = load("res://shaders/scanlines.gdshader")
	_scan_layer.add_child(rect)
	_scan_layer.visible = scanlines


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_scanlines"):
		scanlines = not scanlines
		_scan_layer.visible = scanlines


func col(name: String) -> Color:
	return palette[names[name]]


func char_w(size: int = FONT_SIZE) -> int:
	## Width of one character at `size`. The font only ever renders at 8 or 16.
	return CHAR_W * size / FONT_SIZE


func panel_box(which: String = "panel", margin: int = 6) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/%s.png" % which)
	sb.texture_margin_left = 8
	sb.texture_margin_right = 8
	sb.texture_margin_top = 8
	sb.texture_margin_bottom = 8
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin
	sb.content_margin_bottom = margin
	return sb


func label(text: String, color: String = "ink", wrap: bool = false, size: int = FONT_SIZE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col(color))
	if size != FONT_SIZE:
		l.add_theme_font_size_override("font_size", size)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func clipped(l: Label) -> Label:
	## A label that shortens itself instead of pushing its neighbours off-screen.
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func panel(which: String = "panel", margin: int = 6) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_box(which, margin))
	return p


func icon(name: String) -> TextureRect:
	## 16x16 gear/UI icon from the Blender-rendered icon sheet.
	var t := TextureRect.new()
	t.texture = icon_texture(name)
	t.custom_minimum_size = Vector2(16, 16)
	t.stretch_mode = TextureRect.STRETCH_KEEP
	return t


func icon_texture(name: String) -> AtlasTexture:
	var at := AtlasTexture.new()
	at.atlas = icons_tex
	var a: Dictionary = icons_meta["anims"]
	var row: int = a[name]["row"] if a.has(name) else 0
	at.region = Rect2(0, row * 16, 16, 16)
	return at


func attr_icon(name: String) -> TextureRect:
	## 16x16 site-attribute glyph from assets/ui/attrs.png. Unknown names fall
	## back to the grey "?" tile, which is the honest answer anyway.
	var icons: Dictionary = attrs_meta["icons"]
	var at := AtlasTexture.new()
	at.atlas = attrs_tex
	at.region = Rect2(int(icons[name] if icons.has(name) else icons["unknown"]) * 16, 0, 16, 16)
	var t := TextureRect.new()
	t.texture = at
	t.custom_minimum_size = Vector2(16, 16)
	t.stretch_mode = TextureRect.STRETCH_KEEP
	return t


func chip(icon_name: String, key: String, value: String, tone: String = "ink", known: bool = true) -> PanelContainer:
	## The unit the booking card is built from: a glyph, the thing it measures,
	## and one short word for the answer. An unknown chip is greyed and shows
	## "?" — the row of them is the whole sales pitch for the guidebook.
	var p := panel("panel", 3)
	p.clip_contents = true
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(hb)
	hb.add_child(attr_icon(icon_name if known else "unknown"))
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vb.add_child(clipped(label(key, "ash")))
	vb.add_child(clipped(label(value if known else "?", tone if known else "raccoon")))
	hb.add_child(vb)
	if not known:
		p.modulate = Color(1, 1, 1, 0.72)
	return p


func weather_icon(sky: String, scale: int = 1) -> TextureRect:
	var at := AtlasTexture.new()
	at.atlas = weather_tex
	at.region = Rect2(int(weather_meta["icons"][sky]) * 16, 0, 16, 16)
	var t := TextureRect.new()
	t.texture = at
	t.custom_minimum_size = Vector2(16 * scale, 16 * scale)
	t.stretch_mode = TextureRect.STRETCH_SCALE if scale > 1 else TextureRect.STRETCH_KEEP
	return t


func portrait(who: String, mood_index: int) -> TextureRect:
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/sprites/portrait_%s.png" % who)
	at.region = Rect2(mood_index * 32, 0, 32, 32)
	var t := TextureRect.new()
	t.texture = at
	t.stretch_mode = TextureRect.STRETCH_KEEP
	return t


func meter(value: float, max_value: float, width: int = 60, good: String = "spring", bad: String = "red") -> Control:
	## A chunky bar. Red when over.
	var c := Control.new()
	c.custom_minimum_size = Vector2(width, 6)
	var bg := ColorRect.new()
	bg.color = col("slate_dark")
	bg.size = Vector2(width, 6)
	c.add_child(bg)
	var fg := ColorRect.new()
	fg.color = col(bad if value > max_value else good)
	fg.position = Vector2(1, 1)
	fg.size = Vector2(clampf(value / max(max_value, 0.001), 0.0, 1.0) * (width - 2), 4)
	c.add_child(fg)
	return c


func fit_two_lines(text: String, chars_per_line: int) -> String:
	## Text budget guard: anything longer than two lines gets cut with an ellipsis.
	return fit_lines(text, chars_per_line, 2)


func fit_lines(text: String, chars_per_line: int, lines: int = 2) -> String:
	## Two lines is the budget for anything the player reads while something
	## else is happening. A card they are sitting and studying can afford more.
	var limit := chars_per_line * lines
	if text.length() <= limit:
		return text
	return text.substr(0, limit - 1) + "…"


func fit_px(text: String, width: float, size: int = FONT_SIZE) -> String:
	## One line, guaranteed to fit in `width` pixels. The font is monospaced,
	## so this is division -- but at `size` 16 a character is 12px, not 6.
	var n := int(width / float(char_w(size)))
	if text.length() <= n:
		return text
	return text.substr(0, maxi(n - 1, 0)) + "…"
