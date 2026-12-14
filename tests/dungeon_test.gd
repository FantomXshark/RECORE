extends SceneTree
## Automated test for RE:CORE FOUNDATION / Part 5 (procedural dungeons).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/dungeon_test.gd
##   godot --path . --fixed-fps 60 --script res://tests/dungeon_test.gd
##
## Covers:
##   1. Room library: 4 RoomData .tres + 4 .tscn, sizes, doors, spawn points,
##      LibraryRoom builds its walls (closed / open sides).
##   2. Generator determinism: same seed -> identical data (independent of the
##      global RNG); different seeds -> different dungeons.
##   3. Generator invariants over 200 seeds: 5-8 rooms (6-8 with defaults),
##      1 start (first), 1 boss (last, strictly farthest), 3-5 combat,
##      1-2 treasure, no overlapping rooms, straight corridors between aligned
##      doors, full connectivity start -> every room (and to the boss).
##   4. Composition config: room_count, treasure bounds, 5 -> 6 promotion.
##   5. Spawn data: enemies / chests only in the right rooms, boss variant,
##      exit portal position.
##   6. Runtime dungeon scene: rooms instantiated from the library, corridor
##      colliders, enemies/chests/portal spawned after geometry, player in the
##      start room, camera limits, HUD.
##   7. Walkability proof: physics shape queries + grid flood fill from the
##      player start to the exit portal (a 15 px radius body fits the way).
##   8. Minimap: only visited rooms are tracked, current room follows the player.
##   9. Same seed: replay_current_seed() rebuilds the identical layout.
##  10. Exit portal (Part 7): completion XP + loot, then back to the base hub.
##  11. Death (Part 7): back to the base hub, inventory / level / XP kept.

const GEN_SCRIPT: Script = preload("res://scripts/generation/dungeon_generator.gd")
const DUNGEON_SCENE: PackedScene = preload("res://scenes/dungeons/dungeon_scene.tscn")
const TEST_SEED: int = 424242
const SEED_SCAN: int = 200
const LIBRARY: Dictionary = {
	"start": "res://scenes/rooms/library/start_room",
	"combat": "res://scenes/rooms/library/combat_room_small",
	"treasure": "res://scenes/rooms/library/treasure_room",
	"boss": "res://scenes/rooms/library/boss_room",
}
## Persistent direct children of dungeon_scene.tscn (everything else is runtime).
## Part 6 added BossHealthBar (9 -> 10); Part 7 added ProgressionUI and
## PauseMenu (10 -> 12).
const PERSISTENT_CHILD_COUNT: int = 12
## Part 7: direct persistent children of base_hub.tscn (including the Walls
## body created in _ready). Part 8 added ArchiveUI (12 -> 13).
const HUB_PERSISTENT_CHILDREN: int = 13
## HP of the Part 6 boss (Ruin Guardian, resources/enemies/ruin_guardian_boss.tres).
const BOSS_HEALTH: int = 500
## HP values of the Part 6 enemy archetypes (Scout, Guardian, Hunter).
const ENEMY_HEALTH_VALUES: Array[int] = [30, 80, 50]
const PLAYER_RADIUS_FOR_PATH: float = 15.0
const PATH_GRID_STEP: float = 24.0

var _failures: Array[String] = []
var _passed: int = 0
var _manager: DungeonManager = null
var _player: PlayerController = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE FOUNDATION / Part 5 - procedural dungeon test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])

	_test_library()
	_test_generator_determinism()
	_test_generator_scan()
	_test_composition_config()
	_test_spawn_data()
	await _test_runtime_scene()
	await _test_walkability()
	await _test_minimap_tracking()
	await _test_same_seed_replay()
	await _test_exit_transition()
	await _test_death_transition()
	_cleanup()
	_finish()


func _finish() -> void:
	paused = false
	print("")
	if _failures.is_empty():
		print("RESULT: PASS (%d checks)" % _passed)
		quit(0)
	else:
		print("RESULT: FAIL (%d passed, %d failed)" % [_passed, _failures.size()])
		for failure in _failures:
			print("  FAILED: " + failure)
		quit(1)


func _check(condition: bool, description: String) -> bool:
	if condition:
		_passed += 1
	else:
		_failures.append(description)
		print("  [FAIL] " + description)
	return condition


func _section(title: String) -> void:
	print("\n[%s]" % title)


func _new_generator():
	return GEN_SCRIPT.new()


# ============================================================================
# 1. Room library
# ============================================================================

func _test_library() -> void:
	_section("1/11 Room library: RoomData resources and LibraryRoom scenes")
	var expected := {
		"start": {"size": Vector2i(4, 4), "type": "start", "enemies": 0, "chests": 0},
		"combat": {"size": Vector2i(4, 4), "type": "combat", "enemies": 2, "chests": 0},
		"treasure": {"size": Vector2i(3, 3), "type": "treasure", "enemies": 0, "chests": 1},
		"boss": {"size": Vector2i(6, 6), "type": "boss", "enemies": 3, "chests": 0},
	}
	for key in LIBRARY.keys():
		var base: String = LIBRARY[key]
		var want: Dictionary = expected[key]
		_check(ResourceLoader.exists(base + ".tres"), "%s.tres exists" % base.get_file())
		_check(ResourceLoader.exists(base + ".tscn"), "%s.tscn exists" % base.get_file())
		if not ResourceLoader.exists(base + ".tres") or not ResourceLoader.exists(base + ".tscn"):
			continue
		var data := load(base + ".tres") as RoomData
		_check(data != null, "%s.tres is a RoomData resource" % base.get_file())
		if data == null:
			continue
		_check(data.room_id == base.get_file(), "%s: room_id matches file name (%s)" % [base.get_file(), data.room_id])
		_check(data.size == want["size"], "%s: size is %s tiles (got %s)" % [base.get_file(), str(want["size"]), str(data.size)])
		_check(data.supports_type(String(want["type"])), "%s: allowed_types contains '%s'" % [base.get_file(), want["type"]])
		_check(data.scene_path == base + ".tscn", "%s: scene_path points to its .tscn" % base.get_file())
		for direction in ["N", "E", "S", "W"]:
			_check(data.has_door(direction), "%s: door '%s' is allowed" % [base.get_file(), direction])
		_check(data.get_spawn_tiles("enemies").size() == int(want["enemies"]),
				"%s: %d enemy spawn point(s)" % [base.get_file(), int(want["enemies"])])
		_check(data.get_spawn_tiles("chests").size() == int(want["chests"]),
				"%s: %d chest spawn point(s)" % [base.get_file(), int(want["chests"])])
		_check(not data.tilemap_data.is_empty(), "%s: tilemap_data is filled" % base.get_file())
		_check(int(data.tilemap_data.get("tile_size", 0)) == RoomData.TILE_SIZE,
				"%s: tilemap_data.tile_size == %d" % [base.get_file(), RoomData.TILE_SIZE])

		# The scene instantiates as a LibraryRoom and builds its walls standalone.
		var scene := load(base + ".tscn") as PackedScene
		var room := scene.instantiate() as LibraryRoom
		_check(room != null, "%s.tscn instantiates as LibraryRoom" % base.get_file())
		if room == null:
			continue
		_check(room.room_data == data, "%s.tscn presets its RoomData .tres" % base.get_file())
		root.add_child(room)
		_check(room.get_walls_body() != null, "%s: walls StaticBody2D built" % base.get_file())
		_check(room.get_wall_rects().size() == 4, "%s: 4 solid wall strips with no open doors" % base.get_file())
		_check(room.get_wall_rects().size() == 4 + room.open_doors.size(), "%s: wall strip count matches doors" % base.get_file())
		room.queue_free()
		root.remove_child(room)

	# Spawn point specifics from the task.
	var combat_data := load(LIBRARY["combat"] + ".tres") as RoomData
	_check(combat_data.get_spawn_tiles("enemies").size() == 2 and combat_data.size == Vector2i(4, 4),
			"combat_room_small: 4x4 tiles with exactly 2 enemy spawn points")
	var treasure_data := load(LIBRARY["treasure"] + ".tres") as RoomData
	_check(treasure_data.get_spawn_tiles("chests") == [Vector2i(1, 1)],
			"treasure_room: single chest in the centre tile (1,1) of 3x3")
	var start_data := load(LIBRARY["start"] + ".tres") as RoomData
	_check(start_data.get_spawn_tiles("enemies").is_empty() and start_data.get_spawn_tiles("chests").is_empty(),
			"start_room: safe zone (no enemy or chest spawns)")
	_check(start_data.spawn_points.has("player_start"), "start_room: defines player_start")
	var boss_data := load(LIBRARY["boss"] + ".tres") as RoomData
	_check(boss_data.size == Vector2i(6, 6), "boss_room: 6x6 tiles")
	_check(boss_data.get_exit_tile() == Vector2i(3, 3), "boss_room: exit portal in the centre tile (3,3)")

	# LibraryRoom with open doors: each open side splits its wall into 2 strips.
	var start_scene := load(LIBRARY["start"] + ".tscn") as PackedScene
	var opened := start_scene.instantiate() as LibraryRoom
	opened.open_doors = ["N", "S"]
	root.add_child(opened)
	_check(opened.get_wall_rects().size() == 6, "LibraryRoom: 2 open doors -> 6 wall strips (4 closed sides + 2x2)")
	var walls := opened.get_walls_body()
	_check(walls != null and walls.get_child_count() == 6, "LibraryRoom: 6 wall colliders for 6 strips")
	_check(walls != null and walls.collision_layer == 1 and walls.collision_mask == 0,
			"LibraryRoom: walls live on the World layer (1), mask 0")
	# North wall of a 4x4 room with an open door: gap of 96 px centred on x = 0.
	if opened.get_wall_rects().size() == 6:
		var gap_found := false
		for rect in opened.get_wall_rects():
			if is_equal_approx(rect.position.y, -256.0 - RoomData.WALL_THICKNESS) or is_equal_approx(rect.position.y, -256.0):
				if rect.position.y < -256.0 and is_equal_approx(rect.position.x + rect.size.x, -48.0):
					gap_found = true
					_check(is_equal_approx(rect.end.x - rect.position.x, 256.0 + RoomData.WALL_THICKNESS - 48.0),
							"LibraryRoom: north wall strip ends at the door gap edge (x = -48)")
		_check(gap_found, "LibraryRoom: north wall has a centred 96 px door gap")
	root.remove_child(opened)
	opened.queue_free()


