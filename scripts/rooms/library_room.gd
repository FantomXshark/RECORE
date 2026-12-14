class_name LibraryRoom
extends Node2D
## RE:CORE / Part 5-6: one placed instance of a room-library blueprint, styled
## as a room of the "Забытые руины" (Forgotten Ruins) biome.
##
## Library scenes (scenes/rooms/library/*.tscn) are thin shells around this
## script and a RoomData resource (.tres). The DungeonManager instantiates the
## scene, sets [member room_data] and [member open_doors] and then adds it to
## the tree under its generated position (the node origin is the centre of the
## playable floor).
##
## On _ready() the room builds itself from the blueprint:
##   - four border walls (StaticBody2D "Walls" on the World layer, built from
##     RectangleShape2D colliders); every side listed in [member open_doors]
##     gets a centred CORRIDOR_WIDTH gap, exactly where the corridor meets it;
##   - the floor, painted with tiles of the Forgotten Ruins atlas
##     (assets/tilesets/forgotten_ruins_tileset.tres): checker of two stone
##     flagstones, plus deterministic cracked / mossy / broken variants. The
##     focal tile of a room is special: rune plate in the start room and in the
##     boss room, mosaic in the treasure room, dark rune dais in the boss room;
##   - decor from [member RoomData.decor_kinds] drawn from the same atlas
##     (columns, broken columns, statues, rubble, urns, braziers, rune stones)
##     with painted shadows falling to the bottom-right. Columns, statues,
##     braziers and rune stones also get a round World-layer collider
##     ("DecorBodies"), so they block the player, enemies and projectiles;
##   - atmospheric lighting: a colored PointLight2D per room (teal start,
##     violet combat/boss, amber treasure) and one teal light per brazier;
##   - corridor-coloured door thresholds and the start pad.
##
## Nothing here is random: every tile variant comes from a hash of the tile
## coordinates and the room id, so a room always looks the same and the
## dungeon seed's reproducibility is untouched. If the atlas is missing, the
## flat palette fallback keeps the room playable.

const WALL_EDGE: float = 8.0
const FLOOR_SHADE_WIDTH: float = 14.0
## Path of the radial light texture used by the room lights.
const LIGHT_TEXTURE_PATH: String = "res://assets/sprites/light_radial.png"
## Texture scale of the main room light (256 px texture -> ~1075 px pool).
const ROOM_LIGHT_SCALE: float = 4.2
## Texture scale of a brazier light (~512 px pool).
const BRAZIER_LIGHT_SCALE: float = 2.0

## Fallback palette (used when a key is missing from RoomData.tilemap_data and
## when the tile atlas cannot be loaded).
const DEFAULT_PALETTE: Dictionary = {
	"tile_size": 128,
	"floor_color": Color(0.101961, 0.12549, 0.203922, 1.0),
	"floor_alt_color": Color(0.12549, 0.156863, 0.247059, 1.0),
	"grid_color": Color(0.176471, 0.215686, 0.333333, 1.0),
	"wall_color": Color(0.14902, 0.172549, 0.266667, 1.0),
	"wall_highlight": Color(0.27451, 0.317647, 0.458824, 1.0),
	"wall_shadow": Color(0.043137, 0.054902, 0.101961, 1.0),
	"accent_color": Color(0.309804, 0.878431, 0.815686, 1.0),
	"accent_soft": Color(0.309804, 0.878431, 0.815686, 0.32),
	"pad_color": Color(0.086275, 0.109804, 0.180392, 1.0),
}

## Main light profile per room type: [color, energy].
const ROOM_LIGHTS: Dictionary = {
	"start": [Color(0.36, 0.9, 0.84), 0.55],
	"combat": [Color(0.56, 0.5, 1.0), 0.5],
	"treasure": [Color(1.0, 0.8, 0.52), 0.5],
	"boss": [Color(0.72, 0.45, 1.0), 0.45],
}
## Colour of brazier flames' light.
const BRAZIER_LIGHT_COLOR: Color = Color(0.36, 0.92, 0.86)
const BRAZIER_LIGHT_ENERGY: float = 0.95

