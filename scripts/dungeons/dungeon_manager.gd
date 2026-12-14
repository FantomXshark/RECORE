class_name DungeonManager
extends Node2D
## RE:CORE / Part 5: runtime manager of the generated dungeon
## (root of scenes/dungeons/dungeon_scene.tscn).
##
## Pipeline of [method build_dungeon]:
##   1. DungeonGenerator.generate(seed, config) produces plain data (rooms,
##      corridors, spawns, exit) - no scenes are touched by the generator.
##   2. Old runtime content is removed (rooms, corridor colliders, enemies,
##      chests, loot drops, loot/effects parented to the dungeon root).
##   3. Room geometry is instantiated from the library first (LibraryRoom builds
##      its walls with door gaps for the room's connections).
##   4. Corridor colliders are added under "Corridors"; their floors and side
##      walls are drawn by this node's _draw().
##   5. Only after the geometry exists, enemies and chests are spawned at the
##      generated spawn points; the exit portal is placed in the boss room.
##   6. The player is revived/healed, teleported to the start room, and the
##      camera is clamped to the whole dungeon bounds.
##   7. HUD labels and the minimap are refreshed.
##
## Transitions (Part 7):
##   - Exit: the PlayerController polls [method is_player_at_exit] and calls
##     [method on_exit_reached]; [method complete_expedition] grants the
##     completion XP and loot, then the scene changes back to the base hub.
##   - Death: the PlayerController's death delay calls [method on_player_died];
##     the scene changes back to the base hub with full HP. The dungeon state
##     (rooms, enemies, unpicked loot) is discarded; level, skills, inventory
##     and picked-up loot live in autoloads and are kept.
##   With new_seed_on_regenerate = true every regeneration uses a fresh seed;
##   false repeats the current seed. [method replay_current_seed] and
##   [method _regenerate] rebuild the dungeon in place (tools / tests).
##   The base hub launches an expedition by setting [member pending_launch],
##   [member pending_seed] and [member pending_room_count] before changing to
##   this scene; [method _apply_pending_launch] consumes them in _ready().
##
## Seed sources (in priority order): --dungeon-seed=N user command-line
## argument (after `--`), exported initial_seed (when != 0), random.
## --dungeon-rooms=N (after `--`) overrides the exported room_count.

const GROUP_DUNGEON: StringName = &"dungeon_manager"
## Part 6: one scene per enemy archetype the generator can put in a combat
## room. The spawn variant string ("scout" / "guardian" / "hunter") picks one.
const ENEMY_SCENES: Dictionary = {
	"scout": preload("res://scenes/enemies/scout_enemy.tscn"),
	"guardian": preload("res://scenes/enemies/guardian_enemy.tscn"),
	"hunter": preload("res://scenes/enemies/hunter_enemy.tscn"),
}
## Used when a spawn carries an unknown / missing archetype.
const FALLBACK_ENEMY_TYPE: String = "scout"
## Part 6: the boss of the Forgotten Ruins. Spawned for variant "boss" and
## tracked in [member _boss] for the BossHealthBar UI.
const BOSS_SCENE: PackedScene = preload("res://scenes/bosses/ruin_guardian_boss.tscn")
const BOSS_VARIANT: String = "boss"
const CHEST_SCENE: PackedScene = preload("res://scenes/interactables/chest.tscn")
const PORTAL_SCRIPT: Script = preload("res://scripts/dungeons/exit_portal.gd")

# --- Part 7: base hub, completion rewards ------------------------------------
## Scene of the player's base hub. Loaded through change_scene_to_file() (a
## string path, so dungeon_manager.gd does not preload base_hub.tscn and no
## cyclic resource dependency appears).
const BASE_HUB_SCENE_PATH: String = "res://scenes/base/base_hub.tscn"
## Experience for leaving the dungeon through the exit portal.
const COMPLETION_XP: int = 40
## Loot for completing an expedition: [ {id, amount}, ... ] (item ids from
## ItemDatabase). Anything that does not fit into the inventory is reported in
## the result's "loot_lost" list and simply dropped.
const COMPLETION_LOOT: Array[Dictionary] = [
	{"id": "scrap_metal", "amount": 4},
	{"id": "energy_cell", "amount": 2},
]

# --- Part 8: audio zones and Archive lore -----------------------------------
## AudioManager track of the ordinary dungeon rooms / corridors.
const BGM_DUNGEON: String = "dungeon"
## AudioManager track while the player is in the boss room and the boss lives.
const BGM_BOSS: String = "boss"

## Pending expedition request set by the base hub's terminal right before it
## changes the scene to the dungeon. Static, so it survives the scene change;
## _ready() consumes it once and resets the fields.
static var pending_launch: bool = false
static var pending_seed: int = 0
static var pending_room_count: int = 0