# ============================================================================
# 2. Determinism
# ============================================================================

func _test_generator_determinism() -> void:
	_section("2/11 Generator determinism (same seed -> identical dungeon)")
	var seeds_to_test: Array[int] = [0, 1, 2, 42, 777, 12345, 987654321, 2000000000]
	for seed_value in seeds_to_test:
		var first: Dictionary = _new_generator().generate(seed_value, {})
		var second: Dictionary = _new_generator().generate(seed_value, {})
		_check(not first.is_empty(), "seed %d: generated" % seed_value)
		_check(first == second, "seed %d: two calls return equal data (deep compare)" % seed_value)
		_check(str(first.hash()) == str(second.hash()), "seed %d: data hashes are equal" % seed_value)
		# A generator instance reused for another seed must give the same answer too.
		_check(_new_generator().generate(seed_value, {}) == first, "seed %d: fresh generator instance returns the same data" % seed_value)

	# Determinism must not depend on the global RNG state.
	seed(1)
	var _discard: int = randi()
	var before: Dictionary = _new_generator().generate(TEST_SEED, {})
	seed(999)
	var _discard2: int = randi()
	var after: Dictionary = _new_generator().generate(TEST_SEED, {})
	_check(before == after, "global RNG state does not influence generation")

	# The config dictionary is not mutated by generate().
	var custom_config := {"room_count": 7}
	var _first_custom: Dictionary = _new_generator().generate(TEST_SEED, custom_config)
	_check(custom_config == {"room_count": 7}, "generate() does not mutate the caller's config")

	# Different seeds should normally give different dungeons.
	var signatures: Dictionary = {}
	for s in range(1, 21):
		signatures[_layout_signature(_new_generator().generate(s, {}))] = true
	_check(signatures.size() >= 5, "20 different seeds give many distinct layouts (%d unique)" % signatures.size())


# ============================================================================
# 3. Invariants over many seeds
# ============================================================================

func _test_generator_scan() -> void:
	_section("3/11 Generator invariants over %d seeds" % SEED_SCAN)
	var generated: int = 0
	var min_rooms: int = 999
	var max_rooms: int = 0
	var min_combat: int = 999
	var max_combat: int = 0
	var min_treasure: int = 999
	var max_treasure: int = 0
	var valid_seeds: int = 0
	var attempt_counts: Dictionary = {}
	for seed_value in range(1, SEED_SCAN + 1):
		var gen = _new_generator()
		var data: Dictionary = gen.generate(seed_value, {})
		if data.is_empty():
			_check(false, "seed %d: generator returned no data (%s)" % [seed_value, gen.last_error])
			continue
		generated += 1
		var errors: Array = _validate_dungeon(data)
		if errors.is_empty():
			valid_seeds += 1
		else:
			_check(false, "seed %d: %s" % [seed_value, String(errors[0])])
			if errors.size() > 1:
				print("          (+%d more issue(s) for seed %d)" % [errors.size() - 1, seed_value])
		var counts: Dictionary = data["room_type_counts"]
		min_rooms = mini(min_rooms, int(data["room_count"]))
		max_rooms = maxi(max_rooms, int(data["room_count"]))
		min_combat = mini(min_combat, int(counts.get("combat", 0)))
		max_combat = maxi(max_combat, int(counts.get("combat", 0)))
		min_treasure = mini(min_treasure, int(counts.get("treasure", 0)))
		max_treasure = maxi(max_treasure, int(counts.get("treasure", 0)))
		attempt_counts[int(data["attempt"])] = int(attempt_counts.get(int(data["attempt"]), 0)) + 1
	_check(generated == SEED_SCAN, "all %d scanned seeds generated a dungeon" % SEED_SCAN)
	_check(valid_seeds == SEED_SCAN, "all %d scanned seeds satisfy every invariant" % SEED_SCAN)
	print("  rooms: %d..%d (task range 5-8; start+boss+3..5 combat+1..2 treasure => 6-8)" % [min_rooms, max_rooms])
	print("  combat: %d..%d | treasure: %d..%d | attempts histogram: %s" % [min_combat, max_combat, min_treasure, max_treasure, str(attempt_counts)])
	_check(min_rooms >= 5 and max_rooms <= 8, "room count stays inside 5..8 (%d..%d)" % [min_rooms, max_rooms])
	_check(min_rooms >= 6, "room count respects the type minimums (>= 6, got %d)" % min_rooms)
	_check(min_combat >= 3 and max_combat <= 5, "combat rooms stay inside 3..5 (%d..%d)" % [min_combat, max_combat])
	_check(min_treasure >= 1 and max_treasure <= 2, "treasure rooms stay inside 1..2 (%d..%d)" % [min_treasure, max_treasure])
	_check(min_rooms != max_rooms, "room count actually varies with the seed (%d..%d)" % [min_rooms, max_rooms])

	# Room sizes of a concrete example match the library blueprints.
	var data: Dictionary = _new_generator().generate(TEST_SEED, {})
	_check(not data.is_empty(), "seed %d: generated" % TEST_SEED)
	var expected_sizes := {"start": Vector2i(4, 4), "combat": Vector2i(4, 4), "treasure": Vector2i(3, 3), "boss": Vector2i(6, 6)}
	var sizes_ok := true
	for room in data.get("rooms", []):
		if (room["size"] as Vector2i) != expected_sizes.get(String(room["type"]), Vector2i.ZERO):
			sizes_ok = false
	_check(sizes_ok, "each room uses its library size (4x4 / 4x4 / 3x3 / 6x6 tiles)")
	_check((data.get("rooms", []) as Array).size() >= 6 and data.get("rooms", [])[0]["type"] == "start",
			"room 0 is the start room")
	_check(data.get("rooms", [])[data["boss_room"]]["type"] == "boss", "boss_room index points at the boss room")
	_check(int(data["boss_room"]) == (data["rooms"] as Array).size() - 1, "boss room is the last room")


