class_name TestRoom
extends Node2D
## Test room for FOUNDATION / Parts 1-4.
##
## Part 4: the scene also holds one Chest instance (position 620, 560) and the
## InventoryUI CanvasLayer; enemies and chests spawn loot_drop.tscn nodes into
## this room. The HUD hint lists the inventory key (I / Tab) and interaction
## (E) as well.
##
## Responsibilities:
## - draw the procedural floor (background, plates, grid, spawn pad, markings);
## - clamp the player's camera to the outer wall bounds so the view never leaves
##   the room;
## - keep the HUD health label in sync with the player;
## - keep the HUD energy label in sync with the Core autoload (Part 3): shows
##   the energy pool and what Q / E / R would currently activate (a combination
##   overrides Q). The CoreUI menu itself is a child of the room scene.
##
## Walls, obstacles, lamps and their colliders are explicit nodes in
## test_room.tscn. Their outer wall faces follow this formula:
##   outer bounds = room_size + wall_thickness on every side, centred on (0, 0).
## Keep the scene geometry in sync when changing the exports below.
##
## The Part 2 test enemy is a plain instance "TestEnemy" of
## res://scenes/enemies/test_enemy.tscn in test_room.tscn (position 480, 100).

@export_group("Layout")
## Playable floor size, excluding walls.
@export var room_size: Vector2 = Vector2(2560.0, 1440.0)
## Thickness of the border walls (walls are centred on the floor edge).
@export var wall_thickness: float = 48.0
## Spacing of the background grid in pixels. The room size should divide by it.
@export var grid_step: float = 80.0

@onready var _player: PlayerController = get_node_or_null("Player") as PlayerController
@onready var _health_label: Label = get_node_or_null("HUD/HealthLabel") as Label
@onready var _energy_label: Label = get_node_or_null("HUD/EnergyLabel") as Label

## The Core autoload, resolved by node path (works in test scripts too).
var _core: CoreSystem = null

# Floor palette (cool, low-contrast so actors and lamps stay readable).
const FLOOR_COLOR := Color("0f182a")
const FLOOR_PLATE_COLOR := Color("132138")
const GRID_COLOR := Color("1a2b45")
const GRID_MAJOR_COLOR := Color("243a5c")
const CYAN_GLOW := Color(0.3, 0.84, 0.91, 0.35)
const GUIDE_COLOR := Color(0.16, 0.31, 0.49, 0.7)


func _ready() -> void:
	_core = get_node_or_null("/root/Core") as CoreSystem
	_apply_camera_bounds()
	_connect_health_label()
	_connect_core_hud()
	queue_redraw()


func _connect_core_hud() -> void:
	if _energy_label == null or _core == null:
		return
	if not _core.energy_changed.is_connected(_on_core_energy_changed):
		_core.energy_changed.connect(_on_core_energy_changed)
	if not _core.loadout_changed.is_connected(_on_core_loadout_changed):
		_core.loadout_changed.connect(_on_core_loadout_changed)
	_update_core_hud(_core.energy, _core.max_energy)


func _on_core_energy_changed(current: float, maximum: float) -> void:
	_update_core_hud(current, maximum)


func _on_core_loadout_changed(_slots: Array) -> void:
	_update_core_hud(_core.energy, _core.max_energy)


## HUD line: energy pool plus the current meaning of each core key.
func _update_core_hud(current: float, maximum: float) -> void:
	if _energy_label == null or _core == null:
		return
	var key_texts: PackedStringArray = PackedStringArray()
	for slot_index in range(_core.MAX_SLOTS):
		var ability: Dictionary = _core.get_ability_for_slot(slot_index)
		var title: String = "—"
		if not ability.is_empty():
			title = String(ability.get("title", "—"))
		key_texts.append("%s: %s" % [_core.get_slot_key_name(slot_index), title])
	_energy_label.text = "ЭНЕРГИЯ %d / %d    ·    %s" % [
		int(floorf(current)), int(roundf(maximum)), "    ·    ".join(key_texts)
	]


func _connect_health_label() -> void:
	if _player == null or _health_label == null:
		return
	_player.health_changed.connect(_on_player_health_changed)
	_on_player_health_changed(_player.health, _player.max_health)


func _on_player_health_changed(current: int, maximum: int) -> void:
	if _health_label != null:
		_health_label.text = "HP %d / %d" % [current, maximum]


## Outer rectangle covered by the border walls. The camera is clamped to it.
func get_room_bounds() -> Rect2:
	var half_thickness: Vector2 = Vector2.ONE * wall_thickness * 0.5
	return Rect2(-(room_size * 0.5) - half_thickness, room_size + half_thickness * 2.0)


func _apply_camera_bounds() -> void:
	if _player == null:
		push_warning("TestRoom: node 'Player' is missing, camera limits were not applied.")
		return
	_player.configure_camera_limits(get_room_bounds())


# --- Procedural floor -------------------------------------------------------

