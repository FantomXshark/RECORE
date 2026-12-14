class_name DungeonGenerator
extends RefCounted
## RE:CORE / Part 5: seeded, room-based dungeon generator.
##
## Input: an integer seed and an optional config Dictionary (see
## [constant DEFAULT_CONFIG]). Output: a plain data Dictionary describing the
## whole dungeon (see [method generate]); the generator never instantiates
## scenes, so it can be tested headless and reused by any manager.
##
## Algorithm
## ---------
## 1. Composition. The room count is picked from [config] (clamped to 5..8 by
##    default) and split into 1 start + C combat + T treasure + 1 boss rooms.
##    Because start + boss + 3..5 combat + 1..2 treasure is at least 6 rooms,
##    the effective minimum is 6 rooms (a 5-room request is raised to 6).
## 2. Placement. Rooms are placed on a tile grid, starting from the start room
##    at (0, 0). Every new room is attached to a random existing room on one
##    of its still-free door sides, so that its opposite centred door faces the
##    parent's door with exactly `gap_tiles` free tiles between the floors.
##    A placement is rejected when the floor rectangles (inflated by half the
##    gap) intersect any existing room or leave the map bounds. After random
##    attempts the generator falls back to an exhaustive shuffled candidate
##    list; if even that fails the whole generation is retried (same RNG
##    stream, still deterministic for the seed).
## 3. Boss. The boss room is placed last, always as a child of the deepest
##    room (the largest Euclidean distance breaks ties), so its BFS distance
##    from the start is strictly the largest - it is the farthest room.
## 4. Corridors. Every tree edge becomes one straight corridor: rooms are
##    door-to-door aligned, so the corridor floor rectangle runs from the
##    centre of one door to the centre of the other (through both wall gaps).
##    Two side-wall rectangles (WALL_THICKNESS thick) frame it.
## 5. Spawning data. Every room gets a spawn list derived from its RoomData:
##    enemies, chests (treasure rooms only), decor, the player start (start
##    room) and the exit portal (boss room). World coordinates are included;
##    the DungeonManager spawns these only after the room geometry has been
##    built. Since Part 6 every combat-room enemy gets a random archetype from
##    ENEMY_TYPES ("scout", "guardian" or "hunter"); the first enemy of the
##    boss room is flagged "boss" (Ruin Guardian) and its extra guards get a
##    random archetype too. The rolls happen after the layout is fixed and use
##    [member _rng], so layouts stay deterministic for a seed.
##
## Determinism: every random decision uses [member _rng] (RandomNumberGenerator)
## seeded with the integer seed; global randf()/shuffle()/noise() are never
## used, so the same seed + config always yields identical data.

# --- Geometry constants (mirrored in RoomData) ------------------------------
const TILE_SIZE: int = RoomData.TILE_SIZE
const WALL_THICKNESS: float = RoomData.WALL_THICKNESS
const CORRIDOR_WIDTH: float = RoomData.CORRIDOR_WIDTH
## Radius around the boss-room portal that counts as "reached the exit" (px).
const EXIT_RADIUS: float = 56.0

# --- Room types -------------------------------------------------------------
const TYPE_START: String = "start"
const TYPE_COMBAT: String = "combat"
const TYPE_TREASURE: String = "treasure"
const TYPE_BOSS: String = "boss"
const ROOM_TYPES: Array[String] = [TYPE_START, TYPE_COMBAT, TYPE_TREASURE, TYPE_BOSS]
## Human-readable (Russian) names used in logs and tests.
const ROOM_TYPE_TITLES: Dictionary = {
	TYPE_START: "стартовая",
	TYPE_COMBAT: "боевая",
	TYPE_TREASURE: "сокровищница",
	TYPE_BOSS: "босс",
}

# --- Grid directions --------------------------------------------------------
const DIRECTIONS: Array[String] = ["N", "E", "S", "W"]
const OPPOSITE: Dictionary = {"N": "S", "S": "N", "E": "W", "W": "E"}

