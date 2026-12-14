class_name RoomData
extends Resource
## RE:CORE / Part 5: data-driven description of one dungeon room.
##
## A RoomData resource is the "blueprint" of a library room. The matching
## library scene (scenes/rooms/library/*.tscn) instantiates LibraryRoom with
## this resource, and DungeonGenerator uses it to place rooms on the dungeon
## grid. Nothing in the data is random: the same RoomData always describes the
## same room, so the generator's RandomNumberGenerator seed fully determines
## the generated dungeon.
##
## Coordinates:
##   - [member size] is the playable floor size in tiles (the walls are added
##     around it and are not part of this size).
##   - door sides are strings "N", "E", "S", "W" and are always centred on the
##     matching side of the floor rectangle.
##   - every tile position in [member spawn_points] is relative to the top-left
##     floor tile (0, 0) .. (size.x - 1, size.y - 1).

## Shared geometry constants (pixels). DungeonGenerator, LibraryRoom and
## DungeonManager all read these so rooms, doors and corridors always match.
const TILE_SIZE: int = 128
const WALL_THICKNESS: float = 48.0
const CORRIDOR_WIDTH: float = 96.0

## Corridor colours shared by LibraryRoom (door thresholds) and DungeonManager
## (corridor floors / side walls), so a doorway blends into its corridor.
const CORRIDOR_FLOOR_COLOR: Color = Color("151b2e")
const CORRIDOR_FLOOR_ALT_COLOR: Color = Color("192036")
const CORRIDOR_GUIDE_COLOR: Color = Color(0.31, 0.88, 0.82, 0.16)
const CORRIDOR_WALL_COLOR: Color = Color("1c2238")
const CORRIDOR_WALL_HIGHLIGHT_COLOR: Color = Color("333d60")
const CORRIDOR_WALL_SHADOW_COLOR: Color = Color("0a0e1c")

## Valid door direction names.
const DIRECTIONS: Array[String] = ["N", "E", "S", "W"]
const OPPOSITE: Dictionary = {"N": "S", "S": "N", "E": "W", "W": "E"}

@export_group("Identity")
## Unique id of the library room, e.g. "start_room", "combat_room_small".
@export var room_id: String = ""
## Room types this blueprint may be used for (see DungeonGenerator.TYPE_*):
## "start", "combat", "treasure", "boss".
@export var allowed_types: Array = []
## Path of the library scene (PackedScene) that renders this room.
@export var scene_path: String = ""

@export_group("Geometry")
## Playable floor size in tiles (walls are not included).
@export var size: Vector2i = Vector2i(4, 4)
## Door sides that may be opened: any subset of "N", "E", "S", "W".
@export var doors: Array = ["N", "E", "S", "W"]

@export_group("Visuals")
## Floor / wall palette and tile size:
## { tile_size, floor_color, floor_alt_color, grid_color, wall_color,
##   wall_highlight, wall_shadow, accent_color, accent_soft, pad_color }
@export var tilemap_data: Dictionary = {}

@export_group("Spawns")
## Tile positions relative to the floor's top-left tile:
## { player_start: Vector2i, enemies: Array[Vector2i], chests: Array[Vector2i],
##   decor: Array[Vector2i], exit: Vector2i (boss room portal tile) }
@export var spawn_points: Dictionary = {}

@export_group("Forgotten Ruins decor")
## Decor archetypes for the tiles listed in spawn_points["decor"], in the same
## order: "column", "broken_column", "statue", "rubble", "urn", "brazier",
## "rune_stone" (see RuinsTiles.DECOR_CELLS). Missing entries fall back to
## "rubble". Only used for drawing/colliders, never for generation logic.
@export var decor_kinds: Array[String] = []


## True when this blueprint may serve the given generator room type.
func supports_type(type_name: String) -> bool:
	for entry in allowed_types:
		if String(entry) == type_name:
			return true
	return false


## True when a door may be opened on the given side ("N" / "E" / "S" / "W").
func has_door(direction: String) -> bool:
	for entry in doors:
		if String(entry) == direction:
			return true
	return false


## Door centre offset from the floor's top-left corner, in tiles.
func get_door_offset_tiles(direction: String) -> Vector2:
	var s: Vector2 = Vector2(size)
	match direction:
		"N":
			return Vector2(s.x * 0.5, 0.0)
		"S":
			return Vector2(s.x * 0.5, s.y)
		"W":
			return Vector2(0.0, s.y * 0.5)
		"E":
			return Vector2(s.x, s.y * 0.5)
	return Vector2.ZERO


## List of spawn tiles of the given kind ("enemies", "chests", "decor").
func get_spawn_tiles(kind: String) -> Array:
	var result: Array = []
	for entry in spawn_points.get(kind, []):
		if entry is Vector2i:
			result.append(entry)
	return result


## Decor entries: [{ "tile": Vector2i, "kind": String }] built from the
## "decor" spawn tiles and the parallel [member decor_kinds] list.
func get_decor_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var tiles: Array = get_spawn_tiles("decor")
	for index in range(tiles.size()):
		var kind: String = "rubble"
		if index < decor_kinds.size() and not String(decor_kinds[index]).is_empty():
			kind = String(decor_kinds[index])
		entries.append({"tile": tiles[index], "kind": kind})
	return entries


## Decor kind for one tile ("rubble" when the tile has no decor or no kind).
func get_decor_kind(tile: Vector2i) -> String:
	var tiles: Array = get_spawn_tiles("decor")
	for index in range(tiles.size()):
		if tiles[index] == tile:
			if index < decor_kinds.size() and not String(decor_kinds[index]).is_empty():
				return String(decor_kinds[index])
			return "rubble"
	return "rubble"


## First entry of [member allowed_types], e.g. "start", "combat", "treasure",
## "boss" ("" when the list is empty).
func get_primary_type() -> String:
	if allowed_types.is_empty():
		return ""
	return String(allowed_types[0])


## Player start tile (start room); falls back to the tile nearest the centre.
func get_player_start_tile() -> Vector2i:
	if spawn_points.has("player_start") and spawn_points["player_start"] is Vector2i:
		return spawn_points["player_start"]
	return Vector2i(size.x / 2, size.y / 2)


## Tile of the dungeon exit portal (boss room); falls back to the room centre.
func get_exit_tile() -> Vector2i:
	if spawn_points.has("exit") and spawn_points["exit"] is Vector2i:
		return spawn_points["exit"]
	return Vector2i(size.x / 2, size.y / 2)


## Converts a tile coordinate to the centre of that tile in floor-local pixels
## (origin = top-left corner of the playable floor).
func tile_to_floor_pixels(tile: Vector2i, tile_size: int = TILE_SIZE) -> Vector2:
	return (Vector2(tile) + Vector2(0.5, 0.5)) * float(tile_size)
