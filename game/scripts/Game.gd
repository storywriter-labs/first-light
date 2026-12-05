extends Node
## Trip state + the rules that carried over from v1. Autoload "Game".
## Every mood change goes through mood(); that is the whole explanation system.

signal mood_changed(who: String, delta: int, why: String)
signal banner(text: String)

const BUDGET := 1000

var SITES: Array = []
var GEAR: Array = []
var PARTY: Array = []            # the guests on THIS trip, in role order
var ROSTER: Array = []           # every guest Patch can invite
var PARTIES: Array = []          # pre-made guest lists offered at the ranger station
var HERO: Dictionary = {}        # Patch
var ROLE_WEIGHT: Dictionary = {}
var ROLES: Array = []
var INFO: Array = []
var VERDICTS: Array = []
var CAMPSTORE: Array = []
var ACTIVITIES: Array = []
var CFG: Dictionary = {}
var roles: Dictionary = {}       # role -> guest id on this trip ("" when nobody fills it)
var party_id: String = "usual"  # the pre-made party in play, "" if hand-picked

var budget: int = BUDGET
var info: Array = []            # bought info ids
var site: Dictionary = {}
var gear: Array = []            # owned gear ids
var moods: Dictionary = {}      # id -> int
var weather: Array = []         # per day
var flags: Dictionary = {}
var day: int = 1
var phase: String = "afternoon"
var journal: Array = []         # {day, phase, who, delta, why}
var shots: Array = []           # {img: Image, score, who, delta, why, day, phase}
var rng := RandomNumberGenerator.new()
var seed_value: int = 0
var _forecast: Dictionary = {}   # site id -> the forecast THIS run publishes


func _ready() -> void:
	_load_data()
	_setup_input()
	reset()


func _load_data() -> void:
	SITES = _json("res://data/sites.json")
	GEAR = _json("res://data/gear.json")
	var p: Dictionary = _json("res://data/party.json")
	ROSTER = p["roster"]
	PARTIES = p["parties"]
	HERO = p["hero"]
	ROLES = p["roles"]
	ROLE_WEIGHT = p["role_weight"]
	INFO = p["info"]
	VERDICTS = _json("res://data/verdicts.json")
	CAMPSTORE = _json("res://data/campstore.json")["stock"]
	ACTIVITIES = _json("res://data/activities.json")["activities"]
	CFG = _json("res://data/config.json")


func _json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	assert(f != null, "missing " + path)
	var v = JSON.parse_string(f.get_as_text())
	assert(v != null, "bad json " + path)
	return v


