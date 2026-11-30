extends RefCounted

const Catalog = preload("res://scripts/catalog.gd")
const MAX_LEVEL := 31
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
		if stored is Dictionary and stored.get("version") in [1,2]:
			state.merge(stored, true)
			if state.version == 1:
				state.destination = state.unlocked
				state.version = 2
			exists = true

func defaults() -> Dictionary:
	return {"version":2,"story":false,"tutorial":false,"movement_tip":false,"unlocked":1,
		"destination":1,"level":1,"xp":0,"cards":[],"pending":[],"entry":0,"last_delivery":0,
		"entry_seed":0}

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
	state.unlocked = maxi(state.unlocked,number+1)
	state.destination = number+1
	update_offer()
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
	if state.level < MAX_LEVEL: state.xp += amount
	update_offer()
	if commit_now: save()

func choose(id: String) -> void:
	if state.pending.has(id):
		state.cards.append(id)
		state.pending = []
		update_offer()
		save()
