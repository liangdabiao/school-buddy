extends Control

# School Buddy — offline 聪聪学堂 primary-school curriculum for the R36S.
# Navigation: home → subject → grade → textbook → unit → reader → quiz.
# Reader blocks are h2/h3/para/tip/list only; quiz items are mcq + reveal,
# every item carries the upstream explanation for the feedback panel.

const ContentScript = preload("res://scripts/ContentRepository.gd")
const ProgressScript = preload("res://scripts/ProgressStore.gd")
const UIKitScript = preload("res://scripts/UIKit.gd")
const ChromeScript = preload("res://scripts/Chrome.gd")

const PAGE_SIZE := 8
const PAGE_TOP := 64.0
const PAGE_BOTTOM := 424.0
const CONTENT_WIDTH := 588.0
const OPTION_LETTERS := "ABCDEFGH"

var ui: UIKit
var repo
var progress
var chrome: Control
var screen_root: Control

var screen := "home"
var title_text := "School Buddy" setget _set_title_text
var footer_text := "" setget _set_footer_text
var menu_panels: Array = []
var menu_meta: Array = []
var menu_index := 0
var last_action_msec := 0

var toast_text := ""
var toast_time := 0.0

# navigation state
var current_track_id := ""
var current_grade := 0
var current_textbook_id := ""
var current_unit_index := -1
var list_page := 0

# reader state
var body_pages: Array = []
var body_page := 0

# quiz state
var quiz_items: Array = []
var quiz_index := 0
var quiz_correct := 0
var quiz_state := "playing"          # playing | feedback | reveal_answer | result
var quiz_selected := -1
var quiz_scope := ""
var quiz_result := {}

var _pb_pages: Array = []
var _pb_current: Array = []
var _pb_y := PAGE_TOP


func _ready() -> void:
	ui = UIKitScript.new()
	repo = ContentScript.new()
	progress = ProgressScript.new()
	add_child(repo)
	add_child(progress)
	var backdrop := ui.panel(self, Rect2(0, 0, 640, 480), ui.BG, Color(0, 0, 0, 0), 0)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	move_child(backdrop, 0)
	chrome = ChromeScript.new()
	chrome.app = self
	chrome.rect_size = Vector2(640, 480)
	chrome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(chrome)
	_show_home()


# ============================================================= chrome ======

func _set_title_text(value: String) -> void:
	title_text = value
	_sync_chrome()


func _set_footer_text(value: String) -> void:
	footer_text = value
	_sync_chrome()


func _sync_chrome() -> void:
	if chrome != null and is_instance_valid(chrome):
		chrome.update()


func draw_chrome(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 640, 54), Color(0.043, 0.063, 0.098, 0.95))
	ci.draw_rect(Rect2(0, 53, 640, 1), ui.LINE)
	ci.draw_string(ui.font(19), Vector2(20, 34), title_text, ui.TEXT)
	var track_name := _track_name(current_track_id)
	var status := "%s · %d/%d 课 · %d XP · 连续 %d 天" % [
		track_name, progress.completed_count(), repo.unit_count(),
		int(progress.data.get("xp", 0)), int(progress.data.get("streak", 0))]
	ci.draw_string(ui.font(13), Vector2(620 - ui.font(13).get_string_size(status).x, 33), status, ui.GOLD)
	ci.draw_rect(Rect2(0, 444, 640, 36), Color(0.043, 0.063, 0.098, 0.95))
	ci.draw_rect(Rect2(0, 444, 640, 1), ui.LINE)
	ci.draw_string(ui.font(14), Vector2(20, 467), footer_text, ui.MUTED)
	if toast_text != "":
		var width := ui.font(17).get_string_size(toast_text).x + 40
		ci.draw_rect(Rect2((640 - width) / 2, 61, width, 38), Color(0.09, 0.14, 0.22, 0.96))
		ci.draw_string(ui.font(17), Vector2((640 - width) / 2 + 20, 86), toast_text, ui.GREEN)


func _process(delta: float) -> void:
	if toast_time > 0:
		toast_time -= delta
		if toast_time <= 0:
			toast_text = ""
			_sync_chrome()


func _track_name(track_id: String) -> String:
	var t: Dictionary = repo.track_by_id(track_id)
	return String(t.get("name", track_id)) if not t.empty() else ""


func _show_toast(text: String) -> void:
	toast_text = text
	toast_time = 2.6
	_sync_chrome()


# ============================================================= input =======

func _input(event: InputEvent) -> void:
	if not event.is_pressed():
		return
	if event is InputEventKey and event.echo:
		return
	var action := ""
	for candidate in ["nav_up", "nav_down", "nav_left", "nav_right", "accept", "back", "replay", "hint", "prev", "next", "menu"]:
		if event.is_action_pressed(candidate):
			action = candidate
			break
	if action == "":
		return
	var now := OS.get_ticks_msec()
	if now - last_action_msec < 70:
		return
	last_action_msec = now
	get_viewport().set_input_as_handled()
	match action:
		"nav_up": _navigate(-1)
		"nav_down": _navigate(1)
		"nav_left": _page_step(-1)
		"nav_right": _page_step(1)
		"accept": _accept()
		"back": _back()
		"replay": _replay()
		"hint": _hint()
		"prev": _page_step(-1)
		"next": _page_step(1)
		"menu": _menu_button()


