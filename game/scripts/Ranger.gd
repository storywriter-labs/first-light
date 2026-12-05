extends Control
## Phase 1: the booking terminal at the ranger station.
##
## Layout, top to bottom: a phase breadcrumb; the listing card; the counter.
## The card is two columns -- the place on the left (blurb, who is coming,
## eventually a picture of the site), the numbers on the right (forecast,
## twelve attribute chips, the pack limit). The counter is five things to
## look at plus, set apart in its own bright panel, the one irreversible
## action on the screen.
##
## Left/Right pages the four listings; Down drops to the counter and Left/Right
## walks it; E confirms. Guests is the difficulty dial: the same site is a
## different trip depending on who Patch talked into coming. GUESTS opens the
## guest sheet over the card: a row of quick picks (the pre-made parties) and
## one row per role slot, same zoning -- Up/Down picks the row, Left/Right
## picks who, E closes.

const RACK_H := 68
const CARD_Y := 18
const CARD_H := UI.H - RACK_H - CARD_Y - 12
const PAD := 6
const INNER_W := UI.W - 16 - PAD * 2
const LEFT_W := 320   # the baked site thumbnail is 320x192
const THUMB_CROP := 8
const RIGHT_W := INNER_W - LEFT_W - 10
const BOOK_W := 210

## The counter, in order. Two of these are wired by hand; the middle three are
## the entries in party.json's `info` list.
const SLOTS := ["guests", "reviews", "guide", "forum", "ranger", "book"]
## What each purchasable fact is called on a chip, so the button that sells it
## and the chip that shows it use the same word.
const REVEAL_WORD := {"terrain": "ground", "hazard": "hazard", "bugs": "bugs",
	"neighbors": "neighbors", "hint": "a tip"}

var page := 0
var cursor := 5          # the counter starts on BOOK IT
var zone := 0            # 0 = paging the listings, 1 = walking the counter
var reviews_open := false
var picker_open := false
var pick_row := 0        # 0 = quick picks, then one row per role in Game.ROLES
var quick_i := 0         # the quick pick last shown, for paging from a hand-built party
var card: PanelContainer
var body: VBoxContainer
var rack: HBoxContainer
var overlay: PanelContainer
var budget_label: Label
var rack_buttons: Array = []


func _ready() -> void:
	Game.reset()
	_build()
	_refresh()


# ---------------------------------------------------------------- scaffolding

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = UI.col("bark")
	bg.set_anchors_preset(PRESET_FULL_RECT)
	add_child(bg)
	var top := HBoxContainer.new()
	top.position = Vector2(8, 4)
	top.size = Vector2(UI.W - 16, 10)
	add_child(top)
	top.add_child(UI.label("RANGER STATION", "sun"))
	top.add_child(_spacer(8))
	top.add_child(UI.label("PATCH", "white"))
	top.add_child(_spacer(12))
	top.add_child(UI.label("1 SITE", "white"))
	top.add_child(_spacer(6))
	top.add_child(UI.label("2 GEAR  3 TRIP  4 SCRAPBOOK", "fog"))
	top.add_child(_spacer(16))
	top.add_child(UI.label("←→ listing   ↑↓ counter   E choose", "raccoon"))
	top.add_child(_spacer(0, true))
	budget_label = UI.label("", "sun")
	top.add_child(budget_label)

	card = UI.panel("panel_dark", PAD)
	card.position = Vector2(8, CARD_Y)
	card.size = Vector2(UI.W - 16, CARD_H)
	card.clip_contents = true
	add_child(card)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	card.add_child(body)

	var rack_panel := UI.panel("panel_wood", PAD)
	rack_panel.position = Vector2(8, CARD_Y + CARD_H + 6)
	rack_panel.size = Vector2(UI.W - 16, RACK_H)
	rack_panel.clip_contents = true
	add_child(rack_panel)
	rack = HBoxContainer.new()
	rack.add_theme_constant_override("separation", 3)
	rack_panel.add_child(rack)

	# the reviews sheet, parked on top of the card until asked for
	overlay = UI.panel("panel_dark", 8)
	overlay.position = card.position
	overlay.size = card.size
	overlay.visible = false
	add_child(overlay)


