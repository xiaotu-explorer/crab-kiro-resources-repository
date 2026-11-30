extends Node2D

const Arena = preload("res://scripts/arena.gd")
const Profile = preload("res://scripts/profile.gd")
const Catalog = preload("res://scripts/catalog.gd")
const INK := Color("#604916")
const CREAM := Color("#fff8e8")
const GOLD := Color("#d89214")
const WHITE := Color.WHITE

var profile
var arena = Arena.new()
var stage := Control.new()
var art: Dictionary = Catalog.read_json("art")
var cards: Dictionary = Catalog.read_json("cards")
var story: Array = Catalog.read_json("prologue")
var guide: Array = Catalog.read_json("tutorial")
var screen := ""
var chapter := 1
var selected := 1
var requirement: Label
var page := 0
var story_text: Label
var story_chars := 0.0
var skip_hold := 0.0
var failure_time := 0.0
var level_marker: Label
var level_notice: Label
var score_text: Label
var time_text: Label
var xp_text: Label
var xp_fill: TextureRect
var return_after_cards := ""
var pressed_guard := false
var victory_age := 0.0
var audio := AudioStreamPlayer.new()
var reel := AudioStreamPlayer.new()
var cue := AudioStreamPlayer.new()
var settings := ConfigFile.new()
var sound := true
var music := true
var ambience := AudioStreamPlayer.new()
var settings_path := "user://settings.cfg"
const TYPE_NAMES := {"speed":"速度","power":"力量","range":"范围","general":"通用"}

func _ready() -> void:
	if profile == null:
		profile = Profile.new()
	add_child(arena)
	add_child(stage)
	for player in [audio,reel,cue,ambience]:
		add_child(player)
	stage.size = Vector2(960,540)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings.load(settings_path)
	music = settings.get_value("audio","music",true)
	ambience.stream = preload("res://assets/aquarium.wav")
	ambience.finished.connect(func():
		if music: ambience.play())
	if music: ambience.play()
	sound = settings.get_value("audio","sound",true)
	arena.caught.connect(func(): play_sound("002",reel))
	reel.finished.connect(func():
		if screen == "play" and arena.carried >= 0: reel.play())
	arena.delivered.connect(func(_kind,_serial):
		reel.stop()
		if screen == "play": refresh_xp()
		play_sound("003"))
	arena.needs_card.connect(func():
		play_sound("005",cue)
		show_cards("play"))
	arena.finished.connect(finish_round)
	home()

func _exit_tree() -> void:
	for player in [audio,reel,cue,ambience]:
		if is_instance_valid(player): player.stop()

func reset_view(id: String, field := false) -> void:
	screen = id
	arena.visible = field
	arena.active = id == "play"
	reel.stream_paused = field and id != "play"
	if not field or id == "victory":
		reel.stop()
	for n in stage.get_children():
		stage.remove_child(n)
		n.queue_free()

func play_sound(id: String, player: AudioStreamPlayer = null) -> void:
	if not sound: return
	if player == null: player = audio
	player.stream = load("res://assets/"+id+".wav")
	player.play()

func original_rect(id: String) -> Rect2:
	var a: Array = art[id].rect
	return Rect2(a[0],a[1],a[2],a[3])

func place(c: Control, rect: Rect2) -> void:
	stage.add_child(c)
	c.position = rect.position
	c.size = rect.size

func picture(id: String, rect := Rect2()) -> TextureRect:
	if rect == Rect2(): rect = original_rect(id)
	var obj := TextureRect.new()
	obj.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	obj.texture = Catalog.image(id)
	obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(obj,rect)
	return obj

