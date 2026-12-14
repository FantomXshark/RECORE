extends CanvasLayer
## RE:CORE / Part 8: Archive UI (scenes/ui/archive_ui.tscn).
##
## Opened from the "Архив" station of the base hub (E in range) or directly
## with [method open]. Joins the "pause_menus" group: opening it pauses the
## SceneTree and closes other modal menus; closing it (button, Esc or E) lifts
## the pause it owns and emits [signal closed] (the base hub listens to it to
## reserve the E key for a few physics frames so the same press cannot reopen
## the station).
##
## Contents:
##   - left: the list of OPEN entries (SaveManager.unlocked_lore, validated and
##     ordered by the ArchiveEntries catalog). Only unlocked entries appear;
##     the list is rebuilt on every open(), so entries unlocked during an
##     expedition show up immediately;
##   - right: the reader (category + title + scrollable body text) and a note
##     listing locked entries with the hint how to unlock each one;
##   - header counter "Открыто: N / M" and a close button.
##
## Tests / tools: is_open(), open(), close(), select_entry(id) ->
## get_listed_ids(), get_selected_entry_id(), get_reading_title(),
## get_reading_text(), get_reading_meta(), get_locked_note_text().

signal entry_selected(entry_id: String)
signal closed

@onready var _root: Control = $Root
@onready var _counter_label: Label = $Root/Panel/Margin/Layout/Header/CounterLabel
@onready var _entry_list: VBoxContainer = $Root/Panel/Margin/Layout/Body/LeftColumn/ListScroll/EntryList
@onready var _reader_scroll: ScrollContainer = $Root/Panel/Margin/Layout/Body/Reader/ReaderScroll
@onready var _entry_meta: Label = $Root/Panel/Margin/Layout/Body/Reader/EntryMeta
@onready var _entry_title: Label = $Root/Panel/Margin/Layout/Body/Reader/EntryTitle
@onready var _entry_body: Label = $Root/Panel/Margin/Layout/Body/Reader/ReaderScroll/EntryBody
@onready var _locked_note: Label = $Root/Panel/Margin/Layout/Body/Reader/LockedNote
@onready var _close_button: Button = $Root/Panel/Margin/Layout/Footer/CloseButton

var _is_open: bool = false
var _owns_pause: bool = false
var _selected_id: String = ""
var _listed_ids: Array[String] = []
var _buttons: Dictionary = {}
var _entry_buttons: Array[Button] = []
var _button_group: ButtonGroup = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_root.theme = RecoreUITheme.make_theme()
	_close_button.pressed.connect(close)
	_is_open = false
	_root.visible = false
	_counter_label.text = "Открыто: 0 / %d" % ArchiveEntries.count()


func _exit_tree() -> void:
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return
	# E (interact) doubles as "close" here, like Esc; the press is consumed.
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact"):
		close()
		get_viewport().set_input_as_handled()


# --- Public API ------------------------------------------------------------------

func is_open() -> bool:
	return _is_open


## Opens the Archive and pauses the game. Re-opening while already open only
## refreshes the list.
func open() -> void:
	if _is_open:
		refresh()
		return
	_close_other_pause_menus()
	_is_open = true
	_root.visible = true
	refresh()
	if _listed_ids.is_empty():
		_show_empty_state()
	elif _listed_ids.has(_selected_id):
		select_entry(_selected_id)
	else:
		select_entry(_listed_ids[0])
	var tree: SceneTree = get_tree()
	if tree != null and not tree.paused:
		tree.paused = true
		_owns_pause = true
	print("[ARCHIVE] Архив открыт: доступно записей %d из %d." % [_listed_ids.size(), ArchiveEntries.count()])


func close() -> void:
	if not _is_open:
		return
	_is_open = false
	_root.visible = false
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false
	closed.emit()


