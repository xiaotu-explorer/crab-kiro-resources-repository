extends SceneTree

const Main = preload("res://scripts/main.gd")
const Profile = preload("res://scripts/profile.gd")
const DT := 1.0/60.0
var game
var a
var p
var checks := 0
var errors := 0
var temp := OS.get_temp_dir().path_join("kiro-m2-%d" % OS.get_process_id())

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL: "+message)
		errors += 1

func _initialize() -> void:
	call_deferred("run")

func advance_key() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._input(key)
	key.pressed = false
	game._input(key)

func mouse_cast() -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(480,280)
	click.pressed = true
	game._unhandled_input(click)

func load_game() -> void:
	game = Main.new()
	game.profile = Profile.new(temp+".cfg")
	game.settings_path = temp+"-settings.cfg"
	root.add_child(game)
	a = game.arena
	p = game.profile
	p.rng.seed = 20261130

func close_game() -> void:
	game.ambience.stop()
	game.free()

func nearest_kind() -> String:
	var nearest := INF
	var kind := ""
	var ray: Vector2 = a.direction()
	for slot in a.units:
		if slot.cooldown > 0: continue
		var d: float = a.contact_distance(slot,ray,a.cast_limit(ray))
		if d < nearest:
			nearest = d
			kind = slot.type
	return kind

func read_story() -> void:
	var text_by_page := {}
	var title: String = game.story_title
	var script: Array = game.story
	while game.screen == "story" and game.story_title == title:
		advance_key()
		var label: Label = game.story_text
		text_by_page[game.page] = text_by_page.get(game.page,"") + label.text
		check(label.get_line_count() <= 3 and label.visible_characters == label.text.length(),"readable page "+title)
		advance_key()
	for i in script.size(): check(text_by_page.get(i,"")==script[i][1],"full text "+title)

# Play all 25 maps with only the actual swinging angle, normal cast input, and
# choices. No writes to the timer, score, targets, claw angle, or progress.
func campaign() -> void:
	game.new_game()
	game.select_stage(2)
	check(game.screen=="levels" and not a.active,"locked stage")
	game.select_stage(1)
	read_story()
	for i in 3: advance_key()
	for number in range(1,26):
		if number == 6:
			check(game.screen=="movement" and a.remaining==60,"first cross-chapter guide")
			advance_key()
		if game.screen!="play" or a.number!=number:
			check(false,"entry %d"%number)
			return
		var prior: Array = p.state.cards.duplicate()
		var last_delivery_frame := 0
		for frame in 6400:
			if game.screen=="cards":
				game.pick_card(0)
			if game.screen!="play": break
			if a.phase==a.Phase.SWING:
				var missing: Array = a.missing_targets()
				var kind := nearest_kind()
				if kind != "" and ((not missing.is_empty() and kind in missing) or (missing.is_empty() and a.score < a.level.goal)):
					if number % 2 == 1: advance_key()
					else: mouse_cast()
					last_delivery_frame = frame
				elif number >= 6 and not missing.is_empty() and frame-last_delivery_frame > 110:
					Input.action_press("move_right" if frame%190 < 95 else "move_left")
			a._physics_process(DT)
			Input.action_release("move_left")
			Input.action_release("move_right")
		check(game.screen=="victory" and a.remaining==0,"normal win %d"%number)
		if game.screen!="victory": return
		check(a.score>=a.level.goal and p.state.unlocked==mini(number+1,25),"score and unlock %d"%number)
		for id in prior: check(p.state.cards.has(id),"carry "+id)
		if number==5:
			check(a.collected.has("octopus") and is_inf(a.units[4].cooldown),"designated octopus delivered once")
		print("PASS ",a.level.id," score=",a.score," / ",a.level.goal," deliveries=",a.serial)
		game._process(0.2)
		advance_key()
		if number in [10,20,25]:
			var expected: Array = Profile.STORY_AFTER[number]
			for title in expected:
				check(game.screen == "story" and game.story_title == title,"chapter story "+title)
				if game.screen == "story": read_story()
	check(game.screen=="levels" and game.chapter==5 and p.state.cleared,"campaign completed")
	var saved_cards: Array = p.state.cards.duplicate()
	var saved_xp: int = p.state.xp
	close_game()
	load_game()
	game.continue_game()
	check(game.chapter==5 and p.state.cards==saved_cards and p.state.xp==saved_xp and p.state.movement_tip,"cold restart preserves chapter, cards, XP and guide")
	game.select_stage(6)
	check(game.screen=="play" and a.score==0 and a.remaining==60,"replay starts fresh")