func _spacer(w: int, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, 1)
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _gap(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(1, h)
	return c


func _wrapped(text: String, width: int, color: String = "paper", lines: int = 2) -> Label:
	var l := UI.label(UI.fit_lines(text, int(width / UI.CHAR_W), lines), color, true)
	l.custom_minimum_size = Vector2(width, 0)
	return l


# ---------------------------------------------------------------- the card

func _refresh() -> void:
	for c in body.get_children():
		c.queue_free()
	budget_label.text = "budget " + Game.money(Game.budget)
	var s: Dictionary = Game.SITES[page]
	body.add_child(_head(s))
	body.add_child(_gap(3))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 10)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(_left_column(s))
	cols.add_child(_right_column(s))
	body.add_child(cols)
	body.add_child(_foot(s))
	_build_rack(s)
	_mark_cursor()


func _head(s: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	line.add_child(UI.label("←", "sun" if zone == 0 else "ash", false, UI.BIG))
	var name_label := UI.clipped(UI.label(String(s["name"]), "white", false, UI.BIG))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name_label)
	line.add_child(UI.label("%d/%d" % [page + 1, Game.SITES.size()], "fog"))
	line.add_child(UI.label("→", "sun" if zone == 0 else "ash", false, UI.BIG))
	v.add_child(line)
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 6)
	sub.add_child(UI.attr_icon("car" if s["driveIn"] else "pack"))
	sub.add_child(UI.label(String(s["tag"]), "fog"))
	sub.add_child(_spacer(0, true))
	var price := int(s["price"])
	sub.add_child(UI.label("%s for 3 nights" % Game.money(price * 3), "sun", false, UI.BIG))
	sub.add_child(UI.label("(%s/night)" % Game.money(price), "fog"))
	v.add_child(sub)
	return v


func _left_column(s: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.custom_minimum_size = Vector2(LEFT_W, 0)
	v.add_child(_thumbnail(String(s["id"])))
	v.add_child(_gap(3))
	v.add_child(_wrapped(String(s["desc"]), LEFT_W, "paper", 3))
	v.add_child(_gap(4))
	v.add_child(UI.label("GOING WITH YOU — %s" % _party_name().to_upper(), "sun"))
	if Game.PARTY.is_empty():
		v.add_child(UI.label("· GUESTS, below, to invite someone", "fog"))
	for g in Game.PARTY:
		# the enthusiasm word is the difficulty dial, so it never gets clipped
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		row.custom_minimum_size = Vector2(LEFT_W, 0)
		var who := UI.clipped(UI.label("· %s, %s" % [g["name"], g["role_line"]], "paper"))
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(who)
		row.add_child(UI.label(Game.enthusiasm_word(int(g["enthusiasm"])), "twine"))
		v.add_child(row)
	return v


func _thumbnail(id: String) -> Control:
	## Baked by scripts/sitecards.gd from the same CampMap the trip is played
	## on, so the picture cannot drift from the place. Shown at 1:1 -- the only
	## honest scale for an 8px-per-tile map.
	var at := AtlasTexture.new()
	at.atlas = load("res://assets/ui/site_%s.png" % id)
	# one tile row off the top and bottom: all four maps pad there, and the
	## card needs the 16px more than it needs the padding
	at.region = Rect2(0, THUMB_CROP, LEFT_W, 192 - THUMB_CROP * 2)
	var t := TextureRect.new()
	t.texture = at
	t.custom_minimum_size = Vector2(LEFT_W, 192 - THUMB_CROP * 2)
	t.stretch_mode = TextureRect.STRETCH_KEEP
	return t


func _right_column(s: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UI.label("FORECAST", "raccoon"))
	var fc := HBoxContainer.new()
	fc.add_theme_constant_override("separation", 6)
	var days: Array = Game.forecast(s)
	for i in days.size():
		fc.add_child(_day_tile(i, days[i]))
	v.add_child(fc)
	v.add_child(_gap(4))
	v.add_child(UI.label("THE SITE", "raccoon"))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 3)
	for c in _chips(s):
		grid.add_child(c)
	v.add_child(grid)
	v.add_child(_gap(4))
	v.add_child(_pack_limit(s))
	if Game.revealed().has("hint"):
		# the ranger's tip is site information, so it sits with the chips
		v.add_child(_gap(4))
		v.add_child(_wrapped("ranger: " + String(s["hidden"]["hint"]), RIGHT_W, "shallows", 2))
	return v


func _day_tile(i: int, f: Dictionary) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var icon := UI.weather_icon(String(f["sky"]), 2)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(icon)
	var head := UI.label("DAY %d" % (i + 1), "fog")
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(head)
	var pct := int(f["rain"])
	var bar := UI.meter(float(pct), 100.0, 56, "lake", "lake")
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(bar)
	var n := UI.label("%d%% rain" % pct, "paper")
	n.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(n)
	return v