func _clear_screen() -> void:
	if is_instance_valid(screen_root):
		remove_child(screen_root)
		screen_root.queue_free()
	screen_root = Control.new()
	screen_root.rect_size = Vector2(640, 480)
	screen_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen_root)
	move_child(screen_root, 1)
	menu_panels.clear()
	menu_meta.clear()
	menu_index = 0
	_sync_chrome()


func _show_toast_noop() -> void:
	pass


# ============================================================= menu ========

func _build_menu(items: Array, rect: Rect2, spacing: float, columns: int) -> void:
	for index in range(items.size()):
		var item: Dictionary = items[index]
		var y: float = rect.position.y + index * spacing if spacing > 0 else rect.position.y + index * (rect.size.y + 8)
		var panel := ui.panel(screen_root, Rect2(rect.position.x, y, rect.size.x, rect.size.y), ui.PANEL, ui.LINE, 10)
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.connect("gui_input", self, "_on_menu_gui_input", [index], CONNECT_DEFERRED)
		var status: String = String(item.get("status", ""))
		var status_width: float = ui.font(14).get_string_size(status).x + 8 if status != "" else 0
		ui.label(panel, String(item.get("text", "")), Rect2(16, 3, rect.size.x - status_width - 24, rect.size.y - 6), 17 if rect.size.y >= 40 else 15, ui.TEXT, 0, true)
		if status != "":
			var status_color: Color = ui.GREEN if status.begins_with("已学") else ui.MUTED
			ui.label(panel, status, Rect2(rect.size.x - status_width - 8, 3, status_width, rect.size.y - 6), 13, status_color, 2)
		if not bool(item.get("enabled", true)):
			panel.modulate = Color(1, 1, 1, 0.4)
		menu_panels.append(panel)
		menu_meta.append(item)
	_refresh_menu()


func _refresh_menu() -> void:
	for index in range(menu_panels.size()):
		var selected := index == menu_index
		var background_color: Color = ui.PANEL_LIGHT if selected else ui.PANEL
		var border_color: Color = ui.GOLD if selected else ui.LINE
		menu_panels[index].add_stylebox_override("panel", ui.style(background_color, border_color, 10, 2 if selected else 1))
		if bool(menu_meta[index].get("enabled", true)):
			menu_panels[index].modulate = Color(1, 1, 1, 1)


func _on_menu_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == BUTTON_LEFT:
		menu_index = index
		_refresh_menu()
		_activate_menu()


func _navigate(direction: int) -> void:
	if menu_panels.empty():
		return
	var paging_screens := ["grades", "textbooks", "units"]
	if screen in paging_screens:
		var total: int = _list_count()
		var start := list_page * PAGE_SIZE
		var count: int = min(PAGE_SIZE, total - start)
		if direction < 0 and menu_index == 0 and list_page > 0:
			list_page -= 1
			_show_list()
			menu_index = max(0, min(PAGE_SIZE, total - list_page * PAGE_SIZE) - 1)
			_refresh_menu()
			return
		if direction > 0 and menu_index == count - 1 and (list_page + 1) * PAGE_SIZE < total:
			list_page += 1
			_show_list()
			return
	menu_index = posmod(menu_index + direction, menu_panels.size())
	_refresh_menu()


func _list_count() -> int:
	match screen:
		"grades":
			return repo.grades_for_track(current_track_id).size()
		"textbooks":
			return repo.textbooks_for_grade(current_track_id, current_grade).size()
		"units":
			return repo.units_for_textbook(current_textbook_id).size()
	return 0


func _show_list() -> void:
	match screen:
		"grades": _show_grades()
		"textbooks": _show_textbooks()
		"units": _show_units()


func _page_step(direction: int) -> void:
	match screen:
		"reader":
			var next_page := body_page + direction
			if next_page >= 0 and next_page < body_pages.size():
				body_page = next_page
				_show_reader()
		"grades", "textbooks", "units":
			var total := _list_count()
			var max_page := max(0, int(ceil(float(total) / float(PAGE_SIZE))) - 1)
			var np := clamp(list_page + direction, 0, max_page)
			if np != list_page:
				list_page = np
				_show_list()


func _accept() -> void:
	match screen:
		"reader":
			if body_page + 1 < body_pages.size():
				body_page += 1
				_show_reader()
			else:
				_reader_done()
		"quiz":
			_quiz_accept()
		"reset":
			progress.reset_game()
			_show_home()
		_:
			if not menu_panels.empty():
				_activate_menu()


func _back() -> void:
	match screen:
		"reader": _show_units()
		"units": _show_textbooks()
		"textbooks": _show_grades()
		"grades": _show_home()
		"quiz":
			if quiz_state == "feedback":
				quiz_state = "playing"
				quiz_selected = -1
				_show_quiz()
			elif quiz_state == "reveal_answer":
				quiz_state = "playing"
				_show_quiz()
			else:
				_show_units()
		"controls", "about", "result", "reset": _show_home()
		"home": pass


func _replay() -> void:
	# X on the reader: jump straight to this unit's quiz.
	if screen == "reader":
		_reader_done()


func _hint() -> void:
	pass


func _menu_button() -> void:
	if screen != "home":
		_show_home()


# ============================================================= home ========