func _setup_input() -> void:
	var keys := {
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"move_up": [KEY_W, KEY_UP], "move_down": [KEY_S, KEY_DOWN],
		"interact": [KEY_E, KEY_SPACE, KEY_ENTER], "cancel": [KEY_ESCAPE, KEY_Q],
		"journal": [KEY_TAB], "toggle_scanlines": [KEY_F1],
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for k in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(action, ev)


func reset() -> void:
	budget = BUDGET
	info = []
	site = {}
	gear = []
	set_party(PARTIES[0]["guests"])
	weather = []
	_forecast = {}
	flags = {}
	day = 1
	phase = "afternoon"
	journal = []
	shots = []
	seed_value = int(Time.get_unix_time_from_system()) if seed_value == 0 else seed_value
	rng.seed = seed_value


func cfg(key: String, default = null) -> Variant:
	return CFG.get(key, default)


# ---------------------------------------------------------------- the guests
## Patch plans the trip; the guests are whoever got talked into it. Each one
## has a role (kid / adult / dog) and an enthusiasm, and enthusiasm is the
## whole difficulty dial: keen guests gain more and mind less.

func guest(id: String) -> Dictionary:
	for g in ROSTER:
		if g["id"] == id:
			return g
	return {}


func set_party(ids: Array) -> void:
	## Build this trip's party from roster ids. Order follows ROLES so the
	## face strip and the sleeping bags line up the same way every time.
	PARTY = []
	roles = {}
	for r in ROLES:
		roles[r] = ""
	for id in ids:
		var g := guest(String(id))
		if g.is_empty():
			continue
		var r: String = g["role"]
		if roles.get(r, "") != "":
			continue                      # one guest per role slot
		roles[r] = g["id"]
		PARTY.append(g)
	PARTY.sort_custom(func(a, b): return ROLES.find(a["role"]) < ROLES.find(b["role"]))
	moods = {}
	for g in PARTY:
		moods[g["id"]] = int(g["mood"])
	party_id = matching_party()


func role_options(role: String) -> Array:
	## Who could fill this slot: "" (nobody) first, then every roster guest with
	## that role, in roster order. The guest picker cycles through this list.
	var out := [""]
	for g in ROSTER:
		if g["role"] == role:
			out.append(String(g["id"]))
	return out


func set_role(role: String, id: String) -> void:
	## Put `id` (or nobody, for "") in one role slot and keep the others. Goes
	## through set_party(), so the one-guest-per-role rule has a single home.
	var ids := []
	for r in ROLES:
		var who := id if r == role else rid(r)
		if who != "":
			ids.append(who)
	set_party(ids)


func matching_party() -> String:
	## The pre-made party this guest list is, or "" for one built by hand.
	var mine := party_ids()
	mine.sort()
	for pr in PARTIES:
		var theirs: Array = pr["guests"].duplicate()
		theirs.sort()
		if theirs == mine:
			return String(pr["id"])
	return ""


func party_ids() -> Array:
	var out := []
	for g in PARTY:
		out.append(g["id"])
	return out


func rid(role: String) -> String:
	## The guest filling a role on this trip, or "" when nobody does.
	return String(roles.get(role, ""))


func has_role(role: String) -> bool:
	return rid(role) != ""


func rname(role: String) -> String:
	var g := guest(rid(role))
	return String(g["name"]) if not g.is_empty() else ""


func who_name(id: String) -> String:
	var g := guest(id)
	return String(g["name"]) if not g.is_empty() else id


func enthusiasm(id: String) -> int:
	var g := guest(id)
	return int(g["enthusiasm"]) if not g.is_empty() else 60


func party_enthusiasm() -> int:
	## The trip's overall difficulty, weighted the same way satisfaction is.
	if PARTY.is_empty():
		return 60
	var t := 0.0
	var w := 0.0
	for g in PARTY:
		var gw := float(ROLE_WEIGHT.get(g["role"], 0.3))
		t += float(g["enthusiasm"]) * gw
		w += gw
	return int(round(t / max(w, 0.001)))


func enthusiasm_word(e: int) -> String:
	if e >= 85:
		return "already in the car"
	if e >= 65:
		return "up for it"
	if e >= 45:
		return "willing"
	if e >= 30:
		return "needs convincing"
	return "would rather not"


# ---------------------------------------------------------------- gear queries

func gear_by_id(id: String) -> Dictionary:
	for g in GEAR:
		if g["id"] == id:
			return g
	return {}


func has(id: String) -> bool:
	return gear.has(id)


func grant(id: String) -> void:
	## Anything bought mid-trip joins the pack, so every rule that reads gear
	## picks it up without a special case.
	if id != "" and not gear.has(id):
		gear.append(id)


func tag(name: String) -> int:
	## Highest level of a tag among owned gear (true counts as 1). Same as v1.
	var best := 0
	for id in gear:
		var g := gear_by_id(id)
		if g.has("tags") and g["tags"].has(name):
			var v = g["tags"][name]
			var lv := 1 if v is bool else int(v)
			if lv > best:
				best = lv
	return best


func pack_weight() -> float:
	var w := 0.0
	for id in gear:
		w += float(gear_by_id(id)["weight"])
	return w


func pack_bulk() -> float:
	var b := 0.0
	for id in gear:
		b += float(gear_by_id(id)["bulk"])
	return b


func can_afford(g: Dictionary) -> String:
	## "" if buyable, else the one-line reason.
	if int(g["price"]) > budget:
		return "not enough money"
	var cap: Dictionary = site["capacity"]
	if pack_weight() + float(g["weight"]) > float(cap["weight"]):
		return "too heavy for the pack"
	if pack_bulk() + float(g["bulk"]) > float(cap["bulk"]):
		return "no room in the pack"
	return ""


func stove_ok() -> bool:
	return (has("stove_can") or has("stove_2b")) and has("cookkit") and not flags.get("stoveDead", false)


func can_cook_on_fire() -> bool:
	## A pot over the coals, or hot dogs, which need nothing but a stick.
	return has("cookkit") or has("hotdogs")


func fire_possible() -> bool:
	var h: Dictionary = site["hidden"]
	return bool(h["fires"]) and (has("firewood") or bool(h["gatherWood"]))


func revealed() -> Dictionary:
	var r := {}
	for id in info:
		for i in INFO:
			if i["id"] == id:
				for k in i["reveals"]:
					r[k] = true
	return r


# ---------------------------------------------------------------- moods

func scale_delta(who: String, delta: int) -> int:
	## Enthusiasm bends every consequence. A guest who wanted to come gets more
	## out of the good and shrugs off the bad; a reluctant one does the reverse.
	## 0.7x .. 1.3x either way, and a consequence never rounds away to nothing.
	var swing := float(cfg("enthusiasm_swing", 0.6))
	var e := float(enthusiasm(who)) / 100.0
	var f := (1.0 - swing / 2.0 + swing * e) if delta > 0 else (1.0 + swing / 2.0 - swing * e)
	var out := int(round(float(delta) * f))
	if out == 0:
		out = 1 if delta > 0 else -1
	return out


func mood(who: String, delta: int, why: String) -> void:
	if delta == 0 or who == "" or not moods.has(who):
		return
	delta = scale_delta(who, delta)
	moods[who] = clampi(int(moods[who]) + delta, 0, 100)
	journal.append({"day": day, "phase": phase, "who": who, "delta": delta, "why": why})
	mood_changed.emit(who, delta, why)


func mood_word(m: int) -> String:
	if m >= 80:
		return "delighted"
	if m >= 65:
		return "content"
	if m >= 50:
		return "fine"
	if m >= 35:
		return "grumbling"
	return "miserable"


func mood_face_index(m: int) -> int:
	## 0 delighted .. 4 miserable (matches portrait sheets)
	if m >= 80:
		return 0
	if m >= 65:
		return 1
	if m >= 50:
		return 2
	if m >= 35:
		return 3
	return 4


func score() -> float:
	## Weighted mood, normalised so a party of two scores on the same scale
	## as a party of three.
	if PARTY.is_empty():
		return 50.0
	var s := 0.0
	var w := 0.0
	for p in PARTY:
		var pw := float(ROLE_WEIGHT.get(p["role"], 0.3))
		s += float(moods[p["id"]]) * pw
		w += pw
	return s / max(w, 0.001)


func verdict() -> Dictionary:
	var s := score()
	for v in VERDICTS:
		if s >= float(v["min"]):
			return v
	return VERDICTS[VERDICTS.size() - 1]


func say(text: String) -> void:
	banner.emit(text)


# ---------------------------------------------------------------- weather

func forecast(s: Dictionary) -> Array:
	## What the listing SAYS the weather will do. The numbers in sites.json give
	## each site its character -- Lakeshore is the fair-weather resort, Cedar
	## gets afternoon storms off the lake -- but publishing them verbatim means
	## the third playthrough knows Cedar's day 3 by heart, and a forecast you
	## have memorised is not a forecast. So each run jitters them, deterministic
	## per (seed, site) so the card reads the same every time it is drawn.
	var id := String(s["id"])
	if _forecast.has(id):
		return _forecast[id]
	var r := RandomNumberGenerator.new()
	r.seed = hash(str(seed_value) + id)
	var out := []
	for f in s["forecast"]:
		var pct := clampi(int(f["rain"]) + r.randi_range(-12, 12), 0, 95)
		var base := String(f["sky"])
		var sky := base
		# the icon follows the number, and only a storm site ever shows a storm
		if base == "storm":
			sky = "storm" if pct >= 35 else "partly"
		elif base == "rain":
			sky = "rain" if pct >= 35 else "partly"
		elif base == "partly":
			sky = "rain" if pct >= 55 else ("partly" if pct >= 12 else "sun")
		else:
			sky = "partly" if pct >= 25 else "sun"
		out.append({"sky": sky, "rain": pct})
	_forecast[id] = out
	return out


func roll_weather() -> void:
	## Rolled once, at the store door. Against the PUBLISHED forecast, so the
	## percentage on the booking card is the one the dice actually use.
	weather = []
	for f in forecast(site):
		var rain_pct := float(f["rain"])
		var sky: String = f["sky"]
		if rng.randf() * 100.0 < rain_pct:
			weather.append("storm" if sky == "storm" else "rain")
		else:
			weather.append("partly" if (sky == "rain" or sky == "storm") else sky)


func today() -> String:
	return weather[clampi(day - 1, 0, 2)] if weather.size() > 0 else "sun"


func raining() -> bool:
	return today() == "rain" or today() == "storm"


func terrain() -> String:
	var t: String = site["hidden"]["terrain"]
	if t.begins_with("rocky"):
		return "rocky"
	if t.begins_with("sloped"):
		return "sloped"
	if t.find("gravel") >= 0:
		return "gravel"
	return "flat"


func wildlife_has(kind: String) -> bool:
	return String(site["hidden"]["wildlife"]).find(kind) >= 0


# ---------------------------------------------------------------- night (ported from v1 resolveNight)
## Returns a list of beats: {at: seconds into the night, fx: [[who, delta, why]...], cue: String}
## Camp plays them in order and turns each cue into something on screen.

func resolve_night(store: String, stake_quality: float, pitched: bool = true) -> Array:
	var beats: Array = []
	var K := rid("kid")
	var A := rid("adult")
	var D := rid("dog")
	var h: Dictionary = site["hidden"]
	var tonight := today()
	var wet := raining()
	var new_flags := {}

	if not pitched:
		beats.append({"at": 4, "fx": [[A, -4, "nobody pitched the tent"], [K, -2, "slept in the open"]], "cue": ""})
	# shelter vs rain
	if wet:
		var rp := tag("rainproof") if pitched else 0
		var sh := tag("shelter") if pitched else 0
		if rp >= 3:
			beats.append({"at": 8, "fx": [[A, 2, "dry in the rain; the good tent"]], "cue": "tent_dry"})
		elif rp == 2:
			beats.append({"at": 8, "fx": [], "cue": "tent_dry"})
		elif rp == 1 and sh >= 2:
			beats.append({"at": 8, "fx": [[A, -8, "wet tent walls, wet foot of the bag"], [K, -6, "woke up in a puddle"]], "cue": "tent_leak"})
			new_flags["wetGear"] = true
		else:
			beats.append({"at": 8, "fx": [[A, -13, "slept under a tarp in the rain"], [K, -10, "slept under a tarp in the rain"], [D, -4, "wet dog"]], "cue": "tent_leak"})
			new_flags["wetGear"] = true
		if not has("footprint") and sh >= 2 and rp < 3:
			beats.append({"at": 12, "fx": [[A, -3, "ground water came up through the floor; no footprint"]], "cue": ""})
		if tonight == "storm" and stake_quality < 0.5 and sh < 3:
			beats.append({"at": 14, "fx": [[A, -6, "the stakes came out in the wind"], [K, -4, "tent fell on him"]], "cue": "tent_collapse"})
			new_flags["wetGear"] = true
	# warmth
	var cold := int(h["lowTemp"]) < 45
	var w := tag("warmth") + (1 if has("layers") else 0)
	if cold:
		if w >= 3:
			beats.append({"at": 18, "fx": [], "cue": "cold_ok"})
		elif w == 2:
			beats.append({"at": 18, "fx": [[A, -4, "cold night, summer bag plus layers"], [K, -3, "cold"]], "cue": "shiver"})
		else:
			beats.append({"at": 18, "fx": [[A, -10, "summer bag on a 39° night"], [K, -8, "freezing; the bag was the cheap one"], [D, 3, "promoted to heater"]], "cue": "shiver"})
	# ground
	var pad := tag("pad")
	var terr := terrain()
	if terr == "rocky":
		if pad >= 3:
			beats.append({"at": 22, "fx": [], "cue": ""})
		elif pad == 1:
			beats.append({"at": 22, "fx": [[A, -9, "bedrock through a foam pad"], [K, -3, "lumpy"]], "cue": "toss"})
		else:
			beats.append({"at": 22, "fx": [[A, -14, "slept directly on rock"], [K, -7, "slept on rock"]], "cue": "toss"})
	elif flags.get("campedSlope", false):
		if pad >= 3:
			beats.append({"at": 22, "fx": [[A, -3, "sliding downhill on a good pad"]], "cue": "slide"})
		else:
			beats.append({"at": 22, "fx": [[A, -7, "sliding downhill on a thin pad"], [K, -4, "woke up in a pile at the bottom of the tent"]], "cue": "slide"})
	else:
		if pad >= 3:
			beats.append({"at": 22, "fx": [[A, 3, "a real pad on flat ground"]], "cue": ""})
		elif pad == 1:
			beats.append({"at": 22, "fx": [[A, -3, "foam pad, flat ground, tolerable"]], "cue": ""})
		else:
			beats.append({"at": 22, "fx": [[A, -9, "no sleeping pad at all"], [K, -4, "no pad"]], "cue": "toss"})
	if has("pillows"):
		beats.append({"at": 23, "fx": [[A, 1, "a pillow"]], "cue": ""})
	# dead limb
	if flags.get("campedFlat", false) and not flags.get("limbFell", false) and (tonight == "storm" or (day == 2 and rng.randf() < 0.5)):
		beats.append({"at": 30, "fx": [[A, -12, "a tree limb fell on the tent"], [K, -6, "woke to a tree falling on the tent; later, thrilled"], [D, -6, "the crack"]], "cue": "limb"})
		new_flags["limbFell"] = true
		new_flags["wetGear"] = true
	# light
	if tag("light") == 0 and day == 1:
		beats.append({"at": 5, "fx": [[A, -4, "walked into a guyline in the dark; no headlamp"]], "cue": "dark_walk"})
	# neighbors night 1
	if day == 1 and String(h["neighbors"]).begins_with("very close"):
		if has("earplugs"):
			beats.append({"at": 6, "fx": [[A, 2, "earplugs"]], "cue": "tv"})
		else:
			beats.append({"at": 6, "fx": [[A, -6, "the neighbor's TV, through a wall"], [K, -2, "kept awake"]], "cue": "tv"})
	# thunder
	if tonight == "storm":
		beats.append({"at": 10, "fx": [[D, -6, "thunder"]], "cue": "flash"})
	# wildlife vs storage
	var bear := wildlife_has("bear")
	var has_food: bool = tag("food") >= 1 and not bool(flags.get("lostFood", false))
	if has_food and store != "none":
		var visitor := "bear" if bear else "raccoon"
		match store:
			"canister":
				beats.append({"at": 26, "fx": [[A, 2, "the canister worked; you could hear it working"]], "cue": visitor + ":canister"})
			"hang":
				if rng.randf() < 0.8:
					beats.append({"at": 26, "fx": [], "cue": visitor + ":hang_ok"})
				else:
					beats.append({"at": 26, "fx": [[A, -4, "the food hang was too low"]], "cue": visitor + ":hang_fail"})
					new_flags["lostFood"] = true
					new_flags["lostBy"] = visitor
			"car":
				beats.append({"at": 26, "fx": [], "cue": "raccoon:car"})
			"cooler":
				if bear:
					beats.append({"at": 26, "fx": [[A, -12, "a bear ate the groceries out of the cooler"], [K, -6, "a bear, ten feet away, for twenty minutes"], [D, -8, "a bear; growled at it from inside a tent"]], "cue": "bear:cooler"})
					new_flags["lostFood"] = true
					new_flags["lostBy"] = "bear"
				elif rng.randf() < 0.6:
					beats.append({"at": 26, "fx": [[A, -6, "raccoons opened the cooler"], [K, 3, "a raccoon asleep in the cooler"]], "cue": "raccoon:cooler_open"})
					new_flags["lostFood"] = true
					new_flags["lostBy"] = "raccoon"
				else:
					beats.append({"at": 26, "fx": [[A, -2, "raccoons on the cooler until one"]], "cue": "raccoon:cooler_held"})
			"tent":
				if bear:
					beats.append({"at": 26, "fx": [[A, -10, "a bear outside the tent for forty minutes because the food was inside it"], [K, -8, "a bear outside the tent"], [D, -6, "a bear; held back by the collar"]], "cue": "bear:tent"})
				else:
					var lost := rng.randf() < 0.5
					beats.append({"at": 26, "fx": [[K, 2, "a raccoon face in the tent door"], [A, -5, "a raccoon in the tent"], [D, 4, "defended the tent"]], "cue": "raccoon:tent"})
					if lost:
						new_flags["lostFood"] = true
						new_flags["lostBy"] = "raccoon"
			"table":
				beats.append({"at": 26, "fx": [[A, -6, "left the food on the table"], [K, -3, "no breakfast"]], "cue": visitor + ":table"})
				new_flags["lostFood"] = true
				new_flags["lostBy"] = visitor
	# dog contagion
	if D != "" and int(moods[D]) >= 80:
		beats.append({"at": 36, "fx": [[K, 3, "%s is having the time of their life; it's contagious" % who_name(D)], [A, 3, "%s is having the time of their life; it's contagious" % who_name(D)]], "cue": ""})
	var any := false
	for b in beats:
		if b["fx"].size() > 0:
			any = true
	if not any:
		beats.append({"at": 30, "fx": [[A, 2, "an unremarkable night"], [K, 1, "slept"]], "cue": ""})
	beats.sort_custom(func(a, b): return a["at"] < b["at"])
	for k in new_flags:
		flags[k] = new_flags[k]
	return beats


# ---------------------------------------------------------------- scene flow

func goto(scene: String) -> void:
	get_tree().change_scene_to_file("res://scenes/%s.tscn" % scene)


func money(n: int) -> String:
	return "$" + str(n)