func _chips(s: Dictionary) -> Array:
	var h: Dictionary = s["hidden"]
	var sh: Dictionary = h["short"]
	var rev := Game.revealed()
	var wild := String(sh["wildlife"])
	var out := [
		_chip("GROUND", _ground_icon(String(sh["terrain"])), String(sh["terrain"]), rev.has("terrain")),
		_chip("HAZARD", "hazard", String(sh["hazard"]), rev.has("hazard")),
		_chip("BUGS", "bugs", String(sh["bugs"]), rev.has("bugs")),
		_chip("NEIGHBORS", "neighbors", String(sh["neighbors"]), rev.has("neighbors")),
		_chip("WILDLIFE", "bear" if wild.contains("bear") else "raccoon", wild, true),
		_chip("SHADE", "shade", String(sh["shade"]), true),
		_chip("WATER", "water", String(sh["water"]), true),
		_chip("SWIMMING", "swim", "yes" if h["swim"] else "no", true),
		_chip("FIRES", "fire", _fire_word(h), true),
		_chip("CAMP STORE", "store", "yes" if h["store"] else "no", true),
		_chip("SHOWERS", "showers", "yes" if h["showers"] else "no", true),
		_chip("NIGHT LOW", "cold", "%d°F" % int(h["lowTemp"]), true),
	]
	for c in out:
		c.custom_minimum_size = Vector2(0, 26)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return out


func _chip(key: String, icon_name: String, value: String, known: bool) -> PanelContainer:
	return UI.chip(icon_name, key, value, _tone(key, value), known)


func _ground_icon(v: String) -> String:
	if v.contains("rock"):
		return "rocky"
	return "sloped" if v.contains("slope") else "flat"


func _fire_word(h: Dictionary) -> String:
	if not bool(h["fires"]):
		return "not allowed"
	return "gather wood" if bool(h["gatherWood"]) else "buy wood"


func _tone(key: String, v: String) -> String:
	## Green when it helps, orange when it will cost you something, red when it
	## is the thing that ruins the trip. Read against the paper chip, not the
	## dark card, so these are the dark ends of the ramps.
	match key:
		"HAZARD":
			return "red"
		"BUGS":
			return "red" if v == "high" else ("ember" if v == "moderate" else "pine")
		"NEIGHBORS":
			if v.begins_with("very"):
				return "red"
			return "pine" if v == "none" else "ember"
		"GROUND":
			return "ember" if (v.contains("rock") or v.contains("slope")) else "pine"
		"SHADE":
			return "ember" if v == "none" else ("pine" if v == "full" else "ink")
		"WILDLIFE":
			return "red" if v.contains("bear") else "ember"
		"SWIMMING", "CAMP STORE", "SHOWERS":
			return "pine" if v == "yes" else "ash"
		"FIRES":
			return "ash" if v == "not allowed" else "pine"
		"NIGHT LOW":
			var t := int(v.to_int())
			return "red" if t < 45 else ("ember" if t < 52 else "ink")
	return "ink"