## Part 6: enemy archetypes that can spawn in combat rooms (and as the extra
## guards of the boss room). One is picked per enemy spawn with the generator's
## own RNG, so the choice is deterministic for a seed. The boss room's first
## enemy spawn is always the boss variant "boss".
const ENEMY_TYPES: Array[String] = ["scout", "guardian", "hunter"]

## Room library: room type -> RoomData resource paths. Add more .tres files to
## a list to give the generator more layouts to choose from for that type.
const LIBRARY_PATHS: Dictionary = {
	TYPE_START: ["res://scenes/rooms/library/start_room.tres"],
	TYPE_COMBAT: ["res://scenes/rooms/library/combat_room_small.tres"],
	TYPE_TREASURE: ["res://scenes/rooms/library/treasure_room.tres"],
	TYPE_BOSS: ["res://scenes/rooms/library/boss_room.tres"],
}

## Default configuration. generate(seed, config) merges the passed dictionary
## over these values (unknown keys are kept but ignored by this generator).
const DEFAULT_CONFIG: Dictionary = {
	# Total number of rooms. 0 = random between min_rooms and max_rooms.
	"room_count": 0,
	"min_rooms": 5,
	"max_rooms": 8,
	# Room type ranges. Note: start(1) + boss(1) + min_combat(3) + min_treasure(1)
	# = 6, so the real minimum room count is 6 with these defaults.
	"min_combat_rooms": 3,
	"max_combat_rooms": 5,
	"min_treasure_rooms": 1,
	"max_treasure_rooms": 2,
	# Free tiles between the floors of two aligned rooms (corridor gap).
	# Must be at least 3: the corridor (96 px) plus two wall halves fit in it.
	"gap_tiles": 3,
	# Placement area: floor rectangles must stay inside [-extent, +extent] tiles.
	"map_extent_tiles": 48,
	# Random attempts per room before the exhaustive candidate fallback.
	"max_placement_attempts": 96,
	# Whole-generation retries when a placement fails (stays deterministic).
	"max_generation_attempts": 12,
}

## Seed passed to the last [method generate] call.
var seed: int = 0
## Normalised configuration of the last [method generate] call.
var config: Dictionary = {}
## Last human-readable generation error ("" when the last call succeeded).
var last_error: String = ""

var _rng := RandomNumberGenerator.new()
var _library: Dictionary = {}
var _edges: Array = []


func _init(p_seed: int = 0, p_config: Dictionary = {}) -> void:
	seed = p_seed
	config = _normalize_config(p_config)


# --- Public API -------------------------------------------------------------

## Generates a complete dungeon for `p_seed` and returns its description as a
## Dictionary, or {} when generation failed (see [member last_error]).
##
## Result keys:
##   seed, config, attempt, tile_size, wall_thickness, corridor_width,
##   room_count, room_type_counts {start, combat, treasure, boss},
##   start_room (index), boss_room (index), exit {room, position, radius, tile},
##   bounds (Rect2 of the whole dungeon incl. walls),
##   rooms: Array of room Dictionaries:
##     { index, room_id, type, size (tiles), origin (tiles, Vector2),
##       rect (floor Rect2 px), center (px), doors [{dir, target}],
##       data_path, scene_path, tilemap_data, spawns, player_start, exit,
##       distance (BFS hops from the start room) }
##   corridors: Array of { a, b, a_dir, b_dir, orientation, floor_rect,
##                         walls [Rect2, Rect2], a_door, b_door, center },
##   edges: [{ a, a_dir, b, b_dir }].
##
## Spawn entries: { kind: "enemy"|"chest"|"decor"|"player_start",
##                  tile: Vector2i, position: Vector2,
##                  variant?: "boss"|"scout"|"guardian"|"hunter" }.
## "decor" entries also carry "decor_kind" (e.g. "column", "statue").
func generate(p_seed: int, p_config: Dictionary = {}) -> Dictionary:
	seed = p_seed
	config = _normalize_config(p_config)
	last_error = ""
	_edges.clear()
	_rng.seed = p_seed
	if not _load_library():
		return {}
	var attempts: int = maxi(int(config["max_generation_attempts"]), 1)
	for attempt in range(attempts):
		var result: Dictionary = _try_generate()
		if not result.is_empty():
			result["seed"] = p_seed
			result["config"] = config.duplicate(true)
			result["attempt"] = attempt + 1
			return result
	if last_error.is_empty():
		last_error = "не удалось разместить все комнаты (seed %d)" % p_seed
	return {}


