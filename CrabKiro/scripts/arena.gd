extends Node2D

signal reward_started
signal cast_started
signal caught
signal delivered(kind: String, serial: int)
signal finished(won: bool)
signal needs_card
## Actual mechanic events, shared by the HUD and the visible score breakdown.
signal feedback(detail: Dictionary)

const Catalog = preload("res://scripts/catalog.gd")
const Profile = preload("res://scripts/profile.gd")
const SCORE_FONT = preload("res://assets/ui.ttf")
const CHAPTER_TINTS := [Color.WHITE, Color("#dbefff"), Color("#dcf4eb"), Color("#ebe2ff"), Color("#fff0d6")]
const START := Vector2(480,140)
const EPSILON := 1e-9
const RETURN_SPEED := [950.0,500.0,390.0,300.0]
enum Phase { SWING, EXTEND, RETRACT }

var levels: Array = Catalog.read_json("levels")
var species: Dictionary = Catalog.read_json("units")
var level: Dictionary
var number := 1
var origin := START
var collected: Dictionary = {}
var streak := 0
var heavy_streak := 0
var previous_kind := ""
var missed := false
var catch_depth := 0.0
var locked_jaw := 1.0
var units: Array = []
var textures := {}
var profile
var active := false
var won := false
var phase := Phase.SWING
var angle := 0.0
var sweep := 1.0
var reach := 0.0
var carried := -1
var score := 0
var remaining := 50.0
var elapsed := 0.0
var serial := 0
var entry := 0
var flashes: Array = []
var latch_time := 0.0
var motion_time := 0.0
var bonus_left := 0.0
var bonus_used := false
var sp_rolled := false
var sp_left := 0.0
var sp_index := -1
var event_rng := RandomNumberGenerator.new()
var departures: Array = []
var walking := false
var walk_blend := 0.0
var last_motion_cards: Array = []
var card_titles: Dictionary = Catalog.read_json("cards")

func _ready() -> void:
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	for id in ["sea","platform","fish","star","octopus","jelly","horse","eel","eel_held","urchin","body","joint_tile","joint_rest","claw_4frames","win"]:
		textures[id] = Catalog.image(id)

func begin(save_profile, level_number := 1) -> void:
	number = level_number
	level = levels[number-1]
	origin = START
	collected.clear()
	streak = 0
	heavy_streak = 0
	previous_kind = ""
	missed = false
	locked_jaw = 1.0
	catch_depth = 0.0
	profile = save_profile
	profile.start_entry(number)
	entry = profile.state.entry
	event_rng.seed = profile.state.entry_seed
	motion_time = 0.0
	bonus_left = 0.0
	bonus_used = false
	sp_rolled = false
	sp_left = 0.0
	sp_index = -1
	departures.clear()
	walking = false
	walk_blend = 0.0
	last_motion_cards.clear()
	units = level.slots.duplicate(true)
	for slot in units:
		slot.cooldown = 0.0
		slot.spawn_x = slot.x
		slot.travel = 0.0
	flashes.clear()
	remaining = level.seconds
	elapsed = 0.0
	serial = 0
	score = 0
	carried = -1
	reach = 0.0
	angle = 0.0
	sweep = 1.0
	won = false
	phase = Phase.SWING
	active = false
	queue_redraw()

func cast() -> void:
	if active and phase == Phase.SWING:
		phase = Phase.EXTEND
		walking = false
		last_motion_cards = motion_cards()
		cast_started.emit()
		feedback.emit({"kind":"cast","cards":last_motion_cards.duplicate(),"speed":speed_for(true,0),"jaw":jaw_scale()})

func direction() -> Vector2:
	return Vector2(sin(deg_to_rad(angle)), cos(deg_to_rad(angle)))

func has_card(id: String) -> bool:
	return profile.state.cards.has(id)

func jaw_modifiers(depth: float) -> Dictionary:
	var mods := {}
	if has_card("R01"): mods.R01 = 0.15
	if has_card("R02"): mods.R02 = 0.05
	if has_card("R03"): mods.R03 = 0.05
	if has_card("R04") and depth >= 350 - EPSILON: mods.R04 = 0.15
	if has_card("R05") and absf(angle) >= 35: mods.R05 = 0.10
	if has_card("R06") and previous_kind in ["jelly","horse"]: mods.R06 = 0.15
	if has_card("R07") and depth >= 425 - EPSILON: mods.R07 = 0.15
	if has_card("R08") and missed: mods.R08 = 0.20
	return mods