func _show_home() -> void:
	_clear_screen()
	screen = "home"
	title_text = "School Buddy"
	footer_text = "上下键 选择   A 确认   Start 退出"
	var meta: Dictionary = repo.meta
	ui.label(screen_root, "%s · 小学全科离线版" % String(meta.get("sourceTitle", "聪聪学堂")), Rect2(30, 70, 580, 26), 15, ui.GREEN)
	ui.label(screen_root, "语文 · 数学 · 英语 · 科学", Rect2(30, 100, 580, 40), 27, ui.TEXT)
	var total := max(1, repo.unit_count())
	ui.progress_bar(screen_root, Rect2(30, 150, 580, 6), float(progress.completed_count()) / float(total), ui.GOLD)
	var due: int = progress.due_quiz_ids().size()
	var items := []
	var cont_id: String = progress.current_section_id()
	if cont_id != "":
		var cont: Dictionary = repo.unit_by_id(cont_id)
		if not cont.empty():
			var t: String = String(cont.get("title", ""))
			if t.length() > 18:
				t = t.substr(0, 16) + "…"
			items.append({"text": "继续学习 · " + t, "action": "continue", "enabled": true})
	for track in repo.tracks:
		var tid := String(track.get("id", ""))
		var done := 0
		for tb in repo.textbooks_for_track(tid):
			for uid in tb.get("units", []):
				if progress.is_completed(String(uid)):
					done += 1
		var tcount: int = repo.textbooks_by_track.get(tid, []).size()
		var unit_count := 0
		for tb in repo.textbooks_for_track(tid):
			unit_count += tb.get("units", []).size()
		items.append({
			"text": "%s · %s" % [String(track.get("name", "")), String(track.get("brief", ""))],
			"status": "%d/%d" % [done, unit_count] if unit_count > 0 else "",
			"action": "track", "track": tid, "enabled": unit_count > 0,
		})
		var _unused := tcount
	items.append({"text": "错题复习 · %d 题到期" % due, "action": "review", "enabled": due > 0})
	items.append({"text": "操作说明", "action": "controls", "enabled": true})
	items.append({"text": "关于与版权", "action": "about", "enabled": true})
	items.append({"text": "清除学习记录", "action": "reset", "enabled": true})
	_build_menu(items, Rect2(44, 168, 552, 34), 36, 0)
	ui.label(screen_root, "内容来自聪聪学堂（MIT），仅供个人学习。", Rect2(44, 424, 552, 20), 12, ui.MUTED, 1)


func _open_continue() -> void:
	var cont_id: String = progress.current_section_id()
	if cont_id == "":
		_show_toast("没有学习记录，请选择学科")
		return
	# ensure the subject's units are loaded before the id lookup
	var tid: String = cont_id.split("_")[0]
	if repo.loaded_track != tid:
		repo.load_track(tid)
		current_track_id = tid
	var cont: Dictionary = repo.unit_by_id(cont_id)
	if cont.empty():
		_show_toast("没有学习记录，请选择学科")
		return
	_open_unit(String(cont.get("id", "")))


# ====================================================== subject / lists ====

func _track_menu_item(tid: String) -> void:
	if current_track_id != tid:
		repo.load_track(tid)
		current_track_id = tid
		current_grade = 0
		current_textbook_id = ""
	list_page = 0
	_show_grades()


func _show_grades() -> void:
	_clear_screen()
	screen = "grades"
	list_page = 0
	title_text = "%s · 选择年级" % _track_name(current_track_id)
	footer_text = "上下键 选择   A 进入   B 返回"
	var grades: Array = repo.grades_for_track(current_track_id)
	var items := []
	for grade in grades:
		var books: Array = repo.textbooks_for_grade(current_track_id, int(grade))
		var unit_count := 0
		for tb in books:
			unit_count += tb.get("units", []).size()
		items.append({
			"text": "%d 年级 · %d 本教材" % [int(grade), books.size()],
			"status": "%d 课" % unit_count,
			"action": "grade", "grade": int(grade), "enabled": true,
		})
	_build_menu(items, Rect2(28, 72, 584, 40), 46, 0)


func _show_textbooks() -> void:
	_clear_screen()
	screen = "textbooks"
	title_text = "%d 年级教材" % current_grade
	footer_text = "上下键 选择   A 进入   B 返回   左右键 翻页"
	var books: Array = repo.textbooks_for_grade(current_track_id, current_grade)
	var start := list_page * PAGE_SIZE
	var items := []
	for index in range(start, min(start + PAGE_SIZE, books.size())):
		var tb: Dictionary = books[index]
		var label := String(tb.get("title", ""))
		var edition := String(tb.get("edition", ""))
		if edition != "":
			label += " " + edition
		var done := 0
		var unit_ids: Array = tb.get("units", [])
		for uid in unit_ids:
			if progress.is_completed(String(uid)):
				done += 1
		items.append({
			"text": label,
			"status": "%d/%d" % [done, unit_ids.size()],
			"action": "textbook", "textbook": String(tb.get("id", "")),
			"enabled": true,
		})
	_build_menu(items, Rect2(28, 72, 584, 40), 46, 0)
	var pages := max(1, int(ceil(float(books.size()) / float(PAGE_SIZE))))
	ui.label(screen_root, "第 %d / %d 页" % [list_page + 1, pages], Rect2(420, 452, 192, 22), 13, ui.MUTED, 2)