## True when the given tile rectangle would collide with `rooms` or leave the
## map. Exposed for tests / tools; [param rooms] is an Array of room dicts
## with a "rect" Rect2 entry (tile units).
func is_placement_free(rooms: Array, rect_tiles: Rect2, parent_index: int = -1) -> bool:
	if not _rect_in_map(rect_tiles):
		return false
	var inflate: float = float(config["gap_tiles"]) * 0.5
	var grown: Rect2 = rect_tiles.grow(inflate)
	for index in range(rooms.size()):
		if index == parent_index:
			continue
		var other: Rect2 = rooms[index]["rect"]
		if grown.intersects(other.grow(inflate)):
			return false
	return true


# --- Configuration ----------------------------------------------------------

func _normalize_config(override: Dictionary) -> Dictionary:
	var result: Dictionary = DEFAULT_CONFIG.duplicate(true)
	for key in override.keys():
		result[key] = override[key]
	result["min_rooms"] = maxi(int(result["min_rooms"]), 1)
	result["max_rooms"] = maxi(int(result["max_rooms"]), int(result["min_rooms"]))
	result["min_combat_rooms"] = maxi(int(result["min_combat_rooms"]), 1)
	result["max_combat_rooms"] = maxi(int(result["max_combat_rooms"]), int(result["min_combat_rooms"]))
	result["min_treasure_rooms"] = maxi(int(result["min_treasure_rooms"]), 0)
	result["max_treasure_rooms"] = maxi(int(result["max_treasure_rooms"]), int(result["min_treasure_rooms"]))
	result["gap_tiles"] = maxi(int(result["gap_tiles"]), 3)
	result["map_extent_tiles"] = maxi(int(result["map_extent_tiles"]), 8)
	result["max_placement_attempts"] = maxi(int(result["max_placement_attempts"]), 1)
	result["max_generation_attempts"] = maxi(int(result["max_generation_attempts"]), 1)
	return result


func _load_library() -> bool:
	_library.clear()
	for type in LIBRARY_PATHS.keys():
		var entries: Array = []
		for path in LIBRARY_PATHS[type]:
			if not ResourceLoader.exists(path):
				last_error = "не найден ресурс комнаты: %s" % path
				push_error("DungeonGenerator: " + last_error)
				return false
			var data := load(path) as RoomData
			if data == null:
				last_error = "ресурс комнаты не является RoomData: %s" % path
				push_error("DungeonGenerator: " + last_error)
				return false
			entries.append(data)
		if entries.is_empty():
			last_error = "пустая библиотека комнат для типа '%s'" % type
			push_error("DungeonGenerator: " + last_error)
			return false
		_library[type] = entries
	return true


# --- Composition ------------------------------------------------------------

