extends SceneTree

# Full-duration, accelerated simulation. This exercises all maps for three
# campaigns' worth of gameplay; repeated arena reuse and automatic casts are
# not a substitute for real-time GUI/GPU profiling or a human playthrough.
const Arena = preload("res://scripts/arena.gd")
const Profile = preload("res://scripts/profile.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var path := OS.get_temp_dir().path_join("kiro-core-soak-%d.cfg" % OS.get_process_id())
	var p := Profile.new(path)
	var a := Arena.new()
	root.add_child(a)
	a.set_physics_process(false)
	p.state.level = Profile.MAX_LEVEL
	p.state.cards = p.pool.keys()
	p.state.unlocked = 25
	var ticks := 0
	var deliveries := 0
	var checks := 0
	var failures := 0
	var start := Time.get_ticks_usec()
	var previous_deliveries := -1
	var previous_ticks := -1
	for cycle in 3:
		p.rng.seed = 20261202
		var cycle_ticks := 0
		var cycle_deliveries := 0
		for level in range(1,26):
			a.begin(p,level)
			a.active = true
			# A hard bound prevents a broken phase/clock from hanging CI.
			for frame in ceili((float(a.level.seconds)+6.0)*60.0)+3:
				if not a.active: break
				if a.phase == Arena.Phase.SWING: a.cast()
				a._physics_process(1.0/60.0)
				cycle_ticks += 1
			cycle_deliveries += a.serial
			checks += 1
			if a.active or a.remaining != 0.0:
				failures += 1
				printerr("FAIL: cycle %d stage %d stopped before timeout" % [cycle+1,level])
		if cycle > 0:
			checks += 1
			if cycle_ticks != previous_ticks or cycle_deliveries != previous_deliveries:
				failures += 1
				printerr("FAIL: identical fixed-seed campaign soak diverged")
		previous_ticks = cycle_ticks
		previous_deliveries = cycle_deliveries
		ticks += cycle_ticks
		deliveries += cycle_deliveries
		# MEMORY_STATIC is observable in the editor/debug engine; release
		# templates may not report it. Report the raw monitor, never imply a
		# measured memory guarantee when the counter is unavailable.
		print("Cycle %d: ticks=%d deliveries=%d static_memory_bytes=%s" % [cycle+1,ticks,deliveries,str(Performance.get_monitor(Performance.MEMORY_STATIC))])
	print("Soak elapsed wall ms=%.3f" % (float(Time.get_ticks_usec()-start)/1000.0))
	a.free()
	DirAccess.remove_absolute(path)
	print("Soak: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
