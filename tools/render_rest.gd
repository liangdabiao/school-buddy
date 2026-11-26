extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _capture(name: String) -> void:
	for i in range(3):
		yield(self, "idle_frame")
	var image: Image = root.get_texture().get_data()
	image.flip_y()
	image.save_png("res://.build/screenshots/%s.png" % name)
	print("CAPTURED ", name)

func _run() -> void:
	var main = load("res://scenes/Main.tscn").instance()
	root.add_child(main)
	for i in range(2):
		yield(self, "idle_frame")

	main.repo.load_track("english")
	var en_units: Array = main.repo.units_for_textbook("english_g3上_0")
	main._open_unit(String(en_units[1].get("id", "")))
	main.body_page = 1
	main._show_reader()
	yield(_capture("reader_english"), "completed")

	main._show_controls()
	yield(_capture("controls"), "completed")
	main._show_about()
	yield(_capture("about"), "completed")
	print("REST_DONE")
	quit(0)