## Picks how many combat / treasure rooms the dungeon has. Total room count is
## kept inside [min_rooms..max_rooms] and inside the feasible range implied by
## the type bounds (start + boss + combat + treasure).
func _pick_composition() -> Dictionary:
	var min_combat: int = int(config["min_combat_rooms"])
	var max_combat: int = int(config["max_combat_rooms"])
	var min_treasure: int = int(config["min_treasure_rooms"])
	var max_treasure: int = int(config["max_treasure_rooms"])
	var fixed_rooms: int = 2  # start + boss
	var feasible_min: int = fixed_rooms + min_combat + min_treasure
	var feasible_max: int = fixed_rooms + max_combat + max_treasure
	# The type bounds win over a too-small room count (5 rooms cannot hold a
	# start, a boss, 3 combat rooms and a treasure room at the same time).
	var total_low: int = feasible_min
	var total_high: int = maxi(total_low, mini(int(config["max_rooms"]), feasible_max))
	var requested: int = int(config["room_count"])
	var total: int = 0
	if requested > 0:
		total = clampi(requested, total_low, total_high)
	else:
		var random_low: int = clampi(int(config["min_rooms"]), total_low, total_high)
		total = _rng.randi_range(random_low, total_high)

	# Every treasure count that leaves a valid combat count for this total.
	var valid_treasure: Array = []
	for treasure in range(min_treasure, max_treasure + 1):
		var combat: int = total - fixed_rooms - treasure
		if combat >= min_combat and combat <= max_combat:
			valid_treasure.append(treasure)
	if valid_treasure.is_empty():
		valid_treasure.append(clampi(total - fixed_rooms - min_combat, min_treasure, max_treasure))
	var treasure_count: int = int(valid_treasure[_rng.randi_range(0, valid_treasure.size() - 1)])
	var combat_count: int = total - fixed_rooms - treasure_count
	combat_count = clampi(combat_count, min_combat, max_combat)
	if combat_count < 1:
		# Degenerate configuration (e.g. zero combat rooms configured): still
		# guarantee at least one combat room between the start and the boss.
		combat_count = maxi(combat_count, 1)
	return {
		"combat": combat_count,
		"treasure": treasure_count,
		"start": 1,
		"boss": 1,
		"total": combat_count + treasure_count + fixed_rooms,
	}


# --- Generation attempt -----------------------------------------------------

func _try_generate() -> Dictionary:
	_edges.clear()
	var composition: Dictionary = _pick_composition()
	var rooms: Array = []

	# 1. Start room at the grid origin.
	var start_pool: Array = _library[TYPE_START]
	var start_data: RoomData = start_pool[_rng.randi_range(0, start_pool.size() - 1)]
	var start_origin := Vector2.ZERO
	var start_rect := Rect2(start_origin, Vector2(start_data.size))
	if not _rect_in_map(start_rect):
		last_error = "стартовая комната не помещается в границы карты"
		return {}
	rooms.append({
		"index": 0,
		"data": start_data,
		"type": TYPE_START,
		"origin": start_origin,
		"rect": start_rect,
		"size": start_data.size,
		"allowed": _data_doors(start_data),
		"doors": [],
		"connections": [],
		"distance": 0,
	})

	# 2. Combat and treasure rooms in a shuffled order.
	var queue: Array = []
	for i in range(int(composition["combat"])):
		queue.append(TYPE_COMBAT)
	for i in range(int(composition["treasure"])):
		queue.append(TYPE_TREASURE)
	_shuffle(queue)
	for type in queue:
		if not _place_room(rooms, String(type)):
			if last_error.is_empty():
				last_error = "не удалось разместить комнату типа '%s'" % String(type)
			return {}

	# 3. Boss room last: attached to the deepest room, as far as possible.
	if not _place_boss(rooms):
		if last_error.is_empty():
			last_error = "не удалось разместить комнату босса"
		return {}

	return _build_output(rooms, composition)


## Tries random (then exhaustive shuffled) attachments of one room of `type`.
func _place_room(rooms: Array, type: String) -> bool:
	var pool: Array = _library.get(type, [])
	if pool.is_empty():
		return false
	var attempts: int = int(config["max_placement_attempts"])
	for attempt in range(attempts):
		var parent_index: int = _rng.randi_range(0, rooms.size() - 1)
		var free_dirs: Array = _free_directions(rooms[parent_index])
		if free_dirs.is_empty():
			continue
		var parent_dir: String = String(free_dirs[_rng.randi_range(0, free_dirs.size() - 1)])
		var data: RoomData = pool[_rng.randi_range(0, pool.size() - 1)]
		var placement: Dictionary = _evaluate_placement(rooms, parent_index, parent_dir, data)
		if placement.is_empty():
			continue
		_commit_room(rooms, placement, type)
		return true

	# Exhaustive fallback: every valid (parent, side, blueprint) candidate in
	# random order. Guarantees that a room is only skipped when no placement
	# exists at all (then the whole attempt is retried).
	var candidates: Array = []
	for parent_index in range(rooms.size()):
		for parent_dir in _free_directions(rooms[parent_index]):
			for data in pool:
				var placement: Dictionary = _evaluate_placement(rooms, parent_index, String(parent_dir), data)
				if not placement.is_empty():
					candidates.append(placement)
	if candidates.is_empty():
		return false
	_shuffle(candidates)
	_commit_room(rooms, candidates[0], type)
	return true