func _pack_limit(s: Dictionary) -> Control:
	## Every drive-in site allows the same load; Hollow Pine allows a third of
	## it. That is the biggest mechanical difference between the four listings,
	## so it gets bars rather than the tail of a sentence.
	var cap: Dictionary = s["capacity"]
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	h.add_child(UI.attr_icon("car" if s["driveIn"] else "pack"))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UI.label("PACK LIMIT" if s["driveIn"] else "PACK LIMIT — YOU CARRY IT ALL", "raccoon"))
	for pair in [["weight", 140, "lb"], ["bulk", 70, "space"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var amount := int(cap[pair[0]])
		row.add_child(UI.meter(float(amount), float(pair[1]), 90, "khaki", "khaki"))
		row.add_child(UI.label("%d %s" % [amount, pair[2]], "paper"))
		v.add_child(row)
	h.add_child(v)
	return h


func _foot(s: Dictionary) -> Control:
	## One review on the card and the rest behind a button -- but the pull-quote
	## is the *useful* one, because a long review from someone who actually went
	## is the only free channel that tells you about the bedrock.
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	var best := {}
	for r in s["reviews"]:
		if int(r["stars"]) >= 3 and (best.is_empty() or String(r["text"]).length() > String(best["text"]).length()):
			best = r
	if not best.is_empty():
		v.add_child(_wrapped("“%s” — %s" % [String(best["text"]), String(best["by"])], INNER_W, "twine"))
	return v


# ---------------------------------------------------------------- the counter

func _build_rack(s: Dictionary) -> void:
	for c in rack.get_children():
		c.queue_free()
	rack_buttons.clear()
	var price := int(s["price"]) * 3
	_button("guests", "cards", "GUESTS", _party_name(),
		"" if Game.PARTY.is_empty() else Game.enthusiasm_word(Game.party_enthusiasm()))
	var total := 0
	for r in s["reviews"]:
		total += int(r["stars"])
	_button("reviews", "binder", "REVIEWS", "★ %.1f of 5" % (float(total) / float(s["reviews"].size())),
		"%d of them" % s["reviews"].size())
	for i in Game.INFO.size():
		var inf: Dictionary = Game.INFO[i]
		var owned := Game.info.has(inf["id"])
		var p := int(inf["price"])
		var words := []
		for k in inf["reveals"]:
			words.append(REVEAL_WORD.get(k, k))
		_button(String(inf["id"]), ["guidebook", "binder", "phone"][i],
			["GUIDEBOOK", "TRIP REPORTS", "RANGER"][i],
			"bought" if owned else ("free" if p == 0 else Game.money(p)),
			"+".join(words))
	_book_button(price, Game.budget >= price)


func _button(id: String, icon_name: String, title: String, sub: String, foot: String) -> void:
	var p := UI.panel("panel", 3)
	p.custom_minimum_size = Vector2(0, RACK_H - PAD * 2)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.clip_contents = true
	p.set_meta("id", id)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	var ic := UI.icon(icon_name)
	ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(ic)
	for pair in [[title, "ink"], [sub, "bark"], [foot, "ash"]]:
		var l := UI.clipped(UI.label(pair[0], pair[1]))
		l.set_meta("tone", pair[1])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	rack.add_child(p)
	rack_buttons.append(p)


func _book_button(cost: int, afford: bool) -> void:
	## Set apart on purpose: the other five change what you are looking at,
	## this one spends the money and starts the trip. A trip needs a guest:
	## Patch's job is other people's camping.
	var why := ""
	if Game.PARTY.is_empty():
		why = "invite someone first"
	elif not afford:
		why = "can't afford that"
	rack.add_child(_spacer(4))
	var p := UI.panel("panel", 4)
	p.custom_minimum_size = Vector2(BOOK_W, RACK_H - PAD * 2)
	p.clip_contents = true
	p.set_meta("id", "book")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(v)
	for pair in [["BOOK IT", "ink", UI.BIG],
			[Game.money(cost) + " · 3 nights" if why == "" else why, "bark", UI.FONT_SIZE]]:
		var l := UI.clipped(UI.label(pair[0], pair[1], false, pair[2]))
		l.set_meta("tone", pair[1])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	if why != "":
		p.modulate = Color(1, 1, 1, 0.55)
	rack.add_child(p)
	rack_buttons.append(p)


func _mark_cursor() -> void:
	for i in rack_buttons.size():
		var p: PanelContainer = rack_buttons[i]
		var sel := i == cursor
		var lit := sel and zone == 1
		p.add_theme_stylebox_override("panel", UI.panel_box("panel_dark" if sel else "panel", 4 if p.get_meta("id") == "book" else 3))
		for l in p.find_children("*", "Label", true, false):
			l.add_theme_color_override("font_color", UI.col("sun" if sel else String(l.get_meta("tone", "ink"))))
		p.self_modulate = Color(1, 1, 1, 1) if lit or sel else Color(0.82, 0.82, 0.82, 1)


# ---------------------------------------------------------------- reviews

func _toggle_reviews() -> void:
	reviews_open = not reviews_open
	overlay.visible = reviews_open
	for c in overlay.get_children():
		c.queue_free()
	if not reviews_open:
		return
	var s: Dictionary = Game.SITES[page]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	overlay.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UI.label("WHAT PEOPLE SAID — " + String(s["name"]).to_upper(), "sun", false, UI.BIG))
	head.add_child(_spacer(0, true))
	head.add_child(UI.label("E to close", "raccoon"))
	v.add_child(head)
	v.add_child(_gap(4))
	for r in s["reviews"]:
		var stars := ""
		for i in 5:
			stars += "★" if i < int(r["stars"]) else "☆"
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		line.add_child(UI.label(stars, "sun"))
		line.add_child(UI.label(String(r["by"]), "white"))
		v.add_child(line)
		var body_label := UI.label(String(r["text"]), "paper", true)
		body_label.custom_minimum_size = Vector2(UI.W - 40, 0)
		v.add_child(body_label)
		v.add_child(_gap(4))


# ---------------------------------------------------------------- guests

func _party_name() -> String:
	if Game.PARTY.is_empty():
		return "nobody yet"
	for pr in Game.PARTIES:
		if pr["id"] == Game.party_id:
			return String(pr["name"])
	return "your pick"


func _toggle_picker() -> void:
	picker_open = not picker_open
	overlay.visible = picker_open
	if picker_open:
		pick_row = 0
		for i in Game.PARTIES.size():
			if Game.PARTIES[i]["id"] == Game.party_id:
				quick_i = i
		_refresh()
		_draw_picker()
	else:
		for c in overlay.get_children():
			c.queue_free()
		_refresh()


func _picker_move(d: int) -> void:
	## Left/Right on the selected row. Quick picks replace the whole party;
	## a role row cycles that slot through nobody and every guest of the role.
	if pick_row == 0:
		if Game.party_id != "":
			quick_i = (quick_i + d + Game.PARTIES.size()) % Game.PARTIES.size()
		elif d < 0:
			# from a hand-built party, Right lands on the quick pick last shown
			# and Left on the one before it
			quick_i = (quick_i - 1 + Game.PARTIES.size()) % Game.PARTIES.size()
		Game.set_party(Game.PARTIES[quick_i]["guests"])
	else:
		var role: String = Game.ROLES[pick_row - 1]
		var opts: Array = Game.role_options(role)
		var i := opts.find(Game.rid(role))
		Game.set_role(role, String(opts[(i + d + opts.size()) % opts.size()]))
	_refresh()          # the card and counter under the sheet follow the party
	_draw_picker()


func _draw_picker() -> void:
	for c in overlay.get_children():
		c.queue_free()
	var inner := int(overlay.size.x) - 16
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	overlay.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(UI.label("WHO'S COMING", "sun", false, UI.BIG))
	head.add_child(_spacer(0, true))
	head.add_child(UI.label("↑↓ row   ←→ who   E done", "raccoon"))
	v.add_child(head)
	v.add_child(_gap(8))

	# quick picks
	var sel := pick_row == 0
	var made := Game.party_id != ""
	var pr: Dictionary = Game.PARTIES[quick_i]
	v.add_child(_pick_line("QUICK PICK", null, String(pr["name"]) if made else "hand-picked",
		"%d/%d" % [quick_i + 1, Game.PARTIES.size()] if made else "", "", -1, sel, inner))
	var blurb := String(pr["blurb"]) if made else "Left or Right for the pre-made parties."
	v.add_child(_pick_sub(blurb, inner))
	v.add_child(_gap(8))

	# one row per role
	for ri in Game.ROLES.size():
		var role: String = Game.ROLES[ri]
		var g: Dictionary = Game.guest(Game.rid(role))
		var opts: Array = Game.role_options(role)
		var n := "%d/%d" % [opts.find(Game.rid(role)) + 1, opts.size()]
		if g.is_empty():
			v.add_child(_pick_line(role.to_upper(), null, "nobody", n, "no %s this trip" % role, -1, pick_row == ri + 1, inner))
			v.add_child(_pick_sub("", inner))
		else:
			var port := UI.portrait(String(g["portrait"]), 2)
			port.modulate = Color.html(String(g.get("tint", "#ffffff")))
			v.add_child(_pick_line(role.to_upper(), port, String(g["name"]), n, String(g["role_line"]),
				int(g["enthusiasm"]), pick_row == ri + 1, inner))
			v.add_child(_pick_sub("likes %s.  hates %s." % [g["wants"], g["hates"]], inner))
		v.add_child(_gap(6))

	# the trip as a whole: the same word the counter shows
	v.add_child(_gap(4))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	if Game.PARTY.is_empty():
		foot.add_child(UI.label("NOBODY IS COMING. A TRIP NEEDS AT LEAST ONE GUEST.", "ember"))
	else:
		foot.add_child(UI.label("THE TRIP", "raccoon"))
		foot.add_child(UI.label(Game.enthusiasm_word(Game.party_enthusiasm()), "twine", false, UI.BIG))
		foot.add_child(UI.label("· %d %s" % [Game.PARTY.size(), "guest" if Game.PARTY.size() == 1 else "guests"], "fog"))
	v.add_child(foot)


const PICK_KEY_W := 76     # the row-name column
const PICK_PORT_W := 36    # a 32px portrait and its gap
const PICK_NAME_W := 96    # eight characters at 16px


func _pick_line(key: String, port: Control, name: String, count: String, line: String,
		enth: int, sel: bool, width: int) -> Control:
	## One row of the guest sheet: slot name, portrait, ← name →, who they are,
	## and how keen. The keenness word and its bar never clip; the line does.
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.custom_minimum_size = Vector2(width, 32)
	var k := UI.label(key, "sun" if sel else "raccoon")
	k.custom_minimum_size = Vector2(PICK_KEY_W, 0)
	k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(k)
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(PICK_PORT_W - 6, 32)
	if port != null:
		slot.add_child(port)
	h.add_child(slot)
	var quick := key == "QUICK PICK"
	var l_arrow := UI.label("←", "sun" if sel else "ash", false, UI.BIG)
	l_arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l_arrow)
	# a guest's name gets a fixed column so the lines below it align; a party's
	# name takes the whole row, less the arrows and the count
	var name_w := width - PICK_KEY_W - PICK_PORT_W - 120 if quick else PICK_NAME_W
	var n := UI.label(UI.fit_px(name, name_w, UI.BIG), "sun" if sel else "white", false, UI.BIG)
	n.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if quick:
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		n.custom_minimum_size = Vector2(PICK_NAME_W, 0)
	h.add_child(n)
	if not quick:
		var who := UI.clipped(UI.label(line, "paper"))
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		who.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(who)
		if enth >= 0:
			var bar := UI.meter(float(enth), 100.0, 40, "twine", "twine")
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(bar)
			var w := UI.label(Game.enthusiasm_word(enth), "twine")
			# sized for the longest word, "already in the car"
			w.custom_minimum_size = Vector2(UI.char_w() * 19, 0)
			w.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(w)
	var c := UI.label(count, "fog")
	c.custom_minimum_size = Vector2(UI.char_w() * 3, 0)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(c)
	var r := UI.label("→", "sun" if sel else "ash", false, UI.BIG)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(r)
	return h