## Corridor lighting (Part 6): two cool-blue point lights per corridor.
const CORRIDOR_LIGHT_TEXTURE_PATH: String = "res://assets/sprites/light_radial.png"
const CORRIDOR_LIGHT_COLOR: Color = Color(0.42, 0.58, 1.0)
const CORRIDOR_LIGHT_ENERGY: float = 0.6
const CORRIDOR_LIGHT_SCALE: float = 2.4
const CORRIDOR_LIGHT_POSITIONS: Array[float] = [0.28, 0.72]

## Seed range used for random seeds (1 .. 2 000 000 000, easy to type in logs).
const RANDOM_SEED_MIN: int = 1
const RANDOM_SEED_MAX: int = 2000000000

const CORRIDOR_FLOOR_COLOR: Color = RoomData.CORRIDOR_FLOOR_COLOR
const CORRIDOR_FLOOR_ALT_COLOR: Color = RoomData.CORRIDOR_FLOOR_ALT_COLOR
const CORRIDOR_GUIDE_COLOR: Color = RoomData.CORRIDOR_GUIDE_COLOR
const CORRIDOR_WALL_COLOR: Color = RoomData.CORRIDOR_WALL_COLOR
const CORRIDOR_WALL_HIGHLIGHT_COLOR: Color = RoomData.CORRIDOR_WALL_HIGHLIGHT_COLOR
const CORRIDOR_WALL_SHADOW_COLOR: Color = RoomData.CORRIDOR_WALL_SHADOW_COLOR
const WALL_EDGE: float = 8.0

@export_group("Generation")
## Fixed dungeon seed for a reproducible run. 0 = random seed on every launch.
@export var initial_seed: int = 0
## Override for the number of rooms (0 = generator default: random 5..8, but
## at least 6 because of the room type minimums).
@export var room_count: int = 0
## When true, reaching the exit portal generates a new dungeon.
@export var regenerate_on_exit: bool = true
## When true every transition uses a new random seed; false repeats the same seed.
@export var new_seed_on_regenerate: bool = true

@onready var _rooms_root: Node2D = $Rooms
@onready var _corridors_root: Node2D = $Corridors
@onready var _spawns_root: Node2D = $Spawns
@onready var _player: PlayerController = $Player
@onready var _health_label: Label = get_node_or_null("HUD/HealthLabel") as Label
@onready var _energy_label: Label = get_node_or_null("HUD/EnergyLabel") as Label
@onready var _seed_label: Label = get_node_or_null("HUD/SeedLabel") as Label
@onready var _minimap: Control = get_node_or_null("MinimapUI/Minimap") as Control
## Part 6: boss health bar (bottom of the screen), shown while the player is
## inside the boss room and the boss is alive.
@onready var _boss_bar: BossHealthBar = get_node_or_null("BossHealthBar") as BossHealthBar
## Part 7: level / XP / skill points line of the HUD (null in old scenes).
@onready var _level_label: Label = get_node_or_null("HUD/LevelLabel") as Label

## Generator instance used for the current dungeon (holds seed + config).
var generator: DungeonGenerator = null
## Data of the current dungeon (same structure as DungeonGenerator.generate()).
var dungeon_data: Dictionary = {}
## Seed of the current dungeon.
var current_seed: int = 0

var _core: CoreSystem = null
var _persistent_children: Array[Node] = []
var _room_nodes: Array[LibraryRoom] = []
var _visited: Dictionary = {}
var _current_room: int = -1
var _is_building: bool = false
var _rng := RandomNumberGenerator.new()
var _exit_requests_active: bool = true
## The Ruin Guardian spawned in the current dungeon (null before the boss
## room exists / after a rebuild).
var _boss: BaseEnemy = null
## Part 7: Progression autoload (level / XP HUD, completion XP).
var _progression: ProgressionSystem = null
## True while a scene transition to the base hub is in flight.
var _transitioning: bool = false


func _ready() -> void:
	add_to_group(GROUP_DUNGEON)
	_core = get_node_or_null("/root/Core") as CoreSystem
	_progression = get_node_or_null("/root/Progression") as ProgressionSystem
	# Everything that exists before the first build is persistent scene content.
	_persistent_children = get_children()
	_rng.randomize()
	_connect_hud()
	_apply_cli_overrides()
	_apply_pending_launch()
	var start_seed: int = initial_seed
	if start_seed == 0:
		start_seed = _random_seed()
	build_dungeon(start_seed)
	# Part 8: the first dive into the Forgotten Ruins unlocks "Запись 02".
	_unlock_lore_for(ArchiveEntries.CONDITION_ENTER_DUNGEON)