## Blueprint of this room. The library scene presets it from its .tres; the
## DungeonManager may overwrite it with the same resource before adding the node.
@export var room_data: RoomData = null

## Door sides that are open in this instance ("N", "E", "S", "W"). Set before
## the room enters the tree; sides not listed stay solid walls.
var open_doors: Array = []

var _tile_size: float = 128.0
var _palette: Dictionary = {}
var _half: Vector2 = Vector2.ZERO
var _room_type: String = ""
var _room_hash: int = 0
var _tile_texture: Texture2D = null
var _wall_rects: Array[Rect2] = []
var _walls_body: StaticBody2D = null
var _decor_body: StaticBody2D = null
var _lights: Array[PointLight2D] = []


func _ready() -> void:
	if room_data == null:
		push_warning("LibraryRoom: room_data is not set on '%s'." % name)
		return
	_resolve_palette()
	_room_type = room_data.get_primary_type()
	_room_hash = absi(room_data.room_id.hash())
	_tile_texture = RuinsTiles.get_texture()
	_half = Vector2(room_data.size) * _tile_size * 0.5
	_build_walls()
	_build_decor_colliders()
	_build_lights()
	queue_redraw()


# --- Public API -------------------------------------------------------------

## Floor rectangle in local (room-centred) coordinates.
func get_floor_rect_local() -> Rect2:
	return Rect2(-_half, _half * 2.0)


## True when the given side has an open door gap.
func is_door_open(direction: String) -> bool:
	for entry in open_doors:
		if String(entry) == direction:
			return true
	return false


## Collision shapes built for the walls (local rectangles). Useful for tests.
func get_wall_rects() -> Array[Rect2]:
	return _wall_rects.duplicate()


## The StaticBody2D holding every wall collider (null before _ready).
func get_walls_body() -> StaticBody2D:
	return _walls_body


## The StaticBody2D holding solid decor colliders (null when the room has no
## solid decor).
func get_decor_body() -> StaticBody2D:
	return _decor_body


## PointLight2D nodes created for this room (room light + brazier lights).
func get_lights() -> Array[PointLight2D]:
	return _lights.duplicate()


## True when the room is drawn with the Forgotten Ruins tile atlas.
func uses_tile_atlas() -> bool:
	return _tile_texture != null


# --- Construction -----------------------------------------------------------

func _resolve_palette() -> void:
	_palette = DEFAULT_PALETTE.duplicate()
	if room_data != null:
		for key in room_data.tilemap_data.keys():
			_palette[key] = room_data.tilemap_data[key]
	_tile_size = float(_palette.get("tile_size", 128))


## Wall strips for the four sides. North / south strips include the corners;
## west / east strips span only the floor height so the corners are not doubled.
func _compute_wall_rects() -> Array[Rect2]:
	var thickness: float = RoomData.WALL_THICKNESS
	var gap_half: float = RoomData.CORRIDOR_WIDTH * 0.5
	var half_x: float = _half.x
	var half_y: float = _half.y
	var rects: Array[Rect2] = []

	# North (y from -half_y - thickness to -half_y).
	_add_side_rects(rects, is_door_open("N"),
			-half_x - thickness, -half_y - thickness, half_x * 2.0 + thickness * 2.0, thickness,
			gap_half, half_x + thickness, true)
	# South (y from half_y to half_y + thickness).
	_add_side_rects(rects, is_door_open("S"),
			-half_x - thickness, half_y, half_x * 2.0 + thickness * 2.0, thickness,
			gap_half, half_x + thickness, true)
	# West (x from -half_x - thickness to -half_x).
	_add_side_rects(rects, is_door_open("W"),
			-half_x - thickness, -half_y, thickness, half_y * 2.0,
			gap_half, half_y, false)
	# East (x from half_x to half_x + thickness).
	_add_side_rects(rects, is_door_open("E"),
			half_x, -half_y, thickness, half_y * 2.0,
			gap_half, half_y, false)
	return rects


