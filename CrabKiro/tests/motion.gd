extends SceneTree

const Arena = preload("res://scripts/arena.gd")
const Profile = preload("res://scripts/profile.gd")

var runs: int = 0
var failed: int = 0
var a
var p
var hit: Dictionary
var dock: Dictionary

func _initialize() -> void:
	call_deferred("run")

func verify(ok: bool, text: String) -> void:
	runs += 1
	if not ok:
		failed += 1
		printerr("FAIL: " + text)

func slot(kind: String, x: float, y: float, travel: float = 0.0, spawn: float = -1.0) -> Dictionary:
	return {"id":1,"type":kind,"x":x,"y":y,"travel":travel,"spawn_x":x if spawn < 0 else spawn,"once":true,"cooldown":0.0}

func hit_event() -> void:
	hit = {"time":a.motion_time,"x":a.units[a.carried].x,"travel":a.units[a.carried].travel,"jaw":a.locked_jaw,"reach":a.reach}

func dock_event(_kind: String, _serial: int) -> void:
	dock = {"time":a.motion_time,"score":a.score,"clock":a.remaining}

func play(target: Dictionary, dt: float, cards: Array = []) -> Dictionary:
	p.restart()
	p.state.cards = cards
	a.begin(p,6)
	a.units = [target.duplicate(true)]
	a.active = true
	a.cast()
	hit = {}
	dock = {}
	for _i in 300:
		a._physics_process(dt)
		if not dock.is_empty(): break
	verify(not hit.is_empty() and not dock.is_empty(),"real cast + hit + dock dt %.8f %s" % [dt,target.type])
	return {"hit":hit.duplicate(),"dock":dock.duplicate()}

func run() -> void:
	var path := OS.get_temp_dir().path_join("kiro-core-extra-%d.cfg" % OS.get_process_id())
	p = Profile.new(path)
	a = Arena.new()
	root.add_child(a)
	a.set_physics_process(false)
	a.caught.connect(hit_event)
	a.delivered.connect(dock_event)
	for case in [
		{"name":"stationary fish","slot":slot("fish",480.0,300.0)},
		{"name":"horse approaching right turn","slot":slot("horse",476.0,300.0,35.0,441.0)},
		{"name":"jelly approaching left turn","slot":slot("jelly",478.0,300.0,107.0,513.0)},
		{"name":"GRAZE R04 at 350","slot":slot("fish",511.0,350.0),"cards":["R04"]},
		{"name":"GRAZE R07 at 425","slot":slot("fish",511.0,425.0),"cards":["R07"]},
		{"name":"zero-time dock","slot":slot("fish",480.0,140.0)}
	]:
		var ref := play(case.slot,1.0/120.0,case.get("cards",[]))
		print(case.name," reference: ",ref)
		for dt in [1.0/60.0,1.0/15.0]:
			var actual := play(case.slot,dt,case.get("cards",[]))
			var e := 0.00005
			verify(absf(actual.hit.time-ref.hit.time)<e and absf(actual.dock.time-ref.dock.time)<e and absf(actual.hit.x-ref.hit.x)<0.001,case.name + " same hit, x and dock across dt " + str(dt))
			verify(actual.hit.jaw == ref.hit.jaw and actual.dock.score == ref.dock.score,case.name+" same jaw and score")
			print(" dt=",dt," hit/dock=",actual.hit.time,"/",actual.dock.time," x=",actual.hit.x)
		if case.name.begins_with("GRAZE"):
			verify(is_equal_approx(ref.hit.jaw,1.15),case.name+" resized jaw at contact")
		if case.name == "stationary fish":
			verify(absf(ref.hit.time-130.0/820.0)<0.00005,"analytic stationary time")
		if case.slot.type in ["horse","jelly"]:
			verify(absf(ref.hit.x-(case.slot.spawn_x+36.0-absf(fposmod(ref.hit.travel+36.0,144.0)-72.0)))<0.001,case.name+" path position exactly at hit")
	p.restart()
	a.begin(p,6)
	a.units.clear()
	a.active=true
	a._physics_process(20.0)
	var wide_angle: float = a.angle
	var wide_sweep: float = a.sweep
	a.begin(p,6)
	a.units.clear()
	a.active=true
	for _i in 1200: a._physics_process(1.0/60.0)
	verify(is_equal_approx(a.angle,wide_angle) and a.sweep==wide_sweep,"multi-bounce swing")
	print("Motion: %d checks, %d failures" % [runs,failed])
	a.free()
	DirAccess.remove_absolute(path)
	quit(1 if failed else 0)