func _pick_sub(text: String, width: int) -> Control:
	## The line under a row, indented to sit under the name.
	var h := HBoxContainer.new()
	h.add_child(_spacer(PICK_KEY_W + PICK_PORT_W + 6))
	var room := width - PICK_KEY_W - PICK_PORT_W - 6
	h.add_child(UI.label(UI.fit_px(text, room), "fog"))
	return h


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if reviews_open:
		if event.is_action_pressed("interact") or event.is_action_pressed("cancel"):
			_toggle_reviews()
		return
	if picker_open:
		if event.is_action_pressed("interact") or event.is_action_pressed("cancel"):
			_toggle_picker()
		elif event.is_action_pressed("move_up") or event.is_action_pressed("move_down"):
			var d := 1 if event.is_action_pressed("move_down") else -1
			pick_row = (pick_row + d + Game.ROLES.size() + 1) % (Game.ROLES.size() + 1)
			_draw_picker()
		elif event.is_action_pressed("move_right") or event.is_action_pressed("move_left"):
			_picker_move(1 if event.is_action_pressed("move_right") else -1)
		return
	if event.is_action_pressed("move_up"):
		zone = 0
		_refresh()
	elif event.is_action_pressed("move_down"):
		zone = 1
		_refresh()
	elif event.is_action_pressed("move_right") or event.is_action_pressed("move_left"):
		var d := 1 if event.is_action_pressed("move_right") else -1
		if zone == 0:
			page = (page + d + Game.SITES.size()) % Game.SITES.size()
			_refresh()
		else:
			cursor = (cursor + d + rack_buttons.size()) % rack_buttons.size()
			_mark_cursor()
	elif event.is_action_pressed("interact"):
		zone = 1
		_activate()


func _activate() -> void:
	match SLOTS[cursor]:
		"guests":
			_toggle_picker()
		"reviews":
			_toggle_reviews()
		"book":
			var s: Dictionary = Game.SITES[page]
			var cost := int(s["price"]) * 3
			if Game.budget < cost or Game.PARTY.is_empty():
				return
			Game.site = s
			Game.budget -= cost
			Game.flags["knows_hazard"] = Game.revealed().has("hazard")
			Game.goto("store")
		_:
			var inf: Dictionary = Game.INFO[cursor - 2]
			if Game.info.has(inf["id"]) or Game.budget < int(inf["price"]):
				return
			Game.budget -= int(inf["price"])
			Game.info.append(inf["id"])
			_refresh()