## Appends one full strip (closed side) or two strips around a centred gap
## (open side). `along_x` says whether the strip runs horizontally.
func _add_side_rects(rects: Array[Rect2], is_open: bool, x: float, y: float,
		width: float, height: float, gap_half: float, along_half: float, along_x: bool) -> void:
	if not is_open:
		if width > 0.0 and height > 0.0:
			rects.append(Rect2(x, y, width, height))
		return
	var segment: float = along_half - gap_half
	if segment <= 0.0:
		return
	if along_x:
		rects.append(Rect2(x, y, segment, height))
		rects.append(Rect2(x + width - segment, y, segment, height))
	else:
		rects.append(Rect2(x, y, width, segment))
		rects.append(Rect2(x, y + height - segment, width, segment))


func _build_walls() -> void:
	_wall_rects = _compute_wall_rects()
	_walls_body = StaticBody2D.new()
	_walls_body.name = "Walls"
	_walls_body.collision_layer = 1
	_walls_body.collision_mask = 0
	add_child(_walls_body)
	for rect in _wall_rects:
		var shape := RectangleShape2D.new()
		shape.size = rect.size
		var collision := CollisionShape2D.new()
		collision.name = "WallShape"
		collision.shape = shape
		collision.position = rect.get_center()
		_walls_body.add_child(collision)


## Round World-layer colliders for solid decor (columns, statues, braziers,
## rune stones). The body is created lazily, only when such decor exists.
func _build_decor_colliders() -> void:
	for entry in room_data.get_decor_entries():
		var kind: String = String(entry["kind"])
		if not RuinsTiles.is_solid_decor(kind):
			continue
		if _decor_body == null:
			_decor_body = StaticBody2D.new()
			_decor_body.name = "DecorBodies"
			_decor_body.collision_layer = 1
			_decor_body.collision_mask = 0
			add_child(_decor_body)
		var shape := CircleShape2D.new()
		shape.radius = RuinsTiles.DECOR_COLLIDER_RADIUS
		var collision := CollisionShape2D.new()
		collision.name = "DecorShape_%s" % str(entry["tile"])
		collision.shape = shape
		collision.position = _tile_center(entry["tile"])
		_decor_body.add_child(collision)


## Atmospheric point lights. Without the light texture (e.g. assets missing)
## the rooms simply stay evenly lit.
func _build_lights() -> void:
	if not ResourceLoader.exists(LIGHT_TEXTURE_PATH):
		return
	var light_texture := load(LIGHT_TEXTURE_PATH) as Texture2D
	if light_texture == null:
		return

	# 1. Main room light in the room colour.
	var profile: Array = ROOM_LIGHTS.get(_room_type, ROOM_LIGHTS["combat"])
	var room_light := PointLight2D.new()
	room_light.name = "RoomLight"
	room_light.texture = light_texture
	room_light.color = profile[0]
	room_light.energy = float(profile[1])
	room_light.texture_scale = ROOM_LIGHT_SCALE
	room_light.position = _focal_position()
	add_child(room_light)
	_lights.append(room_light)

	# 2. One teal light per brazier.
	var brazier_index: int = 0
	for entry in room_data.get_decor_entries():
		if String(entry["kind"]) != "brazier":
			continue
		var brazier_light := PointLight2D.new()
		brazier_light.name = "BrazierLight_%d" % brazier_index
		brazier_light.texture = light_texture
		brazier_light.color = BRAZIER_LIGHT_COLOR
		brazier_light.energy = BRAZIER_LIGHT_ENERGY
		brazier_light.texture_scale = BRAZIER_LIGHT_SCALE
		brazier_light.position = _tile_center(entry["tile"]) + Vector2(0.0, -8.0)
		add_child(brazier_light)
		_lights.append(brazier_light)
		brazier_index += 1


## Local position of the room's focal tile (start pad, chest, exit portal or
## simply the centre) - the main light sits there.
func _focal_position() -> Vector2:
	match _room_type:
		"start":
			return _tile_center(room_data.get_player_start_tile())
		"treasure":
			var chests: Array = room_data.get_spawn_tiles("chests")
			if not chests.is_empty():
				return _tile_center(chests[0])
		"boss":
			return _tile_center(room_data.get_exit_tile())
	return Vector2.ZERO


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if room_data == null:
		return
	if _tile_texture != null:
		_draw_floor_tiles()
	else:
		_draw_floor_flat()
	_draw_floor_shading()
	_draw_thresholds()
	_draw_decor()
	_draw_start_pad()
	_draw_walls()


