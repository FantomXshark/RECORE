extends CanvasLayer
## RE:CORE / Part 7: pause menu with manual save (scenes/ui/pause_menu.tscn).
##
## Opened with Esc ("ui_cancel") when no other modal menu is open. Closes with
## Esc or the "Продолжить" button. The menu pauses the SceneTree; this layer
## runs in PROCESS_MODE_ALWAYS. It joins the "pause_menus" group, so opening
## the inventory / core / progression menu closes it automatically and Esc is
## first offered to whichever modal is already open.
##
## Buttons:
##   - Продолжить      - close the menu and resume the game;
##   - Сохранить игру  - manual save: SaveManager.save_game("manual");
##   - Выйти из игры   - save ("quit") and quit the application.
## The location line shows whether the player is at the base or in a dungeon.

const TEXT_DIM := Color(0.62, 0.72, 0.85, 0.95)
const TEXT_GOOD := Color("7cf0c8")
const TEXT_WARN := Color("ff8a7a")

@onready var _root: Control = $Root
@onready var _location_label: Label = $Root/Panel/Margin/Layout/LocationLabel
@onready var _resume_button: Button = $Root/Panel/Margin/Layout/ResumeButton
@onready var _save_button: Button = $Root/Panel/Margin/Layout/SaveButton
@onready var _quit_button: Button = $Root/Panel/Margin/Layout/QuitButton
@onready var _status_label: Label = $Root/Panel/Margin/Layout/StatusLabel

var _is_open: bool = false
var _owns_pause: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	for button in [_resume_button, _save_button, _quit_button]:
		if button != null:
			button.focus_mode = Control.FOCUS_NONE
	_resume_button.pressed.connect(close)
	_save_button.pressed.connect(_on_save_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_status_label.text = ""
	_status_label.add_theme_color_override("font_color", TEXT_DIM)


func _exit_tree() -> void:
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


# --- Open / close ------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _is_open:
		close()
		get_viewport().set_input_as_handled()
	elif not _any_other_menu_open():
		open()
		get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _is_open


func open() -> void:
	if _is_open:
		return
	_close_other_pause_menus()
	_is_open = true
	_root.visible = true
	_status_label.text = ""
	_status_label.add_theme_color_override("font_color", TEXT_DIM)
	if _location_label != null:
		_location_label.text = "Локация: %s" % _location_name()
	var tree: SceneTree = get_tree()
	if tree != null and not tree.paused:
		tree.paused = true
		_owns_pause = true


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


func _any_other_menu_open() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			return true
	return false


func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			node.call("close")


func _location_name() -> String:
	var tree: SceneTree = get_tree()
	if tree == null:
		return "—"
	if tree.get_first_node_in_group("dungeon_manager") != null:
		return "Подземелье (прогресс подземелья не сохраняется)"
	if tree.get_first_node_in_group("base_hub") != null:
		return "База «Убежище руин»"
	return "—"


# --- Buttons -----------------------------------------------------------------

func _on_save_pressed() -> void:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager == null:
		_set_status("Система сохранений недоступна.", TEXT_WARN)
		return
	if save_manager.save_game("manual"):
		_set_status("Сохранено: %s" % Time.get_time_string_from_system(), TEXT_GOOD)
		print("[PAUSE] Ручное сохранение выполнено.")
	else:
		_set_status("Ошибка сохранения: %s" % String(save_manager.get_last_error()), TEXT_WARN)


func _on_quit_pressed() -> void:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager != null:
		save_manager.save_game("quit")
	print("[PAUSE] Выход из игры.")
	get_tree().quit()


func _set_status(text: String, color: Color) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)