func _show_units() -> void:
	_clear_screen()
	screen = "units"
	var tb: Dictionary = repo.textbook_by_id(current_textbook_id)
	title_text = String(tb.get("title", "课程")).substr(0, 22)
	footer_text = "上下键 选择   A 学习   B 返回   左右键 翻页"
	var bucket: Array = repo.units_for_textbook(current_textbook_id)
	var start := list_page * PAGE_SIZE
	var items := []
	for index in range(start, min(start + PAGE_SIZE, bucket.size())):
		var unit: Dictionary = bucket[index]
		var unit_id := String(unit.get("id", ""))
		var label := "第%d单元 %s" % [int(unit.get("number", 0)), String(unit.get("title", ""))]
		var status := ""
		if progress.is_completed(unit_id):
			status = "已学"
		var score: int = progress.best_score(unit_id)
		if score >= 0:
			status = ("%d分" % score) if status == "" else "%s %d分" % [status, score]
		items.append({
			"text": label, "status": status, "action": "unit", "unit": unit_id,
			"enabled": true,
		})
	_build_menu(items, Rect2(28, 72, 584, 40), 46, 0)
	var pages := max(1, int(ceil(float(bucket.size()) / float(PAGE_SIZE))))
	ui.label(screen_root, "第 %d / %d 页" % [list_page + 1, pages], Rect2(420, 452, 192, 22), 13, ui.MUTED, 2)


# ============================================================= reader ======

func _open_unit(unit_id: String) -> void:
	# ensure the subject's units are loaded before the id lookup
	var tid: String = unit_id.split("_")[0]
	if repo.loaded_track != tid:
		repo.load_track(tid)
		current_track_id = tid
	var unit: Dictionary = repo.unit_by_id(unit_id)
	if unit.empty():
		return
	var tb_id := String(unit.get("textbook", ""))
	var tb: Dictionary = repo.textbook_by_id(tb_id)
	if not tb.empty():
		if current_track_id != String(unit.get("track", "")):
			repo.load_track(String(unit.get("track", "")))
			current_track_id = String(unit.get("track", ""))
		current_grade = int(tb.get("grade", 0))
		current_textbook_id = tb_id
	current_unit_index = repo.unit_index(unit_id)
	progress.set_current_section(unit_id)
	body_pages = _build_pages(unit)
	if body_pages.empty():
		body_pages = [[{"k": "p", "lines": [[["t", "（本单元没有知识点内容，直接进入测验）"]]]}]]
	var saved_page: int = progress.reading_page(unit_id)
	body_page = clamp(saved_page, 0, body_pages.size() - 1)
	_show_reader()


func _current_unit() -> Dictionary:
	if current_unit_index < 0 or current_unit_index >= repo.unit_count():
		return {}
	return repo.units[current_unit_index]


func _show_reader() -> void:
	_clear_screen()
	screen = "reader"
	var unit: Dictionary = _current_unit()
	var label := String(unit.get("title", "学习"))
	if label.length() > 24:
		label = label.substr(0, 22) + "…"
	title_text = label
	footer_text = "A 下一页   X 开始测验   B 返回   L/R 翻页"
	var page: Array = body_pages[body_page] if body_page < body_pages.size() else []
	_preload_page(page)
	var page_view := PageCanvas.new()
	page_view.app = self
	page_view.page = page
	page_view.rect_position = Vector2(26, 0)
	page_view.rect_size = Vector2(640, 480)
	page_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_root.add_child(page_view)
	ui.label(screen_root, "第 %d / %d 页" % [body_page + 1, body_pages.size()], Rect2(430, 448, 186, 26), 13, ui.GOLD, 2)


func _preload_page(_page: Array) -> void:
	pass


func _reader_done() -> void:
	var unit: Dictionary = _current_unit()
	var unit_id := String(unit.get("id", ""))
	progress.save_reading_position(unit_id, body_pages.size() - 1, body_pages.size())
	var first: bool = progress.mark_section_done(unit_id)
	var quiz: Array = unit.get("quiz", [])
	if quiz.empty():
		if first:
			_show_toast("本课完成 +5 XP")
		_show_result(unit_id, 0, 0, true)
		return
	_start_quiz(quiz, unit_id)


# ====================================================== pagination =========

func _build_pages(unit: Dictionary) -> Array:
	_pb_pages = []
	_pb_current = []
	_pb_y = PAGE_TOP
	for block in unit.get("blocks", []):
		_flow_block(block)
	if not _pb_current.empty():
		_pb_pages.append(_pb_current)
		_pb_current = []
	var pages := _pb_pages
	_pb_pages = []
	return pages


func _flow_push_page() -> void:
	if not _pb_current.empty():
		_pb_pages.append(_pb_current)
		_pb_current = []
		_pb_y = PAGE_TOP


func _flow_need(height: float) -> void:
	if _pb_y + height > PAGE_BOTTOM and not _pb_current.empty():
		_flow_push_page()