func multiplier(mods: Dictionary) -> float:
	var total := 1.0
	for value in mods.values(): total += value
	return minf(1.6,total)

func jaw_at(depth: float) -> float:
	return multiplier(jaw_modifiers(depth))

func jaw_scale() -> float:
	if carried >= 0: return locked_jaw
	return jaw_at(origin.y + reach * direction().y)

func cast_limit(ray: Vector2) -> float:
	var length := 575.0 if has_card("R02") else 530.0
	var limit := minf(length, (540.0 - origin.y) / ray.y)
	if ray.x > 0.00001: return minf(limit,(960.0-origin.x)/ray.x)
	if ray.x < -0.00001: return minf(limit,-origin.x/ray.x)
	return limit

func hit_center(slot: Dictionary) -> Vector2:
	var center := Vector2(slot.x,slot.y)
	# The eel's slot is rooted in sand. Only its exposed head can be caught.
	if slot.type == "eel": center.y -= 47
	return center

func contact_distance(slot: Dictionary, ray: Vector2, limit: float) -> float:
	var start := reach
	for depth in [350.0,425.0]:
		var boundary: float = (depth-origin.y)/ray.y
		if boundary > start and boundary <= limit:
			var d := segment_contact(slot,ray,start,boundary)
			if d != INF: return d
			start = boundary
	return segment_contact(slot,ray,start,limit)

# First entry into the expanded circle, measured along the swept ray.
func segment_contact(slot: Dictionary, ray: Vector2, start: float, limit: float) -> float:
	var offset := hit_center(slot) - origin
	var along := offset.dot(ray)
	var radius: float = species[slot.type].radius + 12.0 * jaw_at(origin.y + ray.y * (start+limit)*0.5)
	var disc := radius * radius - (offset.length_squared() - along * along)
	if disc < 0.0:
		return INF
	var half_chord := sqrt(disc)
	var first := maxf(start, along - half_chord)
	if along + half_chord < start or first > limit:
		return INF
	return first

func speed_modifiers(outbound: bool, weight: int) -> Dictionary:
	var mods := {}
	if remaining <= 30.0 and has_card("S07"): mods.S07 = 0.18
	if elapsed < 25.0 and has_card("S08"): mods.S08 = 0.20
	if outbound:
		if has_card("S01"): mods.S01 = 0.18
		if streak > 0 and has_card("S06"): mods.S06 = 0.30
		return mods
	if has_card("S02"): mods.S02 = 0.12
	if weight == 0 and has_card("S03"): mods.S03 = 0.35
	if weight == 1 and has_card("S05"): mods.S05 = 0.30
	if weight >= 2 and has_card("P01"): mods.P01 = 0.22
	if weight == 3 and has_card("P02"): mods.P02 = 0.38
	if weight == 2 and has_card("P03"): mods.P03 = 0.32
	if weight > 0 and catch_depth >= 350 and has_card("P04"): mods.P04 = 0.22
	if weight >= 2 and remaining <= 30.0 and has_card("P08"): mods.P08 = 0.35
	return mods

func speed_for(outbound: bool, weight: int) -> float:
	var base: float = 820.0 if outbound else RETURN_SPEED[weight]
	return base * multiplier(speed_modifiers(outbound,weight)) * (1.5 if bonus_left > 0 else 1.0)

func score_bonuses(info: Dictionary, seconds_at_delivery: float) -> Dictionary:
	var extra := {}
	if has_card("G02"): extra.G02 = floori(info.points * 1.10) - int(info.points)
	if has_card("G01"): extra.G01 = 5
	if info.weight == 3 and has_card("P05"): extra.P05 = 18
	if info.weight == 2 and has_card("P06"): extra.P06 = 12
	if heavy_streak >= 2 and has_card("P07"): extra.P07 = 16
	if streak > 0 and streak % 3 == 0 and has_card("G04"): extra.G04 = 15
	if seconds_at_delivery <= 20.0 + EPSILON and has_card("G05"): extra.G05 = 12
	return extra

