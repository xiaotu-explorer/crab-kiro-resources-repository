extends RefCounted

const Catalog = preload("res://scripts/catalog.gd")
const MAX_LEVEL := 31
const LAST_STAGE := 25
const SAVE_VERSION := 3
const STORY_AFTER := {10:["排查真凶"],20:["撕开真相"],25:["掀翻水族馆","真正的下班"]}
var pool: Dictionary = Catalog.read_json("cards")
var rng := RandomNumberGenerator.new()
var path: String
var state: Dictionary
var exists := false

func _init(save_path := "user://progress.cfg") -> void:
	path = save_path
	state = defaults()
	# A complete primary file takes precedence over an interrupted temporary write.
	var stored: Variant = read_progress(path)
	var recovered := false
	# Never replace a readable future/unknown version with a stale temporary file.
	if stored is Dictionary and not supported_version(stored):
		return
	if stored == null or not stored.has("unlocked"):
		stored = read_progress(path + ".tmp")
		recovered = true
	if not stored is Dictionary or not stored.has("unlocked") or not supported_version(stored):
		return
	var version: int = safe_int(stored.get("version",0), -1)
	if recovered and FileAccess.file_exists(path) and not preserve_unreadable_primary():
		return
	state.merge(stored, true)
	# Validate before using legacy indices or passing card/story IDs to the UI.
	state.unlocked = safe_int(state.unlocked, 1)
	state.cards = known_ids(state.cards, pool.keys())
	state.read_stories = known_ids(state.read_stories, story_ids())
	if version == 0:
		# The four-slot prototype used a linear, one-based level number.
		var old := clampi(state.unlocked,1,21)
		var slot := (old-1)%4+1
		state.unlocked = mini(LAST_STAGE, floori((old-1)/4.0)*5 + (5 if slot==4 else slot))
		state.cleared = old == 21
		state.level = state.cards.size()+1
		state.pending = []
		for milestone in STORY_AFTER:
			if milestone < state.unlocked or state.cleared:
				for title in STORY_AFTER[milestone]:
					if not state.read_stories.has(title):
						state.read_stories.append(title)
	if version <= 1:
		state.destination = state.unlocked
	normalize_progress()
	exists = true
	if version < SAVE_VERSION or recovered or state != stored:
		save()

func read_progress(file: String) -> Variant:
	if not FileAccess.file_exists(file):
		return null
	var cfg := ConfigFile.new()
	if cfg.load(file) != OK:
		return null
	var saved: Variant = cfg.get_value("progress", "state", null)
	return saved if saved is Dictionary else null

func supported_version(saved: Dictionary) -> bool:
	var value: Variant = saved.get("version", 0)
	var version := safe_int(value, -1)
	return (value is int or value is float) and value == version and version >= 0 and version <= SAVE_VERSION

func preserve_unreadable_primary() -> bool:
	var backup := path + ".unreadable"
	var suffix := 1
	while FileAccess.file_exists(backup):
		backup = path + ".unreadable-" + str(suffix)
		suffix += 1
	if DirAccess.copy_absolute(path, backup) == OK:
		return true
	push_warning("暂未恢复临时进度：无法备份原存档。")
	return false

func has_stored_progress() -> bool:
	# New game must confirm overwriting even a save this version cannot read.
	return exists or FileAccess.file_exists(path) or FileAccess.file_exists(path + ".tmp")

func safe_int(value: Variant, fallback: int) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(value)
	return fallback

func known_ids(value: Variant, allowed: Array) -> Array:
	var result := []
	if value is Array or value is PackedStringArray:
		for id in value:
			if id is String and allowed.has(id) and not result.has(id):
				result.append(id)
	return result

func story_ids() -> Array:
	var result := []
	for titles in STORY_AFTER.values():
		result.append_array(titles)
	return result

func normalize_progress() -> void:
	state.version = SAVE_VERSION
	for flag in ["cleared","story","tutorial","movement_tip"]:
		if not state[flag] is bool:
			state[flag] = false
	state.unlocked = LAST_STAGE if state.cleared else clampi(state.unlocked, 1, LAST_STAGE)
	state.destination = clampi(safe_int(state.destination, state.unlocked), 1, state.unlocked)
	state.entry = maxi(0, safe_int(state.entry, 0))
	state.last_delivery = maxi(0, safe_int(state.last_delivery, 0)) if state.entry > 0 else 0
	state.entry_seed = maxi(0, safe_int(state.entry_seed, 0))
	state.xp = maxi(0, safe_int(state.xp, 0))
	state.internship_deliveries = posmod(safe_int(state.internship_deliveries, 0), 4) if state.cards.has("G03") else 0
	state.story_queue = known_ids(state.story_queue, story_ids().filter(
		func(title): return not state.read_stories.has(title)))
	# Preserve the exact candidate list and order for a valid saved offer.
	var pending := known_ids(state.pending, pool.keys())
	state.pending = pending.filter(func(id): return is_eligible(id)).slice(0, 3)
	var claimed_level: int = state.cards.size() + 1
	state.level = clampi(safe_int(state.level, claimed_level), claimed_level, mini(MAX_LEVEL, claimed_level + 1))
	# An unclaimed offer is evidence of one unlocked level even in an older save.
	if not state.pending.is_empty() and state.level == claimed_level:
		state.level = mini(MAX_LEVEL, claimed_level + 1)
	update_offer()