func _flow_block(block: Dictionary) -> void:
	var kind := String(block.get("type", ""))
	match kind:
		"h2":
			var h_lines := _wrap_runs(block.get("runs", []), CONTENT_WIDTH, 20)
			var h_h := h_lines.size() * 30 + 8.0
			_flow_need(h_h)
			_pb_current.append({"k": "h", "size": 20, "lines": h_lines})
			_pb_y += h_h
		"h3":
			var h3_lines := _wrap_runs(block.get("runs", []), CONTENT_WIDTH, 18)
			var h3_h := h3_lines.size() * 27 + 6.0
			_flow_need(h3_h)
			_pb_current.append({"k": "h", "size": 18, "lines": h3_lines})
			_pb_y += h3_h
		"para":
			var p_lines := _wrap_runs(block.get("runs", []), CONTENT_WIDTH, 17)
			var offset := 0
			while offset < p_lines.size():
				var room := int((PAGE_BOTTOM - _pb_y) / 25.0)
				if room <= 1 and not _pb_current.empty():
					_flow_push_page()
					continue
				room = max(1, int((PAGE_BOTTOM - _pb_y) / 25.0))
				var take: int = min(room, p_lines.size() - offset)
				_pb_current.append({"k": "p", "lines": p_lines.slice(offset, offset + take - 1)})
				_pb_y += take * 25.0 + 4.0
				offset += take
				if offset < p_lines.size():
					_flow_push_page()
		"tip":
			var t_lines := _wrap_runs(block.get("runs", []), CONTENT_WIDTH - 40, 15)
			var tip_title := String(block.get("title", ""))
			var tip_lines_count: int = t_lines.size()
			var t_h: float = (tip_lines_count + (1 if tip_title != "" else 0)) * 22 + 12.0
			_flow_need(t_h)
			_pb_current.append({"k": "tip", "title": tip_title, "lines": t_lines})
			_pb_y += t_h
		"list":
			var list_items: Array = block.get("items", [])
			var ordered := bool(block.get("ordered", false))
			for li in range(list_items.size()):
				var item_runs: Array = list_items[li]
				var prefix := "%d. " % (li + 1) if ordered else "· "
				var bullet: Dictionary = {"s": "t", "t": prefix}
				var all_runs: Array = [bullet] + item_runs
				var li_lines := _wrap_runs(all_runs, CONTENT_WIDTH - 26, 17)
				var li_offset := 0
				while li_offset < li_lines.size():
					var li_room := int((PAGE_BOTTOM - _pb_y) / 25.0)
					if li_room <= 1 and not _pb_current.empty():
						_flow_push_page()
						continue
					li_room = max(1, int((PAGE_BOTTOM - _pb_y) / 25.0))
					var li_take: int = min(li_room, li_lines.size() - li_offset)
					_pb_current.append({"k": "p", "indent": 26.0, "lines": li_lines.slice(li_offset, li_offset + li_take - 1)})
					_pb_y += li_take * 25.0 + 2.0
					li_offset += li_take
					if li_offset < li_lines.size():
						_flow_push_page()
			_pb_y += 4.0


# ----------------------------------------------- run wrapping --------------

func _is_cjk_char(ch: String) -> bool:
	var o := ch.ord_at(0)
	return (o >= 0x4E00 and o <= 0x9FFF) or (o >= 0x3000 and o <= 0x303F) or (o >= 0xFF00 and o <= 0xFFEF) or (o >= 0x2E80 and o <= 0x2EFF)


const IPA_CHARS := "ăŋɒɔəɛɪʃʊʌʒː"


func _is_ipa_char(ch: String) -> bool:
	return IPA_CHARS.find(ch) >= 0


func _tokenize_runs(runs: Array, tokens: Array) -> void:
	for run in runs:
		var style := String(run.get("s", "t"))
		var text := String(run.get("t", ""))
		var buffer := ""
		for i in range(text.length()):
			var ch := text.substr(i, 1)
			if _is_ipa_char(ch):
				if buffer != "":
					tokens.append([style, buffer])
					buffer = ""
				tokens.append(["ipa", ch])
			elif ch == " ":
				if buffer != "":
					tokens.append([style, buffer])
					buffer = ""
				tokens.append(["t", " "])
			elif _is_cjk_char(ch):
				if buffer != "":
					tokens.append([style, buffer])
					buffer = ""
				tokens.append([style, ch])
			else:
				buffer += ch
		if buffer != "":
			tokens.append([style, buffer])


func _wrap_runs(runs: Array, width: float, size: int) -> Array:
	var tokens: Array = []
	_tokenize_runs(runs, tokens)
	var lines: Array = []
	var line: Array = []
	var used := 0.0
	for token in tokens:
		var style := String(token[0])
		var text := String(token[1])
		var f := ui.font_for_style(style, size)
		var tw := f.get_string_size(text).x
		if text == " ":
			tw = ui.font(size).get_string_size(" ").x
		if used + tw > width and line.size() > 0:
			while line.size() > 0 and String(line[line.size() - 1][1]) == " ":
				line.pop_back()
			lines.append(line)
			line = []
			used = 0.0
			if text == " ":
				continue
		line.append([style, text])
		used += tw
	if line.size() > 0:
		lines.append(line)
	if lines.empty():
		lines.append([["t", ""]])
	return lines


func _wrap_plain(text: String, width: float, size: int) -> Array:
	return _wrap_runs([{"s": "t", "t": text}], width, size)


func _line_text(line: Array) -> String:
	var out := ""
	for seg in line:
		out += String(seg[1])
	return out