## Boss room: attached only to a room with the maximum BFS distance from the
## start, so the boss room's own distance is strictly larger than the distance
## of every other room. Among those placements the largest Euclidean distance
## from the start wins (ties are broken randomly). When the deepest room(s)
## cannot host the 6x6 boss room, the attempt fails and the whole generation
## is retried with the same RNG stream (still deterministic for the seed).
func _place_boss(rooms: Array) -> bool:
	var pool: Array = _library.get(TYPE_BOSS, [])
	if pool.is_empty():
		return false
	var max_distance: int = -1
	for room in rooms:
		max_distance = maxi(max_distance, int(room["distance"]))
	var best: Array = []
	var best_euclid: float = -1.0
	var start_center: Vector2 = (rooms[0]["rect"] as Rect2).get_center()
	for parent_index in range(rooms.size()):
		var parent: Dictionary = rooms[parent_index]
		if int(parent["distance"]) != max_distance:
			continue
		var free_dirs: Array = _free_directions(parent)
		for parent_dir in free_dirs:
			for data in pool:
				var placement: Dictionary = _evaluate_placement(rooms, parent_index, String(parent_dir), data)
				if placement.is_empty():
					continue
				var euclid: float = (placement["rect"] as Rect2).get_center().distance_to(start_center)
				if euclid > best_euclid + 0.0001:
					best.clear()
					best.append(placement)
					best_euclid = euclid
				elif absf(euclid - best_euclid) <= 0.0001:
					best.append(placement)
	if best.is_empty():
		return false
	var chosen: Dictionary = best[_rng.randi_range(0, best.size() - 1)]
	_commit_room(rooms, chosen, TYPE_BOSS)
	return true


# --- Placement math (tile units) --------------------------------------------

func _data_doors(data: RoomData) -> Array:
	var result: Array = []
	for entry in data.doors:
		var direction: String = String(entry)
		if DIRECTIONS.has(direction) and not result.has(direction):
			result.append(direction)
	return result


## Door sides of `room` that are still unused (and allowed by its blueprint).
func _free_directions(room: Dictionary) -> Array:
	var result: Array = []
	for direction in room["allowed"]:
		if not (room["doors"] as Array).has(direction):
			result.append(direction)
	return result


func _rect_in_map(rect: Rect2) -> bool:
	var extent: float = float(config["map_extent_tiles"])
	return rect.position.x >= -extent and rect.position.y >= -extent \
			and rect.end.x <= extent and rect.end.y <= extent


## Where a child room with blueprint `child_data` lands when attached to the
## `parent_dir` side of `parent` (door-to-door aligned, gap_tiles apart).
func _compute_placement(parent: Dictionary, parent_dir: String, child_data: RoomData) -> Vector2:
	var gap: float = float(config["gap_tiles"])
	var parent_origin: Vector2 = parent["origin"]
	var parent_size: Vector2 = Vector2(parent["size"])
	var child_size: Vector2 = Vector2(child_data.size)
	var parent_door: Vector2 = parent["data"].get_door_offset_tiles(parent_dir)
	var child_door: Vector2 = child_data.get_door_offset_tiles(String(OPPOSITE[parent_dir]))
	match parent_dir:
		"S":
			return Vector2(parent_origin.x + parent_door.x - child_door.x, parent_origin.y + parent_size.y + gap)
		"N":
			return Vector2(parent_origin.x + parent_door.x - child_door.x, parent_origin.y - gap - child_size.y)
		"E":
			return Vector2(parent_origin.x + parent_size.x + gap, parent_origin.y + parent_door.y - child_door.y)
		"W":
			return Vector2(parent_origin.x - gap - child_size.x, parent_origin.y + parent_door.y - child_door.y)
	return Vector2.INF


