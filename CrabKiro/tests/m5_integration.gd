extends SceneTree

# M5 lifecycle: equip *every* card via three real casts, a persisted offer and
# keyboard selection. Isolated target arrangements make expected effects
# measurable; the production arena, input handling, physics, and saves run as-is.
# The campaign suite separately uses unmodified maps, all 25 levels and stories.
const Main = preload("res://scripts/main.gd")
const Profile = preload("res://scripts/profile.gd")
const DT := 1.0 / 120.0
var game
var a
var p
var checks := 0
var errors := 0
var checked := {}
var event_log: Array = []
var feedback_events: Array = []
var delivery_times: Array = []
var temp := OS.get_temp_dir().path_join("kiro-m5-%d" % OS.get_process_id())

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("FAIL: " + message)

func near(got: float, wanted: float, message: String, tolerance := 0.02) -> void:
	check(absf(got - wanted) <= tolerance, "%s: got %.4f expected %.4f" % [message, got, wanted])

func step(dt := DT) -> void:
	a._physics_process(dt)

func press(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.pressed = down
		root.push_input(key, true)

func fresh(number := 6) -> void:
	p.restart()
	# Only chapter access and previously read tutorials are fixture prerequisites.
	# No XP, cards, pending offer, timer, score, streak or claw phase is seeded.
	p.state.unlocked = number
	p.state.story = true
	p.state.tutorial = true
	p.state.movement_tip = true
	p.save()
	game.enter_level(number)
	check(game.screen == "play" and a.active, "enter fixture stage %d" % number)
	event_log.clear()
	feedback_events.clear()
	delivery_times.clear()

func target(kind: String, center: Vector2, once := false) -> Dictionary:
	# Use declared target slot geometry (eel's exposed head is 47 px above root).
	return {"id": 1, "type": kind, "x": center.x, "y": center.y + (47 if kind == "eel" else 0),
		"once": once, "spawn_x": center.x, "travel": 0.0, "cooldown": 0.0}

func aim(center: Vector2) -> bool:
	for frame in 460:
		if not a.active or a.phase != a.Phase.SWING: return false
		var angle := rad_to_deg(atan2(center.x - a.origin.x, center.y - a.origin.y))
		if absf(a.angle - angle) <= 0.75: return true
		step()
	return false

func wait_for_clock(value: float, elapsed := false) -> void:
	for frame in 9000:
		if not a.active or (a.elapsed >= value if elapsed else a.remaining <= value): break
		step()

func capture(kind: String, center := Vector2(480, 400), replace_slot := true, once := false) -> Dictionary:
	var out := {"points":-1, "out_speed":-1.0, "return_speed":-1.0, "jaw":-1.0, "elapsed":0.0}
	if not a.active or a.phase != a.Phase.SWING:
		check(false, "capture must start in the live swing: " + kind)
		return out
	if replace_slot: a.units = [target(kind, center, once)]
	# Aim by waiting for natural swing, not assigning the angle or phase. The
	# moving species are tracked through their currently rendered collision center.
	var aligned := false
	for frame in 460:
		var candidate: Dictionary = a.units[0]
		var pos: Vector2 = a.hit_center(candidate)
		var angle := rad_to_deg(atan2(pos.x - a.origin.x, pos.y - a.origin.y))
		if absf(a.angle - angle) <= 0.75 and candidate.cooldown <= 0.0:
			aligned = true
			break
		step()
		if not a.active: break
	check(aligned, "wait for reachable target: " + kind)
	if not aligned: return out
	var old_points: int = a.score
	var old_serial: int = a.serial
	var first_event := event_log.size()
	var first_feedback := feedback_events.size()
	var old_elapsed: float = a.elapsed
	press(KEY_SPACE)
	check(a.phase == a.Phase.EXTEND, "space issues live cast: " + kind)
	for frame in 500:
		var prior_phase: int = a.phase
		var prior: float = a.reach
		step()
		if a.phase == a.Phase.EXTEND and prior_phase == a.Phase.EXTEND and out.out_speed < 0:
			out.out_speed = (a.reach - prior) / DT
		if a.carried >= 0 and out.jaw < 0:
			out.jaw = a.jaw_scale()
			check(a.score == old_points and a.serial == old_serial, "hit awards nothing before dock: " + kind)
		if a.phase == a.Phase.RETRACT and prior_phase == a.Phase.RETRACT and a.carried >= 0 and out.return_speed < 0:
			out.return_speed = (prior - a.reach) / DT
		if a.serial > old_serial or a.phase == a.Phase.SWING or not a.active: break
	out.points = a.score - old_points
	out.elapsed = a.elapsed - old_elapsed
	check(a.serial == old_serial + 1 and a.collected.has(kind) and a.carried < 0, "actual delivery once: " + kind)
	check(event_log.slice(first_event, first_event + 3) == ["cast", "hit", "dock"], "cast→hit→dock sequence: " + kind)
	out.feedback = {}
	for detail in feedback_events.slice(first_feedback):
		if detail.get("kind") == "delivery": out.feedback = detail
	return out

func miss() -> Dictionary:
	check(a.phase == a.Phase.SWING and a.active, "miss starts during live swing")
	a.units.clear() # isolated empty water; no simulated delivery or forced phase
	var first_event := event_log.size()
	var old_serial: int = a.serial
	var points: int = a.score
	var out := {"out_speed":-1.0,"return_speed":-1.0}
	press(KEY_SPACE)
	for frame in 500:
		var old_phase: int = a.phase
		var reach: float = a.reach
		step()
		if old_phase == a.Phase.EXTEND and a.phase == a.Phase.EXTEND and out.out_speed < 0:
			out.out_speed = (a.reach - reach) / DT
		if old_phase == a.Phase.RETRACT and a.phase == a.Phase.RETRACT and out.return_speed < 0:
			out.return_speed = (reach - a.reach) / DT
		if a.phase == a.Phase.SWING or not a.active: break
	check(event_log.slice(first_event) == ["cast"] and a.serial == old_serial and a.score == points and a.missed, "empty return is not a delivery")
	return out

func acquire(id: String) -> bool:
	fresh()
	# Find an offer seed; draw_offer is read-only apart from RNG. Reset the RNG
	# to this seed, then let the third actual delivery generate that offer.
	var seed_value := -1
	for candidate in 10000:
		p.rng.seed = candidate
		if id in p.draw_offer():
			seed_value = candidate
			break
	check(seed_value >= 0, "offer seed for " + id)
	if seed_value < 0: return false
	p.rng.seed = seed_value
	for n in 3:
		var result := capture("fish", Vector2(480,260))
		check(result.points == 24, id + " pre-acquisition base score")
	check(a.serial == 3 and a.score == 72 and p.state.level == 2 and game.screen == "cards" and not a.active,
		id + " real XP upgrade pauses gameplay")
	if game.screen != "cards" or not p.state.pending.has(id):
		check(false, id + " was not offered after actual deliveries")
		return false
	var pending: Array = p.state.pending.duplicate()
	check(Profile.new(temp + ".cfg").state.pending == pending, id + " saved pending offer")
	var clock: float = a.remaining
	step(1.0)
	check(a.remaining == clock, id + " choice freezes clock")
	press(KEY_1 + pending.find(id))
	check(p.state.cards == [id] and Profile.new(temp + ".cfg").state.cards == [id], id + " keyboard selected and saved")
	await create_timer(0.30).timeout
	check(game.screen == "play" and a.active and a.remaining == clock, id + " resumes same live arena")
	checked[id] = true
	return game.screen == "play" and a.active

func score_card(result: Dictionary, id: String, amount: int, expected_points: int) -> void:
	check(result.points == expected_points, "%s actual award was %d instead of %d" % [id, result.points, expected_points])
	var detail: Dictionary = result.get("feedback", {})
	var bonus: Dictionary = detail.get("bonus_points", {})
	check(detail.get("base_points", -1) + amount == expected_points and detail.get("points", -1) == expected_points and bonus.get(id, -1) == amount,
		id + " feedback identifies actual extra points")
	if id == "G04":
		check(not a.flashes.is_empty() and "+15" in a.flashes.back().extra and "连续签到" in a.flashes.back().extra, "G04 rendered score-float content names +15 bonus")

func verify_card(id: String) -> void:
	if not await acquire(id): return
	match id:
		"S01": near(capture("fish").out_speed, 967.6, id + " real outbound travel")
		"S02": near(capture("fish").return_speed, 560.0, id + " real return travel")
		"S03": near(miss().return_speed, 1282.5, id + " empty return travel")
		"S04":
			var x: float = a.origin.x
			Input.action_press("move_right")
			step(0.10)
			Input.action_release("move_right")
			near(a.origin.x - x, 31.25, id + " actual movement input")
			capture("fish", Vector2(a.origin.x, 380))
		"S05": near(capture("fish").return_speed, 650, id + " light return travel")
		"S06":
			# The previous real delivery that triggered the upgrade also satisfies the condition.
			near(capture("fish").out_speed, 1066, id + " following delivery")
			miss()
			near(capture("fish").out_speed, 820, id + " loss after empty cast")
		"S07":
			near(capture("fish").out_speed, 820, id + " inactive early")
			wait_for_clock(29.75)
			var late := capture("fish")
			near(late.out_speed, 967.6, id + " late outbound")
			near(late.return_speed, 590, id + " late return")
		"S08":
			var early := capture("fish")
			near(early.out_speed, 984, id + " early outbound")
			near(early.return_speed, 600, id + " early return")
			wait_for_clock(25.25, true)
			var late := capture("fish")
			near(late.out_speed, 820, id + " expires outbound")
			near(late.return_speed, 500, id + " expires return")
		"P01": near(capture("octopus").return_speed, 366, id + " heavy return travel")
		"P02": near(capture("octopus").return_speed, 414, id + " heavy return travel")
		"P03": near(capture("eel").return_speed, 514.8, id + " medium return travel")
		"P04":
			near(capture("fish", Vector2(480, 315)).return_speed, 500, id + " shallow return")
			near(capture("fish", Vector2(480, 420)).return_speed, 610, id + " deep return")
		"P05": score_card(capture("octopus"), id, 18, 98)
		"P06": score_card(capture("eel"), id, 12, 72)
		"P07":
			check(capture("eel").points == 60, id + " first medium not boosted")
			score_card(capture("octopus"), id, 16, 96)
			miss()
			check(capture("octopus").points == 80, id + " first heavy after miss has no streak award")
		"P08":
			near(capture("eel").return_speed, 390, id + " inactive early")
			wait_for_clock(29.75)
			near(capture("eel").return_speed, 526.5, id + " late medium return")
		"R01": near(capture("fish").jaw, 1.15, id + " caught jaw")
		"R02":
			# A target further than 530 px + the combined default collision radii.
			var far := Vector2(950, 500)
			check(a.origin.distance_to(far) > 560.0, id + " geometry beyond original rope")
			near(capture("fish", far).jaw, 1.05, id + " actual extended-reach catch")
		"R03":
			var arc := 0.0
			for frame in 550:
				step()
				arc = maxf(arc, absf(a.angle))
			check(arc > 73.5 and arc <= 74.001, id + " actual wider swing arc")
			near(capture("fish").jaw, 1.05, id + " actual caught jaw")
		"R04":
			near(capture("fish", Vector2(480, 290)).jaw, 1.0, id + " shallow")
			near(capture("fish", Vector2(480, 400)).jaw, 1.15, id + " deep catch")
		"R05":
			near(capture("fish").jaw, 1.0, id + " central")
			near(capture("fish", Vector2(730, 380)).jaw, 1.10, id + " side catch")
		"R06":
			near(capture("jelly", Vector2(480,370)).jaw, 1.0, id + " triggering water mover")
			near(capture("fish").jaw, 1.15, id + " following catch")
			near(capture("fish").jaw, 1.0, id + " expires on next successful catch")
		"R07":
			near(capture("fish", Vector2(480,390)).jaw, 1.0, id + " above sand")
			near(capture("fish", Vector2(480,500)).jaw, 1.15, id + " near sand")
		"R08":
			miss()
			near(capture("fish").jaw, 1.20, id + " after missed cast")
			near(capture("fish").jaw, 1.0, id + " expires after delivery")
		"G01": score_card(capture("fish"), id, 5, 29)
		"G02": score_card(capture("jelly", Vector2(480,370)), id, 3, 38)
		"G03":
			for count in range(1,5):
				var result := capture("fish")
				check(result.feedback.get("base_xp", -1) == 1 and result.feedback.get("bonus_xp", -1) == (1 if count == 4 else 0), id + " actual XP feedback at delivery %d" % count)
				check(p.state.internship_deliveries == count % 4, id + " interval progress")
			check(p.state.level == 3 and game.screen == "cards" and a.serial == 7, id + " fourth owned delivery reaches next upgrade")
		"G04":
			# Acquire after 3 successes; reset with real missed cast before exercising streak.
			miss()
			for i in 2: check(capture("fish").points == 24, id + " no early extra points")
			score_card(capture("fish"), id, 15, 39)
			miss()
			check(capture("fish").points == 24, id + " reset after miss")
		"G05":
			check(capture("fish").points == 24, id + " early no extra points")
			wait_for_clock(19.75)
			score_card(capture("fish"), id, 12, 36)
		"G06":
			capture("fish")
			var first: float = a.units[0].cooldown
			check(first > 1.98 and first <= 2.0, id + " actual delivery starts two second refill")
			step(first - 0.02)
			check(a.units[0].cooldown > 0, id + " not yet returned")
			step(0.02)
			check(is_zero_approx(a.units[0].cooldown), id + " eligible at exact boundary")
			capture("fish", Vector2(480,400), false)
			capture("fish", Vector2(480,400), true, true)
			step(3.0)
			check(is_inf(a.units[0].cooldown), id + " does not respawn unique slot")
	print("M5 CARD ", id, " actual offer/input/physics/effect checked")

func combinations() -> void:
	fresh()
	# Stacking fixture: use legal persisted ownership rather than 30 extra
	# repetitions of acquisition (already covered independently above).
	p.state.cards = ["G01","G02","P05","P07","G04","G05","S01","S07","S06","S02","P01","P02","P04","P08","R01","R04","R07","R05","R06","R08","G03"]
	p.state.level = p.state.cards.size() + 1
	p.save()
	wait_for_clock(19.75)
	var first := capture("octopus", Vector2(480,500))
	check(first.points == 123, "combo first score floor(80*1.10)+5+18+12")
	near(first.return_speed, 480, "stacked heavy speed cap")
	var second := capture("octopus", Vector2(480,500))
	check(second.points == 139, "combo consecutive heavy +16")
	near(second.out_speed, 1312, "stacked outbound speed cap")
	var third := capture("octopus", Vector2(480,500))
	check(third.points == 154, "combo third consecutive +15, cumulative precision")
	var detail: Dictionary = third.feedback
	check(detail.get("bonus_points", {}).get("G04") == 15, "combo G04 visibly isolated from other bonuses")
	miss()
	note_combo_jaw()

func note_combo_jaw() -> void:
	# After miss, deep side catch carries the merged radius cap; in a true
	# side cast from center the target remains legal inside the play area.
	var result := capture("fish", Vector2(780,500))
	near(result.jaw, 1.6, "stacked range cap")
	check(result.points == 43, "combo light after miss clears heavy and G04; late G05 applies")


func frame_rate_case(rate: int) -> Dictionary:
	fresh()
	p.state.cards = ["S01","P01","G06"]
	p.state.level = 4
	p.save()
	a.units = [target("horse", Vector2(480,415))]
	# Cast identically at the actual starting angle on the moving target.
	# Hold rail movement during the cast; it may begin only after docking.
	press(KEY_SPACE)
	Input.action_press("move_right")
	for frame in rate: step(1.0/rate)
	Input.action_release("move_right")
	check(a.serial == 1 and a.score == 45 and event_log == ["cast","hit","dock"], "moving target delivery across %d Hz" % rate)
	return {"dock":delivery_times[0] if not delivery_times.is_empty() else -1.0,
		"angle":a.angle,"origin_x":a.origin.x,"cooldown":a.units[0].cooldown,"remaining":a.remaining}

func frame_rate_invariance() -> void:
	var reference := frame_rate_case(60)
	for rate in [10, 30, 120, 144]:
		var measured := frame_rate_case(rate)
		for key in reference:
			near(measured[key], reference[key], "fixed one-second action replay %d Hz %s" % [rate,key], 0.01)
	print("M5 PHYSICS identical moving capture replay at 10/30/60/120/144 Hz: dock %.6fs" % reference.dock)

func write_progress(path: String, state: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "state", state)
	check(cfg.save(path) == OK, "write isolated persisted save fixture")

func profile_recovery() -> void:
	var path := temp + "-recovery.cfg"
	# Literal v0.4.1 save schema, with a pending offer, delivered count and
	# exact candidate order. Reload must not reroll, discard or replay events.
	var previous := {"version":3,"cleared":false,"read_stories":["排查真凶"],"story_queue":[],
		"story":true,"tutorial":true,"movement_tip":true,"unlocked":15,"destination":13,
		"level":4,"xp":2,"cards":["G03","G04"],"pending":["P03","S02","R06"],
		"entry":99,"last_delivery":7,"entry_seed":42,"internship_deliveries":3}
	write_progress(path, previous)
	var prior = Profile.new(path)
	check(prior.state == previous and prior.exists, "valid v0.4.1 save preserved exactly")
	check(prior.deliver(99,7,1) == 0 and prior.deliver(98,8,1) == 0 and prior.state == previous,
		"duplicate and stale delivery cannot mutate XP or internship interval")
	prior.choose("P03")
	check(prior.deliver(99,8,1)==1 and prior.state.internship_deliveries==0 and prior.state.xp==4,
		"G03 remainder carried from v0.4.1 through persisted offer selection")
	prior = Profile.new(path)
	check(prior.state.cards == ["G03","G04","P03"] and prior.state.xp == 4 and prior.state.pending.is_empty(), "cold restart exact chosen card and XP")
	for version in [0,1,2]:
		var old: Dictionary = previous.duplicate(true)
		old.version = version
		old.erase("internship_deliveries")
		if version == 0:
			old.unlocked = 8
			old.cards = ["P01","P01","removed_card"]
			old.xp = 0
		write_progress(path, old)
		var migrated = Profile.new(path)
		check(migrated.state.version==3 and migrated.exists, "migration from version %d" % version)
		if version == 0:
			check(migrated.state.unlocked==10 and migrated.state.cards==["P01"] and migrated.state.pending.is_empty(), "v0 old linear chapter slot mapping")
		else:
			check(migrated.state.cards==previous.cards and migrated.state.pending==previous.pending and migrated.state.xp==2 and migrated.state.internship_deliveries==0,
				"migration preserves cards, offer order, XP; older interval restarts %d" % version)
			check(migrated.state.destination==(15 if version==1 else 13), "old destination %d" % version)
		check(Profile.new(path).state == migrated.state, "migration committed once %d" % version)
	var malformed := {"version":3,"unlocked":0,"destination":999,"cards":["G03","P01","G03","retired",3],
		"level":900,"pending":["S04","G03","P02","P02","retired"],"xp":-2,
		"entry":-1,"last_delivery":100,"read_stories":["排查真凶","排查真凶","removed"],
		"story_queue":["排查真凶","撕开真相","removed"],"internship_deliveries":9}
	write_progress(path, malformed)
	var repaired = Profile.new(path)
	check(repaired.state.unlocked==1 and repaired.state.destination==1 and repaired.state.cards==["G03","P01"], "repair malformed stage/card IDs")
	check(repaired.state.pending==["P02"] and repaired.state.level==4 and repaired.state.xp==0, "repair duplicate, ineligible and already-owned offers")
	check(repaired.state.entry==0 and repaired.state.last_delivery==0 and repaired.state.internship_deliveries==1, "repair event counter and interval")
	check(repaired.state.read_stories==["排查真凶"] and repaired.state.story_queue==["撕开真相"], "repair story IDs and suppress already-read story")
	# Healthy primary wins over stale temporary data. A missing primary uses a
	# complete temporary save. A damaged primary is preserved before recovery.
	write_progress(path, previous)
	write_progress(path+".tmp", malformed)
	check(Profile.new(path).state == previous, "primary wins over stale temporary save")
	DirAccess.remove_absolute(path)
	write_progress(path+".tmp", previous)
	check(Profile.new(path).state == previous and FileAccess.file_exists(path) and not FileAccess.file_exists(path+".tmp"), "complete interrupted write recovered")
	write_progress(path, {"version":3,"unrecognized":true})
	write_progress(path+".tmp", previous)
	check(Profile.new(path).state == previous and FileAccess.file_exists(path+".unreadable"), "malformed primary backed up before recovering temporary")
	# Future data cannot be silently downgraded or replaced by stale temp.
	write_progress(path, {"version":99,"unlocked":25,"private_future_state":"unchanged"})
	write_progress(path+".tmp", previous)
	var future_content := FileAccess.get_file_as_string(path)
	var future = Profile.new(path)
	check(not future.exists and future.has_stored_progress() and FileAccess.get_file_as_string(path)==future_content and FileAccess.file_exists(path+".tmp"), "unsupported future save preserved")
	# Closing with an unreadable temp does not produce a bogus progress file.
	DirAccess.remove_absolute(path)
	write_progress(path+".tmp", {"version":3,"unrecognized":true})
	var absent = Profile.new(path)
	check(not absent.exists and absent.has_stored_progress() and not FileAccess.file_exists(path), "invalid temporary save not mistaken for recoverable progress")
	for suffix in ["", ".tmp", ".unreadable"]: DirAccess.remove_absolute(path+suffix)
	print("M5 SAVE v0/v1/v2/v3 migrations, exact v0.4.1 offer/XP/interval, duplicate event, future and interrupted-write recovery checked")

func click_at(pos: Vector2) -> void:
	for down in [true,false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		click.position = pos
		root.push_input(click,true)

func hold_ctrl(down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL
	event.physical_keycode = KEY_CTRL
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func modal_and_story_inputs() -> void:
	fresh()
	game.pause_menu()
	await process_frame
	var clock: float = a.remaining
	click_at(game.original_rect("buffs").get_center())
	check(game.screen == "paused" and not a.active, "modal blocks underlying BUFF button")
	game.show_settings()
	check(game.screen=="settings" and not a.active, "in-game settings pauses arena")
	step(10)
	press(KEY_ESCAPE)
	check(game.screen=="paused" and a.remaining==clock, "from settings return to pause, clocks unchanged")
	press(KEY_ESCAPE)
	check(game.screen=="play" and a.remaining==clock, "resume after nested settings")
	fresh(25)
	p.complete(25)
	game.continue_game()
	check(game.story_title=="掀翻水族馆" and game.screen=="story", "first ending story restored")
	hold_ctrl(true)
	game._process(0.65)
	check(game.screen=="story" and game.story_title=="真正的下班", "Ctrl skip first ending scene")
	game._process(1.0)
	check(game.screen=="story" and game.story_title=="真正的下班", "held Ctrl cannot skip following ending scene")
	hold_ctrl(false)
	game._process(0.01)
	hold_ctrl(true)
	game._process(0.65)
	hold_ctrl(false)
	check(game.screen=="levels" and p.state.story_queue.is_empty() and p.state.read_stories==["掀翻水族馆","真正的下班"], "release and hold skips second scene separately")
	p.complete(25)
	check(p.state.story_queue.is_empty(), "cleared replay does not duplicate ending scenes")

func label_fits(label: Label) -> bool:
	if label.text.is_empty() or not label.visible: return true
	var height := maxi(0, label.get_line_count() - 1) * label.get_theme_constant("line_spacing")
	for line in label.get_line_count(): height += label.get_line_height(line)
	return height <= label.size.y + 1.0

func layout(screen_label: String) -> void:
	for child in game.stage.get_children():
		if child is BaseButton or child is Label:
			var rect: Rect2 = child.get_rect()
			check(rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= 960.5 and rect.end.y <= 540.5,
				"layout %s control within logical canvas: %s" % [screen_label, child.name])
		if child is Label:
			check(label_fits(child), "layout %s complete label: %s" % [screen_label, child.text])

func screen_layouts() -> void:
	fresh(25)
	p.state.cards = p.pool.keys()
	p.state.level = 31
	for size_px in [Vector2i(640,360), Vector2i(960,540), Vector2i(1280,800), Vector2i(1920,1080)]:
		root.size = size_px
		game.home()
		await process_frame
		layout("home " + str(size_px))
		game.show_settings()
		await process_frame
		layout("settings " + str(size_px))
		game.show_staff()
		await process_frame
		layout("staff " + str(size_px))
		game.switch_chapter(5)
		await process_frame
		layout("levels " + str(size_px))
		game.enter_level(25)
		await process_frame
		layout("HUD " + str(size_px))
		game.pause_menu()
		await process_frame
		layout("pause " + str(size_px))
		game.confirmation("leave")
		await process_frame
		layout("leave confirmation " + str(size_px))
		game.show_buffs()
		await process_frame
		layout("buffs " + str(size_px))
		p.state.pending = ["G04","P07","R06"]
		game.show_cards("play")
		await process_frame
		layout("cards " + str(size_px))
		p.state.pending = []
		game.start_story(game.PROLOGUE)
		await process_frame
		layout("story " + str(size_px))
		game.enter_level(1)
		game.guide_page()
		await process_frame
		layout("guide " + str(size_px))
		game.enter_level(25)
		game.finish_round(false)
		await process_frame
		layout("failure " + str(size_px))
		game.enter_level(25)
		game.finish_round(true)
		await process_frame
		layout("victory " + str(size_px))
		p.state.story_queue = []
		p.state.cleared = false
	root.size = Vector2i(960,540)

func repeat_sessions() -> void:
	fresh(25)
	p.state.cards = p.pool.keys()
	p.state.level = Profile.MAX_LEVEL
	p.save()
	var baseline := 0
	var peak := 0
	var started := Time.get_ticks_msec()
	for cycle in 80:
		game.enter_level(cycle % 25 + 1)
		capture("fish", Vector2(480,330))
		game.pause_menu()
		var remaining: float = a.remaining
		step(5.0)
		check(a.remaining == remaining, "stress pause freezes round %d" % cycle)
		game.confirmation("leave")
		game.confirm_action("leave")
		game.continue_game()
		check(game.screen == "levels" and p.state.cards.size() == 30, "stress restart keeps ownership %d" % cycle)
		await process_frame
		await process_frame
		var nodes: int = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
		if cycle == 3: baseline = nodes
		if cycle >= 4: peak = maxi(peak, nodes)
	check(peak <= baseline + 12, "node count stays bounded after repeated transitions (%d → %d)" % [baseline,peak])
	print("M5 STRESS 80 enter/cast/pause/leave/continue loops: %d ms, node baseline %d, peak %d" % [Time.get_ticks_msec()-started,baseline,peak])

func run() -> void:
	game = Main.new()
	p = Profile.new(temp + ".cfg")
	game.profile = p
	game.settings_path = temp + "-settings.cfg"
	root.add_child(game)
	game.sound = false
	game.ambience.stop()
	game.set_process(false)
	a = game.arena
	a.set_physics_process(false)
	a.cast_started.connect(func(): event_log.append("cast"))
	a.caught.connect(func(): event_log.append("hit"))
	a.delivered.connect(func(_kind, _serial):
		event_log.append("dock")
		delivery_times.append(a.elapsed))
	check(a.has_signal("feedback"), "M5 event feedback signal available")
	if a.has_signal("feedback"): a.connect("feedback", func(detail): feedback_events.append(detail.duplicate(true)))
	for id in p.pool.keys():
		await verify_card(id)
		await process_frame
	check(checked.size() == 30, "all 30 cards acquired via actual play and individually exercised")
	combinations()
	frame_rate_invariance()
	profile_recovery()
	await modal_and_story_inputs()
	await screen_layouts()
	await repeat_sessions()
	game.free()
	await process_frame
	await process_frame
	for suffix in [".cfg", ".cfg.tmp", "-settings.cfg"]: DirAccess.remove_absolute(temp + suffix)
	print("M5 integration: %d checks, %d failures" % [checks,errors])
	quit(1 if errors else 0)