## Part 7: consumes an expedition request made from the base hub terminal
## (seed and room count chosen there). CLI arguments are applied before this,
## so an explicit in-game launch wins over the scene's exported defaults.
func _apply_pending_launch() -> void:
	if not pending_launch:
		return
	pending_launch = false
	initial_seed = pending_seed
	room_count = pending_room_count
	pending_seed = 0
	pending_room_count = 0
	print("[DUNGEON] Запуск экспедиции с базы: seed=%s, room_count=%s." % [
		"случайный" if initial_seed == 0 else str(initial_seed),
		"по умолчанию" if room_count == 0 else str(room_count),
	])


func _process(_delta: float) -> void:
	_track_current_room()


# --- Public API -------------------------------------------------------------

## Generates and builds a dungeon for the given seed. Returns false (keeping
## the current dungeon untouched) when generation fails.
func build_dungeon(seed_value: int) -> bool:
	if _is_building:
		return false
	_is_building = true
	var gen := DungeonGenerator.new()
	var result: Dictionary = gen.generate(seed_value, _generation_config())
	if result.is_empty():
		_is_building = false
		push_error("DungeonManager: не удалось сгенерировать подземелье для seed %d (%s)." % [seed_value, gen.last_error])
		return false

	generator = gen
	_clear_runtime()
	dungeon_data = result
	current_seed = seed_value
	_visited.clear()
	_current_room = -1
	_exit_requests_active = true

	# 3. Room geometry.
	for room in dungeon_data["rooms"]:
		_instantiate_room(room)
	# 4. Corridor colliders (floors / walls are painted in _draw()).
	_build_corridor_colliders()
	# 4b. Part 6: corridor lights (after the floors they illuminate exist).
	_spawn_corridor_lights()
	# 5. Enemies, chests and the exit portal - only after the geometry exists.
	_spawn_entities()
	# 6. Player into the start room + camera limits.
	_place_player()
	# 7. HUD + minimap.
	_refresh_hud()
	if _minimap != null and _minimap.has_method("setup"):
		_minimap.setup(dungeon_data)
	_track_current_room()
	queue_redraw()
	_is_building = false
	_print_summary()
	return true


## Generates a fresh dungeon on the same seed (identical dungeon) and moves the
## player to its start room. Useful for "replay" flows and tests.
func replay_current_seed() -> bool:
	return build_dungeon(current_seed)


## True when the world position lies within the exit portal radius (boss room).
func is_player_at_exit(world_position: Vector2) -> bool:
	if dungeon_data.is_empty():
		return false
	var exit_info: Dictionary = dungeon_data.get("exit", {})
	if exit_info.is_empty():
		return false
	var radius: float = float(exit_info.get("radius", 56.0))
	return world_position.distance_to(exit_info["position"]) <= radius


## Called by the PlayerController when the player reaches the exit portal.
## Part 7: reaching the portal completes the expedition - [method complete_expedition]
## grants the completion XP and loot, then the scene changes back to the base
## hub. The dungeon itself is discarded and generated anew on the next launch.
func on_exit_reached() -> void:
	if _is_building or not _exit_requests_active or not regenerate_on_exit or _transitioning:
		return
	_exit_requests_active = false
	print("[DUNGEON] Выход достигнут (seed %d). Экспедиция завершена — возврат на базу." % current_seed)
	complete_expedition()
	_go_to_base("exit")


## Called by the PlayerController after the death delay when inside a dungeon.
## Part 7: death ends only the current expedition: the player returns to the
## base hub with full HP, keeping level, skills, inventory and picked-up loot
## (nothing in the dungeon state is saved or carried over).
func on_player_died() -> void:
	if _is_building or _transitioning:
		return
	_exit_requests_active = false
	print("[DUNGEON] Игрок погиб в подземелье (seed %d). Возврат на базу; глобальный прогресс и собранный лут сохранены." % current_seed)
	_go_to_base("death")


## Part 7: rewards for finishing the dungeon through the exit portal.
##   - [constant COMPLETION_XP] experience through Progression.add_xp();
##   - [constant COMPLETION_LOOT] items through Inventory.add_item() (what does
##     not fit into a full inventory is listed in "loot_lost").
## Does not change the scene, so tests and tools can call it directly.
## Returns { "seed", "xp", "levels_gained", "loot": [{id, amount}], "loot_lost": [...] }.
func complete_expedition() -> Dictionary:
	var result: Dictionary = {
		"seed": current_seed,
		"xp": 0,
		"levels_gained": 0,
		"loot": [],
		"loot_lost": [],
	}
	if dungeon_data.is_empty():
		return result
	if _progression == null:
		_progression = get_node_or_null("/root/Progression") as ProgressionSystem
	if _progression != null and COMPLETION_XP > 0:
		result["xp"] = COMPLETION_XP
		result["levels_gained"] = _progression.add_xp(COMPLETION_XP)
	var inventory: Node = get_node_or_null("/root/Inventory")
	var loot_parts: PackedStringArray = PackedStringArray()
	for entry in COMPLETION_LOOT:
		var item_id: String = String(entry.get("id", ""))
		var amount: int = int(entry.get("amount", 0))
		if item_id.is_empty() or amount <= 0:
			continue
		var accepted: int = 0
		if inventory != null:
			accepted = int(inventory.add_item(item_id, amount))
		var missing: int = amount - accepted
		(result["loot"] as Array).append({"id": item_id, "amount": accepted})
		if missing > 0:
			(result["loot_lost"] as Array).append({"id": item_id, "amount": missing})
		var item: ItemData = ItemDatabase.get_item(item_id)
		loot_parts.append("%s ×%d" % [item.get_title() if item != null else item_id, accepted])
	print("[DUNGEON] Награда за экспедицию (seed %d): +%d опыта, лут: %s." % [
		current_seed, int(result["xp"]), ", ".join(loot_parts) if not loot_parts.is_empty() else "—"
	])
	if not (result["loot_lost"] as Array).is_empty():
		print("[DUNGEON] Инвентарь полон: часть награды потеряна (%s)." % str(result["loot_lost"]))
	return result