func movement_and_goals() -> void:
	p.restart()
	p.state.story=true
	p.state.tutorial=true
	p.state.unlocked=6
	p.state.movement_tip=true
	game.enter_level(5)
	Input.action_press("move_right")
	a._physics_process(DT)
	check(a.origin.x==480,"1-5 fixed")
	a.score=a.level.goal
	a.remaining=DT
	a._physics_process(DT)
	check(game.screen=="levels" and "椰子章鱼" in game.level_notice.text and not "还差" in game.level_notice.text,"pass score but fail required species")
	game.enter_level(6)
	p.state.cards=[]
	for i in 80: a._physics_process(DT)
	check(a.origin.x==670,"right boundary")
	Input.action_release("move_right")
	Input.action_press("move_left")
	for i in 120: a._physics_process(DT)
	check(a.origin.x==290,"left boundary")
	Input.action_release("move_left")
	Input.action_press("move_right")
	a._physics_process(DT)
	var x: float = a.origin.x
	a.cast()
	a._physics_process(DT)
	check(a.origin.x==x and a.phase==a.Phase.EXTEND,"cast locks horizontal position")
	var locked := true
	while a.phase!=a.Phase.SWING:
		a._physics_process(DT)
		# Movement is still locked during every extend/retract interval. Any
		# residual frame time after the exact instant of docking may move KIRO.
		if a.phase!=a.Phase.SWING: locked = locked and a.origin.x==x
		if game.screen=="cards": game.pick_card(0)
		if not a.active: break
	check(locked and a.origin.x >= x and a.origin.x-x <= 250.0*DT + 0.001,"retraction locks horizontal position until actual dock")
	Input.action_release("move_right")
	var bindings := InputMap.action_get_events("move_left")
	check(bindings[0].physical_keycode==KEY_A and bindings[1].keycode==KEY_LEFT,"A and left arrow mapped")
	bindings = InputMap.action_get_events("move_right")
	check(bindings[0].physical_keycode==KEY_D and bindings[1].keycode==KEY_RIGHT,"D and right arrow mapped")
	game.enter_level(6)
	var jelly: Dictionary = a.units[0]
	var horse: Dictionary = a.units[3]
	a._physics_process(DT)
	check(is_equal_approx(jelly.x-jelly.spawn_x,a.level.jelly*DT) and is_equal_approx(horse.x-horse.spawn_x,a.level.horse*DT),"both moving speeds from level data")
	var jx: float=jelly.x
	game.pause_menu()
	a._physics_process(DT)
	check(jx==jelly.x,"pause stops movers")
	game.hud()
	var bounded := true
	var reversed := false
	for i in 150:
		var before: float = horse.x
		a._physics_process(DT)
		bounded = bounded and absf(horse.x-horse.spawn_x)<=36.001 and absf(jelly.x-jelly.spawn_x)<=36.001
		reversed = reversed or horse.x<before
	check(bounded and reversed,"movement endpoints")
	var eel: Dictionary=a.units[5]
	var head: Vector2=a.hit_center(eel)
	check(head.y<eel.y-35 and a.contact_distance(eel,a.origin.direction_to(head),530)!=INF,"eel head is catchable")
	var ray: Vector2=a.origin.direction_to(Vector2(eel.x,eel.y))
	a.reach=a.origin.distance_to(Vector2(eel.x,eel.y))-1
	check(a.contact_distance(eel,ray,a.reach+1)==INF,"eel buried base excluded")