## Returns a list of human-readable invariant violations (empty = valid).
func _validate_dungeon(data: Dictionary) -> Array:
	var errors: Array = []
	var rooms: Array = data.get("rooms", [])
	var corridors: Array = data.get("corridors", [])
	var edges: Array = data.get("edges", [])
	var config: Dictionary = data.get("config", {})
	var tile: float = float(data.get("tile_size", RoomData.TILE_SIZE))
	var wall_thickness: float = float(data.get("wall_thickness", RoomData.WALL_THICKNESS))
	var corridor_width: float = float(data.get("corridor_width", RoomData.CORRIDOR_WIDTH))
	var gap_tiles: float = float(config.get("gap_tiles", 3))

	# --- Room counts and types ---------------------------------------------
	if rooms.size() < 5 or rooms.size() > 8:
		errors.append("room count %d is outside 5..8" % rooms.size())
	if rooms.size() != int(data.get("room_count", -1)):
		errors.append("room_count field does not match the rooms array")
	var counts := {"start": 0, "combat": 0, "treasure": 0, "boss": 0}
	var start_indices: Array = []
	var boss_indices: Array = []
	for i in range(rooms.size()):
		var room: Dictionary = rooms[i]
		var type: String = String(room["type"])
		if not counts.has(type):
			errors.append("room %d has unknown type '%s'" % [i, type])
			continue
		counts[type] = int(counts[type]) + 1
		if type == "start":
			start_indices.append(i)
		if type == "boss":
			boss_indices.append(i)
		if int(room["index"]) != i:
			errors.append("room %d: index field is %d" % [i, int(room["index"])])
	if counts["start"] != 1:
		errors.append("expected exactly 1 start room, got %d" % counts["start"])
	if counts["boss"] != 1:
		errors.append("expected exactly 1 boss room, got %d" % counts["boss"])
	if counts["combat"] < 3 or counts["combat"] > 5:
		errors.append("combat rooms %d outside 3..5" % counts["combat"])
	if counts["treasure"] < 1 or counts["treasure"] > 2:
		errors.append("treasure rooms %d outside 1..2" % counts["treasure"])
	if not start_indices.is_empty() and int(start_indices[0]) != 0:
		errors.append("start room is not first")
	if not boss_indices.is_empty() and int(boss_indices[0]) != rooms.size() - 1:
		errors.append("boss room is not last")
	if int(data.get("start_room", -1)) != 0:
		errors.append("start_room index is not 0")
	if not boss_indices.is_empty() and int(data.get("boss_room", -1)) != int(boss_indices[0]):
		errors.append("boss_room field does not point at the boss room")

	# --- Geometry -----------------------------------------------------------
	for i in range(rooms.size()):
		var room: Dictionary = rooms[i]
		var rect: Rect2 = room["rect"]
		var expected_rect := Rect2((room["origin"] as Vector2) * tile, Vector2(room["size"] as Vector2i) * tile)
		if not rect.is_equal_approx(expected_rect):
			errors.append("room %d: rect does not match origin * tile size" % i)
		if not rect.has_point(rect.position + Vector2(0.5, 0.5)) or rect.size.x <= 0.0 or rect.size.y <= 0.0:
			errors.append("room %d: invalid floor rect" % i)
	# No two rooms may overlap, and any two floors must be at least `gap` apart
	# (inflated by half the gap, rectangles must not intersect).
	for i in range(rooms.size()):
		for j in range(i + 1, rooms.size()):
			var a: Rect2 = rooms[i]["rect"]
			var b: Rect2 = rooms[j]["rect"]
			if a.grow(gap_tiles * 0.5).intersects(b.grow(gap_tiles * 0.5)):
				errors.append("rooms %d and %d overlap or are closer than %.0f tiles" % [i, j, gap_tiles])
			if a.intersects(b):
				errors.append("rooms %d and %d overlap" % [i, j])

	# --- Corridors ----------------------------------------------------------
	if corridors.size() != edges.size():
		errors.append("corridor count does not match edge count")
	if corridors.size() != rooms.size() - 1:
		errors.append("a dungeon of %d rooms must have %d tree corridors, got %d" % [rooms.size(), rooms.size() - 1, corridors.size()])
	var door_usage: Dictionary = {}
	for ci in range(corridors.size()):
		var corridor: Dictionary = corridors[ci]
		var a_index: int = int(corridor["a"])
		var b_index: int = int(corridor["b"])
		if a_index < 0 or a_index >= rooms.size() or b_index < 0 or b_index >= rooms.size():
			errors.append("corridor %d has an invalid room index" % ci)
			continue
		var a_room: Dictionary = rooms[a_index]
		var b_room: Dictionary = rooms[b_index]
		var a_dir: String = String(corridor["a_dir"])
		var b_dir: String = String(corridor["b_dir"])
		if RoomData.OPPOSITE.get(a_dir, "") != b_dir:
			errors.append("corridor %d: doors %s/%s do not face each other" % [ci, a_dir, b_dir])
		var floor_rect: Rect2 = corridor["floor_rect"]
		var walls: Array = corridor["walls"]
		if walls.size() != 2:
			errors.append("corridor %d: expected 2 side walls" % ci)
		var orientation: String = String(corridor["orientation"])
		if orientation == "vertical":
			if not is_equal_approx(floor_rect.size.x, corridor_width) or floor_rect.size.y <= 0.0:
				errors.append("corridor %d: bad vertical floor rect %s" % [ci, str(floor_rect)])
		elif orientation == "horizontal":
			if not is_equal_approx(floor_rect.size.y, corridor_width) or floor_rect.size.x <= 0.0:
				errors.append("corridor %d: bad horizontal floor rect %s" % [ci, str(floor_rect)])
		else:
			errors.append("corridor %d: unknown orientation '%s'" % [ci, orientation])
		# Door centres lie on the floor boundary of both rooms, aligned with
		# each other, and at the middle of the matching side.
		var a_door: Vector2 = corridor["a_door"]
		var b_door: Vector2 = corridor["b_door"]
		if not _door_matches_room(a_door, a_room["rect"], a_dir, corridor_width):
			errors.append("corridor %d: door does not sit in the middle of room %d's %s side" % [ci, a_index, a_dir])
		if not _door_matches_room(b_door, b_room["rect"], b_dir, corridor_width):
			errors.append("corridor %d: door does not sit in the middle of room %d's %s side" % [ci, b_index, b_dir])
		if orientation == "vertical" and not is_equal_approx(a_door.x, b_door.x):
			errors.append("corridor %d: vertical corridor doors are not aligned" % ci)
		if orientation == "horizontal" and not is_equal_approx(a_door.y, b_door.y):
			errors.append("corridor %d: horizontal corridor doors are not aligned" % ci)
		# The floor spans from door to door.
		var span := floor_rect.grow(0.01)
		if not (span.has_point(a_door) and span.has_point(b_door)):
			errors.append("corridor %d: floor does not span between the two doors" % ci)
		# Clean geometry: corridor floor/walls never cut through room floors or
		# other corridors.
		for ri in range(rooms.size()):
			var room_rect: Rect2 = rooms[ri]["rect"]
			if floor_rect.intersects(room_rect):
				errors.append("corridor %d floor intersects room %d" % [ci, ri])
			for wall in walls:
				if (wall as Rect2).intersects(room_rect):
					errors.append("corridor %d wall intersects room %d" % [ci, ri])
		for other in range(corridors.size()):
			if other == ci:
				continue
			var other_corridor: Dictionary = corridors[other]
			for wall in walls:
				if (wall as Rect2).intersects(other_corridor["floor_rect"]):
					errors.append("corridor %d wall intersects corridor %d floor" % [ci, other])
		# Walls: 48 px thick, positive length, on opposite sides of the floor.
		for wall in walls:
			var wall_rect: Rect2 = wall
			if orientation == "vertical":
				if not is_equal_approx(wall_rect.size.x, wall_thickness) or wall_rect.size.y <= 0.0:
					errors.append("corridor %d: bad vertical side wall %s" % [ci, str(wall_rect)])
			else:
				if not is_equal_approx(wall_rect.size.y, wall_thickness) or wall_rect.size.x <= 0.0:
					errors.append("corridor %d: bad horizontal side wall %s" % [ci, str(wall_rect)])
		if walls.size() == 2:
			var w0: Rect2 = walls[0]
			var w1: Rect2 = walls[1]
			if orientation == "vertical":
				if not (w0.end.x <= floor_rect.position.x + 0.01 and w1.position.x >= floor_rect.end.x - 0.01):
					errors.append("corridor %d: side walls are not on both sides of the floor" % ci)
			else:
				if not (w0.end.y <= floor_rect.position.y + 0.01 and w1.position.y >= floor_rect.end.y - 0.01):
					errors.append("corridor %d: side walls are not on both sides of the floor" % ci)
		# Door bookkeeping: each side is used at most once per room and the
		# room's door list mentions exactly this neighbour.
		_record_door_use(door_usage, a_index, a_dir, b_index, errors, ci)
		_record_door_use(door_usage, b_index, b_dir, a_index, errors, ci)
		for room_index in [a_index, b_index]:
			var room: Dictionary = rooms[room_index]
			var this_dir: String = a_dir if room_index == a_index else b_dir
			var other_index: int = b_index if room_index == a_index else a_index
			var found := false
			for door in room["doors"]:
				if String(door["dir"]) == this_dir and int(door["target"]) == other_index:
					found = true
			if not found:
				errors.append("corridor %d: room %d has no door entry %s -> %d" % [ci, room_index, this_dir, other_index])

	# Each room's door count must equal its number of corridor connections.
	for i in range(rooms.size()):
		if (rooms[i]["doors"] as Array).size() != (door_usage.get(i, []) as Array).size():
			errors.append("room %d: door list size does not match its corridors" % i)
		var seen_dirs: Array = []
		for door in rooms[i]["doors"]:
			if seen_dirs.has(String(door["dir"])):
				errors.append("room %d: two doors on side %s" % [i, String(door["dir"])])
			seen_dirs.append(String(door["dir"]))

	# --- Connectivity + BFS distances ---------------------------------------
	var adjacency: Dictionary = {}
	for i in range(rooms.size()):
		adjacency[i] = []
	for edge in edges:
		var ea: int = int(edge["a"])
		var eb: int = int(edge["b"])
		if not adjacency.has(ea) or not adjacency.has(eb):
			errors.append("edge references an unknown room")
			continue
		(adjacency[ea] as Array).append(eb)
		(adjacency[eb] as Array).append(ea)
	var distances: Dictionary = {0: 0}
	var queue: Array = [0]
	var head: int = 0
	while head < queue.size():
		var current: int = int(queue[head])
		head += 1
		for neighbour in adjacency[current]:
			if not distances.has(int(neighbour)):
				distances[int(neighbour)] = int(distances[current]) + 1
				queue.append(int(neighbour))
	if distances.size() != rooms.size():
		errors.append("only %d of %d rooms are reachable from the start" % [distances.size(), rooms.size()])
	for i in range(rooms.size()):
		if int(rooms[i]["distance"]) != int(distances.get(i, -1)):
			errors.append("room %d: stored distance %d != BFS distance %d" % [i, int(rooms[i]["distance"]), int(distances.get(i, -1))])
	# Boss must be strictly farther from the start than every other room.
	if not boss_indices.is_empty():
		var boss_index: int = int(boss_indices[0])
		var boss_distance: int = int(distances.get(boss_index, -1))
		for i in range(rooms.size()):
			if i != boss_index and int(distances.get(i, 0)) >= boss_distance:
				errors.append("boss (distance %d) is not strictly farther than room %d (distance %d)" % [boss_distance, i, int(distances.get(i, 0))])

	# --- Spawns -------------------------------------------------------------
	for i in range(rooms.size()):
		var room: Dictionary = rooms[i]
		var type: String = String(room["type"])
		var floor_rect: Rect2 = room["rect"]
		var enemies: Array = []
		var chests: Array = []
		var player_starts: Array = []
		for spawn in room["spawns"]:
			var kind: String = String(spawn["kind"])
			var position: Vector2 = spawn["position"]
			var spawn_tile: Vector2i = spawn["tile"]
			# Spawn position == centre of its tile.
			var expected_position: Vector2 = floor_rect.position + (Vector2(spawn_tile) + Vector2(0.5, 0.5)) * tile
			if not position.is_equal_approx(expected_position):
				errors.append("room %d: spawn %s position is not the tile centre" % [i, kind])
			if spawn_tile.x < 0 or spawn_tile.y < 0 or spawn_tile.x >= (room["size"] as Vector2i).x or spawn_tile.y >= (room["size"] as Vector2i).y:
				errors.append("room %d: spawn %s tile %s is outside the room" % [i, kind, str(spawn_tile)])
			if not floor_rect.has_point(position):
				errors.append("room %d: spawn %s is outside the floor rect" % [i, kind])
			match kind:
				"enemy":
					enemies.append(spawn)
				"chest":
					chests.append(spawn)
				"player_start":
					player_starts.append(spawn)
				"decor":
					pass
				_:
					errors.append("room %d: unknown spawn kind '%s'" % [i, kind])
		match type:
			"start":
				if not enemies.is_empty():
					errors.append("start room must not spawn enemies")
				if not chests.is_empty():
					errors.append("start room must not spawn chests")
				if player_starts.size() != 1:
					errors.append("start room must have exactly one player_start spawn")
				elif not (player_starts[0]["position"] as Vector2).is_equal_approx(room["player_start"]):
					errors.append("start room: player_start field differs from the spawn entry")
			"combat":
				if enemies.size() != 2:
					errors.append("combat room %d: expected 2 enemy spawns, got %d" % [i, enemies.size()])
				for enemy in enemies:
					if not GEN_SCRIPT.ENEMY_TYPES.has(String(enemy.get("variant", ""))):
						errors.append("combat room %d: enemy variant must be one of scout/guardian/hunter" % i)
				if not chests.is_empty():
					errors.append("combat room %d: must not spawn chests" % i)
				if not player_starts.is_empty():
					errors.append("combat room %d: must not spawn the player" % i)
			"treasure":
				if not enemies.is_empty():
					errors.append("treasure room %d: must not spawn enemies" % i)
				if chests.size() != 1:
					errors.append("treasure room %d: expected 1 chest spawn, got %d" % [i, chests.size()])
				elif not (chests[0]["position"] as Vector2).is_equal_approx(floor_rect.get_center()):
					errors.append("treasure room %d: chest is not in the centre of the room" % i)
			"boss":
				if enemies.size() != 3:
					errors.append("boss room: expected 3 enemy spawns, got %d" % enemies.size())
				elif String(enemies[0].get("variant", "")) != "boss":
					errors.append("boss room: first enemy must be the boss variant")
				for k in range(1, enemies.size()):
					if not GEN_SCRIPT.ENEMY_TYPES.has(String(enemies[k].get("variant", ""))):
						errors.append("boss room: extra enemies must be scout/guardian/hunter variants")
				if not chests.is_empty():
					errors.append("boss room: must not spawn chests")
				var exit_entry: Dictionary = room.get("exit", {})
				if exit_entry.is_empty():
					errors.append("boss room: no exit data")
				else:
					# The 6x6 boss room has no single centre tile, so the exit
					# tile (3,3) sits half a tile off the exact geometric centre.
					var exit_position: Vector2 = exit_entry["position"]
					if exit_entry["tile"] != Vector2i(3, 3):
						errors.append("boss room: exit tile is not (3,3)")
					if not floor_rect.grow(-(wall_thickness + 1.0)).has_point(exit_position):
						errors.append("boss room: exit portal is too close to the walls")
					if exit_position.distance_to(floor_rect.get_center()) > tile * 1.5:
						errors.append("boss room: exit portal is not in the central area of the room")
					if not exit_position.is_equal_approx(floor_rect.position + (Vector2(exit_entry["tile"]) + Vector2(0.5, 0.5)) * tile):
						errors.append("boss room: exit position is not the centre of its tile")
					if int(exit_entry.get("room", -1)) != i:
						errors.append("boss room: exit.room does not point at the boss room")
					if float(exit_entry.get("radius", 0.0)) != float(data["exit"]["radius"]):
						errors.append("boss room: exit radius differs from the top-level exit entry")
		var exit_top: Dictionary = data.get("exit", {})
		if exit_top.is_empty():
			errors.append("missing top-level exit info")
		elif boss_indices.size() == 1 and int(exit_top.get("room", -1)) != int(boss_indices[0]):
			errors.append("top-level exit.room does not point at the boss room")

	# --- Bounds -------------------------------------------------------------
	var bounds: Rect2 = data.get("bounds", Rect2())
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		errors.append("bounds are empty")
	for room in rooms:
		if not bounds.encloses((room["rect"] as Rect2).grow(wall_thickness - 0.01)):
			errors.append("bounds do not enclose room %d including its walls" % int(room["index"]))
	for corridor in corridors:
		if not bounds.encloses((corridor["floor_rect"] as Rect2)):
			errors.append("bounds do not enclose a corridor floor")
		for wall in corridor["walls"]:
			if not bounds.encloses((wall as Rect2).grow(-0.01)):
				errors.append("bounds do not enclose a corridor wall")
	return errors