func delivery_points(info: Dictionary, seconds_at_delivery := -1.0) -> int:
	if seconds_at_delivery < 0.0: seconds_at_delivery = remaining
	var points: int = info.points
	for extra in score_bonuses(info,seconds_at_delivery).values(): points += int(extra)
	return points

func motion_cards() -> Array:
	var ids: Array = []
	if phase == Phase.SWING:
		if number >= 6 and has_card("S04") and walking:
			ids.append("S04")
		return ids
	var weight: int = 0 if carried < 0 else species[units[carried].type].weight
	ids.append_array(speed_modifiers(phase == Phase.EXTEND,weight).keys())
	# The range modifiers are relevant until the hit; the caught jaw is locked.
	if phase == Phase.EXTEND:
		ids.append_array(jaw_modifiers(origin.y + reach * direction().y).keys())
	return ids

func report_motion_changes() -> void:
	var ids := motion_cards()
	var added := ids.filter(func(id): return not last_motion_cards.has(id))
	last_motion_cards = ids
	if not added.is_empty():
		var active_speed := 312.5 if phase == Phase.SWING else speed_for(phase == Phase.EXTEND,0 if carried < 0 else int(species[units[carried].type].weight))
		feedback.emit({"kind":"buff","cards":added,"jaw":jaw_scale(),"speed":active_speed})

func move_platform(axis: float,dt: float) -> void:
	if not active or number < 6 or phase != Phase.SWING: return
	var speed := 312.5 if has_card("S04") else 250.0
	origin.x = clampf(origin.x + axis*speed*dt,290.0,670.0)

## Signed speed of a moving target, between the exact endpoints of its path.
func target_velocity(slot: Dictionary, bonus: bool) -> Vector2:
	if bonus or slot.type not in ["horse","jelly"]: return Vector2.ZERO
	var cycle := fposmod(slot.travel + 36.0,144.0)
	var velocity: float = level[slot.type]
	return Vector2(velocity if cycle < 72.0 else -velocity,0.0)

## Keep each interval linear (no target turns, respawns or speed changes).
func linear_interval(dt: float, bonus: bool) -> float:
	if bonus: return dt
	for index in units.size():
		var slot: Dictionary = units[index]
		if index == carried: continue
		if slot.cooldown > EPSILON:
			dt = minf(dt,slot.cooldown)
		elif slot.cooldown <= 0.0 and slot.type in ["horse","jelly"]:
			var cycle := fposmod(slot.travel + 36.0,144.0)
			var distance := (72.0 if cycle < 72.0 else 144.0) - cycle
			if distance > EPSILON:
				dt = minf(dt,distance/float(level[slot.type]))
	return dt

## Swept circle collision in relative space: both mouth and target advance.
## A depth-triggered radius is instantaneously available at its boundary.
func contact_time(slot: Dictionary, ray: Vector2, speed: float, horizon: float, bonus: bool) -> float:
	var start := 0.0
	var bounds: Array = []
	for depth in [350.0,425.0]:
		var at: float = ((depth-origin.y)/ray.y - reach)/speed
		if at > 0.0 and at <= horizon:
			bounds.append(at)
	bounds.append(horizon)
	var offset := origin + ray * reach - hit_center(slot)
	var velocity := ray*speed - target_velocity(slot,bonus)
	var vv := velocity.length_squared()
	for end in bounds:
		var midpoint: float = (start+end)*0.5
		var radius: float = species[slot.type].radius + 12.0*jaw_at(origin.y + ray.y*(reach+speed*midpoint))
		var at_start := offset + velocity*start
		# If expansion at a boundary envelopes the target, contact is immediate.
		if at_start.length_squared() <= radius*radius + EPSILON: return start
		if vv > EPSILON:
			var projection := at_start.dot(velocity)
			var discriminant := projection*projection - vv*(at_start.length_squared()-radius*radius)
			if discriminant >= 0.0:
				var hit := (-projection - sqrt(discriminant))/vv
				if hit >= 0.0 and start+hit <= end + EPSILON:
					return minf(end,start+hit)
		start = end
	return INF

