extends CanvasLayer
## RE:CORE / Part 7: small modal popup used by the stub stations (Мастерская and
## Архив). Shows a title, a multi-line text and one "Закрыть" button (Esc also
## closes). It joins "pause_menus" and pauses the SceneTree while open, so it
## behaves like every other modal in the base hub.

## Emitted whenever the popup closes. The base hub uses it to ignore the very
## E press that closed the popup (so the station does not reopen immediately).
signal closed

const TEXT_BODY := Color(0.82, 0.87, 0.95, 0.95)

@onready var _root: Control = $Root
@onready var _title_label: Label = $Root/Panel/Margin/Layout/TitleLabel
@onready var _body_label: Label = $Root/Panel/Margin/Layout/BodyLabel
@onready var _close_button: Button = $Root/Panel/Margin/Layout/CloseButton

var _is_open: bool = false
var _owns_pause: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.pressed.connect(close)


func _exit_tree() -> void:
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _unhandled_input(event: InputEvent) -> void:
	if _is_open and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact")):
		close()
		get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _is_open


## Shows the popup with the given title and body text.
func open(title: String, body: String) -> void:
	if not _is_open:
		_close_other_pause_menus()
		_is_open = true
		_root.visible = true
		var tree: SceneTree = get_tree()
		if tree != null and not tree.paused:
			tree.paused = true
			_owns_pause = true
	_title_label.text = title
	_body_label.text = body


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


func get_title_text() -> String:
	return _title_label.text


func get_body_text() -> String:
	return _body_label.text


func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			node.call("close")
