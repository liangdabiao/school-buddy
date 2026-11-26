extends SceneTree

# Reproduce the user's click path: menu clicks through subject/grade/book/unit.

var main: Node
var step := 0


func _init() -> void:
	call_deferred("_run")


func dlog(msg: String) -> void:
	var f := File.new()
	f.open("res://.build/clicktest.log", File.READ_WRITE)
	f.seek_end()
	f.store_string(msg + "\n")
	f.close()
	print(msg)


func click_menu(index: int) -> void:
	dlog("click menu[%d] of %d (screen=%s)" % [index, main.menu_meta.size(), main.screen])
	main.menu_index = index
	main._activate_menu()


func _run() -> void:
	var f0 := File.new()
	f0.open("res://.build/clicktest.log", File.WRITE)
	f0.close()
	main = load("res://scenes/Main.tscn").instance()
	root.add_child(main)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("booted screen=%s" % main.screen)

	# click subject item 0 (语文)
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after subject: screen=%s" % main.screen)

	# click grade item 0
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after grade: screen=%s" % main.screen)

	# click textbook item 0
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after textbook: screen=%s units=%d" % [main.screen, main.repo.unit_count()])

	# click unit item 0 -> reader
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after unit: screen=%s pages=%d" % [main.screen, main.body_pages.size()])

	# turn pages
	for p in range(3):
		main._accept()
		for i in range(2):
			yield(self, "idle_frame")
		dlog("page turn %d: screen=%s page=%d" % [p, main.screen, main.body_page])

	# X -> quiz
	main._replay()
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after X: screen=%s quiz_items=%d" % [main.screen, main.quiz_items.size()])

	# answer first question
	var item: Dictionary = main.quiz_items[0] if main.quiz_items.size() > 0 else {}
	dlog("q1 type=%s" % String(item.get("type", "?")))
	if String(item.get("type", "")) == "mcq":
		click_menu(0)
		for i in range(2):
			yield(self, "idle_frame")
		dlog("answered: state=%s" % main.quiz_state)
		main._accept()
		for i in range(2):
			yield(self, "idle_frame")
		dlog("next q: index=%d state=%s" % [main.quiz_index, main.quiz_state])
	else:
		main._accept()
		for i in range(2):
			yield(self, "idle_frame")
		dlog("reveal shown: state=%s" % main.quiz_state)
		click_menu(0)
		for i in range(2):
			yield(self, "idle_frame")
		dlog("self-assessed: index=%d" % main.quiz_index)

	# back to home, click another subject (数学) — heavy JSON parse path
	main._show_home()
	for i in range(2):
		yield(self, "idle_frame")
	click_menu(1)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after subject2: screen=%s" % main.screen)
	click_menu(1)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after grade2: screen=%s" % main.screen)
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after textbook2: screen=%s" % main.screen)
	click_menu(0)
	for i in range(2):
		yield(self, "idle_frame")
	dlog("after unit2: screen=%s pages=%d" % [main.screen, main.body_pages.size()])
	main._show_home()
	for i in range(2):
		yield(self, "idle_frame")
	dlog("DONE")
	quit(0)