func card_rules() -> void:
	game.new_game()
	game.enter_level(1)
	p.state.story=true
	p.state.tutorial=true
	game.hud()
	check(p.pool.size()==30,"30 distinct configurations")
	var all_valid := true
	var general_count := 0
	for i in 4000:
		var draw: Array=p.draw_offer()
		var unique := {}
		for id in draw:
			unique[id]=true
			if id.begins_with("G"): general_count+=1
		all_valid=all_valid and unique.size()==3 and not unique.has("S04")
	check(all_valid and general_count>1440 and general_count<1760,"eligibility, uniqueness and 40 percent replacement")
	p.state.cards=p.pool.keys()
	p.state.cards.erase("R06")
	p.state.cards.erase("G04")
	var last: Array=p.draw_offer()
	check(last.size()==2 and "R06" in last and "G04" in last,"exhausted pools")
	p.restart()
	p.start_entry(1)
	var xp_total := 0
	for i in range(1,31):
		var needed: int=p.threshold()
		xp_total+=needed
		p.deliver(p.state.entry,i,needed)
		if i<30:
			check(not p.state.pending.is_empty(),"offer before full "+str(i))
			p.choose(p.state.pending[0])
	check(xp_total==336 and p.state.level==31 and p.state.pending.is_empty() and p.state.cards.size()==29,"bank final upgrade before movement")
	p.complete(5)
	check(p.state.pending==["S04"],"deferred offer on 2-1 unlock")
	p.choose("S04")
	p.deliver(p.state.entry,31,4)
	check(p.state.xp==0 and p.state.cards.size()==30 and p.state.pending.is_empty(),"cap")
	p.state.cards=[]
	game.enter_level(6)
	check(a.speed_for(false,1)==500 and a.speed_for(false,2)==390 and a.speed_for(false,3)==300,"weight tiers")
	p.state.cards=["G02","P05"]
	check(a.delivery_points(a.species.octopus)==106,"percentage before flat points")
	p.state.cards=p.pool.keys()
	a.remaining=18
	a.streak=3
	a.heavy_streak=2
	a.catch_depth=400
	a.angle=40
	a.previous_kind="horse"
	check(is_equal_approx(a.speed_for(false,3),480) and is_equal_approx(a.speed_for(true,0),1312),"speed caps")
	check(is_equal_approx(a.jaw_at(430)*12,19.2),"jaw cap")
	check(a.delivery_points(a.species.octopus)==154,"conditional additive points")
	p.state.cards=["R01","R04"]
	check(is_equal_approx(a.jaw_at(349),1.15) and is_equal_approx(a.jaw_at(350),1.30),"depth threshold")
	game.show_buffs()
	check(game.screen=="buffs" and not a.active,"buff list pauses arena")

func card_description_layout() -> void:
	var ids: Array = game.cards.keys()
	for start in range(0, ids.size(), 3):
		var offer := ids.slice(start, start + 3)
		p.state.pending = offer
		game.show_cards("levels")
		await process_frame
		var labels := {}
		var buttons := []
		for child in game.stage.get_children():
			if child is Label: labels[child.text] = child
			if child is TextureButton: buttons.append(child)
		for i in offer.size():
			var card: Dictionary = game.cards[offer[i]]
			var effect: Label = labels.get(card.effect)
			var fits := false
			if effect != null and i < buttons.size():
				var height := (effect.get_line_count() - 1) * effect.get_theme_constant("line_spacing")
				for line in effect.get_line_count():
					height += effect.get_line_height(line)
				fits = height <= effect.size.y and effect.get_rect().end.y <= buttons[i].position.y
			check(fits, "complete description above choice button: " + card.title)
	p.state.pending = []

