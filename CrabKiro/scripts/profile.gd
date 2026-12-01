extends RefCounted

const Catalog = preload("res://scripts/catalog.gd")
const MAX_LEVEL := 31
const STORY_AFTER := {10:["排查真凶"],20:["撕开真相"],25:["掀翻水族馆","真正的下班"]}
var pool: Dictionary = Catalog.read_json("cards")
var rng := RandomNumberGenerator.new()
var path: String
var state: Dictionary
var exists := false

func _init(save_path := "user://progress.cfg") -> void:
	path = save_path
	state = defaults()
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		var stored = cfg.get_value("progress", "state", {})
		if stored is Dictionary and int(stored.get("version",0)) in [0,1,2,3] and stored.has("unlocked"):
			var version := int(stored.get("version",0))
			state.merge(stored, true)
			if version == 0:
				# The four-slot prototype used a linear, one-based level number.
				var old := clampi(state.unlocked,1,21)
				var slot := (old-1)%4+1
				state.unlocked = mini(25, floori((old-1)/4.0)*5 + (5 if slot==4 else slot))
				state.cleared = old == 21
				var known := []
				for id in state.cards:
					if pool.has(id) and not known.has(id): known.append(id)
				state.cards = known
				state.level = known.size()+1
				state.pending = []
				for milestone in STORY_AFTER:
					if milestone < state.unlocked or state.cleared:
						state.read_stories.append_array(STORY_AFTER[milestone])
			if version <= 1: state.destination = state.unlocked
			state.version = 3
			exists = true
			if version < 3: save()

func defaults() -> Dictionary:
	return {"version":3,"cleared":false,"read_stories":[],"story_queue":[],"story":false,"tutorial":false,"movement_tip":false,"unlocked":1,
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
	var first: bool = number == state.unlocked and not state.cleared
	if first:
		for title in STORY_AFTER.get(number, []):
			if not state.read_stories.has(title) and not state.story_queue.has(title):
				state.story_queue.append(title)
	state.unlocked = maxi(state.unlocked,mini(number+1,25))
	state.destination = mini(number+1,25)
	if number == 25: state.cleared = true
	update_offer()
	save()

func read_scene(title: String) -> void:
	if state.story_queue.is_empty() or state.story_queue.front() != title: return
	state.story_queue.pop_front()
	state.read_stories.append(title)
	save()

func threshold() -> int:
	return [3,5,7,9][state.level-1] if state.level <= 4 else 12

func random_item(items: Array) -> String:
	return items[rng.randi_range(0,items.size()-1)]

func draw_offer() -> Array:
	var buckets := {"speed":[],"power":[],"range":[],"general":[]}
	var eligible := []
	for id in pool:
		if state.cards.has(id) or (id == "S04" and state.unlocked < 6):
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
	if not state.pending.is_empty(): return
	if state.level < MAX_LEVEL and state.level == state.cards.size()+1 and state.xp >= threshold():
		state.xp -= threshold()
		state.level += 1
	if state.level > state.cards.size()+1:
		state.pending = draw_offer()
	if state.level == MAX_LEVEL:
		state.xp = 0

func deliver(entry: int, serial: int, amount: int, commit_now := true) -> void:
	if state.entry != entry or serial <= state.last_delivery: return
	state.last_delivery = serial
	if state.level < MAX_LEVEL:
		if state.cards.has("G03"):
			state.internship_deliveries = (int(state.internship_deliveries) + 1) % 4
			if state.internship_deliveries == 0: amount += 1
		state.xp += amount
	update_offer()
	if commit_now: save()

func choose(id: String) -> void:
	if state.pending.has(id):
		state.cards.append(id)
		state.pending = []
		update_offer()
		save()