## Part 7: switches the scene back to the base hub. Saves the global progress
## first ("return_to_base"); the hub autosaves once more when it is entered.
func _go_to_base(reason: String) -> void:
	if _transitioning:
		return
	_transitioning = true
	var tree: SceneTree = get_tree()
	if tree == null:
		_transitioning = false
		return
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager != null:
		save_manager.autosave("return_to_base")
	print("[DUNGEON] Переход на базу (%s)." % ("выход через портал" if reason == "exit" else "смерть игрока"))
	# Part 9: fade to black + music fade-out through the SceneTransition
	# autoload; an instant change is the fallback for isolated tool scenes.
	var error: int = _change_scene_with_fade(BASE_HUB_SCENE_PATH)
	if error != OK:
		_transitioning = false
		_exit_requests_active = true
		push_error("[DUNGEON] Не удалось загрузить сцену базы '%s' (код %d)." % [BASE_HUB_SCENE_PATH, error])


## Part 9: starts the fade-to-black transition to `scene_path`. Returns OK
## when the transition was accepted. Falls back to change_scene_to_file()
## when the SceneTransition autoload is missing.
func _change_scene_with_fade(scene_path: String) -> int:
	var transition: Node = get_node_or_null("/root/SceneTransition")
	if transition != null and transition.has_method("change_scene"):
		return int(transition.call("change_scene", scene_path))
	var tree: SceneTree = get_tree()
	if tree == null:
		return ERR_UNAVAILABLE
	return tree.change_scene_to_file(scene_path)


## World position of the current exit portal (Vector2.ZERO when no dungeon).
func get_exit_position() -> Vector2:
	if dungeon_data.is_empty():
		return Vector2.ZERO
	var exit_info: Dictionary = dungeon_data.get("exit", {})
	return exit_info.get("position", Vector2.ZERO)


## World position of the current start room's player spawn.
func get_start_position() -> Vector2:
	if dungeon_data.is_empty():
		return Vector2.ZERO
	var start_room: Dictionary = dungeon_data["rooms"][int(dungeon_data["start_room"])]
	return start_room.get("player_start", Vector2.ZERO)


## Index of the room the player is currently inside, or -1 in a corridor.
func get_current_room_index() -> int:
	return _current_room


## True when the room has been entered at least once in the current dungeon.
func is_room_visited(room_index: int) -> bool:
	return _visited.has(room_index)


# --- Build steps ------------------------------------------------------------

func _generation_config() -> Dictionary:
	var result: Dictionary = {}
	if room_count > 0:
		result["room_count"] = room_count
	return result


func _instantiate_room(room: Dictionary) -> void:
	var scene_path: String = String(room["scene_path"])
	var packed: PackedScene = null
	if ResourceLoader.exists(scene_path):
		packed = load(scene_path) as PackedScene
	if packed == null:
		push_error("DungeonManager: не найдена сцена комнаты '%s'." % scene_path)
		return
	var room_node: LibraryRoom = packed.instantiate() as LibraryRoom
	if room_node == null:
		push_error("DungeonManager: сцена '%s' не является LibraryRoom." % scene_path)
		return
	var data_path: String = String(room["data_path"])
	if ResourceLoader.exists(data_path):
		var room_data := load(data_path) as RoomData
		if room_data != null:
			room_node.room_data = room_data
	var opened: Array = []
	for door in room["doors"]:
		opened.append(String(door["dir"]))
	room_node.open_doors = opened
	room_node.name = "Room_%02d_%s" % [int(room["index"]), String(room["type"])]
	room_node.position = room["center"]
	_rooms_root.add_child(room_node)
	_room_nodes.append(room_node)


