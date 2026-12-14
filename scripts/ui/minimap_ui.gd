class_name MinimapUI
extends Control
## RE:CORE / Part 5: minimal dungeon minimap (optional UI).
##
## Draws only the rooms the player has already visited (plus the corridors
## between two visited rooms). Room letters: С - старт, Б - бой, К - сундук,
## В - босс. The current room is outlined in white. The DungeonManager feeds
## the minimap through setup(), mark_visited() and set_current().

const TYPE_COLORS: Dictionary = {
	"start": Color(0.298039, 0.843137, 0.909804, 1.0),
	"combat": Color(0.352941, 0.560784, 0.94902, 1.0),
	"treasure": Color(1.0, 0.784314, 0.341176, 1.0),
	"boss": Color(1.0, 0.36, 0.36, 1.0),
}
const TYPE_LETTERS: Dictionary = {
	"start": "С",
	"combat": "Б",
	"treasure": "К",
	"boss": "В",
}
const BG_COLOR: Color = Color(0.027, 0.043, 0.078, 0.86)
const BORDER_COLOR: Color = Color(0.24, 0.36, 0.55, 0.9)
const ROOM_FILL_COLOR: Color = Color(0.12, 0.19, 0.31, 0.96)
const CORRIDOR_COLOR: Color = Color(0.25, 0.34, 0.5, 0.95)
const TITLE_COLOR: Color = Color(0.78, 0.88, 0.97, 0.95)
const DIM_COLOR: Color = Color(0.55, 0.66, 0.8, 0.9)
const CURRENT_OUTLINE_COLOR: Color = Color(1.0, 1.0, 1.0, 0.92)

const TITLE_HEIGHT: float = 26.0
const MARGIN: float = 12.0

var _data: Dictionary = {}
var _visited: Dictionary = {}
var _current_room: int = -1


## Binds the minimap to a freshly generated dungeon (clears visited rooms).
func setup(dungeon_data: Dictionary) -> void:
	_data = dungeon_data
	_visited.clear()
	_current_room = -1
	queue_redraw()


## Marks a room as visited (it becomes visible on the map).
func mark_visited(room_index: int) -> void:
	if room_index < 0 or _visited.has(room_index):
		return
	_visited[room_index] = true
	queue_redraw()


## Highlights the room the player is currently in (-1 while in a corridor).
func set_current(room_index: int) -> void:
	if _current_room == room_index:
		return
	_current_room = room_index
	queue_redraw()


## Removes every room from the map (no dungeon loaded).
func clear_minimap() -> void:
	_data = {}
	_visited.clear()
	_current_room = -1
	queue_redraw()


func get_visited_count() -> int:
	return _visited.size()


func is_room_visited(room_index: int) -> bool:
	return _visited.has(room_index)


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR, true)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, 2.0)
	var font: Font = get_theme_default_font()
	var title: String = "КАРТА ПОДЗЕМЕЛЬЯ"
	if not _data.is_empty():
		title = "КАРТА ПОДЗЕМЕЛЬЯ  ·  SEED %d" % int(_data.get("seed", 0))
	draw_string(font, Vector2(MARGIN, 20.0), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - MARGIN * 2.0, 13, TITLE_COLOR)

	if _data.is_empty():
		draw_string(font, Vector2(MARGIN, 46.0), "нет данных", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, DIM_COLOR)
		return
	var bounds: Rect2 = _data.get("bounds", Rect2())
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var area := Rect2(MARGIN, TITLE_HEIGHT + 6.0, size.x - MARGIN * 2.0, size.y - TITLE_HEIGHT - MARGIN - 6.0)
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		return
	var scale_factor: float = minf(area.size.x / bounds.size.x, area.size.y / bounds.size.y)
	var map_size: Vector2 = bounds.size * scale_factor
	var offset: Vector2 = area.position + (area.size - map_size) * 0.5
	var rooms: Array = _data.get("rooms", [])
	var corridor_pixel_width: float = maxf(2.0, float(_data.get("corridor_width", 96.0)) * scale_factor)

	# Corridors first (only between two visited rooms), rooms on top.
	for corridor in _data.get("corridors", []):
		var a: int = int(corridor["a"])
		var b: int = int(corridor["b"])
		if not (_visited.has(a) and _visited.has(b)):
			continue
		var from_center: Vector2 = _to_map(rooms[a]["center"], bounds, offset, scale_factor)
		var to_center: Vector2 = _to_map(rooms[b]["center"], bounds, offset, scale_factor)
		draw_line(from_center, to_center, CORRIDOR_COLOR, corridor_pixel_width, true)

	for room in rooms:
		var index: int = int(room["index"])
		if not _visited.has(index):
			continue
		var floor_rect: Rect2 = room["rect"]
		var top_left: Vector2 = offset + (floor_rect.position - bounds.position) * scale_factor
		var rect := Rect2(top_left, floor_rect.size * scale_factor)
		var type: String = String(room["type"])
		var type_color: Color = TYPE_COLORS.get(type, ROOM_FILL_COLOR)
		draw_rect(rect, ROOM_FILL_COLOR, true)
		draw_rect(rect, type_color, false, 2.0)
		# Accent strip along the top edge marks the room type at a glance.
		draw_rect(Rect2(rect.position + Vector2(1.0, 1.0), Vector2(rect.size.x - 2.0, minf(4.0, rect.size.y * 0.16))), type_color, true)
		if index == _current_room:
			draw_rect(rect.grow(2.0), CURRENT_OUTLINE_COLOR, false, 2.0)
		var letter: String = String(TYPE_LETTERS.get(type, "?"))
		if rect.size.x >= 20.0 and rect.size.y >= 20.0:
			var text_size: Vector2 = font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12)
			var text_position: Vector2 = rect.position + (rect.size - text_size) * 0.5 + Vector2(0.0, text_size.y * 0.32)
			draw_string(font, text_position, letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, TITLE_COLOR)


func _to_map(world_position: Vector2, bounds: Rect2, offset: Vector2, scale_factor: float) -> Vector2:
	return offset + (world_position - bounds.position) * scale_factor