func boundary_events() -> void:
	p.restart()
	p.state.unlocked = 25
	p.state.level = Profile.MAX_LEVEL
	p.state.cards = p.pool.keys()
	game.enter_level(7)
	a.event_rng.seed = 412
	a.elapsed = 24.99
	a._physics_process(0.02)
	var appeared: bool = a.sp_index >= 0
	check(a.sp_rolled,"one SP roll at 25 s")
	game.enter_level(7)
	a.event_rng.seed = 412
	a.elapsed = 24.99
	a._physics_process(0.02)
	check((a.sp_index >= 0) == appeared,"entry seed repeats roll")
	# Exercise an actual successful seeded roll without relying on a platform RNG constant.
	for seed_value in 100:
		game.enter_level(7)
		a.event_rng.seed = seed_value
		a.elapsed = 24.99
		a._physics_process(0.01)
		if a.sp_index >= 0: break
	check(a.sp_index >= 0 and is_equal_approx(a.sp_left,8.0),"SP appears at specified origin for eight seconds")
	for i in a.sp_index: a.units[i].cooldown = INF
	a.angle = 0
	a.phase = a.Phase.EXTEND
	a.reach = 135
	a.sp_left = DT
	a._physics_process(DT)
	check(a.carried == a.sp_index and a.sp_left == 0,"SP hit at expiration takes priority")
	for i in 120: a._physics_process(DT)
	check(a.collected.has("sp") and a.serial==1 and is_inf(a.units[a.sp_index].cooldown),"SP delivered exactly once")
	game.enter_level(11)
	a.score = 207
	a._physics_process(DT)
	check(a.bonus_left == 6 and a.bonus_used,"3-1 threshold 207")
	var seconds: float = a.remaining
	var x: float = a.units[0].x
	check(is_equal_approx(a.speed_for(false,3),720.0),"reward speed after normal cap")
	game.pause_menu()
	a._physics_process(1)
	check(a.remaining==seconds and a.bonus_left==6,"menu freezes both clocks")
	game.hud()
	game.show_cards("play")
	a._physics_process(1)
	check(a.bonus_left==6,"choice freezes reward")
	game.hud()
	for frame in 360: a._physics_process(DT)
	check(is_equal_approx(a.remaining,seconds) and is_zero_approx(a.bonus_left) and a.units[0].x==x,"six independent seconds with fixed units")
	a._physics_process(DT)
	check(a.remaining<seconds and is_zero_approx(a.bonus_left),"reward never retriggers")
	game.enter_level(10)
	p.state.cards = []
	a.angle = 0
	for slot in a.units: slot.cooldown = INF
	var ordinary: Dictionary
	for slot in a.units:
		if slot.type=="eel" and not slot.once: ordinary=slot
	ordinary.cooldown = 0
	a.angle = rad_to_deg(atan2(ordinary.x-a.origin.x,a.hit_center(ordinary).y-a.origin.y))
	a.cast()
	for frame in 20: a._physics_process(0.10)
	check(a.collected.has("eel") and a.missing_targets().is_empty(),"10 FPS sweep, ordinary eel counts")
	p.restart()
	p.state.unlocked = 25
	for order in [["fish","jelly","star"],["star","fish","jelly"]]:
		game.enter_level(25)
		for kind in order:
			check(kind in a.missing_targets(),"final required "+kind)
			a.collected[kind] = true
		check(a.missing_targets().is_empty(),"all final targets in either order")

func story_recovery() -> void:
	for milestone in [10,20,25]:
		p.restart()
		p.state.unlocked = milestone
		p.state.pending = ["P01"]
		p.state.level = 2
		p.complete(milestone)
		close_game()
		load_game()
		game.continue_game()
		for title in Profile.STORY_AFTER[milestone]:
			check(game.screen == "story" and game.story_title == title,"cold pending "+title)
			game.end_story()
		check(game.screen == ("levels" if milestone==25 else "cards") and p.state.pending==["P01"],"story before saved offer")
		p.complete(milestone)
		check(p.state.story_queue.is_empty(),"replayed chapter has no movie")
	var old_file := temp+"-legacy.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("progress","state",{"version":0,"unlocked":8,"cards":["P01","retired","P01"]})
	cfg.save(old_file)
	var legacy = Profile.new(old_file)
	check(legacy.state.unlocked==10 and legacy.state.level==2 and legacy.state.cards==["P01"],"four-slot migration")
	DirAccess.remove_absolute(old_file)

func old_save_and_settings() -> void:
	var prior := ConfigFile.new()
	prior.set_value("progress","state",{"version":1,"story":true,"tutorial":true,"unlocked":2,"cards":["P01"],"level":3,"xp":2,"pending":["S01","R01"],"entry":11,"last_delivery":3})
	prior.save(temp+"-old.cfg")
	var old = Profile.new(temp+"-old.cfg")
	check(old.state.destination==2 and old.state.cards==["P01"] and old.state.pending==["S01","R01"],"M1 migration preserves pending choices")
	old.choose("S01")
	old=Profile.new(temp+"-old.cfg")
	check(old.state.version==3 and old.state.cards==["P01","S01"] and old.state.xp==2,"M1 migration persisted")
	game.show_settings()
	game.set_audio("音乐",false)
	game.set_audio("音效",true)
	check(not game.ambience.playing and game.sound,"independent sound settings")
	close_game()
	load_game()
	check(not game.music and game.sound,"settings restored")
	DirAccess.remove_absolute(temp+"-old.cfg")

func run() -> void:
	load_game()
	game.sound=false
	campaign()
	movement_and_goals()
	card_rules()
	await card_description_layout()
	boundary_events()
	story_recovery()
	old_save_and_settings()
	close_game()
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	for suffix in [".cfg","-settings.cfg"]: DirAccess.remove_absolute(temp+suffix)
	print("Campaign: %d checks, %d failures" % [checks,errors])
	quit(1 if errors else 0)
