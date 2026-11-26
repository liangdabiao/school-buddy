extends SceneTree

# Drive school-buddy screens and capture screenshots for visual review.
# Run with a display: godot --path . --script res://tools/render_all.gd

const OUT_DIR := "res://.build/screenshots"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var dir := Directory.new()
	if not dir.dir_exists(OUT_DIR):
		dir.make_dir_recursive(OUT_DIR)
	var main = load("res://scenes/Main.tscn").instance()
	root.add_child(main)
	yield(self, "idle_frame")
	yield(self, "idle_frame")

	# home
	yield(_capture("home"), "completed")

	# subject grades (math)
	main.current_track_id = "math"
	main.repo.load_track("math")
	main._show_grades()
	yield(_capture("grades"), "completed")

	# textbooks for grade 3
	main.current_grade = 3
	main.list_page = 0
	main._show_textbooks()
	yield(_capture("textbooks"), "completed")

	# units of the first grade-3 math book
	var books: Array = main.repo.textbooks_for_grade("math", 3)
	main.current_textbook_id = String(books[0].get("id", ""))
	main.list_page = 0
	main._show_units()
	yield(_capture("units"), "completed")

	# reader: first unit knowledge points
	var units: Array = main.repo.units_for_textbook(String(books[0].get("id", "")))
	main._open_unit(String(units[0].get("id", "")))
	main.body_page = 0
	main._show_reader()
	yield(_capture("reader_knowledge"), "completed")

	# reader: knowledge summary page (usually near the end)
	main.body_page = clamp(main.body_pages.size() - 2, 0, main.body_pages.size() - 1)
	main._show_reader()
	yield(_capture("reader_summary"), "completed")

	# quiz: mcq with options
	var mcq := {}
	for unit in main.repo.units:
		for q in unit.get("quiz", []):
			if String(q.get("type", "")) == "mcq" and (q.get("options", []) as Array).size() >= 4:
				mcq = q
				break
		if not mcq.empty():
			break
	main._start_quiz([mcq], String(mcq.get("section", "")))
	yield(_capture("quiz_mcq"), "completed")
	main._answer_question(1)
	yield(_capture("quiz_feedback"), "completed")

	# quiz: reveal self-assessment
	var reveal := {}
	for unit in main.repo.units:
		for q in unit.get("quiz", []):
			if String(q.get("type", "")) == "reveal":
				reveal = q
				break
		if not reveal.empty():
			break
	main._start_quiz([reveal], "review")
	main.quiz_state = "reveal_answer"
	main._show_quiz()
	yield(_capture("quiz_reveal"), "completed")

	# true/false question (2 options)
	var tf := {}
	for unit in main.repo.units:
		for q in unit.get("quiz", []):
			if String(q.get("type", "")) == "mcq" and (q.get("options", []) as Array).size() == 2:
				tf = q
				break
		if not tf.empty():
			break
	main._start_quiz([tf], "review")
	yield(_capture("quiz_truefalse"), "completed")

	# english content with IPA phonetics
	var en_tb := {}
	for tb in main.repo.textbooks_for_track("english"):
		en_tb = tb
		break
	var en_units: Array = main.repo.units_for_textbook(String(en_tb.get("id", "")))
	var en_unit_id := String(en_units[min(1, en_units.size() - 1)].get("id", ""))
	main._open_unit(en_unit_id)
	main.body_page = 0
	main._show_reader()
	yield(_capture("reader_english"), "completed")

	# controls + about
	main._show_controls()
	yield(_capture("controls"), "completed")
	main._show_about()
	yield(_capture("about"), "completed")

	print("RENDER_DONE")
	quit(0)


func _capture(name: String) -> void:
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	var image: Image = root.get_texture().get_data()
	image.flip_y()
	var path := "%s/%s.png" % [OUT_DIR, name]
	var err := image.save_png(path)
	print("CAPTURED ", name, " err=", err)