func _build_corridor_colliders() -> void:
	for index in range((dungeon_data["corridors"] as Array).size()):
		var corridor: Dictionary = dungeon_data["corridors"][index]
		var body := StaticBody2D.new()
		body.name = "Corridor_%02d" % index
		body.collision_layer = 1
		body.collision_mask = 0
		_corridors_root.add_child(body)
		for wall in corridor["walls"]:
			var wall_rect: Rect2 = wall
			var shape := RectangleShape2D.new()
			shape.size = wall_rect.size
			var collision := CollisionShape2D.new()
			collision.name = "WallShape"
			collision.shape = shape
			collision.position = wall_rect.get_center()
			body.add_child(collision)


func _spawn_entities() -> void:
	# The portal is created first so it renders below the enemies and the player.
	var exit_info: Dictionary = dungeon_data.get("exit", {})
	if not exit_info.is_empty():
		_spawn_portal(exit_info)
	for room in dungeon_data["rooms"]:
		var spawned_enemies: int = 0
		var spawned_chests: int = 0
		for spawn in room["spawns"]:
			match String(spawn["kind"]):
				"enemy":
					_spawn_enemy(spawn, room, spawned_enemies)
					spawned_enemies += 1
				"chest":
					_spawn_chest(spawn, room, spawned_chests)
					spawned_chests += 1
				_:
					# "decor" is painted by LibraryRoom, "player_start" is used
					# in _place_player().
					pass


func _spawn_portal(exit_info: Dictionary) -> void:
	var portal := Node2D.new()
	portal.set_script(PORTAL_SCRIPT)
	portal.name = "ExitPortal"
	portal.set("radius", float(exit_info.get("radius", 56.0)))
	_spawns_root.add_child(portal)
	portal.position = exit_info["position"]


func _spawn_enemy(spawn: Dictionary, room: Dictionary, index_in_room: int) -> void:
	var variant: String = String(spawn.get("variant", FALLBACK_ENEMY_TYPE))
	var is_boss: bool = variant == BOSS_VARIANT
	var enemy: BaseEnemy = null
	if is_boss:
		enemy = BOSS_SCENE.instantiate() as BaseEnemy
	else:
		var scene: PackedScene = ENEMY_SCENES.get(variant, ENEMY_SCENES[FALLBACK_ENEMY_TYPE]) as PackedScene
		enemy = scene.instantiate() as BaseEnemy if scene != null else null
	if enemy == null:
		push_error("DungeonManager: не удалось создать врага варианта '%s'." % variant)
		return
	if is_boss:
		enemy.name = "Boss"
		# The boss keeps its actions inside the boss room floor. Must be set
		# before _ready(); stats come from its EnemyData resource.
		enemy.set("arena_rect", room["rect"] as Rect2)
		_boss = enemy
		# Part 8: defeating the boss unlocks "Запись 03" and ends the boss music.
		if not enemy.died.is_connected(_on_boss_died):
			enemy.died.connect(_on_boss_died)
	else:
		enemy.name = "Enemy_Room%02d_%d_%s" % [int(room["index"]), index_in_room, variant]
	_spawns_root.add_child(enemy)
	enemy.position = spawn["position"]


## Part 6: two cool-blue point lights per corridor, parented to Spawns so the
## corridor containers keep holding colliders only and everything is freed by
## _clear_runtime().
func _spawn_corridor_lights() -> void:
	if not ResourceLoader.exists(CORRIDOR_LIGHT_TEXTURE_PATH):
		return
	var light_texture := load(CORRIDOR_LIGHT_TEXTURE_PATH) as Texture2D
	if light_texture == null:
		return
	var corridors: Array = dungeon_data.get("corridors", [])
	for corridor_index in range(corridors.size()):
		var corridor: Dictionary = corridors[corridor_index]
		var floor_rect: Rect2 = corridor["floor_rect"]
		var horizontal: bool = String(corridor.get("orientation", "vertical")) == "horizontal"
		for light_index in range(CORRIDOR_LIGHT_POSITIONS.size()):
			var t: float = CORRIDOR_LIGHT_POSITIONS[light_index]
			var local_point: Vector2 = Vector2(t, 0.5) if horizontal else Vector2(0.5, t)
			var light := PointLight2D.new()
			light.name = "CorridorLight_%02d_%d" % [corridor_index, light_index]
			light.texture = light_texture
			light.color = CORRIDOR_LIGHT_COLOR
			light.energy = CORRIDOR_LIGHT_ENERGY
			light.texture_scale = CORRIDOR_LIGHT_SCALE
			light.position = floor_rect.position + floor_rect.size * local_point
			_spawns_root.add_child(light)


func _spawn_chest(spawn: Dictionary, room: Dictionary, index_in_room: int) -> void:
	var chest := CHEST_SCENE.instantiate() as Chest
	if chest == null:
		return
	chest.name = "Chest_Room%02d_%d" % [int(room["index"]), index_in_room]
	_spawns_root.add_child(chest)
	chest.position = spawn["position"]


