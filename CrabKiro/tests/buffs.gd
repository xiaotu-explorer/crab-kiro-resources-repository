extends SceneTree

const Arena = preload("res://scripts/arena.gd")
const Profile = preload("res://scripts/profile.gd")
const Main = preload("res://scripts/main.gd")

var p
var a
var path := OS.get_temp_dir().path_join("kiro-buffs-%d.cfg" % OS.get_process_id())
var checked := {}
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func verify(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: " + label)

func near(actual: float, expected: float, label: String) -> void:
	verify(absf(actual - expected) < 0.0001, "%s (got %.6f, expected %.6f)" % [label, actual, expected])

# Start each card alone, then acquire it through a saved pending offer.
func equip(id: String) -> void:
	p.restart()
	p.state.unlocked = 25
	p.state.level = 2
	p.state.pending = [id]
	p.save()
	p = Profile.new(path)
	p.choose(id)
	p = Profile.new(path)
	verify(p.state.cards == [id] and p.state.pending.is_empty(), id + " persists after selection")
	a.begin(p, 6)
	a.units.clear()
	a.active = true
	checked[id] = true

func travel(outbound: bool, weight: int = 0) -> float:
	a.phase = Arena.Phase.EXTEND if outbound else Arena.Phase.RETRACT
	a.reach = 100
	a.units = []
	a.carried = -1
	if weight:
		a.units = [slot(["","fish","horse","octopus"][weight], 500)]
		a.carried = 0
	a._physics_process(0.01)
	return absf(a.reach - 100) / 0.01

func slot(kind: String, y: float, once := false) -> Dictionary:
	return {"id":1, "type":kind, "x":480.0, "y":y, "once":once, "spawn_x":480.0, "travel":0.0, "cooldown":0.0}

func deliver(kind: String, once := false) -> int:
	a.units = [slot(kind, 350, once)]
	a.carried = 0
	a.reach = 1
	a.phase = Arena.Phase.RETRACT
	a.active = true
	var before: int = a.score
	a._physics_process(0.01)
	return a.score - before

func miss() -> void:
	a.units.clear()
	a.carried = -1
	a.reach = 1
	a.phase = Arena.Phase.RETRACT
	a.active = true
	a._physics_process(0.01)

func speeds() -> void:
	for row in [
		["S01", true, 0, 967.6], ["S02", false, 3, 336.0], ["S03", false, 0, 1282.5],
		["S05", false, 1, 650.0], ["P01", false, 2, 475.8],
		["P02", false, 3, 414.0], ["P03", false, 2, 514.8]
	]:
		equip(row[0])
		near(travel(row[1], row[2]), row[3], row[0] + " movement")
		var other_weight := 1 if row[2] != 1 else 2
		if row[0] not in ["S01","S02"]:
			near(travel(false, other_weight), Arena.RETURN_SPEED[other_weight], row[0] + " other weight")
		near(travel(not row[1]), 950 if row[1] else 820, row[0] + " opposite direction")
	equip("S04")
	a.move_platform(1, 0.1)
	near(a.origin.x, 511.25, "S04 unlocked rail speed")
	a.cast()
	a.move_platform(1, 0.1)
	near(a.origin.x, 511.25, "S04 locked during cast")
	equip("S06")
	near(travel(true), 820, "S06 initial cast")
	deliver("fish")
	near(travel(true), 1066, "S06 cast after delivery")
	miss()
	near(travel(true), 820, "S06 resets after miss")
	equip("P04")
	a.units = [slot("horse", 355)]
	a.angle = 0
	a.cast()
	a._physics_process(0.3)
	verify(a.carried == 0 and a.origin.y + a.reach < 350, "P04 target in deep water caught by near edge")
	near(travel(false, 2), 475.8, "P04 deep target retains lift bonus")
	equip("P04")
	a.units = [slot("fish", 349)]
	a.cast()
	a._physics_process(0.3)
	near(travel(false, 1), 500, "P04 shallow catch")
	for id in ["S07", "P08"]:
		equip(id)
		a.remaining = 30.01
		a.phase = Arena.Phase.RETRACT
		a.reach = 200
		a.units = [slot("octopus", 500)]
		a.carried = 0
		a._physics_process(0.03)
		var boosted := 354.0 if id == "S07" else 405.0
		near(a.reach, 200 - 3 - 0.02*boosted, id + " crosses 30 s within physics step")
		near(travel(true), 967.6 if id == "S07" else 820.0, id + " outbound in last 30 s")
	equip("S08")
	a.elapsed = 24.99
	a.phase = Arena.Phase.EXTEND
	a._physics_process(0.03)
	near(a.reach, 820.0*(1.2*0.01 + 0.02), "S08 expires exactly at 25 s")
	a.elapsed = 5
	near(travel(false, 1), 600, "S08 early return")

func ranges() -> void:
	for row in [["R01",1.15], ["R02",1.05], ["R03",1.05], ["R04",1.15], ["R05",1.10], ["R06",1.15], ["R07",1.15], ["R08",1.20]]:
		var id: String = row[0]
		equip(id)
		if id in ["R04","R05","R06","R07","R08"]:
			near(a.jaw_scale(), 1.0, id + " initially inactive")
		match id:
			"R02":
				a.angle = 50
				near(a.cast_limit(a.direction()), 575, "R02 additional 45 px")
			"R03":
				a.angle = 68
				a._physics_process(0.05)
				near(a.angle, 72.25, "R03 extra swing arc")
			"R04": a.reach = 210
			"R05": a.angle = -35
			"R06": deliver("jelly")
			"R07": a.reach = 285
			"R08": miss()
		near(a.jaw_scale(), row[1], id + " rendered jaw scale")
		# Graze with just the additional jaw width. Both drawing and the actual catch must grow.
		var ray: Vector2 = a.direction()
		var center: Vector2 = a.origin + ray*(a.reach + 40.0) + ray.orthogonal()*(18 + 12*(1.0+row[1])/2)
		var target := slot("fish", center.y)
		target.x = center.x
		a.units = [target]
		a.phase = Arena.Phase.EXTEND
		a.active = true
		var before_serial: int = a.serial
		a._physics_process(0.12)
		# Exact event integration may finish a close catch within the same step.
		verify(a.carried == 0 or a.serial == before_serial + 1, id + " grazing catch")
		if id in ["R06","R08"]:
			deliver("fish")
			near(a.jaw_scale(), 1.0, id + " next cast only")

func boundary_grazes() -> void:
	for row in [["R04", 350.0], ["R07", 425.0]]:
		equip(row[0])
		var depth: float = row[1]
		var edge := slot("fish", depth)
		edge.x = 511.0
		a.units = [edge]
		a.phase = Arena.Phase.EXTEND
		a.reach = depth - a.origin.y - 8.2
		a._physics_process(0.01)
		verify(a.carried == 0, row[0] + " radius grows on the exact boundary frame")

func selection_inputs() -> void:
	var game = Main.new()
	game.profile = p
	game.settings_path = path + "-settings"
	root.add_child(game)
	game.sound = false
	for keyboard in [true, false]:
		p.restart()
		game.enter_level(1)
		p.state.level = 2
		p.state.pending = ["S01","G01","R01"]
		game.show_cards("play")
		var index := 0 if keyboard else 2
		if keyboard:
			var key := InputEventKey.new()
			key.keycode = KEY_1
			key.pressed = true
			game._input(key)
		else:
			var button: BaseButton = game.choice_buttons[index]
			for down in [true, false]:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = down
				click.position = button.get_global_rect().get_center()
				root.push_input(click, true)
		var id := "S01" if keyboard else "R01"
		verify(p.state.cards == [id] and Profile.new(path).state.cards == [id], id + " UI pick immediately saved")
		await create_timer(0.3).timeout
		verify(game.screen == "play" and game.arena.active, id + " resumes the same arena")
		if keyboard: near(game.arena.speed_for(true, 0), 967.6, "keyboard pick changes outgoing speed")
		else: near(game.arena.jaw_scale(), 1.15, "mouse pick changes live jaw")
	game.free()

func scores_and_respawn() -> void:
	for row in [["P05","octopus",98],["P06","horse",57],["G01","fish",29],["G02","jelly",38]]:
		equip(row[0])
		verify(deliver(row[1]) == row[2], row[0] + " actual score")
		verify(a.flashes.back().points == row[2], row[0] + " displayed award")
	equip("P07")
	verify(deliver("horse") == 45 and deliver("octopus") == 96, "P07 mixed consecutive medium and heavy")
	miss()
	verify(deliver("octopus") == 80, "P07 resets on miss")
	equip("G04")
	verify(deliver("fish")==24 and deliver("fish")==24 and deliver("fish")==39, "G04 every third success")
	miss()
	verify(deliver("fish")==24, "G04 resets on miss")
	equip("G05")
	a.remaining = 20.001
	verify(deliver("fish") == 36, "G05 arrival inside final 20 s")
	a.remaining = 20.008
	verify(deliver("fish") == 24, "G05 arrival before threshold in frame ending inside it")
	equip("G06")
	deliver("fish")
	a._physics_process(1.99)
	verify(a.units[0].cooldown > 0, "G06 slot still empty")
	a._physics_process(0.01)
	verify(a.units[0].cooldown == 0, "G06 ordinary slot selectable at exactly 2 s")
	deliver("fish", true)
	a._physics_process(3)
	verify(is_inf(a.units[0].cooldown), "G06 one-shot slot stays empty")

func internship() -> void:
	equip("G03")
	p.state.cards = []
	deliver("fish")
	deliver("fish")
	p.state.pending = ["G03"]
	p.choose("G03")
	var xp: int = p.state.xp
	deliver("fish")
	deliver("fish")
	verify(p.state.xp == xp + 2, "G03 excludes deliveries before acquisition")
	# A new stage, an intervening miss, a duplicate and a cold restart preserve the interval.
	p = Profile.new(path)
	a.begin(p, 7)
	miss()
	p.deliver(a.entry, 0, 1)
	var before: int = p.state.xp
	deliver("fish")
	deliver("fish")
	# Level 2 requires 5 XP; include XP spent should we cross it.
	var earned: int = p.state.xp + (5 if p.state.level == 3 else 0) - before
	verify(earned == 3, "G03 fourth owned delivery across stages/reload grants XP")

func legacy_internship() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "state", {"version":3, "unlocked":7, "cards":["G03"],
		"level":2, "xp":0, "entry":7, "last_delivery":3})
	cfg.save(path)
	p = Profile.new(path)
	a.begin(p, 7)
	for index in range(1, 4):
		deliver("fish")
		p.deliver(a.entry, index, 1)
	verify(p.state.xp == 3, "legacy G03 starts a new interval and ignores duplicate deliveries")
	# Even a failed round and a process restart must retain those three deliveries.
	a.remaining = 0.01
	a.active = true
	a._physics_process(0.01)
	verify(not a.active and not a.won, "G03 fixture failed the round")
	p = Profile.new(path)
	a.begin(p, 7)
	deliver("fish")
	verify(p.state.level == 3 and p.state.xp == 0, "legacy G03 grants fifth XP on fourth delivery")
	p.restart()
	verify(p.state.internship_deliveries == 0 and p.state.cards.is_empty(), "new game resets G03")

func run() -> void:
	p = Profile.new(path)
	a = Arena.new()
	root.add_child(a)
	a.set_physics_process(false)
	speeds()
	ranges()
	scores_and_respawn()
	boundary_grazes()
	internship()
	legacy_internship()
	await selection_inputs()
	verify(checked.size() == p.pool.size() and checked.size() == 30, "every configured card exercised")
	a.free()
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + "-settings")
	print("BUFF: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