func _record_door_use(usage: Dictionary, room_index: int, direction: String, target: int, errors: Array, corridor_index: int) -> void:
	if not usage.has(room_index):
		usage[room_index] = []
	var entry: String = "%s->%d" % [direction, target]
	if (usage[room_index] as Array).has(entry):
		errors.append("corridor %d: duplicate door %s on room %d" % [corridor_index, entry, room_index])
	(usage[room_index] as Array).append(entry)
	for other in usage[room_index]:
		if String(other) != entry and String(other).begins_with(direction + "->"):
			errors.append("corridor %d: room %d uses side %s twice" % [corridor_index, room_index, direction])


func _door_matches_room(door: Vector2, rect: Rect2, direction: String, _corridor_width: float) -> bool:
	var center: Vector2 = rect.get_center()
	match direction:
		"N":
			return is_equal_approx(door.y, rect.position.y) and is_equal_approx(door.x, center.x)
		"S":
			return is_equal_approx(door.y, rect.end.y) and is_equal_approx(door.x, center.x)
		"W":
			return is_equal_approx(door.x, rect.position.x) and is_equal_approx(door.y, center.y)
		"E":
			return is_equal_approx(door.x, rect.end.x) and is_equal_approx(door.y, center.y)
	return false


# ============================================================================
# 4. Composition config
# ============================================================================