func _runs_plain(runs: Array) -> String:
	var out := ""
	for run in runs:
		out += String(run.get("t", ""))
	return out


# ====================================================== page canvas ========

class PageCanvas extends Control:
	var app: Node
	var page: Array

	func _draw() -> void:
		if app != null and is_instance_valid(app):
			app.draw_page(self, page)


func draw_page(ci: CanvasItem, page: Array) -> void:
	var y := PAGE_TOP
	for item in page:
		var kind := String(item.get("k", ""))
		match kind:
			"h":
				for line in item.get("lines", []):
					_draw_run_line(ci, line, Vector2(0, y), int(item.get("size", 18)))
					y += 30 if int(item.get("size", 18)) >= 20 else 27
				y += 8.0 if int(item.get("size", 18)) >= 20 else 6.0
			"p":
				var indent: float = float(item.get("indent", 0.0))
				for line in item.get("lines", []):
					_draw_run_line(ci, line, Vector2(indent, y), 17)
					y += 25.0
				y += 4.0
			"tip":
				var tip_lines_count: int = item.get("lines", []).size()
				var tip_h: float = (tip_lines_count + (1 if String(item.get("title", "")) != "" else 0)) * 22 + 12.0
				ci.draw_style_box(ui.style(Color("152234"), ui.LINE, 8), Rect2(0, y, CONTENT_WIDTH, tip_h))
				var ty := y + 10.0
				if String(item.get("title", "")) != "":
					ci.draw_string(ui.font(15), Vector2(20, ty + 15), "Tips · " + String(item.get("title", "")), ui.GOLD)
					ty += 22.0
				for line in item.get("lines", []):
					_draw_run_line(ci, line, Vector2(20, ty), 15)
					ty += 22.0
				y += tip_h + 6.0


func _draw_text_block(parent: Control, text: String, rect: Rect2, size: int) -> void:
	var block := TextBlock.new()
	block.app = self
	block.text = text
	block.width = rect.size.x - 20
	block.font_size = size
	block.rect_position = rect.position
	block.rect_size = rect.size
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(block)


class TextBlock extends Control:
	var app: Node
	var text: String
	var width: float
	var font_size: int

	func _draw() -> void:
		if app == null or not is_instance_valid(app):
			return
		var y := 0.0
		for line in app._wrap_runs([{"s": "t", "t": text}], width, font_size):
			app._draw_run_line(self, line, Vector2(0, y), font_size)
			y += font_size * 1.45


func _draw_run_line(ci: CanvasItem, line: Array, pos: Vector2, size: int) -> void:
	var x := pos.x
	for seg in line:
		var style := String(seg[0])
		var text := String(seg[1])
		if text == "":
			continue
		var f := ui.font_for_style(style, size)
		ci.draw_string(f, Vector2(x, pos.y + size), text, ui.color_for_style(style))
		x += f.get_string_size(text).x


# ====================================================== quiz ===============

func _start_quiz(items: Array, scope: String) -> void:
	var valid: Array = []
	for item in items:
		if item is Dictionary and String(item.get("question", "")) != "":
			valid.append(item)
	if valid.empty():
		_show_toast("本课没有练习题")
		return
	quiz_items = valid.duplicate(true)
	quiz_index = 0
	quiz_correct = 0
	quiz_state = "playing"
	quiz_selected = -1
	quiz_scope = scope
	quiz_result = {}
	_show_quiz()


func _show_quiz() -> void:
	_clear_screen()
	screen = "quiz"
	title_text = "练习"
	if quiz_state == "result":
		_build_quiz_result()
		return
	if quiz_index >= quiz_items.size():
		_finish_quiz()
		return
	footer_text = "上下键 选择   A 确认   B 返回"
	var item: Dictionary = quiz_items[quiz_index]
	var kind := String(item.get("type", "mcq"))
	ui.label(screen_root, "第 %d / %d 题 · %s" % [quiz_index + 1, quiz_items.size(), "选择" if kind == "mcq" else "问答"], Rect2(28, 62, 584, 24), 14, ui.GOLD, 2)
	if kind == "mcq":
		_draw_text_block(screen_root, String(item.get("question", "")), Rect2(40, 92, 560, 84), 19)
		var options: Array = item.get("options", [])
		var items := []
		for index in range(options.size()):
			items.append({"text": "%s. %s" % [OPTION_LETTERS.substr(index, 1), String(options[index])], "action": "answer", "index": index, "enabled": true})
		# options may contain IPA phonetics: TextBlock switches fonts per segment
		var spacing := 44 if options.size() <= 4 else 36
		var row_h := 40 if options.size() <= 4 else 34
		var list_y := 190.0
		for index in range(options.size()):
			var oy: float = list_y + index * spacing
			var panel := ui.panel(screen_root, Rect2(44, oy, 552, row_h), ui.PANEL, ui.LINE, 10)
			panel.mouse_filter = Control.MOUSE_FILTER_STOP
			panel.connect("gui_input", self, "_on_menu_gui_input", [index], CONNECT_DEFERRED)
			_draw_text_block(panel, "%s. %s" % [OPTION_LETTERS.substr(index, 1), String(options[index])], Rect2(10, 4, 532, row_h - 8), 15)
			menu_panels.append(panel)
			menu_meta.append(items[index])
		_refresh_menu()
	else:
		_draw_text_block(screen_root, String(item.get("question", "")), Rect2(40, 92, 560, 110), 19)
		if quiz_state == "reveal_answer":
			var a_lines := _wrap_plain(String(item.get("answer", "")), 560, 15)
			var shown := ""
			for i in range(min(5, a_lines.size())):
				shown += _line_text(a_lines[i]) + "\n"
			if a_lines.size() > 5:
				shown += "……"
			ui.panel(screen_root, Rect2(30, 206, 580, 132), Color("152234"), ui.GREEN, 10)
			ui.label(screen_root, shown, Rect2(46, 214, 548, 116), 15, ui.GREEN, 0, true)
			var items2 := [
				{"text": "答对了", "action": "self_ok", "enabled": true},
				{"text": "没答上来", "action": "self_bad", "enabled": true},
			]
			_build_menu(items2, Rect2(140, 344, 360, 34), 0, 0)
		else:
			ui.label(screen_root, "想一想，按 A 显示参考答案", Rect2(40, 240, 560, 30), 15, ui.MUTED)
			menu_panels.clear()
			menu_meta.clear()
	if quiz_state == "feedback":
		_show_feedback(item)