## Resolve the earliest event in a linear interval. Residual frame time is
## processed in the new phase rather than discarded after hits or docking.
func claw_event(dt: float, bonus: bool) -> Dictionary:
	if phase == Phase.EXTEND:
		var ray := direction()
		var speed := speed_for(true,0)
		var to_limit := maxf(0.0,(cast_limit(ray)-reach)/speed)
		var horizon := minf(dt,to_limit)
		var nearest := INF
		var target := -1
		for index in units.size():
			var slot: Dictionary = units[index]
			if slot.cooldown > 0.0: continue
			var hit := contact_time(slot,ray,speed,horizon,bonus)
			if hit < nearest-EPSILON or (target >= 0 and hit != INF and absf(hit-nearest) <= EPSILON and int(slot.id) < int(units[target].id)):
				nearest = hit
				target = index
		if target >= 0: return {"dt":nearest,"type":"hit","target":target,"speed":speed}
		return {"dt":horizon,"type":"edge" if to_limit <= dt else "extend","speed":speed}
	if phase == Phase.RETRACT:
		var weight: int = 0 if carried < 0 else species[units[carried].type].weight
		var speed := speed_for(false,weight)
		var to_dock := reach/speed
		return {"dt":minf(dt,to_dock),"type":"dock" if to_dock <= dt else "retract","speed":speed}
	return {"dt":dt,"type":"swing"}

func complete_delivery(bonus: bool) -> void:
	phase = Phase.SWING
	catch_depth = 0.0
	last_motion_cards.clear()
	if carried < 0:
		missed = true
		streak = 0
		heavy_streak = 0
		previous_kind = ""
		feedback.emit({"kind":"miss","cards":[]})
		return
	var slot: Dictionary = units[carried]
	carried = -1
	slot.cooldown = INF if slot.once else (2.0 if has_card("G06") else 3.0)
	slot.x = slot.spawn_x
	slot.travel = 0.0
	collected[slot.type] = true
	previous_kind = slot.type
	missed = false
	streak += 1
	var info: Dictionary = species[slot.type]
	heavy_streak = heavy_streak+1 if info.weight >= 2 else 0
	var extra := score_bonuses(info,remaining)
	var points: int = int(info.points)
	for amount in extra.values(): points += int(amount)
	score += points
	serial += 1
	var base_xp: int = int(info.xp) if profile.state.level < Profile.MAX_LEVEL else 0
	var extra_xp: int = profile.deliver(entry,serial,info.xp,bonus or remaining >= EPSILON)
	var applied: Array = extra.keys()
	if extra_xp > 0: applied.append("G03")
	if not slot.once and has_card("G06"): applied.append("G06")
	departures.append({"kind":slot.type,"age":0.0,"origin":origin})
	var text := ""
	var additional := points - int(info.points)
	if extra.has("G04"):
		text = "连续签到 +15"
		if additional > 15: text += " · 其他 +%d" % (additional-15)
	elif extra.size() == 1:
		text = "%s +%d" % [card_titles[extra.keys()[0]].title, additional]
	elif additional > 0:
		text = "BUFF 额外 +%d" % additional
	flashes.append({"age":0.0,"points":points,"row":(serial-1) % 3,"origin":origin,"extra":text})
	if flashes.size() > 3:
		flashes.pop_front()
	feedback.emit({"kind":"delivery","unit":slot.type,"base_points":int(info.points),"bonus_points":extra,
		"points":points,"base_xp":base_xp,"bonus_xp":extra_xp,"cards":applied,"streak":streak,"cooldown":slot.cooldown})
	delivered.emit(slot.type,serial)

func _physics_process(delta: float) -> void:
	if not active:
		return
	var left := delta
	while active and left > EPSILON:
		var bonus := bonus_left > 0.0
		var dt := minf(left, bonus_left if bonus else remaining)
		if not bonus:
			if elapsed < 25.0 and ((number >= 7 and not sp_rolled) or has_card("S08")):
				dt = minf(dt, 25.0 - elapsed)
			if remaining > 30.0 and (has_card("S07") or has_card("P08")):
				dt = minf(dt, remaining - 30.0)
		if sp_left > 0 and carried != sp_index:
			dt = minf(dt, sp_left)
		dt = linear_interval(dt,bonus)
		var event := claw_event(dt,bonus)
		step_game(event,bonus)
		left -= float(event.dt)
	queue_redraw()