func _test_composition_config() -> void:
	_section("4/11 Composition config")
	# Explicit room counts 5..8.
	for requested in [5, 6, 7, 8]:
		var data: Dictionary = _new_generator().generate(TEST_SEED + requested, {"room_count": requested})
		_check(not data.is_empty(), "room_count=%d: generated" % requested)
		if data.is_empty():
			continue
		var errors: Array = _validate_dungeon(data)
		_check(errors.is_empty(), "room_count=%d: invariants hold%s" % [requested, "" if errors.is_empty() else " (%s)" % String(errors[0])])
		if requested == 5:
			_check(int(data["room_count"]) == 6,
					"room_count=5 is raised to 6 (start+boss+3 combat+1 treasure cannot fit in 5 rooms)")
		else:
			_check(int(data["room_count"]) == requested, "room_count=%d is honoured exactly (got %d)" % [requested, int(data["room_count"])])

	# Room count above the maximum is clamped to max_rooms.
	var clamped: Dictionary = _new_generator().generate(TEST_SEED, {"room_count": 12})
	_check(not clamped.is_empty() and int(clamped["room_count"]) == 8,
			"room_count=12 is clamped to max_rooms=8 (got %s)" % str(clamped.get("room_count", -1)))

	# Force two treasure rooms in a 7-room dungeon: 1 start + 1 boss + 3 combat + 2 treasure.
	var two_treasures: Dictionary = _new_generator().generate(TEST_SEED, {
		"room_count": 7, "min_treasure_rooms": 2, "max_treasure_rooms": 2,
	})
	_check(not two_treasures.is_empty(), "forced 2 treasure rooms: generated")
	if not two_treasures.is_empty():
		var counts: Dictionary = two_treasures["room_type_counts"]
		_check(int(two_treasures["room_count"]) == 7 and int(counts["treasure"]) == 2 and int(counts["combat"]) == 3,
				"room_count=7 with 2 treasure rooms -> 3 combat rooms")
		_check(_validate_dungeon(two_treasures).is_empty(), "forced 2 treasure rooms: invariants hold")

	# Config variation changes the result deterministically for the same seed.
	var default_data: Dictionary = _new_generator().generate(TEST_SEED, {})
	var custom_data: Dictionary = _new_generator().generate(TEST_SEED, {"room_count": 8})
	_check(_layout_signature(default_data) != _layout_signature(custom_data) or int(default_data["room_count"]) != int(custom_data["room_count"]),
			"a different config changes the generated dungeon for the same seed")
	_check(_new_generator().generate(TEST_SEED, {"room_count": 8}) == custom_data,
			"custom config stays deterministic for the same seed")

	# Every composition has exactly 1 start and 1 boss room for many seeds/configs.
	var composition_ok := true
	for s in range(1, 41):
		for cfg in [{}, {"room_count": 6}, {"room_count": 8}, {"room_count": 7, "min_treasure_rooms": 2, "max_treasure_rooms": 2}]:
			var data: Dictionary = _new_generator().generate(s, cfg)
			var counts: Dictionary = data.get("room_type_counts", {})
			if data.is_empty() or int(counts.get("start", 0)) != 1 or int(counts.get("boss", 0)) != 1 \
					or int(counts.get("combat", 0)) < 3 or int(counts.get("combat", 0)) > 5 \
					or int(counts.get("treasure", 0)) < 1 or int(counts.get("treasure", 0)) > 2:
				composition_ok = false
	_check(composition_ok, "40 seeds x 4 configs: composition always 1 start / 1 boss / 3-5 combat / 1-2 treasure")


# ============================================================================
# 5. Spawn data
# ============================================================================

func _test_spawn_data() -> void:
	_section("5/11 Spawn data")
	var data: Dictionary = _new_generator().generate(TEST_SEED, {})
	var rooms: Array = data.get("rooms", [])
	_check(not rooms.is_empty(), "seed %d: generated for spawn checks" % TEST_SEED)
	if rooms.is_empty():
		return
	var enemy_total: int = 0
	var chest_total: int = 0
	var boss_variants: int = 0
	for room in rooms:
		for spawn in room["spawns"]:
			match String(spawn["kind"]):
				"enemy":
					enemy_total += 1
					if String(spawn.get("variant", "normal")) == "boss":
						boss_variants += 1
				"chest":
					chest_total += 1
	var counts: Dictionary = data["room_type_counts"]
	_check(enemy_total == int(counts["combat"]) * 2 + 3,
			"enemy spawns = 2 per combat room + 3 in the boss room (%d)" % enemy_total)
	_check(chest_total == int(counts["treasure"]), "chest spawns = 1 per treasure room (%d)" % chest_total)
	_check(boss_variants == 1, "exactly one enemy is flagged as the boss variant")
	# Start room's player start is inside the start room and not inside a wall.
	var start_room: Dictionary = rooms[0]
	var start_pos: Vector2 = start_room["player_start"]
	_check((start_room["rect"] as Rect2).grow(-1.0).has_point(start_pos), "player start lies inside the start room floor")
	var start_wall_margin: float = minf(minf(start_pos.x - (start_room["rect"] as Rect2).position.x, (start_room["rect"] as Rect2).end.x - start_pos.x),
			minf(start_pos.y - (start_room["rect"] as Rect2).position.y, (start_room["rect"] as Rect2).end.y - start_pos.y))
	_check(start_wall_margin >= 48.0, "player start keeps at least 48 px from the walls (got %.1f)" % start_wall_margin)


# ============================================================================
# 6. Runtime dungeon scene
# ============================================================================