func _place_player() -> void:
	if _player == null:
		return
	var start_position: Vector2 = get_start_position()
	# A new dungeon starts with full health: revive after death, heal otherwise.
	if _player.is_dead():
		_player.revive()
	elif _player.health < _player.max_health:
		_player.heal(_player.max_health)
	_player.configure_camera_limits(dungeon_data["bounds"])
	_player.teleport_to(start_position)


## Frees everything generated by the previous build. Scene content captured in
## _ready() (containers, player, HUD, UIs) stays.
func _clear_runtime() -> void:
	if _boss_bar != null:
		_boss_bar.hide_bar()
	_boss = null
	for container in [_rooms_root, _corridors_root, _spawns_root]:
		if container == null:
			continue
		for child in container.get_children():
			container.remove_child(child)
			child.queue_free()
	for child in get_children():
		if not _persistent_children.has(child):
			remove_child(child)
			child.queue_free()
	_room_nodes.clear()


# --- Runtime tracking (minimap, HUD) ----------------------------------------

func _track_current_room() -> void:
	if dungeon_data.is_empty() or _player == null:
		return
	var found: int = -1
	var position: Vector2 = _player.global_position
	for room in dungeon_data["rooms"]:
		if (room["rect"] as Rect2).has_point(position):
			found = int(room["index"])
			break
	if found == _current_room:
		return
	_current_room = found
	if found >= 0 and not _visited.has(found):
		_visited[found] = true
		if _minimap != null and _minimap.has_method("mark_visited"):
			_minimap.mark_visited(found)
		var room: Dictionary = dungeon_data["rooms"][found]
		print("[DUNGEON] Посещена комната %d: %s (%s)." % [found, String(room["room_id"]), DungeonGenerator.ROOM_TYPE_TITLES.get(String(room["type"]), "?")])
	if _minimap != null and _minimap.has_method("set_current"):
		_minimap.set_current(found)
	_update_boss_bar(found)
	# Part 8: normal rooms / corridors play the dungeon track, the boss room
	# (while its guardian is alive) switches to the boss track.
	_refresh_bgm()


## Part 8: boss defeated - unlock the Archive entry tied to the victory and
## cross-fade the music back to the dungeon track.
func _on_boss_died() -> void:
	_unlock_lore_for(ArchiveEntries.CONDITION_DEFEAT_BOSS)
	_refresh_bgm()


## Part 8: unlocks every Archive entry whose condition is `condition`.
func _unlock_lore_for(condition: String) -> void:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager == null or not save_manager.has_method("unlock_lore_by_condition"):
		return
	var unlocked: Array = save_manager.call("unlock_lore_by_condition", condition)
	if unlocked.is_empty() or not save_manager.has_method("autosave"):
		return
	# During _ready() of a freshly changed scene current_scene is not assigned
	# yet, so the autosave requested by unlock_lore() is skipped. Retry it
	# deferred (once the scene really is the current one) in that case only;
	# unlocks during normal play (boss defeat) were already autosaved.
	var tree: SceneTree = get_tree()
	if tree != null and tree.current_scene == null:
		save_manager.call_deferred("autosave", "lore_unlocked")


## Track that should play right now: "boss" in the boss room while the Ruin
## Guardian is alive, "dungeon" everywhere else. Play_bgm ignores repeats.
func _current_zone_bgm() -> String:
	if dungeon_data.is_empty():
		return BGM_DUNGEON
	var boss_room_index: int = int(dungeon_data.get("boss_room", -1))
	var boss_alive: bool = _boss != null and is_instance_valid(_boss) and not _boss.is_dead()
	if boss_alive and _current_room == boss_room_index:
		return BGM_BOSS
	return BGM_DUNGEON


func _refresh_bgm() -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_bgm"):
		audio.play_bgm(_current_zone_bgm())


## Part 8: AudioManager track expected for the player's current position
## ("boss" or "dungeon"); used by tests and tools.
func get_current_bgm_track() -> String:
	return _current_zone_bgm()


## Part 6: the BossHealthBar is shown only while the player stands in the boss
## room and the Ruin Guardian is still alive. Once the boss dies its bar hides
## itself after a short delay; leaving the room hides it immediately.
func _update_boss_bar(room_index: int) -> void:
	if _boss_bar == null or dungeon_data.is_empty():
		return
	var boss_room_index: int = int(dungeon_data.get("boss_room", -1))
	var boss_alive: bool = _boss != null and is_instance_valid(_boss) and not _boss.is_dead()
	if boss_alive and room_index == boss_room_index:
		if not _boss_bar.is_active() or _boss_bar.get_boss() != _boss:
			_boss_bar.show_boss(_boss)
	elif _boss_bar.is_active():
		_boss_bar.hide_bar()


## The Ruin Guardian of the current dungeon (null when not built yet / freed).
func get_boss() -> BaseEnemy:
	return _boss