func words(value: String, rect: Rect2, font_size := 17, color := INK, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.clip_text = true
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",color)
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(label,rect)
	label.text = value
	return label

func sea_words(value: String, rect: Rect2, size_px := 18) -> Label:
	var label := words(value,rect,size_px,WHITE)
	label.add_theme_constant_override("outline_size",4)
	label.add_theme_color_override("font_outline_color",Color("#176585"))
	return label

func action_button(button: BaseButton, rect: Rect2, callback: Callable, disabled: bool) -> void:
	button.disabled = disabled
	button.mouse_default_cursor_shape = Control.CURSOR_ARROW if disabled else Control.CURSOR_POINTING_HAND
	button.pressed.connect(func():
		play_sound("001")
		callback.call())
	place(button,rect)

func image_button(id: String, callback: Callable, rect := Rect2(), disabled := false) -> TextureButton:
	if rect == Rect2(): rect = original_rect(id)
	var b := TextureButton.new()
	b.texture_normal = Catalog.image(id)
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.modulate = Color(0.67,0.67,0.67,0.65) if disabled else WHITE
	b.mouse_entered.connect(func():
		if not b.disabled: b.modulate = Color(1.12,1.12,1.04))
	b.mouse_exited.connect(func():
		if not b.disabled: b.modulate = WHITE)
	action_button(b,rect,callback,disabled)
	return b

func button(title: String,rect: Rect2,callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.add_theme_font_size_override("font_size",16)
	for state in ["normal","hover","pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#f9c75d") if state == "normal" else Color("#ffe099")
		style.set_corner_radius_all(10)
		b.add_theme_stylebox_override(state,style)
		b.add_theme_color_override("font_color" if state == "normal" else "font_"+state+"_color",INK)
	action_button(b,rect,callback,false)
	return b

func window(title: String, rect := Rect2(265,137,430,265)) -> void:
	for item in stage.get_children():
		if item is BaseButton:
			item.focus_mode = Control.FOCUS_NONE
	var dim := ColorRect.new()
	dim.color = Color(0.03,0.15,0.23,0.51)
	place(dim,Rect2(0,0,960,540))
	picture("panel",rect)
	words(title,Rect2(rect.position+Vector2(18,19),Vector2(rect.size.x-36,45)),25)

func home() -> void:
	reset_view("home")
	for id in ["home_bg","home_eel","home_octopus","home_jelly","home_horse","home_kiro","logo"]: picture(id)
	image_button("new",func():
		if profile.exists: confirmation("new")
		else: new_game())
	image_button("continue",continue_game,Rect2(),not profile.exists)
	image_button("settings",show_settings)
	image_button("staff",show_staff)
	image_button("exit",func(): confirmation("exit_home"))

func new_game() -> void:
	profile.restart()
	chapter = 1
	levels()

func continue_game() -> void:
	chapter = 2 if profile.state.destination >= 6 else 1
	if not profile.state.pending.is_empty(): show_cards("levels")
	else: levels()

func show_settings() -> void:
	home()
	screen = "settings"
	window("声音设置")
	audio_choice("音乐",music,218)
	audio_choice("音效",sound,270)
	button("返回",Rect2(411,335,138,40),home)
	close_button(home)

func audio_choice(title: String, enabled: bool, y: int) -> void:
	words(title,Rect2(320,y,80,39),18)
	for i in 2:
		var value := i == 0
		var label := "开" if value else "关"
		button(("● " if enabled==value else "")+label,Rect2(415+i*110,y,90,38),set_audio.bind(title,value))

func set_audio(title: String, value: bool) -> void:
	if title == "音乐":
		music = value
		if music and not ambience.playing: ambience.play()
		elif not music: ambience.stop()
	else:
		sound = value
		if sound: play_sound("001")
		else:
			for player in [audio,reel,cue]: player.stop()
	settings.set_value("audio","music",music)
	settings.set_value("audio","sound",sound)
	settings.save(settings_path)
	show_settings()

func close_button(callback: Callable, rect := Rect2(663,145,28,28)) -> void:
	image_button("close",callback,rect)

func show_staff() -> void:
	home()
	screen = "staff"
	window("制作人员")
	words("策划　张宸\n美术　维斯、张宸\n程序　曹培文、卢卓然\n音乐　乌鸦Producer",Rect2(295,205,370,116))
	button("返回",Rect2(411,335,138,39),home)
	close_button(home)

func confirmation(kind: String) -> void:
	if kind == "new" or kind == "exit_home": home()
	else: hud("paused")
	screen = "confirm_"+kind
	var messages := {"new":["开始新游戏？","现有的读档、等级和卡牌将被覆盖。"],
		"exit_home":["退出游戏？","已保存的进度可在下次继续。"],
		"leave":["回到主界面？","本局积分和倒计时将清空，等级与卡牌会保留。"],
		"quit":["退出游戏？","本局积分和倒计时将清空，等级与卡牌会保留。"]}
	window(messages[kind][0])
	words(messages[kind][1],Rect2(305,218,350,68))
	button("取消",Rect2(323,318,135,42),func(): back_from_confirm()).grab_focus()
	button("确定",Rect2(502,318,135,42),confirm_action.bind(kind))
	close_button(back_from_confirm)

func confirm_action(kind: String) -> void:
	match kind:
		"new": new_game()
		"leave": home()
		_: get_tree().quit()

func back_from_confirm() -> void:
	if screen in ["confirm_leave","confirm_quit"]: pause_menu()
	else: home()

func levels(message := "", failure := false) -> void:
	reset_view("levels")
	picture("sea")
	image_button("back",home)
	sea_words("第一章" if chapter==1 else "第二章",Rect2(315,104,330,60),36)
	image_button("prev_chapter",switch_chapter.bind(1),Rect2(135,225,22,45),chapter==1)
	image_button("next_chapter",switch_chapter.bind(2),Rect2(807,225,22,45),chapter==2)
	level_marker = null
	for i in range(1,6):
		var number := (chapter-1)*5+i
		var rect := original_rect("level"+str(i))
		var level_name: String = arena.levels[number-1].name if number<=arena.levels.size() else "后续关卡"
		image_button("level"+str(i),select_stage.bind(number),rect)
		if number > profile.state.unlocked: picture("lock",rect.grow(-4))
		if failure and selected == number:
			level_marker = sea_words("▼",Rect2(rect.position+Vector2(0,-39),Vector2(rect.size.x,35)),22)
		sea_words(level_name,Rect2(rect.position+Vector2(-22,72),Vector2(108,32)),15)
	level_notice = sea_words(message,Rect2(115,370,730,68),19)
	failure_time = 4.0 if message != "" else 0.0

func switch_chapter(value: int) -> void:
	chapter = value
	levels()

func select_stage(number: int) -> void:
	if number > arena.levels.size(): levels("本次试玩开放至 2-1「侧门通道」。")
	elif number > profile.state.unlocked: levels("请先完成前一关。")
	else: enter_level(number)

func enter_level(number := 1) -> void:
	if number < 1 or number > mini(profile.state.unlocked,arena.levels.size()): return
	selected = number
	chapter = 2 if number >= 6 else 1
	if not profile.state.pending.is_empty():
		show_cards("enter")
		return
	arena.begin(profile,number)
	page = 0
	if number==1 and not profile.state.story:
		skip_hold = 0
		story_page()
	elif number==6 and not profile.state.movement_tip:
		hud("movement")
		window("平台横移")
		words("按 A / D 或左右方向键沿平台移动。瞄准时可以走位，出钳后站位锁定，直到蟹钳收回。",Rect2(304,207,352,102),18)
		words("空格或点击开始",Rect2(304,323,352,40))
	elif number==1: begin_guide()
	else: hud()

func story_page() -> void:
	reset_view("story")
	picture("story_bg")
	var who: String = story[page][0]
	var right := {"海象社长":"walrus","斑点花园鳗":"eel","公子小丑鱼":"fish"}.get(who,"walrus") as String
	var kiro := picture("kiro",Rect2(176,117,245,263))
	var partner := picture(right,Rect2(538,86,238,290))
	partner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if who != "蟹kiro": kiro.modulate = Color("#c2cdce")
	else: partner.modulate = Color("#c2cdce")
	picture("dialogue",Rect2(84,304,792,185))
	words("序章　全员下班",Rect2(42,22,260,40),22,INK,HORIZONTAL_ALIGNMENT_LEFT)
	words("按住 Ctrl 跳过",Rect2(736,26,181,35),15)
	words(who if not who.begins_with("旁白") else "",Rect2(141,322,675,30),18,INK,HORIZONTAL_ALIGNMENT_LEFT)
	story_text = words(story[page][1],Rect2(141,357,672,83),17,INK,HORIZONTAL_ALIGNMENT_LEFT)
	story_text.visible_characters = 0
	story_chars = 0
	words("空格 / 点击继续　›",Rect2(617,446,180,25),13)

func end_story() -> void:
	profile.state.story = true
	profile.save()
	begin_guide()

func begin_guide() -> void:
	page = 0
	if profile.state.tutorial: hud()
	else: guide_page()

func guide_page() -> void:
	hud("guide")
	window(guide[page][0])
	words(guide[page][1],Rect2(305,213,350,86),19)
	words("%d / 3　·　空格或点击%s" % [page+1,"开始" if page==2 else "继续"],Rect2(300,328,360,38),16)

func hud(mode := "play") -> void:
	reset_view(mode,true)
	for id in ["time_tag","score_tag","goal_tag","xp_bg"]: picture(id)
	xp_fill = picture("xp_fill")
	xp_fill.stretch_mode = TextureRect.STRETCH_SCALE
	xp_text = sea_words("",Rect2(400,4,210,22),13)
	refresh_xp()
	time_text = sea_words("",Rect2(132,31,78,35),22)
	score_text = sea_words("",Rect2(132,79,78,35),22)
	sea_words(str(int(arena.level.goal)),Rect2(132,126,78,35),22)
	image_button("menu",pause_menu)
	image_button("buffs",show_buffs)
	sea_words(arena.level.id+"　"+arena.level.name,Rect2(22,4,204,24),15)
	requirement = null
	if arena.level.required != "":
		requirement = sea_words("",Rect2(26,171,200,37),16)
	refresh_numbers()

func refresh_xp() -> void:
	var r := original_rect("xp_fill")
	var fraction: float = 1.0 if profile.state.level == Profile.MAX_LEVEL else float(profile.state.xp)/profile.threshold()
	# The progress strip has uniform color. Region crop keeps the end cap undistorted.
	var strip := AtlasTexture.new()
	strip.atlas = Catalog.image("xp_fill")
	strip.region = Rect2(0,0,maxf(1,strip.atlas.get_width()*fraction),strip.atlas.get_height())
	xp_fill.texture = strip
	xp_fill.size.x = maxf(1,r.size.x * fraction)
	xp_fill.visible = fraction > 0
	xp_text.text = "Lv.%d　%s" % [profile.state.level,("已满级" if profile.state.level==Profile.MAX_LEVEL else "%d / %d" % [profile.state.xp,profile.threshold()])]

func refresh_numbers() -> void:
	time_text.text = "%d s" % ceili(arena.remaining)
	score_text.text = str(arena.score)
	if is_instance_valid(requirement):
		var caught: bool = arena.collected.has(arena.level.required)
		requirement.text = ("已带回　" if caught else "需带回　")+arena.species[arena.level.required].name

func pause_menu() -> void:
	hud("paused")
	window("已暂停")
	button("继续抓捕",Rect2(371,218,218,40),func(): hud())
	button("回到主界面",Rect2(371,268,218,40),func(): confirmation("leave"))
	button("退出游戏",Rect2(371,318,218,40),func(): confirmation("quit"))
	close_button(func(): hud())

func show_buffs() -> void:
	hud("buffs")
	window("已获得加成　%d / 30" % profile.state.cards.size(),Rect2(190,60,580,428))
	var summary := "当前出钳 %d　·　轻 / 中 / 重回收 %d / %d / %d px/s　·　钳口 %.1f px" % [
		roundi(arena.speed_for(true,0)),roundi(arena.speed_for(false,1)),roundi(arena.speed_for(false,2)),
		roundi(arena.speed_for(false,3)),12.0*arena.jaw_scale()]
	words(summary,Rect2(208,116,542,34),13)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	place(scroll,Rect2(222,157,517,250))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",9)
	scroll.add_child(list)
	if profile.state.cards.is_empty():
		var empty := Label.new()
		empty.text = "升级后可选择加成"
		empty.add_theme_color_override("font_color",INK)
		list.add_child(empty)
	for id in profile.state.cards:
		var card: Dictionary = cards[id]
		var row := Label.new()
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.text = "【%s】%s　·　%s\n%s" % [TYPE_NAMES[card.type],card.title,card.condition,card.effect]
		row.add_theme_font_size_override("font_size",16)
		row.add_theme_color_override("font_color",INK)
		list.add_child(row)
	button("继续抓捕",Rect2(402,427,156,38),func(): hud())
	close_button(func(): hud(),Rect2(729,72,28,28))

func show_cards(destination: String) -> void:
	return_after_cards = destination
	if destination == "play":
		hud("cards")
		for control in stage.get_children():
			if control is BaseButton: control.focus_mode = Control.FOCUS_NONE
	else:
		reset_view("cards")
		picture("sea")
	var dim := ColorRect.new()
	dim.color = Color(0.04,0.20,0.28,0.54)
	place(dim,Rect2(0,0,960,540))
	play_sound("004")
	sea_words("升级！选择一项永久加成",Rect2(200,37,560,60),28)
	var count: int = profile.state.pending.size()
	for i in count:
		var id: String = profile.state.pending[i]
		var card: Dictionary = cards[id]
		var center_x := 480.0 + (i - (count - 1) / 2.0) * 260.0
		picture("card", Rect2(center_x - 118, 140, 236, 286))
		picture("card_title", Rect2(center_x - 51, 108, 102, 54))
		if card.type == "general": words("通用", Rect2(center_x - 49, 167, 98, 48), 24, GOLD)
		else: picture(card.type, Rect2(center_x - 24, 167, 48, 48))
		words(card.title, Rect2(center_x - 104, 219, 208, 38), 21)
		var effect := words(card.effect, Rect2(center_x - 102, 260, 204, 104), 16)
		effect.clip_text = false
		image_button("choose", func(): pick_card(i), Rect2(center_x - 40, 372, 80, 34))
		sea_words("按 %d" % (i + 1), Rect2(center_x - 118, 433, 236, 30), 15)

func pick_card(i: int) -> void:
	if i < 0 or i >= profile.state.pending.size(): return
	profile.choose(profile.state.pending[i])
	if not profile.state.pending.is_empty():
		show_cards(return_after_cards)
		return
	match return_after_cards:
		"play": hud()
		"enter": enter_level(selected)
		_: levels()

func finish_round(success: bool) -> void:
	reel.stop()
	if success:
		profile.complete(selected)
		hud("victory")
		victory_age = 0
		window(arena.level.name+"　通关！")
		words("%d 分" % arena.score,Rect2(310,216,340,70),34)
		var next_label: String = "进入 "+arena.levels[selected].id+" "+arena.levels[selected].name if selected < arena.levels.size() else "本次试玩已完成，返回选关"
		words(next_label+"\n空格或点击继续",Rect2(303,296,354,77),18)
		play_sound("006")
	else:
		var missing := PackedStringArray()
		if arena.score < arena.level.goal: missing.append("还差 %d 分" % (arena.level.goal-arena.score))
		if arena.level.required != "" and not arena.collected.has(arena.level.required):
			missing.append("还需带回"+arena.species[arena.level.required].name)
		levels("本关未完成，"+"，".join(missing)+"。点击高亮关卡重玩。",true)
		play_sound("007")

func advance() -> void:
	match screen:
		"story":
			if story_text.visible_characters < story_text.text.length():
				story_chars = story_text.text.length()
				story_text.visible_characters = int(story_chars)
			elif page+1 < story.size():
				page += 1
				story_page()
			else: end_story()
		"guide":
			if page < 2:
				page += 1
				guide_page()
			else:
				profile.state.tutorial = true
				profile.save()
				hud()
		"movement":
			profile.state.movement_tip = true
			profile.save()
			hud()
		"victory":
			if victory_age < 0.18: return
			if selected < arena.levels.size(): enter_level(selected+1)
			else: levels()

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var mouse := event as InputEventMouseButton
	if key != null and key.echo: return
	var advance_key := key != null and key.keycode == KEY_SPACE
	var click := mouse != null and mouse.button_index == MOUSE_BUTTON_LEFT
	if (advance_key or click) and not event.is_pressed():
		pressed_guard = false
		return
	if not event.is_pressed(): return
	if (advance_key or click) and pressed_guard:
		get_viewport().set_input_as_handled()
		return
	if (advance_key or click) and screen in ["story","guide","movement","victory"]:
		pressed_guard = true
		advance()
	elif key != null and screen=="cards" and key.keycode in [KEY_1,KEY_2,KEY_3]:
		pick_card(key.keycode-KEY_1)
	elif key != null and key.keycode==KEY_ESCAPE:
		match screen:
			"play": pause_menu()
			"paused","buffs": hud()
			"settings","staff","levels": home()
			"home": confirmation("exit_home")
			_:
				if screen.begins_with("confirm_"): back_from_confirm()
	elif advance_key and screen=="play": arena.cast()
	else: return
	get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if screen=="play" and event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		if event.position.y >= 140:
			arena.cast()
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	match screen:
		"play": refresh_numbers()
		"victory": victory_age += delta
		"levels":
			if failure_time > 0:
				failure_time -= delta
				if failure_time <= 0:
					level_notice.text = ""
					if is_instance_valid(level_marker): level_marker.hide()
		"story":
			story_chars += delta*52
			story_text.visible_characters = mini(story_text.text.length(),int(story_chars))
			skip_hold = skip_hold+delta if Input.is_key_pressed(KEY_CTRL) else 0.0
			if skip_hold >= 0.6: end_story()
