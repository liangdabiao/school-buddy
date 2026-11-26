extends SceneTree

# Headless smoke test for school-buddy.
# Run: godot --headless --path . --script res://tools/smoke.gd

var failures := 0
var checks := 0


func dlog(msg: String) -> void:
	var f := File.new()
	f.open("res://.build/smoke.log", File.READ_WRITE)
	f.seek_end()
	f.store_string(msg + "\n")
	f.close()


func _init2() -> void:
	pass


func _init() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		dlog("FAIL: " + label)
		print("FAIL: ", label)


func _run() -> void:
	var f0 := File.new()
	f0.open("res://.build/smoke.log", File.WRITE)
	f0.close()
	dlog("start")
	var repo = load("res://scripts/ContentRepository.gd").new()
	root.add_child(repo)
	yield(self, "idle_frame")

	check(repo.track_count() == 4, "4 tracks, got %d" % repo.track_count())
	check(repo.textbooks.size() == 85, "85 textbooks, got %d" % repo.textbooks.size())

	# fonts
	check(load("res://assets/fonts/ui.ttf") != null, "ui.ttf loads")
	check(load("res://assets/fonts/code.ttf") != null, "code.ttf loads")

	# every subject loads and every unit has blocks + quiz
	dlog("per-track checks")
	var total_questions := 0
	for track in repo.tracks:
		var tid := String(track.get("id", ""))
		repo.load_track(tid)
		yield(self, "idle_frame")
		check(repo.unit_count() > 0, "%s has units" % tid)
		var with_quiz := 0
		var qn := 0
		for unit in repo.units:
			qn += 1
			if qn % 100 == 0:
				dlog("  %s unit %d" % [tid, qn])
			check(not (unit.get("blocks", []) as Array).empty(), "unit has blocks (%s)" % unit.get("id"))
			if not (unit.get("quiz", []) as Array).empty():
				with_quiz += 1
				for q in unit.get("quiz", []):
					if String(q.get("type", "")) == "mcq":
						var opts: Array = q.get("options", [])
						check(opts.size() >= 2, "mcq >=2 options (%s)" % q.get("id"))
						check(opts.has(String(q.get("answer", ""))), "mcq answer in options (%s)" % q.get("id"))
					else:
						check(String(q.get("answer", "")) != "", "reveal has answer (%s)" % q.get("id"))
					if String(q.get("question", "")) == "":
						check(false, "empty question (%s)" % q.get("id"))
			total_questions += (unit.get("quiz", []) as Array).size()
		check(with_quiz == repo.unit_count(), "%s all units have quiz (%d/%d)" % [tid, with_quiz, repo.unit_count()])
	check(total_questions == 36503, "36503 questions, got %d" % total_questions)

	# boot the app and paginate a sample of units from every track
	dlog("boot app")
	var main = load("res://scenes/Main.tscn").instance()
	root.add_child(main)
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	check(main.screen == "home", "app boots to home")

	var sampled := 0
	for track in repo.tracks:
		var tid := String(track.get("id", ""))
		repo.load_track(tid)
		var stride: int = max(1, int(repo.unit_count() / 6.0))
		var i := 0
		for unit in repo.units:
			if i % stride == 0 and sampled < 40:
				var pages: Array = main._build_pages(unit)
				check(pages.size() >= 1 and pages.size() <= 80,
					"pagination sane (%s, %d pages)" % [unit.get("id"), pages.size()])
				sampled += 1
			i += 1
	check(sampled >= 16, "sampled %d units for pagination" % sampled)

	dlog("pagination done, quiz flow")
	# quiz flow regression: answer -> feedback -> next
	dlog("quizflow: load_track")
	repo.load_track("math")
	dlog("quizflow: open_unit")
	var first_unit: Dictionary = repo.units[0]
	main._open_unit(String(first_unit.get("id", "")))
	dlog("quizflow: opened, screen=%s pages=%d" % [main.screen, main.body_pages.size()])
	check(main.screen == "reader", "unit opens into reader")
	var quiz: Array = first_unit.get("quiz", [])
	check(not quiz.empty(), "first unit has quiz")
	dlog("quizflow: reader_done")
	main._reader_done()
	dlog("quizflow: after reader_done screen=%s qitems=%d" % [main.screen, main.quiz_items.size()])
	check(main.screen == "quiz", "reader_done starts quiz")
	dlog("quizflow: answering")
	if main.quiz_items.empty():
		check(false, "quiz items populated after reader_done")
		print("SMOKE_CHECKS=%d FAILURES=%d" % [checks, failures])
		print("SMOKE_DONE")
		quit(1)
	dlog("quizflow: answering")
	var first_item: Dictionary = main.quiz_items[0]
	if String(first_item.get("type", "")) == "mcq":
		dlog("quizflow: mcq options=%d" % (first_item.get("options", []) as Array).size())
		dlog("quizflow: mcq path options=%d" % (first_item.get("options", []) as Array).size())
		var opts: Array = first_item.get("options", [])
		var pick := 0
		for oi in range(opts.size()):
			if String(opts[oi]) == String(first_item.get("answer", "")):
				pick = oi
				break
		dlog("quizflow: answering")
		main._answer_question(pick)
		dlog("quizflow: answered state=%s" % main.quiz_state)
		check(main.quiz_state == "feedback", "answer leads to feedback")
		dlog("quizflow: accept feedback")
		main._accept()
		dlog("quizflow: advanced index=%d" % main.quiz_index)
		check(main.quiz_state == "playing" and main.quiz_index == 1, "feedback A advances to next question")

	dlog("SMOKE_CHECKS=%d FAILURES=%d" % [checks, failures])
	dlog("SMOKE_DONE")
	print("SMOKE_CHECKS=%d FAILURES=%d" % [checks, failures])
	print("SMOKE_DONE")
	quit(1 if failures > 0 else 0)
