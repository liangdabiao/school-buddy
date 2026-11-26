extends SceneTree

# Reproduce with synthesized REAL mouse events (true gui_input path).

var main: Node


func dlog(msg: String) -> void:
	var f := File.new()
	f.open("res://.build/mousetest.log", File.READ_WRITE)
	f.seek_end()
	f.store_string(msg + "\n")
	f.close()
	print(msg)


func click(x: float, y: float) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = BUTTON_LEFT
	down.pressed = true
	down.position = Vector2(x, y)
	down.global_position = Vector2(x, y)
	Input.parse_input_event(down)
	var up: InputEventMouseButton = down.duplicate()
	up.pressed = false
	Input.parse_input_event(up)


func click_menu_row(row: int) -> void:
	# menu rows: subject Rect2(44,168,552,34)+36 steps; list rows Rect2(28,72,584,40)+46
	var y: float
	if main.screen == "home":
		y = 168.0 + row * 36.0 + 17.0
	else:
		y = 72.0 + row * 46.0 + 20.0
	dlog("click row %d at (300, %.0f) screen=%s" % [row, y, main.screen])
	click(300.0, y)


func wait_frames(n: int) -> void:
	for i in range(n):
		yield(self, "idle_frame")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var f0 := File.new()
	f0.open("res://.build/mousetest.log", File.WRITE)
	f0.close()
	main = load("res://scenes/Main.tscn").instance()
	root.add_child(main)
	yield(wait_frames(3), "completed")
	dlog("booted screen=%s menus=%d" % [main.screen, main.menu_meta.size()])

	# home: click subject row 0 (语文)
	click_menu_row(0)
	yield(wait_frames(3), "completed")
	dlog("after subject: screen=%s" % main.screen)

	# grades: row 0
	click_menu_row(0)
	yield(wait_frames(3), "completed")
	dlog("after grade: screen=%s" % main.screen)

	# textbooks: row 0
	click_menu_row(0)
	yield(wait_frames(3), "completed")
	dlog("after textbook: screen=%s" % main.screen)

	# units: row 0 -> reader
	click_menu_row(0)
	yield(wait_frames(3), "completed")
	dlog("after unit: screen=%s pages=%d" % [main.screen, main.body_pages.size()])

	# reader: click nothing, use A key to turn page then X to quiz
	var a := InputEventKey.new()
	a.physical_scancode = KEY_J
	a.pressed = true
	Input.parse_input_event(a)
	var a_up: InputEventKey = a.duplicate()
	a_up.pressed = false
	Input.parse_input_event(a_up)
	yield(wait_frames(3), "completed")
	dlog("after A: screen=%s page=%d" % [main.screen, main.body_page])

	var x := InputEventKey.new()
	x.physical_scancode = KEY_X
	x.pressed = true
	Input.parse_input_event(x)
	var x_up: InputEventKey = x.duplicate()
	x_up.pressed = false
	Input.parse_input_event(x_up)
	yield(wait_frames(3), "completed")
	dlog("after X: screen=%s quiz=%d" % [main.screen, main.quiz_items.size()])

	# click first option row (quiz rows at Rect2(44,190,552,40)+44)
	click(300.0, 210.0)
	yield(wait_frames(3), "completed")
	dlog("after option click: state=%s" % main.quiz_state)

	# stress: rapid same-frame double clicks on two different rows of a list
	main._show_home()
	yield(wait_frames(2), "completed")
	click(300.0, 185.0)      # row 0 same frame
	click(300.0, 221.0)      # row 1 same frame
	click(300.0, 185.0)      # row 0 again
	yield(wait_frames(3), "completed")
	dlog("rapid clicks survived: screen=%s" % main.screen)
	click(300.0, 185.0)
	yield(wait_frames(3), "completed")
	dlog("click after rapid: screen=%s" % main.screen)

	dlog("MOUSE_DONE")
	quit(0)
