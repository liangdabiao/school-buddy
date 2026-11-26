extends Node

# Loads school-buddy content: content.json (meta/tracks/textbooks index) plus
# one units_<track>.json per subject, lazily loaded when a subject is opened.

signal track_loaded

var meta: Dictionary = {}
var tracks: Array = []
var textbooks: Array = []
var textbooks_by_track: Dictionary = {}
var units_by_id: Dictionary = {}

var loaded_track := ""
var units: Array = []                    # units of the currently loaded track


func _ready() -> void:
	var file := File.new()
	if file.open("res://data/content.json", File.READ) != OK:
		push_error("Could not open bundled curriculum index")
		return
	content_parse(file)
	file.close()
	for textbook in textbooks:
		var tid := String(textbook.get("track", ""))
		if not textbooks_by_track.has(tid):
			textbooks_by_track[tid] = []
		textbooks_by_track[tid].append(textbook)


func content_parse(file: File) -> void:
	var parsed = JSON.parse(file.get_as_text()).result
	if parsed == null or not parsed is Dictionary:
		push_error("content index parse failed")
		return
	meta = parsed.get("meta", {})
	tracks = parsed.get("tracks", [])
	textbooks = parsed.get("textbooks", [])


func track_count() -> int:
	return tracks.size()


func get_track(index: int) -> Dictionary:
	if index < 0 or index >= tracks.size():
		return {}
	return tracks[index]


func track_by_id(track_id: String) -> Dictionary:
	for t in tracks:
		if String(t.get("id", "")) == track_id:
			return t
	return {}


func textbook_count_for_track(track_id: String) -> int:
	return textbooks_by_track.get(track_id, []).size()


func textbooks_for_track(track_id: String) -> Array:
	return textbooks_by_track.get(track_id, [])


func textbook_by_id(tb_id: String) -> Dictionary:
	for t in textbooks:
		if String(t.get("id", "")) == tb_id:
			return t
	return {}


func grades_for_track(track_id: String) -> Array:
	# sorted unique grades across the subject's textbooks
	var seen := {}
	for t in textbooks_for_track(track_id):
		seen[int(t.get("grade", 0))] = true
	var grades: Array = seen.keys()
	grades.sort()
	return grades


func textbooks_for_grade(track_id: String, grade: int) -> Array:
	var out: Array = []
	for t in textbooks_for_track(track_id):
		if int(t.get("grade", 0)) == grade:
			out.append(t)
	return out


# ------------------------------------------------------------------ units --

func load_track(track_id: String) -> void:
	if loaded_track == track_id:
		return
	var file := File.new()
	var path := "res://data/units_%s.json" % track_id
	if file.open(path, File.READ) != OK:
		push_error("Could not open %s" % path)
		return
	var parsed = JSON.parse(file.get_as_text()).result
	file.close()
	units = []
	units_by_id = {}
	if parsed is Dictionary and parsed.has("units"):
		units = parsed["units"]
		for u in units:
			units_by_id[String(u.get("id", ""))] = u
	loaded_track = track_id
	emit_signal("track_loaded")


func unit_count() -> int:
	return units.size()


func unit_by_id(unit_id: String) -> Dictionary:
	return units_by_id.get(unit_id, {})


func units_for_textbook(tb_id: String) -> Array:
	var out: Array = []
	for u in units:
		if String(u.get("textbook", "")) == tb_id:
			out.append(u)
	out.sort_custom(self, "_unit_less")
	return out


func _unit_less(a: Dictionary, b: Dictionary) -> bool:
	return int(a.get("number", 0)) < int(b.get("number", 0))


func unit_index(unit_id: String) -> int:
	for i in range(units.size()):
		if String(units[i].get("id", "")) == unit_id:
			return i
	return -1