func roll_sp() -> void:
	sp_rolled = true
	if event_rng.randf() >= 0.35: return
	sp_index = units.size()
	units.append({"id":1000,"type":"sp","x":480.0,"y":310.0,"once":true,
			"spawn_x":480.0,"travel":0.0,"cooldown":0.0})
	sp_left = 8.0

func missing_targets() -> Array:
	return level.required.filter(func(kind): return not collected.has(kind))

func step_game(event: Dictionary, bonus: bool) -> void:
	var dt: float = event.dt
	motion_time += dt
	var axis := Input.get_axis("move_left","move_right")
	walking = false
	if not bonus:
		for i in units.size():
			var slot: Dictionary = units[i]
			if slot.cooldown > 0.0:
				slot.cooldown -= dt
				if slot.cooldown < EPSILON: slot.cooldown = 0.0
			elif i != carried and slot.type in ["horse","jelly"]:
				slot.travel += dt * level[slot.type]
				# Snap exact turn endpoints to avoid taking a near-zero followup
				# interval or choosing the wrong signed velocity due to roundoff.
				var turn := roundf((slot.travel+36.0)/72.0)*72.0-36.0
				if absf(slot.travel-turn) < EPSILON: slot.travel = turn
				slot.x = slot.spawn_x + 36.0 - absf(fposmod(slot.travel+36.0,144.0)-72.0)
	for ghost in departures: ghost.age += dt
	while not departures.is_empty() and departures[0].age >= 0.12:
		departures.pop_front()
	for f in flashes: f.age += dt
	while not flashes.is_empty() and flashes[0].age >= 0.75:
		flashes.pop_front()
	# Update motion with the speed captured before crossing a clock boundary.
	match phase:
		Phase.SWING:
			var previous_x := origin.x
			move_platform(axis,dt)
			walking = not is_equal_approx(previous_x,origin.x)
			var arc := 74.0 if has_card("R03") else 68.0
			var travel := (angle+arc if sweep > 0.0 else 3.0*arc-angle)+85.0*dt
			var cycle := fposmod(travel,4.0*arc)
			if absf(cycle-2.0*arc) < EPSILON: cycle = 2.0*arc
			if cycle < EPSILON or 4.0*arc-cycle < EPSILON: cycle = 0.0
			sweep = 1.0 if cycle < 2.0*arc else -1.0
			angle = -arc+cycle if sweep > 0.0 else 3.0*arc-cycle
		Phase.EXTEND:
			reach += float(event.speed)*dt
		Phase.RETRACT:
			reach = maxf(0.0,reach-float(event.speed)*dt)
	walk_blend = move_toward(walk_blend,1.0 if walking else 0.0,dt/0.1)
	if bonus:
		bonus_left = maxf(0.0, bonus_left - dt)
	else:
		elapsed += dt
		remaining = maxf(0.0, remaining - dt)
		if absf(elapsed-25.0) < EPSILON: elapsed = 25.0
		if absf(remaining-30.0) < EPSILON: remaining = 30.0
	match event.type:
		"hit":
			carried = event.target
			latch_time = motion_time
			catch_depth = hit_center(units[carried]).y
			locked_jaw = jaw_at(origin.y + reach*direction().y)
			var range_cards := jaw_modifiers(origin.y + reach*direction().y).keys()
			phase = Phase.RETRACT
			if carried == sp_index: sp_left = 0.0
			last_motion_cards = motion_cards()
			var applied := last_motion_cards.duplicate()
			applied.append_array(range_cards)
			var info: Dictionary = species[units[carried].type]
			caught.emit()
			feedback.emit({"kind":"catch","unit":units[carried].type,"weight":int(info.weight),
				"cards":applied,"speed":speed_for(false,int(info.weight)),"jaw":locked_jaw})
		"edge":
			phase = Phase.RETRACT
		"dock":
			reach = 0.0
			complete_delivery(bonus)
	if sp_left > 0:
		sp_left = maxf(0.0, sp_left-dt)
		if sp_left < EPSILON:
			sp_left = 0.0
			units[sp_index].cooldown = INF
	if not sp_rolled and number >= 7 and elapsed >= 25.0 - EPSILON:
		roll_sp()
	if remaining < EPSILON:
		remaining = 0.0
		active = false
		won = score >= level.goal and missing_targets().is_empty()
		if not won: profile.save()
		finished.emit(won)
	else:
		if not bonus_used and number >= 11 and phase == Phase.SWING and score >= ceili(level.goal * 0.7):
			bonus_used = true
			bonus_left = 6.0
			reward_started.emit()
		if not profile.state.pending.is_empty():
			active = false
			needs_card.emit()
		elif event.type not in ["dock","hit"]:
			report_motion_changes()