func _test_runtime_scene() -> void:
	_section("6/11 Runtime scene: rooms, corridors, spawns, player")
	# Part 7: transitions now lead to the base hub. Keep the real save file
	# untouched and start from a clean profile.
	var save_manager: Node = root.get_node_or_null("SaveManager")
	if save_manager != null:
		save_manager.save_path = "user://dungeon_test_save.json"
		save_manager.delete_save(true)
		save_manager.autosave_enabled = false
	var progression_auto: Node = root.get_node_or_null("Progression")
	if progression_auto != null:
		progression_auto.reset()
	var inventory_auto: Node = root.get_node_or_null("Inventory")
	if inventory_auto != null:
		inventory_auto.reset_to_start()
	_manager = DUNGEON_SCENE.instantiate() as DungeonManager
	_check(_manager != null, "dungeon_scene.tscn instantiates as DungeonManager")
	if _manager == null:
		return
	_manager.initial_seed = TEST_SEED
	root.add_child(_manager)
	# Part 7: the dungeon is the current scene, so change_scene_to_file() frees
	# it on the way back to the base hub exactly like in the real game.
	current_scene = _manager
	await process_frame
	await physics_frame
	_player = _manager.get_node_or_null("Player") as PlayerController
	_check(_player != null, "Player node present")
	_check(_manager.current_seed == TEST_SEED, "initial_seed is honoured (current_seed == %d, got %d)" % [TEST_SEED, _manager.current_seed])
	var data: Dictionary = _manager.dungeon_data
	var reference: Dictionary = _new_generator().generate(TEST_SEED, {})
	_check(_signature(data) == _signature(reference), "scene data equals a direct generator call with the same seed")
	_check(_manager.is_in_group("dungeon_manager"), "manager is in the 'dungeon_manager' group")
	_check(_manager.get_child_count() == PERSISTENT_CHILD_COUNT,
			"dungeon root has %d persistent children after build (got %d)" % [PERSISTENT_CHILD_COUNT, _manager.get_child_count()])

	# --- Rooms from the library ---------------------------------------------
	var rooms_root: Node = _manager.get_node("Rooms")
	var room_nodes: Array = rooms_root.get_children()
	_check(room_nodes.size() == int(data["room_count"]), "Rooms container has one node per generated room (%d)" % room_nodes.size())
	var rooms_ok := true
	for i in range(mini(room_nodes.size(), (data["rooms"] as Array).size())):
		var room_node := room_nodes[i] as LibraryRoom
		var room: Dictionary = data["rooms"][i]
		if room_node == null:
			rooms_ok = false
			continue
		# The manager adds rooms in index order.
		if room_node.name != "Room_%02d_%s" % [int(room["index"]), String(room["type"])]:
			rooms_ok = false
		if not room_node.position.is_equal_approx(room["center"]):
			rooms_ok = false
		var size_px: Vector2 = Vector2(room["size"] as Vector2i) * float(data["tile_size"])
		if not Rect2(room_node.position - size_px * 0.5, size_px).is_equal_approx(room["rect"]):
			rooms_ok = false
		if room_node.room_data == null or room_node.room_data.room_id != String(room["room_id"]):
			rooms_ok = false
		# Door sides opened == generated door entries.
		var expected_dirs: Array = []
		for door in room["doors"]:
			expected_dirs.append(String(door["dir"]))
		if room_node.open_doors.size() != expected_dirs.size():
			rooms_ok = false
		for direction in expected_dirs:
			if not room_node.is_door_open(String(direction)):
				rooms_ok = false
		var walls := room_node.get_walls_body()
		if walls == null or walls.get_child_count() != 4 + expected_dirs.size():
			rooms_ok = false
		if room_node.get_wall_rects().size() != 4 + expected_dirs.size():
			rooms_ok = false
	_check(rooms_ok, "every room is a LibraryRoom instance from the library with walls, doors and position matching the data")

	# --- Corridors ----------------------------------------------------------
	var corridor_nodes: Array = _manager.get_node("Corridors").get_children()
	_check(corridor_nodes.size() == (data["corridors"] as Array).size(), "Corridors container has one node per corridor (%d)" % corridor_nodes.size())
	var corridors_ok := true
	for i in range(mini(corridor_nodes.size(), (data["corridors"] as Array).size())):
		var body := corridor_nodes[i] as StaticBody2D
		var corridor: Dictionary = data["corridors"][i]
		if body == null or body.collision_layer != 1 or body.collision_mask != 0:
			corridors_ok = false
			continue
		if body.get_child_count() != 2:
			corridors_ok = false
			continue
		for k in range(2):
			var collision := body.get_child(k) as CollisionShape2D
			var shape := collision.shape as RectangleShape2D if collision != null else null
			if shape == null:
				corridors_ok = false
				continue
			var wall_rect: Rect2 = corridor["walls"][k]
			if not shape.size.is_equal_approx(wall_rect.size) or not collision.position.is_equal_approx(wall_rect.get_center()):
				corridors_ok = false
	_check(corridors_ok, "every corridor has 2 World-layer side-wall colliders matching the generated wall rects")

	# --- Spawns (after geometry) --------------------------------------------
	var spawns_root: Node = _manager.get_node("Spawns")
	var expected_enemy_positions: Array = []
	var expected_chest_positions: Array = []
	for room in data["rooms"]:
		for spawn in room["spawns"]:
			if String(spawn["kind"]) == "enemy":
				expected_enemy_positions.append(spawn["position"])
			elif String(spawn["kind"]) == "chest":
				expected_chest_positions.append(spawn["position"])
	var enemy_nodes: Array = []
	var chest_nodes: Array = []
	var portal: Node2D = null
	for child in spawns_root.get_children():
		if child is BaseEnemy:
			enemy_nodes.append(child)
		elif child is Chest:
			chest_nodes.append(child)
		elif child.name == "ExitPortal" and child is Node2D:
			portal = child
	_check(enemy_nodes.size() == expected_enemy_positions.size(), "enemy nodes spawned: %d (expected %d)" % [enemy_nodes.size(), expected_enemy_positions.size()])
	_check(chest_nodes.size() == expected_chest_positions.size(), "chest nodes spawned: %d (expected %d)" % [chest_nodes.size(), expected_chest_positions.size()])
	var enemy_positions_ok := true
	for enemy in enemy_nodes:
		var matched := false
		for position in expected_enemy_positions:
			if (enemy as Node2D).position.is_equal_approx(position):
				matched = true
				break
		if not matched:
			enemy_positions_ok = false
	_check(enemy_positions_ok, "every enemy sits exactly on a generated enemy spawn point")
	var chest_positions_ok := true
	for chest in chest_nodes:
		var matched := false
		for position in expected_chest_positions:
			if (chest as Node2D).position.is_equal_approx(position):
				matched = true
				break
		if not matched:
			chest_positions_ok = false
		if not (chest as Node).is_in_group("interactables"):
			chest_positions_ok = false
	_check(chest_positions_ok, "every chest sits in a treasure room centre and is interactable")
	# Boss variant (Part 6: RuinGuardianBoss) and the three enemy archetypes.
	var boss_found := false
	var boss_health_ok := true
	var archetype_health_ok := true
	for enemy in enemy_nodes:
		var e := enemy as BaseEnemy
		if e.name == "Boss":
			boss_found = true
			if not (e is RuinGuardianBoss) or e.max_health != BOSS_HEALTH or e.health != BOSS_HEALTH:
				boss_health_ok = false
		else:
			if not ENEMY_HEALTH_VALUES.has(e.max_health):
				boss_health_ok = false
			if not (e is ScoutEnemy or e is GuardianEnemy or e is HunterEnemy):
				archetype_health_ok = false
	_check(boss_found, "boss variant enemy (RuinGuardianBoss) spawned in the boss room")
	_check(boss_health_ok, "boss has %d HP, normal enemies have Scout/Guardian/Hunter HP (30/80/50)" % BOSS_HEALTH)
	_check(archetype_health_ok, "every non-boss enemy is a ScoutEnemy, GuardianEnemy or HunterEnemy")
	# No enemies in the start room: the nearest enemy is at least one gap away.
	var start_rect: Rect2 = (data["rooms"][0] as Dictionary)["rect"]
	var start_has_enemy := false
	for enemy in enemy_nodes:
		if start_rect.has_point((enemy as Node2D).position):
			start_has_enemy = true
	_check(not start_has_enemy, "start room contains no enemies")
	# Portal.
	_check(portal != null, "ExitPortal spawned")
	if portal != null:
		_check(portal.position.is_equal_approx(data["exit"]["position"]), "ExitPortal sits on the generated exit position")
		var boss_room: Dictionary = data["rooms"][int(data["boss_room"])]
		var boss_rect: Rect2 = boss_room["rect"]
		_check(boss_rect.grow(-(float(data["wall_thickness"]) + 1.0)).has_point(portal.position),
				"ExitPortal is inside the boss room floor, clear of the walls")
		_check(portal.position.distance_to(boss_rect.get_center()) <= float(data["tile_size"]) * 1.5,
				"ExitPortal is in the central area of the boss room")
		_check(portal.has_method("_draw") and portal.get("radius") != null and is_equal_approx(float(portal.get("radius")), float(data["exit"]["radius"])),
				"ExitPortal exposes the exit radius used by is_player_at_exit()")

	# --- Player -------------------------------------------------------------
	if _player != null:
		_check(_player.global_position.is_equal_approx(_manager.get_start_position()), "player starts on the start room spawn point")
		_check(start_rect.grow(-1.0).has_point(_player.global_position), "player starts inside the start room")
		_check(not _player.is_dead() and _player.health == _player.max_health, "player starts alive with full health")
		var camera: Camera2D = _player.get_camera()
		var bounds: Rect2 = data["bounds"]
		_check(camera.limit_left == int(floorf(bounds.position.x)) and camera.limit_top == int(floorf(bounds.position.y))
				and camera.limit_right == int(ceilf(bounds.end.x)) and camera.limit_bottom == int(ceilf(bounds.end.y)),
				"player camera is clamped to the whole dungeon bounds")

	# --- HUD / minimap ------------------------------------------------------
	var seed_label := _manager.get_node_or_null("HUD/SeedLabel") as Label
	_check(seed_label != null and seed_label.text.contains("SEED %d" % TEST_SEED), "HUD seed label shows the current seed")
	_check(seed_label != null and seed_label.text.contains("комнат: %d" % int(data["room_count"])), "HUD seed label shows the room count")
	var health_label := _manager.get_node_or_null("HUD/HealthLabel") as Label
	_check(health_label != null and health_label.text == "HP %d / %d" % [_player.max_health, _player.max_health], "HUD health label shows full HP")
	var hint := _manager.get_node_or_null("HUD/ControlsHint") as Label
	_check(hint != null and hint.text.contains("портал"), "HUD hint mentions the exit portal")
	_check(_manager.is_room_visited(0), "start room is marked visited right after the build")
	var minimap := _manager.get_node_or_null("MinimapUI/Minimap") as MinimapUI
	_check(minimap != null, "MinimapUI/Minimap node present and typed MinimapUI")
	if minimap != null:
		_check(minimap.get_visited_count() == 1 and minimap.is_room_visited(0), "minimap shows exactly the visited start room")
	_check(_manager.get_current_room_index() == 0, "current room is the start room")


# ============================================================================
# 7. Walkability proof (physics queries + flood fill)
# ============================================================================

func _test_walkability() -> void:
	_section("7/11 Walkability: start -> boss exit through doors and corridors")
	if _manager == null or _player == null:
		_check(false, "walkability skipped: no dungeon")
		return
	var data: Dictionary = _manager.dungeon_data
	var start_position: Vector2 = _manager.get_start_position()
	var exit_position: Vector2 = _manager.get_exit_position()
	_check(_manager.is_player_at_exit(exit_position), "is_player_at_exit() is true on the portal")
	_check(not _manager.is_player_at_exit(exit_position + Vector2(0.0, 300.0)), "is_player_at_exit() is false far from the portal")
	var path: Array = _find_walk_path(data, start_position, exit_position)
	_check(not path.is_empty(), "a 15 px radius body can walk from the start to the boss exit (%d grid nodes)" % path.size())
	# The same flood fill must also reach every room (the dungeon is fully connected in physics).
	var reachable_rooms: Dictionary = {}
	for point in path:
		for room in data["rooms"]:
			if (room["rect"] as Rect2).has_point(point):
				reachable_rooms[int(room["index"])] = true
	print("  walkable grid path reaches the exit; rooms touched by the found path: %s" % str(reachable_rooms.keys()))
	_check(reachable_rooms.has(0), "the path starts in the start room")
	_check(reachable_rooms.has(int(data["boss_room"])), "the path reaches the boss room")