## Rebuilds the list of open entries from SaveManager and updates the counter.
func refresh() -> void:
	_listed_ids = _collect_unlocked_ids()
	_clear_buttons()
	_button_group = ButtonGroup.new()
	for entry_id in _listed_ids:
		var entry: LoreEntry = ArchiveEntries.get_entry(entry_id)
		if entry == null:
			continue
		var button := Button.new()
		button.name = "Entry_%s" % entry_id
		button.text = entry.title
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.button_group = _button_group
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0.0, 52.0)
		button.add_theme_font_size_override("font_size", 16)
		button.pressed.connect(_on_entry_pressed.bind(entry_id))
		_entry_list.add_child(button)
		_buttons[entry_id] = button
		_entry_buttons.append(button)
	_counter_label.text = "Открыто: %d / %d" % [_listed_ids.size(), ArchiveEntries.count()]


## Shows an open entry in the reader. Returns false for a locked or unknown id.
func select_entry(entry_id: String) -> bool:
	if not _listed_ids.has(entry_id):
		return false
	var entry: LoreEntry = ArchiveEntries.get_entry(entry_id)
	if entry == null:
		return false
	_selected_id = entry_id
	if _buttons.has(entry_id):
		var button: Button = _buttons[entry_id] as Button
		button.set_pressed_no_signal(true)
		for other_id in _buttons:
			if other_id != entry_id:
				(_buttons[other_id] as Button).set_pressed_no_signal(false)
	_entry_meta.text = "%s  ·  %s" % [entry.category.to_upper(), _progress_text(entry_id)]
	_entry_meta.add_theme_color_override("font_color", entry.accent_color.lightened(0.2))
	_entry_title.text = entry.title
	_entry_body.text = entry.body
	_locked_note.text = get_locked_note_text()
	_reader_scroll.set_deferred("scroll_vertical", 0)
	entry_selected.emit(entry_id)
	return true


func get_listed_ids() -> Array[String]:
	return _listed_ids.duplicate()


func get_selected_entry_id() -> String:
	return _selected_id


func get_reading_title() -> String:
	return _entry_title.text


func get_reading_text() -> String:
	return _entry_body.text


func get_reading_meta() -> String:
	return _entry_meta.text


## Hint block under the reader: lists the entries that are still locked.
func get_locked_note_text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	var locked_count: int = 0
	for entry in ArchiveEntries.get_entries():
		if _listed_ids.has(entry.id):
			continue
		locked_count += 1
		var hint: String = entry.unlock_hint if not entry.unlock_hint.is_empty() else entry.get_condition_title()
		lines.append("▸ «%s» — %s" % [entry.title, hint])
	if locked_count == 0:
		return "Все записи Архива открыты."
	return "Закрыто записей: %d.\n%s" % [locked_count, "\n".join(lines)]


## Number of entry buttons currently in the list (tests / tools).
func get_entry_button_count() -> int:
	return _entry_buttons.size()


# --- Internals -------------------------------------------------------------------

func _collect_unlocked_ids() -> Array[String]:
	var result: Array[String] = []
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager == null:
		return result
	for entry_id in ArchiveEntries.get_ids():
		if bool(save_manager.call("has_lore", entry_id)):
			result.append(entry_id)
	return result


func _progress_text(entry_id: String) -> String:
	var index: int = _listed_ids.find(entry_id) + 1
	return "Запись %d из %d" % [index, _listed_ids.size()]


func _show_empty_state() -> void:
	_selected_id = ""
	_entry_meta.text = "АРХИВ ПУСТ"
	_entry_title.text = "Записей пока нет"
	_entry_body.text = "Исследуйте Забытые руины — Архив пополнится сам."
	_locked_note.text = get_locked_note_text()


func _clear_buttons() -> void:
	for button in _entry_buttons:
		if is_instance_valid(button):
			if button.get_parent() == _entry_list:
				_entry_list.remove_child(button)
			button.queue_free()
	_entry_buttons.clear()
	_buttons.clear()


func _on_entry_pressed(entry_id: String) -> void:
	if not select_entry(entry_id):
		return
	var entry: LoreEntry = ArchiveEntries.get_entry(entry_id)
	if entry != null:
		print("[ARCHIVE] Выбрана запись: «%s»." % entry.title)


func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if bool(node.call("is_open")):
			node.call("close")