func draw_unit(kind: String, center: Vector2, idx: int, held: bool, shrink := 1.0) -> void:
	var tex: Texture2D = textures["fish" if kind=="sp" else ("eel_held" if kind=="eel" and held else kind)]
	var h: float = {"fish":33.0,"star":49.0,"octopus":59.0,"jelly":48.0,"horse":47.0,"eel":57.0,"urchin":52.0,"sp":33.0}[kind]
	var size := Vector2(h * tex.get_width() / tex.get_height(), h)
	var rotation_angle := 0.0
	var scale_factor := Vector2.ONE
	if kind=="eel": center.y += 19.0 if held else -28.5
	var t := elapsed + idx * 0.22
	var age := motion_time-latch_time
	if held:
		rotation_angle = deg_to_rad(12.0) * signf(angle)
		scale_factor.y = lerpf(0.92,1.0,minf(age/0.1,1.0))
		match kind:
			"jelly": rotation_angle = deg_to_rad(8.0)*signf(angle)
			"horse": rotation_angle = deg_to_rad(10.0)*signf(angle)
			"star": rotation_angle = deg_to_rad(6.0)*sin(motion_time*12)
			"eel": center.y += 4.0*(1.0-minf(age/0.12,1.0))
			"urchin":
				rotation_angle = 0.0
				if age < 0.12: center.x += 2.0*sin(TAU*2.0*age/0.12)
	else:
		match kind:
			"horse":
				center.y -= 3.0*sin(t*TAU/0.65)
				if fposmod(units[idx].travel+36.0,144.0) >= 72: scale_factor.x = -1
			"jelly":
				scale_factor.x -= 0.05*(1+sin(t*TAU/0.8))
				scale_factor.y += 0.04*(1+sin(t*TAU/0.8))
				center.y -= 2.0*(1+sin(t*TAU/0.8))
			"urchin":
				rotation_angle = deg_to_rad(4.0)*sin(t*TAU/1.8)
				scale_factor *= 1.0+0.02*sin(t*TAU/1.8)
			"eel": rotation_angle = deg_to_rad(4.0)*sin(t*TAU/1.4)
			"fish": center.y -= 1.5 * (1.0 + sin(t * TAU / 0.9))
			"star": rotation_angle = deg_to_rad(2.5) * sin(t * TAU / 1.6)
			"octopus": scale_factor.x += 0.04 * sin(t * TAU / 1.3)
	if kind == "sp" and shrink == 1.0:
		var period := 0.25 if sp_left <= 2.0 else 0.6
		var glow := Color("#ffd350")
		glow.a = 0.75 if held else 0.64 + 0.36*cos(TAU*motion_time/period)
		draw_arc(center, 24, -PI/2, TAU-PI/2, 40, Color("#956215"), 4.0, true)
		draw_arc(center, 24, -PI/2, TAU*(1.0 if held else sp_left/8.0)-PI/2, 40, glow, 3.0, true)
	draw_set_transform(center, rotation_angle, scale_factor * shrink)
	draw_texture_rect(tex, Rect2(-size/2,size),false)
	draw_set_transform(Vector2.ZERO)