## Deterministic 0..2^31 hash of a tile position inside this room. Keeps the
## choice of cracked / mossy / broken floor variants reproducible.
func _tile_hash(tx: int, ty: int) -> int:
	var h: int = (tx * 73856093) ^ (ty * 19349663) ^ (_room_hash * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))


## Atlas cell for a floor tile. `tx`/`ty` are tile coordinates inside the room.
func _floor_cell_for(tx: int, ty: int) -> Vector2i:
	# Focal tiles: rune plate / mosaic / boss dais.
	var start_tile: Vector2i = room_data.get_player_start_tile() if _room_type == "start" else Vector2i(-1, -1)
	var exit_tile: Vector2i = room_data.get_exit_tile() if _room_type == "boss" else Vector2i(-1, -1)
	var chest_tiles: Array = room_data.get_spawn_tiles("chests")
	var chest_tile: Vector2i = chest_tiles[0] if (not chest_tiles.is_empty() and _room_type == "treasure") else Vector2i(-1, -1)
	if tx == start_tile.x and ty == start_tile.y:
		return RuinsTiles.floor_cell("rune")
	if tx == chest_tile.x and ty == chest_tile.y:
		return RuinsTiles.floor_cell("mosaic")
	if exit_tile.x >= 0:
		if tx == exit_tile.x and ty == exit_tile.y:
			return RuinsTiles.floor_cell("rune")
		# Dark rune dais: the 2x2 block of tiles just north-west of the exit.
		if tx >= exit_tile.x - 1 and tx <= exit_tile.x and ty >= exit_tile.y - 1 and ty <= exit_tile.y:
			return RuinsTiles.floor_cell("dark")

	var parity: int = (tx + ty) % 2
	var kind: String = "floor_b" if parity == 0 else "floor_a"
	var roll: int = _tile_hash(tx, ty) % 100
	if roll < 13:
		kind = "cracked"
	elif roll < 26:
		kind = "moss"
	elif roll < 32:
		kind = "broken"
	return RuinsTiles.floor_cell(kind)


## Floor painted with 64 px atlas tiles, each drawn at 2x (128 px) so the
## pixel art keeps crisp 2x2 pixels.
func _draw_floor_tiles() -> void:
	var cols: int = room_data.size.x
	var rows: int = room_data.size.y
	for ty in range(rows):
		for tx in range(cols):
			var tile_origin: Vector2 = -_half + Vector2(float(tx), float(ty)) * _tile_size
			var tile_rect := Rect2(tile_origin, Vector2(_tile_size, _tile_size))
			var region: Rect2 = RuinsTiles.region_for_cell(_floor_cell_for(tx, ty))
			draw_texture_rect_region(_tile_texture, tile_rect, region, Color.WHITE)


## Palette fallback floor (Part 5 look), used only when the atlas is missing.
func _draw_floor_flat() -> void:
	var floor_color: Color = _palette["floor_color"]
	var alt_color: Color = _palette["floor_alt_color"]
	var grid_color: Color = _palette["grid_color"]
	var cols: int = room_data.size.x
	var rows: int = room_data.size.y

	for ty in range(rows):
		for tx in range(cols):
			var tile_origin: Vector2 = -_half + Vector2(float(tx), float(ty)) * _tile_size
			var tile_rect := Rect2(tile_origin, Vector2(_tile_size, _tile_size))
			var color: Color = alt_color if (tx + ty) % 2 == 0 else floor_color
			draw_rect(tile_rect, color, true)
			var inset: float = _tile_size * 0.12
			draw_rect(Rect2(tile_origin + Vector2(inset, inset),
					Vector2(_tile_size - inset * 2.0, _tile_size - inset * 2.0)), color, true)

	for i in range(cols + 1):
		var x: float = -_half.x + float(i) * _tile_size
		draw_line(Vector2(x, -_half.y), Vector2(x, _half.y), grid_color, 2.0)
	for j in range(rows + 1):
		var y: float = -_half.y + float(j) * _tile_size
		draw_line(Vector2(-_half.x, y), Vector2(_half.x, y), grid_color, 2.0)