## Checks one attachment and returns a placement Dictionary, or {} when the
## side is unavailable, the child does not fit the map or the floor rectangles
## collide (with at least gap_tiles clearance between every pair of rooms).
func _evaluate_placement(rooms: Array, parent_index: int, parent_dir: String, data: RoomData) -> Dictionary:
	if parent_index < 0 or parent_index >= rooms.size() or data == null:
		return {}
	if data.size.x <= 0 or data.size.y <= 0:
		return {}
	var parent: Dictionary = rooms[parent_index]
	if not (parent["allowed"] as Array).has(parent_dir) or (parent["doors"] as Array).has(parent_dir):
		return {}
	var child_dir: String = String(OPPOSITE[parent_dir])
	if not _data_doors(data).has(child_dir):
		return {}
	var origin: Vector2 = _compute_placement(parent, parent_dir, data)
	if not origin.is_finite():
		return {}
	var rect := Rect2(origin, Vector2(data.size))
	if not is_placement_free(rooms, rect):
		return {}
	return {
		"parent": parent_index,
		"parent_dir": parent_dir,
		"child_dir": child_dir,
		"data": data,
		"origin": origin,
		"rect": rect,
	}


## Adds a checked placement to `rooms` and records the door edge.
func _commit_room(rooms: Array, placement: Dictionary, type: String) -> int:
	var parent_index: int = int(placement["parent"])
	var child_dir: String = String(placement["child_dir"])
	var parent_dir: String = String(placement["parent_dir"])
	var parent: Dictionary = rooms[parent_index]
	var index: int = rooms.size()
	var data: RoomData = placement["data"]
	var room: Dictionary = {
		"index": index,
		"data": data,
		"type": type,
		"origin": placement["origin"],
		"rect": placement["rect"],
		"size": data.size,
		"allowed": _data_doors(data),
		"doors": [child_dir],
		"connections": [{"dir": child_dir, "to": parent_index}],
		"distance": int(parent["distance"]) + 1,
	}
	(parent["doors"] as Array).append(parent_dir)
	(parent["connections"] as Array).append({"dir": parent_dir, "to": index})
	_edges.append({"a": parent_index, "a_dir": parent_dir, "b": index, "b_dir": child_dir})
	rooms.append(room)
	return index