func get_visited_rooms() -> Array:
	var result: Array = _visited.keys()
	result.sort()
	return result


# --- Transitions ------------------------------------------------------------

func _regenerate() -> void:
	var previous_seed: int = current_seed
	var next_seed: int = previous_seed
	if new_seed_on_regenerate:
		next_seed = _random_seed()
		var guard: int = 0
		while next_seed == previous_seed and guard < 16:
			next_seed = _random_seed()
			guard += 1
	if build_dungeon(next_seed):
		print("[DUNGEON] Новое подземелье готово: seed %d -> %d. Игрок в стартовой комнате." % [previous_seed, next_seed])
	else:
		# Extremely unlikely fallback: keep playing the old dungeon.
		_exit_requests_active = true


func _random_seed() -> int:
	return _rng.randi_range(RANDOM_SEED_MIN, RANDOM_SEED_MAX)


# --- HUD --------------------------------------------------------------------

func _connect_hud() -> void:
	if _player != null:
		if not _player.health_changed.is_connected(_on_player_health_changed):
			_player.health_changed.connect(_on_player_health_changed)
		_on_player_health_changed(_player.health, _player.max_health)
	if _core != null and _energy_label != null:
		if not _core.energy_changed.is_connected(_on_core_energy_changed):
			_core.energy_changed.connect(_on_core_energy_changed)
		if not _core.loadout_changed.is_connected(_on_core_loadout_changed):
			_core.loadout_changed.connect(_on_core_loadout_changed)
		_update_core_hud(_core.energy, _core.max_energy)
	# Part 7: level / XP line.
	if _progression != null and _level_label != null:
		if not _progression.xp_changed.is_connected(_on_progression_changed):
			_progression.xp_changed.connect(_on_progression_changed)
		if not _progression.skill_points_changed.is_connected(_on_progression_points_changed):
			_progression.skill_points_changed.connect(_on_progression_points_changed)
		_refresh_level_hud()


func _on_progression_changed(_xp: int, _xp_needed: int, _level: int) -> void:
	_refresh_level_hud()


func _on_progression_points_changed(_points: int) -> void:
	_refresh_level_hud()


## Part 7: "УР. N · Опыт X / Y · Очки навыков: Z" HUD line.
func _refresh_level_hud() -> void:
	if _level_label == null or _progression == null:
		return
	var needed: int = _progression.xp_to_next()
	var xp_text: String = ("Опыт %d / %d" % [_progression.xp, needed]) if needed > 0 else "Максимальный уровень"
	_level_label.text = "УР. %d  ·  %s  ·  Очки навыков: %d" % [_progression.level, xp_text, _progression.skill_points]


func _on_player_health_changed(current: int, maximum: int) -> void:
	if _health_label != null:
		_health_label.text = "HP %d / %d" % [current, maximum]


func _on_core_energy_changed(current: float, maximum: float) -> void:
	_update_core_hud(current, maximum)


func _on_core_loadout_changed(_slots: Array) -> void:
	if _core != null:
		_update_core_hud(_core.energy, _core.max_energy)


## Same HUD line as in test_room.gd: energy pool + what Q / E / R currently do.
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


func _refresh_hud() -> void:
	if dungeon_data.is_empty():
		return
	var counts: Dictionary = dungeon_data["room_type_counts"]
	if _seed_label != null:
		_seed_label.text = "SEED %d  ·  комнат: %d (старт 1 · бой %d · сокровищниц %d · босс 1)  ·  коридоров: %d  ·  выход — портал в комнате босса (%d)" % [
			current_seed, int(dungeon_data["room_count"]),
			int(counts.get(DungeonGenerator.TYPE_COMBAT, 0)),
			int(counts.get(DungeonGenerator.TYPE_TREASURE, 0)),
			(dungeon_data["corridors"] as Array).size(),
			int(dungeon_data["boss_room"]),
		]
	if _player != null:
		_on_player_health_changed(_player.health, _player.max_health)
	if _core != null:
		_update_core_hud(_core.energy, _core.max_energy)


func _print_summary() -> void:
	var counts: Dictionary = dungeon_data["room_type_counts"]
	var boss_index: int = int(dungeon_data["boss_room"])
	print("[DUNGEON] Подземелье сгенерировано: seed=%d, комнат=%d (старт %d, боевых %d, сокровищниц %d, босс %d), коридоров=%d, попытка=%d." % [
		current_seed, int(dungeon_data["room_count"]),
		int(counts.get(DungeonGenerator.TYPE_START, 0)),
		int(counts.get(DungeonGenerator.TYPE_COMBAT, 0)),
		int(counts.get(DungeonGenerator.TYPE_TREASURE, 0)),
		int(counts.get(DungeonGenerator.TYPE_BOSS, 0)),
		(dungeon_data["corridors"] as Array).size(),
		int(dungeon_data.get("attempt", 1)),
	])
	var start_room: Dictionary = dungeon_data["rooms"][int(dungeon_data["start_room"])]
	var boss_distance: int = int(dungeon_data["rooms"][boss_index]["distance"])
	print("[DUNGEON] Старт: комната 0 (%s). Босс: комната %d (%s), расстояние от старта: %d переходов. Выход: %s." % [
		String(start_room["room_id"]), boss_index,
		String(dungeon_data["rooms"][boss_index]["room_id"]),
		boss_distance, str(get_exit_position()),
	])