func _draw() -> void:
	var half: Vector2 = room_size * 0.5
	draw_rect(Rect2(-half, room_size), FLOOR_COLOR)
	_draw_floor_plates(half)
	_draw_grid(half)
	_draw_floor_markings(half)
	_draw_center_pad()


## Alternating 4x4-cell floor plates break up the large empty floor.
func _draw_floor_plates(half: Vector2) -> void:
	var cols: int = int(roundf(room_size.x / grid_step))
	var rows: int = int(roundf(room_size.y / grid_step))
	for gx in range(0, cols, 4):
		for gy in range(0, rows, 4):
			if ((gx >> 2) + (gy >> 2)) % 2 == 0:
				continue
			var origin: Vector2 = Vector2(
				-half.x + float(gx) * grid_step,
				-half.y + float(gy) * grid_step
			)
			var plate_size: Vector2 = Vector2(
				minf(4.0 * grid_step, room_size.x - float(gx) * grid_step),
				minf(4.0 * grid_step, room_size.y - float(gy) * grid_step)
			)
			draw_rect(Rect2(origin, plate_size), FLOOR_PLATE_COLOR)


func _draw_grid(half: Vector2) -> void:
	var cols: int = int(roundf(room_size.x / grid_step))
	var rows: int = int(roundf(room_size.y / grid_step))

	for i in range(cols + 1):
		var x: float = -half.x + float(i) * grid_step
		var color: Color = GRID_MAJOR_COLOR if i % 4 == 0 else GRID_COLOR
		draw_line(Vector2(x, -half.y), Vector2(x, half.y), color, 2.0)

	for j in range(rows + 1):
		var y: float = -half.y + float(j) * grid_step
		var color: Color = GRID_MAJOR_COLOR if j % 4 == 0 else GRID_COLOR
		draw_line(Vector2(-half.x, y), Vector2(half.x, y), color, 2.0)


func _draw_floor_markings(half: Vector2) -> void:
	# Dashed guide lanes along both axes.
	draw_dashed_line(
		Vector2(-half.x + 120.0, 0.0), Vector2(-320.0, 0.0),
		GUIDE_COLOR, 3.0, 26.0, true, true
	)
	draw_dashed_line(
		Vector2(320.0, 0.0), Vector2(half.x - 120.0, 0.0),
		GUIDE_COLOR, 3.0, 26.0, true, true
	)
	draw_dashed_line(
		Vector2(0.0, -half.y + 120.0), Vector2(0.0, -320.0),
		GUIDE_COLOR, 3.0, 26.0, true, true
	)
	draw_dashed_line(
		Vector2(0.0, 320.0), Vector2(0.0, half.y - 120.0),
		GUIDE_COLOR, 3.0, 26.0, true, true
	)

	# Corner brackets frame the playable area.
	var margin: float = 72.0
	_draw_corner_bracket(Vector2(-half.x + margin, -half.y + margin), 1.0, 1.0)
	_draw_corner_bracket(Vector2(half.x - margin, -half.y + margin), -1.0, 1.0)
	_draw_corner_bracket(Vector2(-half.x + margin, half.y - margin), 1.0, -1.0)
	_draw_corner_bracket(Vector2(half.x - margin, half.y - margin), -1.0, -1.0)


func _draw_corner_bracket(corner: Vector2, dir_x: float, dir_y: float) -> void:
	var arm: float = 56.0
	draw_line(corner, corner + Vector2(dir_x * arm, 0.0), CYAN_GLOW, 5.0, true)
	draw_line(corner, corner + Vector2(0.0, dir_y * arm), CYAN_GLOW, 5.0, true)


## Circular spawn pad at world origin: rings, segmented outer arc and cross ticks.
func _draw_center_pad() -> void:
	draw_circle(Vector2.ZERO, 190.0, Color("112038"), true, -1.0, true)
	draw_circle(Vector2.ZERO, 172.0, Color("16283f"), true, -1.0, true)
	draw_arc(Vector2.ZERO, 190.0, 0.0, TAU, 96, CYAN_GLOW, 3.0, true)

	for index in range(12):
		var start_angle: float = TAU * float(index) / 12.0 + 0.06
		var end_angle: float = TAU * float(index + 1) / 12.0 - 0.06
		draw_arc(Vector2.ZERO, 160.0, start_angle, end_angle, 16, Color(0.3, 0.84, 0.91, 0.28), 4.0, true)

	var tick_color := Color(0.3, 0.84, 0.91, 0.25)
	draw_line(Vector2(-132.0, 0.0), Vector2(-72.0, 0.0), tick_color, 3.0, true)
	draw_line(Vector2(72.0, 0.0), Vector2(132.0, 0.0), tick_color, 3.0, true)
	draw_line(Vector2(0.0, -132.0), Vector2(0.0, -72.0), tick_color, 3.0, true)
	draw_line(Vector2(0.0, 72.0), Vector2(0.0, 132.0), tick_color, 3.0, true)