## Fisher-Yates shuffle driven by the generator's own RNG (Array.shuffle() uses
## the global RNG and would break seed reproducibility).
func _shuffle(array: Array) -> void:
	for i in range(array.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var swap = array[i]
		array[i] = array[j]
		array[j] = swap


# --- Output (pixels) --------------------------------------------------------

func _build_output(rooms: Array, composition: Dictionary) -> Dictionary:
	var rooms_out: Array = []
	var corridors: Array = []
	var type_counts: Dictionary = {TYPE_START: 0, TYPE_COMBAT: 0, TYPE_TREASURE: 0, TYPE_BOSS: 0}
	var boss_index: int = -1
	var exit_info: Dictionary = {}
	var bounds := Rect2()
	var bounds_initialized: bool = false

	for room in rooms:
		var type: String = String(room["type"])
		var data: RoomData = room["data"]
		var origin_px: Vector2 = (room["origin"] as Vector2) * float(TILE_SIZE)
		var floor_rect := Rect2(origin_px, Vector2(data.size) * float(TILE_SIZE))

		var doors_out: Array = []
		for connection in room["connections"]:
			doors_out.append({"dir": String(connection["dir"]), "target": int(connection["to"])})

		var spawn_info: Dictionary = _build_spawns(type, data, floor_rect)
		var exit_entry: Dictionary = {}
		if type == TYPE_BOSS:
			boss_index = int(room["index"])
			var exit_tile: Vector2i = data.get_exit_tile()
			if exit_tile.x < 0 or exit_tile.y < 0 or exit_tile.x >= data.size.x or exit_tile.y >= data.size.y:
				exit_tile = Vector2i(data.size.x / 2, data.size.y / 2)
			var exit_position: Vector2 = _tile_to_world(floor_rect, exit_tile)
			exit_entry = {"room": boss_index, "tile": exit_tile, "position": exit_position, "radius": EXIT_RADIUS}
			exit_info = exit_entry.duplicate(true)

		rooms_out.append({
			"index": int(room["index"]),
			"room_id": data.room_id,
			"type": type,
			"size": data.size,
			"origin": room["origin"],
			"rect": floor_rect,
			"center": floor_rect.get_center(),
			"doors": doors_out,
			"data_path": data.resource_path,
			"scene_path": data.scene_path,
			"tilemap_data": data.tilemap_data.duplicate(true),
			"spawns": spawn_info["spawns"],
			"player_start": spawn_info["player_start"],
			"exit": exit_entry,
			"distance": int(room["distance"]),
		})
		type_counts[type] = int(type_counts.get(type, 0)) + 1

		var room_bounds: Rect2 = floor_rect.grow(WALL_THICKNESS)
		if bounds_initialized:
			bounds = bounds.merge(room_bounds)
		else:
			bounds = room_bounds
			bounds_initialized = true

	# Corridors are built from the placed rooms (door centres are aligned, so
	# each corridor is a straight rectangle; no L-shape is ever necessary).
	for edge in _edges:
		var corridor: Dictionary = _build_corridor(rooms_out, edge)
		corridors.append(corridor)
		bounds = bounds.merge(corridor["floor_rect"])
		for wall in corridor["walls"]:
			bounds = bounds.merge(wall)

	return {
		"seed": 0,
		"tile_size": TILE_SIZE,
		"wall_thickness": WALL_THICKNESS,
		"corridor_width": CORRIDOR_WIDTH,
		"rooms": rooms_out,
		"corridors": corridors,
		"edges": _edges.duplicate(true),
		"room_count": rooms_out.size(),
		"room_type_counts": type_counts,
		"composition": composition.duplicate(true),
		"start_room": 0,
		"boss_room": boss_index,
		"exit": exit_info,
		"bounds": bounds,
	}


## Builds the spawn list and the player start position for one room. Geometry
## is never needed here beyond the floor rectangle; the manager instantiates
## the actual nodes after all rooms and corridors exist.
func _build_spawns(type: String, data: RoomData, floor_rect: Rect2) -> Dictionary:
	var spawns: Array = []
	var player_start: Vector2 = floor_rect.get_center()

	# Enemies: combat rooms and the boss room only. In the boss room the first
	# listed enemy is the boss ("boss" = Ruin Guardian); every other enemy
	# (including all combat-room enemies) gets a random archetype.
	if type == TYPE_COMBAT or type == TYPE_BOSS:
		var enemy_index: int = 0
		for tile in data.get_spawn_tiles("enemies"):
			if not _tile_inside(tile, data.size):
				continue
			var variant: String = "boss" if (type == TYPE_BOSS and enemy_index == 0) else _roll_enemy_type()
			spawns.append({
				"kind": "enemy",
				"tile": tile,
				"position": _tile_to_world(floor_rect, tile),
				"variant": variant,
			})
			enemy_index += 1

	# Chests: treasure rooms only (one or more, from the blueprint).
	if type == TYPE_TREASURE:
		for tile in data.get_spawn_tiles("chests"):
			if not _tile_inside(tile, data.size):
				continue
			spawns.append({"kind": "chest", "tile": tile, "position": _tile_to_world(floor_rect, tile)})

	# Decor: every room (drawn by LibraryRoom from its decor_kinds list).
	for tile in data.get_spawn_tiles("decor"):
		if not _tile_inside(tile, data.size):
			continue
		spawns.append({
			"kind": "decor",
			"tile": tile,
			"position": _tile_to_world(floor_rect, tile),
			"decor_kind": data.get_decor_kind(tile),
		})

	# Player start: start room only.
	if type == TYPE_START:
		var start_tile: Vector2i = data.get_player_start_tile()
		if _tile_inside(start_tile, data.size):
			player_start = _tile_to_world(floor_rect, start_tile)
		spawns.append({"kind": "player_start", "tile": start_tile, "position": player_start})

	return {"spawns": spawns, "player_start": player_start}


## Straight corridor between the aligned doors of edge.a and edge.b. floor_rect
## spans from door centre to door centre (through both wall gaps); the two
## `walls` rectangles are the side walls between the outer wall faces.
func _build_corridor(rooms_out: Array, edge: Dictionary) -> Dictionary:
	var a: Dictionary = rooms_out[int(edge["a"])]
	var b: Dictionary = rooms_out[int(edge["b"])]
	var a_dir: String = String(edge["a_dir"])
	var b_dir: String = String(edge["b_dir"])
	var a_rect: Rect2 = a["rect"]
	var b_rect: Rect2 = b["rect"]
	var half: float = CORRIDOR_WIDTH * 0.5
	var thickness: float = WALL_THICKNESS
	var a_door := Vector2.ZERO
	var b_door := Vector2.ZERO
	var orientation: String = "vertical"
	var floor_rect := Rect2()
	var walls: Array = []

	match a_dir:
		"S":
			var cx_s: float = a_rect.get_center().x
			a_door = Vector2(cx_s, a_rect.end.y)
			b_door = Vector2(cx_s, b_rect.position.y)
			var y0_s: float = a_door.y + thickness
			var y1_s: float = b_door.y - thickness
			floor_rect = Rect2(cx_s - half, a_door.y, CORRIDOR_WIDTH, b_door.y - a_door.y)
			walls = [
				Rect2(cx_s - half - thickness, y0_s, thickness, y1_s - y0_s),
				Rect2(cx_s + half, y0_s, thickness, y1_s - y0_s),
			]
		"N":
			var cx_n: float = a_rect.get_center().x
			a_door = Vector2(cx_n, a_rect.position.y)
			b_door = Vector2(cx_n, b_rect.end.y)
			var y0_n: float = b_door.y + thickness
			var y1_n: float = a_door.y - thickness
			floor_rect = Rect2(cx_n - half, b_door.y, CORRIDOR_WIDTH, a_door.y - b_door.y)
			walls = [
				Rect2(cx_n - half - thickness, y0_n, thickness, y1_n - y0_n),
				Rect2(cx_n + half, y0_n, thickness, y1_n - y0_n),
			]
		"E":
			orientation = "horizontal"
			var cy_e: float = a_rect.get_center().y
			a_door = Vector2(a_rect.end.x, cy_e)
			b_door = Vector2(b_rect.position.x, cy_e)
			var x0_e: float = a_door.x + thickness
			var x1_e: float = b_door.x - thickness
			floor_rect = Rect2(a_door.x, cy_e - half, b_door.x - a_door.x, CORRIDOR_WIDTH)
			walls = [
				Rect2(x0_e, cy_e - half - thickness, x1_e - x0_e, thickness),
				Rect2(x0_e, cy_e + half, x1_e - x0_e, thickness),
			]
		"W":
			orientation = "horizontal"
			var cy_w: float = a_rect.get_center().y
			a_door = Vector2(a_rect.position.x, cy_w)
			b_door = Vector2(b_rect.end.x, cy_w)
			var x0_w: float = b_door.x + thickness
			var x1_w: float = a_door.x - thickness
			floor_rect = Rect2(b_door.x, cy_w - half, a_door.x - b_door.x, CORRIDOR_WIDTH)
			walls = [
				Rect2(x0_w, cy_w - half - thickness, x1_w - x0_w, thickness),
				Rect2(x0_w, cy_w + half, x1_w - x0_w, thickness),
			]

	return {
		"a": int(edge["a"]),
		"b": int(edge["b"]),
		"a_dir": a_dir,
		"b_dir": b_dir,
		"orientation": orientation,
		"floor_rect": floor_rect,
		"walls": walls,
		"a_door": a_door,
		"b_door": b_door,
		"center": floor_rect.get_center(),
	}


## Picks one of ENEMY_TYPES with the generator's RNG (deterministic per seed).
func _roll_enemy_type() -> String:
	return ENEMY_TYPES[_rng.randi_range(0, ENEMY_TYPES.size() - 1)]


func _tile_inside(tile: Vector2i, size: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < size.x and tile.y < size.y


func _tile_to_world(floor_rect: Rect2, tile: Vector2i) -> Vector2:
	return floor_rect.position + (Vector2(tile) + Vector2(0.5, 0.5)) * float(TILE_SIZE)