func _show_feedback(item: Dictionary) -> void:
	var ok := quiz_selected == 1
	var answer := String(item.get("answer", ""))
	ui.panel(screen_root, Rect2(30, 372, 580, 64), Color("14241f") if ok else Color("2a2220"), ui.GREEN if ok else ui.RED, 10)
	var head := "答对了！" if ok else "正确答案：%s" % answer
	ui.label(screen_root, head, Rect2(46, 376, 548, 26), 17, ui.GREEN if ok else ui.RED, 0, true)
	var expl := String(item.get("explanation", ""))
	if expl != "":
		_draw_text_block(screen_root, expl, Rect2(46, 402, 548, 32), 13)


func _quiz_accept() -> void:
	var item: Dictionary = quiz_items[quiz_index] if quiz_index < quiz_items.size() else {}
	var kind := String(item.get("type", "mcq"))
	if quiz_state == "feedback":
		quiz_index += 1
		quiz_selected = -1
		quiz_state = "playing"
		_show_quiz()
		return
	if kind != "mcq" and quiz_state == "playing":
		quiz_state = "reveal_answer"
		_show_quiz()
		return
	if not menu_panels.empty():
		_activate_menu()


func _answer_question(index: int) -> void:
	if quiz_state != "playing" or quiz_index >= quiz_items.size():
		return
	var item: Dictionary = quiz_items[quiz_index]
	var options: Array = item.get("options", [])
	quiz_selected = 1 if (index >= 0 and index < options.size() and String(options[index]) == String(item.get("answer", ""))) else 0
	if quiz_selected == 1:
		quiz_correct += 1
	progress.record_srs(String(item.get("id", "")), String(item.get("section", "")), quiz_selected == 1)
	quiz_state = "feedback"
	_show_quiz()


func _self_assess(correct: bool) -> void:
	if quiz_index >= quiz_items.size():
		return
	var item: Dictionary = quiz_items[quiz_index]
	if correct:
		quiz_correct += 1
	progress.record_srs(String(item.get("id", "")), String(item.get("section", "")), correct)
	quiz_index += 1
	quiz_selected = -1
	quiz_state = "playing"
	_show_quiz()


func _finish_quiz() -> void:
	var total := quiz_items.size()
	var score := 0 if total == 0 else int(round(100.0 * float(quiz_correct) / float(total)))
	quiz_result = {"correct": quiz_correct, "total": total, "score": score}
	progress.record_quiz(quiz_scope, score)
	quiz_state = "result"
	_show_quiz()


func _build_quiz_result() -> void:
	var total := int(quiz_result.get("total", 0))
	var correct := int(quiz_result.get("correct", 0))
	var score := int(quiz_result.get("score", 0))
	footer_text = "A 确认   B 返回"
	var scope_label := "本课测验"
	ui.label(screen_root, "%s · %d%%" % [scope_label, score], Rect2(40, 96, 300, 60), 34, ui.GOLD if score >= 60 else ui.RED)
	ui.label(screen_root, "答对 %d / %d" % [correct, total], Rect2(340, 108, 260, 40), 22, ui.TEXT)
	var verdict := "通过！继续加油。" if score >= 60 else "未到 60 分，建议重读知识总结再试。"
	ui.label(screen_root, verdict, Rect2(40, 164, 560, 30), 16, ui.GREEN if score >= 60 else ui.MUTED)
	var items := [
		{"text": "重新测验", "action": "retry", "enabled": true},
		{"text": "继续学习本课", "action": "reader_back", "enabled": true},
		{"text": "回到课表", "action": "units", "enabled": true},
		{"text": "回到首页", "action": "home", "enabled": true},
	]
	_build_menu(items, Rect2(180, 228, 360, 40), 46, 0)


func _show_result(section_id: String, correct: int, total: int, reading_only: bool) -> void:
	_clear_screen()
	screen = "result"
	title_text = "本课完成"
	footer_text = "A 确认   B 返回"
	var detail := "已读完本课，进度已保存。"
	if not reading_only:
		detail = "测验完成。"
	ui.label(screen_root, detail, Rect2(50, 140, 540, 60), 23, ui.GREEN, 1, true)
	_build_menu([
		{"text": "下一课", "action": "next_section", "enabled": current_unit_index + 1 < repo.unit_count()},
		{"text": "回到课表", "action": "units", "enabled": true},
		{"text": "回到首页", "action": "home", "enabled": true},
	], Rect2(180, 230, 360, 44), 50, 0)


