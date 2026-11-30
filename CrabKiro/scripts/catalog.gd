extends RefCounted

static func read_json(filename: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/" + filename + ".json"))

static func image(id: String) -> Texture2D:
	return load("res://assets/" + id + ".png")
