extends SceneTree

const Main = preload("res://scripts/main.gd")
const Profile = preload("res://scripts/profile.gd")
var game
var use_mouse := "--mouse" in OS.get_cmdline_user_args()
var errors := 0
var checks := 0
var path := OS.get_temp_dir().path_join("kiro-regression-%s.cfg" % OS.get_process_id())

func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		errors += 1
		printerr("FAIL: ",description)

func _initialize() -> void:
	call_deferred("run")

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	game._input(event)

func press(code: Key) -> void:
	if use_mouse and code == KEY_SPACE:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = Vector2(480,280)
		for down in [true,false]:
			click.pressed = down
			root.push_input(click,true)
		return
	key(code,true)
	key(code,false)

# Select a reachable casting angle, then use actual swept collisions and physics steps.
func capture(kind: String) -> void:
	var a = game.arena
	var best := INF
	var selected := 999.0
	for tenth in range(-680,681):
		var angle := float(tenth)/10
		var ray := Vector2(sin(deg_to_rad(angle)),cos(deg_to_rad(angle)))
		var first := INF
		var target := ""
		for slot in a.units:
			if slot.cooldown > 0: continue
			var distance: float = a.contact_distance(slot,ray,a.cast_limit(ray))
			if distance < first:
				first = distance
				target = slot.type
		if target == kind and first < best:
			best = first
			selected = angle
	check(selected != 999.0,"reachable: "+kind)
	if selected == 999.0: return
	a.angle = selected
	var before: int = a.score
	press(KEY_SPACE)
	for step in 100:
		a._physics_process(1.0/60)
		if a.carried >= 0: break
	check(a.carried >= 0 and a.score==before,"no score at hit")
	for step in 180:
		a._physics_process(1.0/60)
		if a.carried < 0: break
	check(a.score == before+int(a.species[kind].points),"score on arrival")

func expire() -> void:
	for frame in 3100:
		if game.screen != "play": break
		game.arena._physics_process(1.0/60)

func run() -> void:
	game = Main.new()
	game.profile = Profile.new(path)
	root.add_child(game)
	game.sound = false
	var a = game.arena
	check(game.screen=="home","cold start")
	game.new_game()
	game.enter_level()
	check(game.screen=="story" and game.story.size()==25,"full prologue")
	check(game.story_text.get_rect().end.y <= 446,"dialogue stays above the continue hint")
	for paragraph in game.story:
		press(KEY_SPACE)
		var label: Label = game.story_text
		var height := (label.get_line_count() - 1) * label.get_theme_constant("line_spacing")
		for line in label.get_line_count():
			height += label.get_line_height(line)
		check(label.text == paragraph[1] and label.visible_characters == label.text.length()
				and height <= label.size.y, "full paragraph fits: " + str(game.page + 1))
		press(KEY_SPACE)
	check(game.screen=="guide","story leads to guide")
	for n in 2: press(KEY_SPACE)
	a._physics_process(1.0)
	check(a.remaining==50 and a.angle==0,"guide freezes time and claw")
	key(KEY_SPACE,true)
	key(KEY_SPACE,true)
	check(game.screen=="play" and a.phase==a.Phase.SWING,"held tutorial key")
	key(KEY_SPACE,false)
	game.pause_menu()
	game.confirmation("leave")
	press(KEY_ESCAPE)
	a._physics_process(1.0)
	check(game.screen=="paused" and a.remaining==50,"nested pause")
	press(KEY_ESCAPE)
	capture("fish")
	capture("star")
	capture("octopus")
	check(game.screen=="cards" and a.score==134,"upgrade at third catch")
	var saved = Profile.new(path)
	check(saved.state.pending==game.profile.state.pending and saved.state.pending.size()==3,"pending choices survive restart")
	for id in game.profile.state.pending:
		if id.begins_with("R") or id.begins_with("S"):
			game.pick_card(game.profile.state.pending.find(id))
			break
	capture("fish")
	check(a.score==158 and game.profile.state.level==2 and game.profile.state.xp==2,"T2 totals")
	game.profile.deliver(a.entry,a.serial,2)
	check(game.profile.state.xp==2,"duplicate delivery ignored")
	check(a.active and a.remaining>0,"goal does not end prematurely")
	expire()
	check(game.screen=="victory" and game.profile.state.unlocked==2,"timeout win and unlock")
	game._process(0.19)
	press(KEY_SPACE)
	check(game.screen=="play" and a.level.id=="1-2","victory enters next level once")
	game.new_game()
	game.enter_level()
	game.end_story()
	for n in 3: press(KEY_SPACE)
	for n in 3: capture("fish")
	check(a.score==72 and game.screen=="cards","T3 scoring")
	var picked: String = game.profile.state.pending[1]
	game.pick_card(1)
	expire()
	check(game.screen=="levels" and "73" in game.level_notice.text,"T3 shortfall")
	saved=Profile.new(path)
	check(saved.state.cards==[picked] and saved.state.level==2 and saved.state.unlocked==1,"failure progression retained")
	game.enter_level()
	check(game.screen=="play" and a.score==0 and a.remaining==50 and a.serial==0,"fresh replay skips guide")
	for offset in [0.0, 0.5]:
		game.enter_level()
		game.profile.state.cards.clear()
		a.score=121
		a.phase=a.Phase.RETRACT
		a.carried=1
		a.reach=500.0/60 + offset
		a.remaining=1.0/60
		a._physics_process(1.0/60)
		check((game.screen=="victory") == (offset==0.0),"zero-frame delivery")
	DirAccess.remove_absolute(path)
	print("First Shift: %d checks, %d failures" % [checks,errors])
	game.ambience.stop()
	game.free()
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	quit(1 if errors else 0)