# --- Command-line overrides -------------------------------------------------

func _apply_cli_overrides() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dungeon-seed="):
			var seed_text: String = arg.get_slice("=", 1)
			if seed_text.is_valid_int():
				initial_seed = int(seed_text)
		elif arg.begins_with("--dungeon-rooms="):
			var rooms_text: String = arg.get_slice("=", 1)
			if rooms_text.is_valid_int():
				room_count = int(rooms_text)


# --- Corridor painting ------------------------------------------------------

func _draw() -> void:
	if dungeon_data.is_empty():
		return
	for corridor in dungeon_data["corridors"]:
		var floor_rect: Rect2 = corridor["floor_rect"]
		_draw_corridor_floor(floor_rect, corridor)
		for wall in corridor["walls"]:
			_draw_wall_rect(wall)


func _draw_corridor_floor(floor_rect: Rect2, corridor: Dictionary) -> void:
	draw_rect(floor_rect, CORRIDOR_FLOOR_COLOR, true)
	# Alternate plates along the passage, matching the rooms' checker rhythm.
	var orientation: String = String(corridor["orientation"])
	if orientation == "vertical":
		var rows: int = int(roundf(floor_rect.size.y / float(RoomData.TILE_SIZE)))
		for row in range(rows):
			if row % 2 == 1:
				continue
			var y: float = floor_rect.position.y + float(row) * float(RoomData.TILE_SIZE)
			var height: float = minf(float(RoomData.TILE_SIZE), floor_rect.end.y - y)
			draw_rect(Rect2(floor_rect.position.x, y, floor_rect.size.x, height), CORRIDOR_FLOOR_ALT_COLOR, true)
		# Centre guide line.
		var cx: float = floor_rect.get_center().x
		draw_dashed_line(Vector2(cx, floor_rect.position.y + 10.0), Vector2(cx, floor_rect.end.y - 10.0),
				CORRIDOR_GUIDE_COLOR, 3.0, 22.0, true, true)
		# Soft inner shadow along both walls.
		draw_rect(Rect2(floor_rect.position.x, floor_rect.position.y, 8.0, floor_rect.size.y), Color(0.02, 0.03, 0.06, 0.45), true)
		draw_rect(Rect2(floor_rect.end.x - 8.0, floor_rect.position.y, 8.0, floor_rect.size.y), Color(0.02, 0.03, 0.06, 0.45), true)
	else:
		var cols: int = int(roundf(floor_rect.size.x / float(RoomData.TILE_SIZE)))
		for col in range(cols):
			if col % 2 == 1:
				continue
			var x: float = floor_rect.position.x + float(col) * float(RoomData.TILE_SIZE)
			var width: float = minf(float(RoomData.TILE_SIZE), floor_rect.end.x - x)
			draw_rect(Rect2(x, floor_rect.position.y, width, floor_rect.size.y), CORRIDOR_FLOOR_ALT_COLOR, true)
		var cy: float = floor_rect.get_center().y
		draw_dashed_line(Vector2(floor_rect.position.x + 10.0, cy), Vector2(floor_rect.end.x - 10.0, cy),
				CORRIDOR_GUIDE_COLOR, 3.0, 22.0, true, true)
		draw_rect(Rect2(floor_rect.position.x, floor_rect.position.y, floor_rect.size.x, 8.0), Color(0.02, 0.03, 0.06, 0.45), true)
		draw_rect(Rect2(floor_rect.position.x, floor_rect.end.y - 8.0, floor_rect.size.x, 8.0), Color(0.02, 0.03, 0.06, 0.45), true)


func _draw_wall_rect(wall_rect: Rect2) -> void:
	# `wall_rect` spans the corridor between the two room wall faces; the
	# visual is the same top-down wall style as the rooms.
	draw_rect(wall_rect, CORRIDOR_WALL_COLOR, true)
	var edge: float = minf(WALL_EDGE, wall_rect.size.y)
	draw_rect(Rect2(wall_rect.position, Vector2(wall_rect.size.x, edge)), CORRIDOR_WALL_HIGHLIGHT_COLOR, true)
	draw_rect(Rect2(wall_rect.position.x, wall_rect.end.y - edge, wall_rect.size.x, edge), CORRIDOR_WALL_SHADOW_COLOR, true)
