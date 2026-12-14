extends CanvasLayer
## RE:CORE / Part 7: expedition terminal of the base hub (the "Терминал" station).
##
## Lets the player pick the dungeon parameters and start an expedition:
##   - Seed: empty = random (1..2 000 000 000), or a fixed integer 1..2e9;
##   - Rooms: random (generator default 6..8) or exactly 6 / 7 / 8 rooms.
## Pressing "Начать экспедицию" (or Enter in the seed field) validates the input,
## closes the panel and emits [signal expedition_requested]; base_hub.gd then
## hands the values to DungeonManager and switches to the dungeon scene.
##
## The panel is modal: it joins "pause_menus", pauses the SceneTree while open
## (this layer runs in PROCESS_MODE_ALWAYS) and closes on Esc or "Отмена".

signal expedition_requested(seed_value: int, room_count: int)

## Seed range accepted by the terminal (same range DungeonManager uses).
const SEED_MIN: int = 1
const SEED_MAX: int = 2000000000
## Value of the "Размер подземелья" option -> room_count (0 = generator default).
const ROOM_COUNT_OPTIONS: Array[int] = [0, 6, 7, 8]
const ROOM_COUNT_LABELS: Array[String] = [
	"Случайно (6–8 комнат)", "Ровно 6 комнат", "Ровно 7 комнат", "Ровно 8 комнат",
]
const TEXT_DIM := Color(0.62, 0.72, 0.85, 0.95)
const TEXT_WARN := Color("ff8a7a")

@onready var _root: Control = $Root
@onready var _seed_input: LineEdit = $Root/Panel/Margin/Layout/SeedRow/SeedInput
@onready var _room_option: OptionButton = $Root/Panel/Margin/Layout/RoomsRow/RoomCount
@onready var _start_button: Button = $Root/Panel/Margin/Layout/Buttons/StartButton
@onready var _cancel_button: Button = $Root/Panel/Margin/Layout/Buttons/CancelButton
@onready var _status_label: Label = $Root/Panel/Margin/Layout/StatusLabel

var _is_open: bool = false
var _owns_pause: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	_room_option.clear()
	for label in ROOM_COUNT_LABELS:
		_room_option.add_item(label)
	_room_option.select(0)
	_room_option.focus_mode = Control.FOCUS_NONE
	_start_button.focus_mode = Control.FOCUS_NONE
	_cancel_button.focus_mode = Control.FOCUS_NONE
	_start_button.pressed.connect(start_expedition)
	_cancel_button.pressed.connect(close)
	_seed_input.text_submitted.connect(func(_text: String) -> void: start_expedition())
	_reset_status()


func _exit_tree() -> void:
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


## Uses _input (not _unhandled_input): while the seed LineEdit has keyboard
## focus it consumes Esc, so the form must see the cancel key before the GUI.
func _input(event: InputEvent) -> void:
	if _is_open and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _is_open


func open() -> void:
	if _is_open:
		return
	_close_other_pause_menus()
	_is_open = true
	_root.visible = true
	_reset_status()
	var tree: SceneTree = get_tree()
	if tree != null and not tree.paused:
		tree.paused = true
		_owns_pause = true
	_seed_input.grab_focus()


func close() -> void:
	if not _is_open:
		return
	_is_open = false
	_root.visible = false
	if _seed_input.has_focus():
		_seed_input.release_focus()
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			node.call("close")


func _reset_status() -> void:
	if _status_label != null:
		_status_label.text = "Seed определяет расположение комнат. В подземелье — бой, сокровищницы и босс; выход — портал в комнате босса."
		_status_label.add_theme_color_override("font_color", TEXT_DIM)


func _set_error(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
		_status_label.add_theme_color_override("font_color", TEXT_WARN)


## Selected room count: 0 means "generator default".
func get_selected_room_count() -> int:
	var index: int = _room_option.selected
	if index < 0 or index >= ROOM_COUNT_OPTIONS.size():
		return 0
	return ROOM_COUNT_OPTIONS[index]


## Parses the seed field: empty -> 0 (random); invalid text -> -1.
func parse_seed_text(text: String) -> int:
	var stripped: String = text.strip_edges()
	if stripped.is_empty():
		return 0
	if not stripped.is_valid_int():
		return -1
	var value: int = int(stripped)
	if value < SEED_MIN or value > SEED_MAX:
		return -1
	return value


## Validates the form, closes the panel and emits [signal expedition_requested].
## Returns false (and shows an error in the panel) when the seed is invalid.
func start_expedition() -> bool:
	var seed_value: int = parse_seed_text(_seed_input.text)
	if seed_value < 0:
		_set_error("Seed должен быть целым числом от %d до %d (или оставьте поле пустым)." % [SEED_MIN, SEED_MAX])
		return false
	var room_count: int = get_selected_room_count()
	close()
	print("[BASE] Терминал: запуск экспедиции (seed=%s, комнат=%s)." % [
		"случайный" if seed_value == 0 else str(seed_value),
		"случайно" if room_count == 0 else str(room_count),
	])
	expedition_requested.emit(seed_value, room_count)
	return true


## Text of the hint / error line (test helper).
func get_status_text() -> String:
	return _status_label.text if _status_label != null else ""


## Test helper: set the seed text field directly (bypasses keyboard input).
func set_seed_text(text: String) -> void:
	_seed_input.text = text


## Test helper: choose a room count option by its value (0/6/7/8).
func select_room_count(room_count: int) -> bool:
	for index in range(ROOM_COUNT_OPTIONS.size()):
		if ROOM_COUNT_OPTIONS[index] == room_count:
			_room_option.select(index)
			return true
	return false