func defaults() -> Dictionary:
	return {"version":SAVE_VERSION,"cleared":false,"read_stories":[],"story_queue":[],"story":false,"tutorial":false,"movement_tip":false,"unlocked":1,
		"destination":1,"level":1,"xp":0,"cards":[],"pending":[],"entry":0,"last_delivery":0,
		"entry_seed":0,"internship_deliveries":0}

func restart() -> void:
	state = defaults()
	save()

func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "state", state)
	var temp := path + ".tmp"
	if cfg.save(temp) == OK and DirAccess.rename_absolute(temp, path) == OK:
		exists = true
	else:
		push_error("无法保存进度：" + path)

func start_entry(number: int) -> void:
	state.entry += 1
	state.destination = number
	state.entry_seed = rng.randi()
	state.last_delivery = 0
	save()

func complete(number: int) -> void:
	if number < 1 or number > LAST_STAGE: return
	var first: bool = number == state.unlocked and not state.cleared
	if first:
		for title in STORY_AFTER.get(number, []):
			if not state.read_stories.has(title) and not state.story_queue.has(title):
				state.story_queue.append(title)
	state.unlocked = maxi(state.unlocked,mini(number+1,LAST_STAGE))
	state.destination = mini(number+1,LAST_STAGE)
	if number == LAST_STAGE: state.cleared = true
	update_offer()
	save()

func read_scene(title: String) -> void:
	if state.story_queue.is_empty() or state.story_queue.front() != title: return
	state.story_queue.pop_front()
	if not state.read_stories.has(title):
		state.read_stories.append(title)
	save()

func threshold() -> int:
	return [3,5,7,9][state.level-1] if state.level <= 4 else 12

func random_item(items: Array) -> String:
	return items[rng.randi_range(0,items.size()-1)]

func is_eligible(id: String) -> bool:
	return pool.has(id) and not state.cards.has(id) and (id != "S04" or state.unlocked >= 6)

func draw_offer() -> Array:
	var buckets := {"speed":[],"power":[],"range":[],"general":[]}
	var eligible := []
	for id in pool:
		if not is_eligible(id):
			continue
		buckets[pool[id].type].append(id)
		eligible.append(id)
	var offer := []
	for category in ["speed","power","range"]:
		if not buckets[category].is_empty():
			offer.append(random_item(buckets[category]))
	if offer.size() == 3:
		if not buckets.general.is_empty() and rng.randf() < 0.4:
			offer[rng.randi_range(0,2)] = random_item(buckets.general)
	else:
		for id in offer: eligible.erase(id)
		while offer.size() < 3 and not eligible.is_empty():
			var id := random_item(eligible)
			offer.append(id)
			eligible.erase(id)
	return offer

func update_offer() -> void:
	if state.level == MAX_LEVEL:
		state.xp = 0
	if not state.pending.is_empty(): return
	if state.level < MAX_LEVEL and state.level == state.cards.size()+1 and state.xp >= threshold():
		state.xp -= threshold()
		state.level += 1
	if state.level > state.cards.size()+1:
		state.pending = draw_offer()
	if state.level == MAX_LEVEL:
		state.xp = 0

func deliver(entry: int, serial: int, amount: int, commit_now := true) -> int:
	if entry <= 0 or state.entry != entry or serial <= state.last_delivery or serial <= 0 or amount < 0:
		return 0
	state.last_delivery = serial
	var internship_bonus := 0
	if state.level < MAX_LEVEL:
		if state.cards.has("G03"):
			state.internship_deliveries = (int(state.internship_deliveries) + 1) % 4
			if state.internship_deliveries == 0: internship_bonus = 1
		state.xp += amount + internship_bonus
	update_offer()
	if commit_now: save()
	return internship_bonus

func choose(id: String) -> void:
	if state.pending.has(id) and is_eligible(id):
		state.cards.append(id)
		state.pending = []
		update_offer()
		save()