func _draw() -> void:
	if textures.is_empty() or profile == null:
		return
	draw_texture_rect(textures.sea,Rect2(0,0,960,540),false,CHAPTER_TINTS[floori((number-1)/5.0)])
	draw_texture_rect(textures.platform,Rect2(282,142.5,397,21.5),false)
	for i in units.size():
		var s: Dictionary = units[i]
		if i != carried and s.cooldown <= 0.0:
			draw_unit(s.type,Vector2(s.x,s.y),i,false)
	for ghost in departures:
		draw_unit(ghost.kind,ghost.origin,-1,true,maxf(0.01,1.0-ghost.age/0.12))
	var ray := direction()
	var tip := origin + ray * reach
	if carried >= 0:
		draw_unit(units[carried].type,tip,carried,true)
	# The artist's attachment point and the collision center are different
	# points in each 256 × 320 frame. Position the mouth on the swept ray.
	var anchor_px := Vector2(176,36)
	var mouth_px := Vector2(128,200)
	var tilt := (mouth_px-anchor_px).angle_to(ray)
	var pixel_scale := 0.11 * jaw_scale()
	var anchor := tip + ((anchor_px-mouth_px)*pixel_scale).rotated(tilt)
	draw_set_transform(origin,-deg_to_rad(angle),Vector2(0.14,0.14))
	if (anchor-origin).dot(ray) > 0:
		draw_texture_rect(textures.joint_tile,Rect2(-20,0,40,origin.distance_to(anchor)/0.14),true)
	draw_set_transform(Vector2.ZERO)
	if phase == Phase.SWING and not won:
		for dot in [20.0,29.0,38.0]:
			draw_circle(origin+ray*dot,1.8,Color(1.0,0.97,0.75,0.8))
	var frame := 0
	if carried >= 0:
		frame = mini(2, int((motion_time-latch_time)/0.06))
	if not departures.is_empty() and carried < 0: frame = 3
	draw_set_transform(anchor,tilt,Vector2.ONE*pixel_scale)
	draw_texture_rect_region(textures.claw_4frames,Rect2(-anchor_px,Vector2(256,320)),Rect2(frame*256,0,256,320))
	draw_set_transform(Vector2.ZERO)
	if won:
		draw_texture_rect(textures.win,Rect2(origin.x-10,51,85,91),false)
	else:
		draw_texture_rect(textures.joint_rest,Rect2(origin.x-2,102,10,39),false)
		var bob := lerpf(sin(motion_time*TAU/1.8),2.0*sin(motion_time*TAU/0.2),walk_blend)
		draw_texture_rect(textures.body,Rect2(origin.x-1.5,57+bob,65,88),false)
	for f in flashes:
		var tint := Color("#fff2ae")
		tint.a = minf(1.0,(0.75-f.age)/0.2)
		var label := "+%d" % int(f.points)
		var size_px := roundi(20.0 * (1.0+0.15*minf(f.age/0.10,1.0)))
		var width := SCORE_FONT.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px).x
		# The outer HUD is reserved. Flip the whole popup horizontally when
		# KIRO is near the rail's right edge; its origin is the actual dock.
		var extra_width := SCORE_FONT.get_string_size(f.extra,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
		width = maxf(width,extra_width)
		var offset_x: float = 30.0+f.row*14.0
		var pos: Vector2 = f.origin + Vector2(offset_x,-12-20*clampf((f.age-0.10)/0.45,0.0,1.0))
		if pos.x+width > 735.0: pos.x = f.origin.x-width-offset_x
		draw_string_outline(SCORE_FONT,pos,label,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,4,Color(0.2,0.19,0.11,tint.a))
		draw_string(SCORE_FONT,pos,label,HORIZONTAL_ALIGNMENT_LEFT,-1,size_px,tint)
		if not f.extra.is_empty():
			var extra_pos := pos + Vector2(0,17)
			var extra_color := Color("#e1ffe5")
			extra_color.a = tint.a
			draw_string_outline(SCORE_FONT,extra_pos,f.extra,HORIZONTAL_ALIGNMENT_LEFT,-1,13,3,Color(0.1,0.18,0.19,tint.a))
			draw_string(SCORE_FONT,extra_pos,f.extra,HORIZONTAL_ALIGNMENT_LEFT,-1,13,extra_color)