func _start_review() -> void:
	var due: Array = progress.due_quiz_ids()
	var items: Array = []
	for unit in repo.units:
		for item in unit.get("quiz", []):
			if due.has(String(item.get("id", ""))):
				items.append(item)
	if items.empty():
		_show_toast("今天没有到期的复习题")
		return
	items.shuffle()
	_start_quiz(items.slice(0, min(12, items.size()) - 1), "review")


# ====================================================== static screens =====

func _show_controls() -> void:
	_clear_screen()
	screen = "controls"
	title_text = "操作说明"
	footer_text = "B 返回首页"
	var rows := [
		["十字键 / 左摇杆", "上下选择，左右翻页"],
		["A", "确认 / 下一页 / 显示答案"],
		["B", "返回上一级"],
		["X", "阅读页直接开始本课测验"],
		["L1 / R1", "上一页 / 下一页"],
		["Select", "回到首页"],
		["Start", "退出到 PortMaster"],
	]
	for index in range(rows.size()):
		var y := 72 + index * 48
		ui.panel(screen_root, Rect2(48, y, 544, 40), ui.PANEL, ui.LINE, 8)
		ui.label(screen_root, rows[index][0], Rect2(64, y + 4, 220, 32), 17, ui.GOLD)
		ui.label(screen_root, rows[index][1], Rect2(290, y + 4, 290, 32), 17, ui.TEXT)


func _show_about() -> void:
	_clear_screen()
	screen = "about"
	title_text = "关于与版权"
	footer_text = "B 返回首页"
	var meta: Dictionary = repo.meta
	var unit_count: int = repo.unit_count()
	var question_count := 0
	for unit in repo.units:
		question_count += unit.get("quiz", []).size()
	var lines := [
		["本应用", "School Buddy · R36S 小学全科学习"],
		["内容来源", "%s（%s）" % [String(meta.get("sourceTitle", "聪聪学堂")), String(meta.get("source", "congcong-school"))]],
		["作者", String(meta.get("author", "wuwangzhang1216"))],
		["网址", String(meta.get("sourceUrl", "https://github.com/wuwangzhang1216/congcong-school"))],
		["授权", "MIT（内容随库分发，保留上游署名）"],
		["收录", "4 科 %d 本教材 · %d 课 · %d 题" % [repo.textbooks.size(), unit_count, question_count]],
		["说明", "内容版权归原作者所有，本应用为个人学习用途的离线阅读器。"],
	]
	for index in range(lines.size()):
		var y := 72 + index * 50
		ui.label(screen_root, lines[index][0], Rect2(40, y, 110, 44), 15, ui.GOLD)
		var label := ui.label(screen_root, lines[index][1], Rect2(158, y, 452, 46), 14, ui.TEXT, 0, true)
		label.autowrap = true


func _show_reset_confirm() -> void:
	_clear_screen()
	screen = "reset"
	title_text = "确认清除"
	footer_text = "A 确认清除   B 取消"
	ui.panel(screen_root, Rect2(100, 150, 440, 190), Color("2a2220"), ui.RED, 16)
	ui.label(screen_root, "确定清除全部学习记录？", Rect2(120, 178, 400, 50), 23, ui.TEXT, 1)
	ui.label(screen_root, "学习进度、测验成绩与复习队列都会被删除", Rect2(120, 232, 400, 32), 15, ui.MUTED, 1)
	ui.label(screen_root, "A 确定    B 取消", Rect2(120, 288, 400, 32), 19, ui.GOLD, 1)


# ====================================================== dispatch ===========

func _activate_menu() -> void:
	if menu_index < 0 or menu_index >= menu_meta.size():
		return
	var item: Dictionary = menu_meta[menu_index]
	if not bool(item.get("enabled", true)):
		return
	match String(item.get("action", "")):
		"continue": _open_continue()
		"track": _track_menu_item(String(item.get("track", "")))
		"grade":
			current_grade = int(item.get("grade", 0))
			list_page = 0
			_show_textbooks()
		"textbook":
			current_textbook_id = String(item.get("textbook", ""))
			list_page = 0
			_show_units()
		"unit": _open_unit(String(item.get("unit", "")))
		"review": _start_review()
		"answer": _answer_question(int(item.get("index", 0)))
		"self_ok": _self_assess(true)
		"self_bad": _self_assess(false)
		"retry":
			var scope := quiz_scope
			var items2: Array = []
			if scope == "review":
				_start_review()
				return
			else:
				var unit: Dictionary = repo.unit_by_id(scope)
				items2 = unit.get("quiz", [])
			_start_quiz(items2, scope)
		"reader_back": _show_reader()
		"units": _show_units()
		"next_section":
			current_unit_index = min(repo.unit_count() - 1, current_unit_index + 1)
			_open_unit(String(repo.units[current_unit_index].get("id", "")))
		"controls": _show_controls()
		"about": _show_about()
		"reset": _show_reset_confirm()
		"home": _show_home()