## BFS over a 24 px grid inside the dungeon bounds. A node is free when a
## 15 px circle at that point overlaps no World-layer collider. Returns the
## grid points of the found path (empty when unreachable).
func _find_walk_path(data: Dictionary, from: Vector2, to: Vector2) -> Array:
	var world: World2D = _manager.get_world_2d()
	var space: PhysicsDirectSpaceState2D = world.direct_space_state
	var shape := CircleShape2D.new()
	shape.radius = PLAYER_RADIUS_FOR_PATH
	var bounds: Rect2 = data["bounds"]
	var cols: int = int(ceilf(bounds.size.x / PATH_GRID_STEP))
	var rows: int = int(ceilf(bounds.size.y / PATH_GRID_STEP))
	var free_cache: Dictionary = {}

	var is_free := func(cell: Vector2i) -> bool:
		if free_cache.has(cell):
			return free_cache[cell]
		var point: Vector2 = bounds.position + Vector2(cell) * PATH_GRID_STEP
		var params := PhysicsShapeQueryParameters2D.new()
		params.shape = shape
		params.transform = Transform2D(0.0, point)
		params.collision_mask = 1
		params.collide_with_bodies = true
		params.collide_with_areas = false
		var result: bool = space.intersect_shape(params, 1).is_empty()
		free_cache[cell] = result
		return result

	var cell_of := func(point: Vector2) -> Vector2i:
		return Vector2i(int(floorf((point.x - bounds.position.x) / PATH_GRID_STEP)),
				int(floorf((point.y - bounds.position.y) / PATH_GRID_STEP)))

	# Start / goal: every free grid node within 30 px of the point.
	var start_cells: Array = []
	var goal_cells: Dictionary = {}
	var start_cell: Vector2i = cell_of.call(from)
	var goal_cell: Vector2i = cell_of.call(to)
	for dx in range(-2, 3):
		for dy in range(-2, 3):
			for base in [[start_cell, start_cells, false], [goal_cell, goal_cells, true]]:
				var cell: Vector2i = (base[0] as Vector2i) + Vector2i(dx, dy)
				if cell.x < 0 or cell.y < 0 or cell.x >= cols or cell.y >= rows:
					continue
				var point: Vector2 = bounds.position + Vector2(cell) * PATH_GRID_STEP
				if point.distance_to(from if not base[2] else to) > 30.0:
					continue
				if not is_free.call(cell):
					continue
				if base[2]:
					goal_cells[cell] = true
				elif not (base[1] as Array).has(cell):
					(base[1] as Array).append(cell)
	if start_cells.is_empty() or goal_cells.is_empty():
		return []

	# BFS. came_from[cell] = previous cell; the start cells point at themselves.
	var came_from: Dictionary = {}
	var queue: Array = []
	var head: int = 0
	for cell in start_cells:
		came_from[cell] = cell
		queue.append(cell)
	var found_goal: Vector2i = Vector2i(-1, -1)
	while head < queue.size():
		var current: Vector2i = queue[head]
		head += 1
		if goal_cells.has(current):
			found_goal = current
			break
		for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = current + offset
			if next.x < 0 or next.y < 0 or next.x >= cols or next.y >= rows or came_from.has(next):
				continue
			if not is_free.call(next):
				continue
			came_from[next] = current
			queue.append(next)
	if found_goal.x < 0:
		return []
	var path: Array = []
	var walk: Vector2i = found_goal
	while true:
		path.append(bounds.position + Vector2(walk) * PATH_GRID_STEP)
		var previous: Vector2i = came_from[walk]
		if previous == walk:
			break
		walk = previous
	path.reverse()
	return path


# ============================================================================
# 9. Same-seed replay (Part 7: no regeneration on the exit portal any more;
#    replay_current_seed() is the explicit "same dungeon again" tool)
# ============================================================================

func _test_same_seed_replay() -> void:
	_section("9/11 replay_current_seed(): the same seed rebuilds the identical dungeon")
	if _manager == null or _player == null:
		_check(false, "same-seed replay skipped: no dungeon")
		return
	var seed_before: int = _manager.current_seed
	var signature_before: String = _layout_signature(_manager.dungeon_data)
	var old_rooms: Array = _manager.get_node("Rooms").get_children()
	var old_room_node: Node = old_rooms[0] if not old_rooms.is_empty() else null
	var old_enemies: Array = _enemy_nodes()
	var old_corridor_nodes: Array = _manager.get_node("Corridors").get_children()
	_manager.new_seed_on_regenerate = false
	_check(_manager.replay_current_seed(), "replay_current_seed() succeeds")
	await process_frame
	await process_frame
	_check(_manager.current_seed == seed_before, "seed stays the same (%d)" % seed_before)
	_check(_layout_signature(_manager.dungeon_data) == signature_before, "the repeated dungeon has the identical layout")
	_check(_player.global_position.is_equal_approx(_manager.get_start_position()), "player is back in the (same) start room")
	_check(_validate_dungeon(_manager.dungeon_data).is_empty(), "the replayed dungeon satisfies every invariant")
	_check(_manager.get_node("Rooms").get_child_count() == int(_manager.dungeon_data["room_count"]), "rooms rebuilt exactly once")
	_check(_manager.get_child_count() == PERSISTENT_CHILD_COUNT, "no runtime nodes leaked after the replay")
	var old_nodes_freed := true
	for node in old_enemies:
		if is_instance_valid(node) and node.is_inside_tree():
			old_nodes_freed = false
	if old_room_node != null and is_instance_valid(old_room_node) and old_room_node.is_inside_tree():
		old_nodes_freed = false
	for node in old_corridor_nodes:
		if is_instance_valid(node) and node.is_inside_tree():
			old_nodes_freed = false
	_check(old_nodes_freed, "nodes of the previous build are no longer in the scene tree")
	_check(_manager.is_room_visited(0) and _manager.get_visited_rooms() == [0], "visited-room tracking restarted")
	_manager.new_seed_on_regenerate = true


# ============================================================================
# 10. Exit transition (Part 7: completion rewards + return to the base hub)
# ============================================================================

func _test_exit_transition() -> void:
	_section("10/11 Exit portal -> completion XP and loot -> base hub")
	if _manager == null or _player == null:
		_check(false, "exit transition skipped: no dungeon")
		return
	if not _check(not _manager.dungeon_data.is_empty(), "dungeon data available"):
		return
	var old_seed: int = _manager.current_seed
	var progression := root.get_node_or_null("Progression") as ProgressionSystem
	var inventory: Node = root.get_node_or_null("Inventory")

	# Not on the exit: nothing happens.
	_player.teleport_to(_manager.get_start_position())
	await physics_frame
	await physics_frame
	_check(_manager.current_seed == old_seed and is_instance_valid(_manager), "no transition while the player stays in the start room")

	# Rewards are granted when the player steps onto the portal.
	var xp_before: int = _total_xp(progression)
	var scrap_before: int = int(inventory.get_quantity("scrap_metal"))
	var cells_before: int = int(inventory.get_quantity("energy_cell"))
	var level_before: int = progression.level
	var points_before: int = progression.skill_points
	var old_enemies: Array = _enemy_nodes()
	var old_rooms: Array = _manager.get_node("Rooms").get_children()
	_player.teleport_to(_manager.get_exit_position())
	var manager_ref: WeakRef = weakref(_manager)
	var arrived_hub := false
	for _i in range(60):
		await process_frame
		if current_scene != null and current_scene is BaseHub:
			arrived_hub = true
			break
	_check(arrived_hub, "reaching the exit portal switches to the base hub scene")
	_check(manager_ref.get_ref() == null, "the dungeon scene was freed after the exit transition (no leak)")
	var old_nodes_freed := true
	for node in old_enemies:
		if is_instance_valid(node) and node.is_inside_tree():
			old_nodes_freed = false
	for node in old_rooms:
		if is_instance_valid(node) and node.is_inside_tree():
			old_nodes_freed = false
	_check(old_nodes_freed, "rooms and enemies of the finished dungeon are no longer in the scene tree")
	_check(_total_xp(progression) == xp_before + DungeonManager.COMPLETION_XP,
			"completion XP +%d is granted (%d -> %d)" % [DungeonManager.COMPLETION_XP, xp_before, _total_xp(progression)])
	_check(int(inventory.get_quantity("scrap_metal")) == scrap_before + 4,
			"completion loot: +4 scrap metal (%d -> %d)" % [scrap_before, int(inventory.get_quantity("scrap_metal"))])
	_check(int(inventory.get_quantity("energy_cell")) == cells_before + 2,
			"completion loot: +2 energy cells (%d -> %d)" % [cells_before, int(inventory.get_quantity("energy_cell"))])
	_check(progression.level >= level_before and progression.skill_points >= points_before, "level and skill points are kept")
	var hub := current_scene as BaseHub
	_check(hub != null and hub.is_in_group("base_hub"), "current scene is the base hub")
	if hub == null:
		_manager = null
		_player = null
		return
	for _i in range(4):
		await process_frame
	var hub_player := hub.get_node_or_null("Player") as PlayerController
	_check(hub_player != null and not hub_player.is_dead() and hub_player.health == hub_player.max_health,
			"player arrives at the base alive with full health")
	_check(hub_player != null and hub_player.global_position.distance_to(BaseHub.PLAYER_START) < 2.0,
			"player stands at the hub start position")
	_check(hub.get_stations().size() == 5, "base hub has its five stations")
	_check(hub.get_child_count() == HUB_PERSISTENT_CHILDREN, "hub has %d persistent children (got %d)" % [HUB_PERSISTENT_CHILDREN, hub.get_child_count()])
	_check(get_nodes_in_group("enemies").is_empty(), "no enemies in the base hub")
	_check(get_nodes_in_group("dungeon_manager").is_empty(), "the old DungeonManager is gone from the tree")
	# The test runs with autosave disabled, so the player's real save is untouched.
	_check(current_scene == hub, "the base hub is the current scene")
	_manager = null
	_player = null