func _draw_floor_shading() -> void:
	var shadow: Color = _palette["wall_shadow"]
	shadow.a = 0.5
	var s: float = FLOOR_SHADE_WIDTH
	# Ambient occlusion along the walls; door gaps skip their threshold.
	for direction in RoomData.DIRECTIONS:
		var gap_half: float = RoomData.CORRIDOR_WIDTH * 0.5 if is_door_open(direction) else 0.0
		match direction:
			"N":
				_draw_shaded_edge(Rect2(-_half.x, -_half.y, _half.x * 2.0, s), gap_half, shadow, true)
			"S":
				_draw_shaded_edge(Rect2(-_half.x, _half.y - s, _half.x * 2.0, s), gap_half, shadow, true)
			"W":
				_draw_shaded_edge(Rect2(-_half.x, -_half.y, s, _half.y * 2.0), gap_half, shadow, false)
			"E":
				_draw_shaded_edge(Rect2(_half.x - s, -_half.y, s, _half.y * 2.0), gap_half, shadow, false)


## Draws one inner-shadow strip, leaving a `gap_half`-wide opening in the
## middle when the side has a door (`horizontal` = true for N/S sides).
func _draw_shaded_edge(rect: Rect2, gap_half: float, color: Color, horizontal: bool) -> void:
	if gap_half <= 0.0:
		draw_rect(rect, color, true)
		return
	if horizontal:
		var center_x: float = rect.position.x + rect.size.x * 0.5
		var left_w: float = maxf(center_x - gap_half - rect.position.x, 0.0)
		var right_x: float = center_x + gap_half
		draw_rect(Rect2(rect.position.x, rect.position.y, left_w, rect.size.y), color, true)
		draw_rect(Rect2(right_x, rect.position.y, maxf(rect.end.x - right_x, 0.0), rect.size.y), color, true)
	else:
		var center_y: float = rect.position.y + rect.size.y * 0.5
		var top_h: float = maxf(center_y - gap_half - rect.position.y, 0.0)
		var bottom_y: float = center_y + gap_half
		draw_rect(Rect2(rect.position.x, rect.position.y, rect.size.x, top_h), color, true)
		draw_rect(Rect2(rect.position.x, bottom_y, rect.size.x, maxf(rect.end.y - bottom_y, 0.0)), color, true)


## Door thresholds: the piece of corridor floor that passes under the wall gap,
## drawn in the corridor colours so each doorway blends into its corridor.
func _draw_thresholds() -> void:
	var thickness: float = RoomData.WALL_THICKNESS
	var width: float = RoomData.CORRIDOR_WIDTH
	var gap_half: float = width * 0.5
	var accent: Color = _palette["accent_soft"]
	for direction in RoomData.DIRECTIONS:
		if not is_door_open(direction):
			continue
		var rect := Rect2()
		match direction:
			"N":
				rect = Rect2(-gap_half, -_half.y - thickness, width, thickness)
			"S":
				rect = Rect2(-gap_half, _half.y, width, thickness)
			"W":
				rect = Rect2(-_half.x - thickness, -gap_half, thickness, width)
			"E":
				rect = Rect2(_half.x, -gap_half, thickness, width)
		draw_rect(rect, RoomData.CORRIDOR_FLOOR_COLOR, true)
		# Thin centre guide and jamb accents along the passage.
		var center := rect.get_center()
		if direction == "N" or direction == "S":
			draw_line(Vector2(center.x, rect.position.y), Vector2(center.x, rect.end.y), RoomData.CORRIDOR_GUIDE_COLOR, 3.0)
			draw_line(Vector2(rect.position.x + 2.0, rect.position.y), Vector2(rect.position.x + 2.0, rect.end.y), accent, 3.0)
			draw_line(Vector2(rect.end.x - 2.0, rect.position.y), Vector2(rect.end.x - 2.0, rect.end.y), accent, 3.0)
		else:
			draw_line(Vector2(rect.position.x, center.y), Vector2(rect.end.x, center.y), RoomData.CORRIDOR_GUIDE_COLOR, 3.0)
			draw_line(Vector2(rect.position.x, rect.position.y + 2.0), Vector2(rect.end.x, rect.position.y + 2.0), accent, 3.0)
			draw_line(Vector2(rect.position.x, rect.end.y - 2.0), Vector2(rect.end.x, rect.end.y - 2.0), accent, 3.0)