# ============================================================================
# 11. Death transition (Part 7: back to the base hub, no loss of progress)
# ============================================================================

func _test_death_transition() -> void:
	_section("11/11 Death in the dungeon -> base hub, global progress kept")
	var hub := current_scene as BaseHub
	if not _check(hub != null, "base hub is the current scene before the death test"):
		return
	# A new expedition is started from the hub terminal (base -> dungeon).
	hub.activate_station("terminal")
	await process_frame
	var terminal_ui = hub.get_node("TerminalUI")
	terminal_ui.set_seed_text("424242")
	terminal_ui.select_room_count(6)
	_check(terminal_ui.start_expedition(), "the hub terminal starts a new expedition (seed 424242, 6 rooms)")
	var manager: DungeonManager = null
	for _i in range(120):
		await process_frame
		if current_scene is DungeonManager:
			manager = current_scene as DungeonManager
			break
	if not _check(manager != null, "the dungeon scene is loaded from the terminal"):
		return
	await physics_frame
	await process_frame
	_check(manager.current_seed == 424242 and int(manager.dungeon_data.get("seed", -1)) == 424242, "dungeon seed comes from the terminal (424242)")
	_check(int(manager.dungeon_data["room_count"]) == 6, "dungeon room count comes from the terminal (6)")
	_check(manager.get_child_count() == PERSISTENT_CHILD_COUNT, "dungeon root has %d persistent children" % PERSISTENT_CHILD_COUNT)
	var player := manager.get_node("Player") as PlayerController
	var progression := root.get_node_or_null("Progression") as ProgressionSystem
	var inventory: Node = root.get_node_or_null("Inventory")

	# Emulate loot picked up in the dungeon: it lives in the Inventory autoload.
	inventory.add_item("scrap_metal", 3)
	var scrap_before: int = int(inventory.get_quantity("scrap_metal"))
	var cells_before: int = int(inventory.get_quantity("energy_cell"))
	var xp_before: int = _total_xp(progression)
	var level_before: int = progression.level
	var points_before: int = progression.skill_points
	var ranks_before: Dictionary = progression.skill_ranks.duplicate(true)

	_check(player.reload_on_death, "reload_on_death is enabled on the player in the dungeon")
	_check(not player.is_invulnerable(), "player is vulnerable before the lethal hit")
	var accepted: bool = player.take_damage(player.max_health + 50, player.global_position + Vector2(32.0, 0.0))
	_check(accepted and player.is_dead() and player.health == 0, "lethal damage kills the player")
	var manager_ref: WeakRef = weakref(manager)
	var back_home := false
	for _i in range(150):
		await physics_frame
		await process_frame
		if current_scene != null and current_scene is BaseHub:
			back_home = true
			break
	_check(back_home, "after the death delay the player returns to the base hub")
	_check(manager_ref.get_ref() == null, "the dungeon scene was freed after death (no leak)")
	_check(_total_xp(progression) == xp_before, "death costs no XP (total XP unchanged)")
	_check(progression.level == level_before and progression.skill_points == points_before
			and progression.skill_ranks == ranks_before, "level, skill points and learned skills survive death")
	_check(int(inventory.get_quantity("scrap_metal")) == scrap_before and int(inventory.get_quantity("energy_cell")) == cells_before,
			"inventory and loot picked up in the dungeon survive death")
	var hub_after := current_scene as BaseHub
	if not _check(hub_after != null, "current scene is the base hub after death"):
		return
	for _i in range(4):
		await process_frame
	var revived := hub_after.get_node_or_null("Player") as PlayerController
	_check(revived != null and not revived.is_dead() and revived.health == revived.max_health,
			"player at the base is alive with full health")
	_check(revived != null and revived.global_position.distance_to(BaseHub.PLAYER_START) < 2.0,
			"player stands at the hub start position after reviving")
	_check(get_nodes_in_group("enemies").is_empty(), "no enemies in the base after death")
	_check(get_nodes_in_group("dungeon_manager").is_empty(), "the dead dungeon manager is gone from the tree")
	_manager = null
	_player = null


# ============================================================================
# 11. Minimap tracking and helper API
# ============================================================================

func _test_minimap_tracking() -> void:
	_section("8/11 Minimap tracks visited rooms; helper APIs")
	if _manager == null or _player == null:
		_check(false, "minimap tracking skipped: no dungeon")
		return
	var data: Dictionary = _manager.dungeon_data
	var minimap := _manager.get_node_or_null("MinimapUI/Minimap") as MinimapUI
	if not _check(minimap != null, "minimap node available"):
		return
	_check(minimap.get_visited_count() == 1, "after a fresh dungeon only the start room is visited")
	var rooms: Array = data["rooms"]
	# Visit room 1 by teleporting into its centre (avoid the exit portal).
	var target_index: int = 1
	var target_room: Dictionary = rooms[target_index]
	_player.teleport_to(target_room["center"])
	await process_frame
	await process_frame
	_check(_manager.get_current_room_index() == target_index, "current room follows the player into room %d" % target_index)
	_check(_manager.is_room_visited(target_index), "room %d is marked visited" % target_index)
	_check(minimap.is_room_visited(target_index) and minimap.is_room_visited(0), "minimap shows the start room and the newly visited room")
	_check(minimap.get_visited_count() == _manager.get_visited_rooms().size(), "minimap visited count matches the manager")
	# In a corridor the current room is -1 until the player enters a room again.
	var corridor: Dictionary = data["corridors"][0]
	_player.teleport_to(corridor["center"])
	await process_frame
	await process_frame
	_check(_manager.get_current_room_index() == -1, "no current room while standing in a corridor")
	_check(_manager.is_room_visited(0) and _manager.is_room_visited(target_index), "visited rooms are remembered while in a corridor")
	# Marking a room twice does not change the count.
	var count_before: int = minimap.get_visited_count()
	minimap.mark_visited(target_index)
	minimap.mark_visited(-1)
	_check(minimap.get_visited_count() == count_before, "mark_visited() is idempotent and ignores invalid indices")
	# Back to the start spawn for a clean final state.
	_player.teleport_to(_manager.get_start_position())
	await process_frame
	await process_frame
	_check(_manager.get_current_room_index() == 0, "player returns to the start room")


# ============================================================================
# Helpers
# ============================================================================

func _enemy_nodes() -> Array:
	if _manager == null:
		return []
	var result: Array = []
	for child in _manager.get_node("Spawns").get_children():
		if child is BaseEnemy:
			result.append(child)
	return result


func _chest_nodes() -> Array:
	if _manager == null:
		return []
	var result: Array = []
	for child in _manager.get_node("Spawns").get_children():
		if child is Chest:
			result.append(child)
	return result


func _count_spawn_kind(data: Dictionary, kind: String) -> int:
	var count: int = 0
	for room in data.get("rooms", []):
		for spawn in room["spawns"]:
			if String(spawn["kind"]) == kind:
				count += 1
	return count


## Compact layout signature (rooms + corridors + types), independent of the
## 'seed' string itself, used to compare two generated dungeons structurally.
func _layout_signature(data: Dictionary) -> String:
	if data.is_empty():
		return ""
	return _signature({
		"rooms": data["rooms"],
		"corridors": data["corridors"],
		"boss_room": data["boss_room"],
		"exit": data["exit"],
	})


func _signature(data: Dictionary) -> String:
	if data.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for room in data.get("rooms", []):
		parts.append("R|%s|%s|%s|%s|%s|%d" % [
			str(room["index"]), str(room["type"]), str(room["rect"]), str(room["room_id"]),
			str(room["doors"]), int(room["distance"]),
		])
		for spawn in room["spawns"]:
			parts.append("S|%s|%s|%s|%s" % [str(spawn["kind"]), str(spawn["tile"]), str(spawn["position"]), str(spawn.get("variant", ""))])
	for corridor in data.get("corridors", []):
		parts.append("C|%d|%d|%s|%s|%s|%s|%s" % [
			int(corridor["a"]), int(corridor["b"]), str(corridor["a_dir"]), str(corridor["b_dir"]),
			str(corridor["floor_rect"]), str(corridor["walls"]), str(corridor["orientation"]),
		])
	parts.append("B|%s|%s" % [str(data.get("boss_room", -1)), str(data.get("exit", {}))])
	return "\n".join(parts)


## Total experience of the profile (XP inside the current level plus every
## completed level threshold). Part 7 tests use it to check XP rewards across
## level-ups.
func _total_xp(progression: ProgressionSystem) -> int:
	var total: int = progression.xp
	for lvl in range(1, progression.level):
		total += progression.xp_to_next(lvl)
	return total


func _cleanup() -> void:
	paused = false
	# Part 7: remove the private test save and restore the real save path.
	var save_manager: Node = root.get_node_or_null("SaveManager")
	if save_manager != null:
		save_manager.delete_save(true)
		save_manager.save_path = "user://savegame.json"
		save_manager.autosave_enabled = true
	if _manager != null and is_instance_valid(_manager):
		if _manager.get_parent() != null:
			_manager.get_parent().remove_child(_manager)
		_manager.queue_free()
	_manager = null
	_player = null