## Decor: atlas sprites (2x) with soft painted shadows cast to the bottom-right
## (light comes from the top-left). Without the atlas the Part 5 markers are
## drawn instead.
func _draw_decor() -> void:
	for entry in room_data.get_decor_entries():
		var tile: Vector2i = entry["tile"]
		var kind: String = String(entry["kind"])
		var center: Vector2 = _tile_center(tile)
		if _tile_texture == null:
			_draw_decor_fallback(center)
			continue
		_draw_decor_shadow(center, kind)
		var region: Rect2 = RuinsTiles.region_for_cell(RuinsTiles.decor_cell(kind))
		# The atlas cell is 64 px; it is drawn at 2x across one 128 px tile.
		var sprite_size := Vector2(float(RuinsTiles.CELL_SIZE) * RuinsTiles.DRAW_SCALE, float(RuinsTiles.CELL_SIZE) * RuinsTiles.DRAW_SCALE)
		var sprite_rect := Rect2(center - sprite_size * 0.5, sprite_size)
		draw_texture_rect_region(_tile_texture, sprite_rect, region, Color.WHITE)
		if kind == "brazier":
			# Warm halo around the teal flame.
			draw_circle(center + Vector2(0.0, -14.0), 26.0, Color(0.31, 0.88, 0.82, 0.07), true, -1.0, true)


## Soft drop shadow under a decor sprite. Tall objects cast a longer shadow
## to the bottom-right (single top-left light source).
func _draw_decor_shadow(center: Vector2, kind: String) -> void:
	var shadow := Color(0.02, 0.03, 0.08, 0.42)
	match kind:
		"column", "statue", "rune_stone":
			# Long cast shadow: a diagonal capsule from the base toward SE.
			var from: Vector2 = center + Vector2(4.0, 10.0)
			var to: Vector2 = center + Vector2(26.0, 30.0)
			draw_line(from, to, Color(0.02, 0.03, 0.08, 0.22), 30.0, true)
			_polygon_ellipse(Rect2(center + Vector2(2.0, 8.0), Vector2(54.0, 22.0)), shadow)
			_polygon_ellipse(Rect2(center + Vector2(14.0, 18.0), Vector2(46.0, 18.0)), Color(0.02, 0.03, 0.08, 0.24))
		"brazier":
			_polygon_ellipse(Rect2(center + Vector2(2.0, 6.0), Vector2(46.0, 20.0)), shadow)
			_polygon_ellipse(Rect2(center + Vector2(10.0, 14.0), Vector2(42.0, 16.0)), Color(0.02, 0.03, 0.08, 0.24))
		"broken_column":
			_polygon_ellipse(Rect2(center + Vector2(-2.0, 6.0), Vector2(52.0, 20.0)), shadow)
		"urn":
			_polygon_ellipse(Rect2(center + Vector2(0.0, 12.0), Vector2(34.0, 14.0)), shadow)
		_:
			_polygon_ellipse(Rect2(center + Vector2(-12.0, 4.0), Vector2(52.0, 20.0)), shadow)


## Part 5 marker style (used only when the atlas texture is unavailable).
func _draw_decor_fallback(center: Vector2) -> void:
	var pad_color: Color = _palette["pad_color"]
	var accent: Color = _palette["accent_color"]
	var accent_soft: Color = _palette["accent_soft"]
	var half_plate: float = _tile_size * 0.26
	var plate := Rect2(center - Vector2(half_plate, half_plate), Vector2(half_plate, half_plate) * 2.0)
	draw_rect(plate, pad_color, true)
	draw_rect(plate, accent_soft, false, 2.0)
	var d: float = _tile_size * 0.075
	_polygon([center + Vector2(0.0, -d), center + Vector2(d, 0.0),
			center + Vector2(0.0, d), center + Vector2(-d, 0.0)], Color(accent.r, accent.g, accent.b, 0.7))


## Spawn pad drawn in rooms whose blueprint defines a player_start tile.
func _draw_start_pad() -> void:
	if not room_data.spawn_points.has("player_start"):
		return
	var center: Vector2 = _tile_center(room_data.get_player_start_tile())
	var pad_color: Color = _palette["pad_color"]
	var accent: Color = _palette["accent_color"]
	var radius: float = _tile_size * 0.42
	var fill_color: Color = pad_color.lightened(0.12)
	draw_circle(center, radius, fill_color, true, -1.0, true)
	draw_arc(center, radius, 0.0, TAU, 48, Color(accent.r, accent.g, accent.b, 0.55), 3.0, true)
	draw_arc(center, radius * 0.72, 0.0, TAU, 36, Color(accent.r, accent.g, accent.b, 0.28), 2.0, true)
	for index in range(4):
		var direction: Vector2 = Vector2.RIGHT.rotated(float(index) * PI * 0.5)
		draw_line(center + direction * radius * 0.35, center + direction * radius * 0.62,
				Color(accent.r, accent.g, accent.b, 0.4), 3.0, true)


func _draw_walls() -> void:
	var wall_color: Color = _palette["wall_color"]
	var highlight: Color = _palette["wall_highlight"]
	var shadow: Color = _palette["wall_shadow"]
	var seam := Color(shadow.r, shadow.g, shadow.b, 0.7)
	var brick_light := Color(highlight.r, highlight.g, highlight.b, 0.35)
	for rect in _wall_rects:
		draw_rect(rect, wall_color, true)
		var edge: float = minf(WALL_EDGE, rect.size.y)
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, edge)), highlight, true)
		draw_rect(Rect2(rect.position.x, rect.end.y - edge, rect.size.x, edge), shadow, true)
		# Stone brick seams: two staggered courses of ~64 px blocks.
		if rect.size.x >= rect.size.y:
			var mid_y: float = rect.position.y + rect.size.y * 0.5
			draw_line(Vector2(rect.position.x, mid_y), Vector2(rect.end.x, mid_y), seam, 2.0)
			var x: float = rect.position.x + 24.0
			var index: int = 0
			while x < rect.end.x - 8.0:
				if index % 2 == 0:
					draw_line(Vector2(x, rect.position.y + edge), Vector2(x, mid_y), seam, 2.0)
					draw_line(Vector2(x + 1.0, rect.position.y + edge), Vector2(x + 1.0, mid_y), brick_light, 1.0)
				else:
					draw_line(Vector2(x, mid_y), Vector2(x, rect.end.y - edge), seam, 2.0)
				x += 56.0
				index += 1
		else:
			var mid_x: float = rect.position.x + rect.size.x * 0.5
			draw_line(Vector2(mid_x, rect.position.y), Vector2(mid_x, rect.end.y), seam, 2.0)
			var y: float = rect.position.y + 24.0
			var course: int = 0
			while y < rect.end.y - 8.0:
				if course % 2 == 0:
					draw_line(Vector2(rect.position.x, y), Vector2(mid_x, y), seam, 2.0)
				else:
					draw_line(Vector2(mid_x, y), Vector2(rect.end.x, y), seam, 2.0)
				y += 56.0
				course += 1
		draw_line(Vector2(rect.position.x + 2.0, rect.position.y + edge + 2.0), Vector2(rect.position.x + 2.0, rect.end.y - edge - 2.0), brick_light, 1.0)


func _tile_center(tile: Vector2i) -> Vector2:
	return -_half + (Vector2(tile) + Vector2(0.5, 0.5)) * _tile_size


func _polygon(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)


## Filled ellipse inscribed in `rect` (drawn as a polygon so it can be used for
## soft, flat shadows).
func _polygon_ellipse(rect: Rect2, color: Color) -> void:
	var center: Vector2 = rect.get_center()
	var radii: Vector2 = rect.size * 0.5
	var points := PackedVector2Array()
	for index in range(20):
		var angle: float = TAU * float(index) / 20.0
		points.append(center + Vector2(cos(angle) * radii.x, sin(angle) * radii.y))
	draw_colored_polygon(points, color)
