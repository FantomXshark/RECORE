extends SceneTree
## Automated test for RE:CORE / Part 6 (content: enemies, boss, first biome).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage6_test.gd
##
## Covers:
##   1. EnemyData resources + enemy scenes (stats, armor, loot tables, BaseEnemy API).
##   2. Forgotten Ruins assets: TileSet atlas, room decor, lights, solid decor.
##   3. Generator: random Scout/Guardian/Hunter variants, boss variant, determinism.
##   4. ScoutEnemy: 180 px/s, series of 3 fast strikes, cooldown, slow, loot.
##   5. GuardianEnemy: 80 px/s, 30% armor, red-zone telegraph, slam, stagger cancel.
##   6. HunterEnemy: 120 px/s, keeps 200-300 px, fires 250 px/s / 8 dmg projectiles.
##   7. Projectile: straight flight, wall / player collision, expiry.
##   8. RuinGuardianBoss: 500 HP, phase 1 (slam + 2 scouts), phase 2 at 50%
##      (speed, fan of 5, dash), telegraphs, death cleanup, unique loot.
##   9. Boss loot: the epic module "Гнев Хранителя" works in Core/Inventory.
##  10. Dungeon runtime: archetype nodes, boss spawning, BossHealthBar UI.
##  11. Dungeon seed walkthrough helpers (seed 2025): room archetypes, boss room data.

const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")
const DUNGEON_SCENE: PackedScene = preload("res://scenes/dungeons/dungeon_scene.tscn")
const SCOUT_SCENE_PATH: String = "res://scenes/enemies/scout_enemy.tscn"
const GUARDIAN_SCENE_PATH: String = "res://scenes/enemies/guardian_enemy.tscn"
const HUNTER_SCENE_PATH: String = "res://scenes/enemies/hunter_enemy.tscn"
const BOSS_SCENE_PATH: String = "res://scenes/bosses/ruin_guardian_boss.tscn"
const PROJECTILE_SCENE: PackedScene = preload("res://scenes/effects/projectile.tscn")
const DANGER_ZONE_SCENE: PackedScene = preload("res://scenes/effects/danger_zone.tscn")
const TEST_SEED: int = 2025
const SCAN_SEEDS: int = 200
const LIBRARY_PATHS: Array[String] = [
	"res://scenes/rooms/library/start_room",
	"res://scenes/rooms/library/combat_room_small",
	"res://scenes/rooms/library/treasure_room",
	"res://scenes/rooms/library/boss_room",
]
const BOSS_MODULE_ID: String = "module_ruin_guardian"

var _failures: Array[String] = []
var _passed: int = 0
var _arena_root: Node2D = null
var _manager: DungeonManager = null
var _core: CoreSystem = null
var _inventory: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE / Part 6 - enemies, boss and Forgotten Ruins test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])
	_core = root.get_node_or_null("Core") as CoreSystem
	_inventory = root.get_node_or_null("Inventory")
	_arena_root = Node2D.new()
	_arena_root.name = "Stage6ArenaRoot"
	root.add_child(_arena_root)

	await _test_data_resources()
	_test_biome_assets()
	_test_generator_variants()
	await _test_scout()
	await _test_guardian()
	await _test_hunter()
	await _test_projectiles()
	await _test_boss()
	await _test_boss_module()
	await _test_dungeon_integration()
	await _test_seed_2025_content()
	await _cleanup()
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


func _physics(frames: int) -> void:
	for _i in range(frames):
		await physics_frame


# ============================================================================
# 1. Data resources and enemy scenes
# ============================================================================

func _test_data_resources() -> void:
	_section("1/11 EnemyData resources, inheritance and BaseEnemy API")
	_check(BaseEnemy.State.keys() == ["IDLE", "CHASE", "ATTACK", "HURT", "DEATH"],
			"BaseEnemy FSM has IDLE, CHASE, ATTACK, HURT, DEATH")
	var base_probe := BaseEnemy.new()
	var base_api_ok := true
	for method_name in ["take_damage", "die", "apply_slow", "get_loot_table", "is_dead", "get_state", "get_health"]:
		if not base_probe.has_method(method_name):
			base_api_ok = false
	_check(base_api_ok, "BaseEnemy exposes take_damage(), die(), apply_slow(), get_loot_table()")
	_check(base_probe is CharacterBody2D, "BaseEnemy extends CharacterBody2D")
	var probe_state_names: Array = BaseEnemy.State.keys()
	_check(probe_state_names.has("IDLE") and probe_state_names.has("DEATH"), "BaseEnemy.State enum is available")
	base_probe.free()

	var expected: Dictionary = {
		"scout": {
			"hp": 30, "speed": 180.0, "armor": 0.0, "id": "scout", "name": "Разведчик",
			"scene": SCOUT_SCENE_PATH, "script": "scout_enemy.gd", "boss": false,
		},
		"guardian": {
			"hp": 80, "speed": 80.0, "armor": 0.3, "id": "guardian", "name": "Страж",
			"scene": GUARDIAN_SCENE_PATH, "script": "guardian_enemy.gd", "boss": false,
		},
		"hunter": {
			"hp": 50, "speed": 120.0, "armor": 0.0, "id": "hunter", "name": "Охотник",
			"scene": HUNTER_SCENE_PATH, "script": "hunter_enemy.gd", "boss": false,
		},
		"ruin_guardian_boss": {
			"hp": 500, "speed": 88.0, "armor": 0.0, "id": "ruin_guardian", "name": "Хранитель Руин",
			"scene": BOSS_SCENE_PATH, "script": "ruin_guardian_boss.gd", "boss": true, "visual": "boss",
		},
	}
	var arena := _new_arena()
	for key in expected.keys():
		var want: Dictionary = expected[key]
		var data_path: String = "res://resources/enemies/%s.tres" % key
		_check(ResourceLoader.exists(data_path), "%s.tres exists" % key)
		var data := load(data_path) as EnemyData
		_check(data != null, "%s.tres loads as EnemyData" % key)
		if data == null:
			continue
		_check(data.id == want["id"], "%s: id is '%s'" % [key, want["id"]])
		_check(data.display_name == want["name"], "%s: display_name is '%s'" % [key, want["name"]])
		_check(data.max_health == int(want["hp"]), "%s: max_health == %d" % [key, want["hp"]])
		_check(is_equal_approx(data.move_speed, float(want["speed"])), "%s: move_speed == %.0f px/s" % [key, want["speed"]])
		_check(is_equal_approx(data.armor, float(want["armor"])), "%s: armor == %.2f" % [key, want["armor"]])
		_check(data.is_boss() == bool(want["boss"]), "%s: is_boss() is %s" % [key, str(want["boss"])])
		_check(not data.loot_table.is_empty(), "%s: loot_table is filled" % key)
		_check(not data.description.is_empty(), "%s: description is filled" % key)

		# Loot entries are valid.
		var loot_valid := true
		for entry in data.loot_table:
			var entry_id: String = String(entry.get("id", ""))
			if entry_id != BaseEnemy.RANDOM_MODULE_ID and not ItemDatabase.has_item(entry_id):
				loot_valid = false
			if int(entry.get("min_amount", 0)) < 1 or int(entry.get("max_amount", 0)) < int(entry.get("min_amount", 0)):
				loot_valid = false
			var chance: float = float(entry.get("chance", -1.0))
			if chance <= 0.0 or chance > 1.0:
				loot_valid = false
		_check(loot_valid, "%s: loot_table entries reference known items with valid ranges/chances" % key)

		# Scene is a BaseEnemy subclass with the right data and scripts.
		_check(ResourceLoader.exists(String(want["scene"])), "%s: scene exists" % want["scene"].get_file())
		var packed := load(String(want["scene"])) as PackedScene
		var enemy := packed.instantiate() as BaseEnemy if packed != null else null
		_check(enemy != null, "%s: scene instantiates as BaseEnemy" % key)
		if enemy == null:
			continue
		_check(enemy.data == data, "%s: scene uses its EnemyData resource" % key)
		_check(enemy.get_script().resource_path.ends_with(String(want["script"])), "%s: script is %s" % [key, want["script"]])
		arena.add_child(enemy)
		_check(enemy.health == int(want["hp"]) and enemy.max_health == int(want["hp"]), "%s: starts with full HP (%d)" % [key, want["hp"]])
		_check(absf(enemy.move_speed - float(want["speed"])) < 0.001, "%s: stats copied from data in _ready" % key)
		_check(enemy.is_in_group("enemies"), "%s: joins the 'enemies' group" % key)
		_check(enemy.collision_layer == 4 and enemy.collision_mask == 1, "%s: Enemy layer, collides with World only" % key)
		var detection := enemy.get_node("DetectionZone/CollisionShape2D") as CollisionShape2D
		_check(detection != null and is_equal_approx((detection.shape as CircleShape2D).radius, data.detection_radius),
				"%s: detection circle matches EnemyData.detection_radius (%d px)" % [key, int(data.detection_radius)])
		var visual := enemy.get_node_or_null("Visual")
		var expected_visual: String = String(want.get("visual", data.id))
		_check(visual != null and visual.get("kind") == expected_visual, "%s: Visual node uses the '%s' look" % [key, expected_visual])
		enemy.queue_free()
		await physics_frame

	# Boss loot: guaranteed unique epic module + resources.
	var boss_data := load("res://resources/enemies/ruin_guardian_boss.tres") as EnemyData
	var guaranteed_module := false
	var cell_range := Vector2i(-1, -1)
	var scrap_range := Vector2i(-1, -1)
	for entry in boss_data.loot_table:
		if String(entry.get("id", "")) == BOSS_MODULE_ID and float(entry.get("chance", 0.0)) >= 1.0 \
				and int(entry.get("min_amount", 0)) == 1 and int(entry.get("max_amount", 0)) == 1:
			guaranteed_module = true
		if String(entry.get("id", "")) == "energy_cell":
			cell_range = Vector2i(int(entry.get("min_amount", 0)), int(entry.get("max_amount", 0)))
		if String(entry.get("id", "")) == "scrap_metal":
			scrap_range = Vector2i(int(entry.get("min_amount", 0)), int(entry.get("max_amount", 0)))
	_check(guaranteed_module, "boss loot_table guarantees module_ruin_guardian x1")
	_check(cell_range == Vector2i(3, 5) and scrap_range == Vector2i(4, 6), "boss loot: energy_cell 3-5 and scrap_metal 4-6")

	# BaseEnemy.get_loot_table() rolls.
	var scout := _spawn_enemy(SCOUT_SCENE_PATH, arena, Vector2.ZERO)
	var scout_loot_ok := true
	for _i in range(80):
		var rolled: Array[Dictionary] = scout.get_loot_table()
		var scrap_found := false
		for entry in rolled:
			var entry_id: String = String(entry["id"])
			if not ItemDatabase.has_item(entry_id):
				scout_loot_ok = false
			if entry_id == "scrap_metal":
				scrap_found = true
				if int(entry["amount"]) < 1 or int(entry["amount"]) > 2:
					scout_loot_ok = false
			elif entry_id == "energy_cell" and int(entry["amount"]) != 1:
				scout_loot_ok = false
		if not scrap_found:
			scout_loot_ok = false
	_check(scout_loot_ok, "Scout loot roll: scrap_metal 1-2 always, optional energy_cell x1 / base module")

	var boss := (load(BOSS_SCENE_PATH) as PackedScene).instantiate() as RuinGuardianBoss
	boss.arena_rect = Rect2(-300, -300, 600, 600)
	arena.add_child(boss)
	var boss_loot_ok := true
	for _i in range(25):
		var rolled: Array[Dictionary] = boss.get_loot_table()
		var has_module := false
		for entry in rolled:
			var entry_id: String = String(entry["id"])
			if entry_id == BOSS_MODULE_ID:
				has_module = true
				if int(entry["amount"]) != 1:
					boss_loot_ok = false
			elif entry_id == "energy_cell" and (int(entry["amount"]) < 3 or int(entry["amount"]) > 5):
				boss_loot_ok = false
			elif entry_id == "scrap_metal" and (int(entry["amount"]) < 4 or int(entry["amount"]) > 6):
				boss_loot_ok = false
			elif not ItemDatabase.has_item(entry_id):
				boss_loot_ok = false
		if not has_module:
			boss_loot_ok = false
	_check(boss_loot_ok, "boss loot roll (25x): module_ruin_guardian x1, energy_cell 3-5, scrap_metal 4-6 always")

	var item := ItemDatabase.get_item(BOSS_MODULE_ID)
	_check(item != null and item.category == ItemData.Category.MODULE, "module_ruin_guardian is registered as a MODULE item")
	_check(item != null and item.get_rarity() == ItemData.Rarity.EPIC and item.get_title() == "Гнев Хранителя",
			"unique boss module is EPIC and named «Гнев Хранителя»")
	_check(item != null and item.module != null and item.module.name == "RuinGuardian" and item.module.energy_cost == 60,
			"module_ruin_guardian references the RuinGuardian ModuleData (60 energy)")
	await _free_arena(arena)


# ============================================================================
# 2. Forgotten Ruins biome assets
# ============================================================================

func _test_biome_assets() -> void:
	_section("2/11 Forgotten Ruins: TileSet atlas, room decor, colliders and lights")
	_check(ResourceLoader.exists("res://assets/tilesets/forgotten_ruins_tileset.tres"), "forgotten_ruins_tileset.tres exists")
	_check(ResourceLoader.exists("res://assets/tilesets/forgotten_ruins_tileset.png"), "forgotten_ruins_tileset.png exists")
	_check(ResourceLoader.exists("res://assets/sprites/light_radial.png"), "light_radial.png exists")
	var tileset := load("res://assets/tilesets/forgotten_ruins_tileset.tres") as TileSet
	_check(tileset != null, "tileset loads as TileSet")
	if tileset != null:
		_check(tileset.tile_size == Vector2i(64, 64), "tileset tile_size is 64x64 (drawn 2x = 128 px)")
		_check(tileset.get_source_count() >= 1, "tileset has an atlas source")
		var source := tileset.get_source(RuinsTiles.SOURCE_ID) as TileSetAtlasSource
		_check(source != null, "source 0 is a TileSetAtlasSource")
		if source != null:
			_check(source.texture != null, "atlas source has a texture")
			_check(source.get_tiles_count() == 19, "atlas exposes 19 tiles (8 floors, 8 decor, 3 overlays), got %d" % source.get_tiles_count())
			_check(source.has_tile(Vector2i(0, 0)) and source.has_tile(Vector2i(5, 0)) and source.has_tile(Vector2i(0, 1))
					and source.has_tile(Vector2i(6, 1)) and source.has_tile(Vector2i(2, 2)),
					"atlas contains floor, rune, column, rune_stone and overlay tiles")
	_check(RuinsTiles.has_atlas(), "RuinsTiles resolves the atlas texture")
	for kind in ["floor_a", "floor_b", "cracked", "moss", "broken", "rune", "mosaic", "dark"]:
		_check(RuinsTiles.FLOOR_CELLS.has(kind), "floor kind '%s' is mapped to an atlas cell" % kind)
	for kind in ["column", "broken_column", "statue", "rubble", "urn", "brazier", "rune_stone"]:
		_check(RuinsTiles.DECOR_CELLS.has(kind), "decor kind '%s' is mapped to an atlas cell" % kind)

	var expected_lights: Dictionary = {
		"start_room": 2, "combat_room_small": 1, "treasure_room": 2, "boss_room": 3,
	}
	for base in LIBRARY_PATHS:
		var data := load(base + ".tres") as RoomData
		var label: String = base.get_file()
		_check(data != null, "%s.tres loads as RoomData" % label)
		if data == null:
			continue
		_check(not data.decor_kinds.is_empty(), "%s: decor_kinds is filled" % label)
		_check(data.decor_kinds.size() == data.get_spawn_tiles("decor").size(),
				"%s: one decor_kind per decor tile (%d)" % [label, data.get_spawn_tiles("decor").size()])
		var kinds_ok := true
		var solid_count: int = 0
		var brazier_count: int = 0
		for entry in data.get_decor_entries():
			var kind: String = String(entry["kind"])
			if not RuinsTiles.has_decor(kind):
				kinds_ok = false
			if RuinsTiles.is_solid_decor(kind):
				solid_count += 1
			if kind == "brazier":
				brazier_count += 1
		_check(kinds_ok, "%s: every decor kind exists in the ruins atlas" % label)
		_check(solid_count >= 1, "%s: has solid decor (columns/statues/braziers/rune stones)" % label)

		# Room scene drawn with the atlas.
		var scene := load(base + ".tscn") as PackedScene
		var room := scene.instantiate() as LibraryRoom
		root.add_child(room)
		_check(room.uses_tile_atlas(), "%s: floor and decor are drawn with the ruins tile atlas" % label)
		var lights: Array[PointLight2D] = room.get_lights()
		_check(lights.size() == int(expected_lights.get(data.room_id, -1)),
				"%s: %d point light(s) (main room light + one per brazier), got %d" % [label, int(expected_lights.get(data.room_id, 0)), lights.size()])
		var lights_ok := true
		for light in lights:
			if light.texture == null or light.energy <= 0.0 or light.color.a <= 0.0:
				lights_ok = false
		_check(lights_ok, "%s: every light has a radial texture, colour and positive energy" % label)
		if not lights.is_empty():
			_check(lights[0].name == "RoomLight" and lights[0].energy > 0.3, "%s: main RoomLight is present" % label)
		var decor_body := room.get_decor_body()
		if solid_count > 0:
			_check(decor_body != null and decor_body.get_child_count() == solid_count
					and decor_body.collision_layer == 1, "%s: DecorBodies holds %d World-layer colliders" % [label, solid_count])
		else:
			_check(decor_body == null, "%s: no DecorBodies without solid decor" % label)
		# Extra brazier lights are teal.
		if brazier_count > 0:
			var brazier_light_found := false
			for light in lights:
				if light.name.begins_with("BrazierLight"):
					brazier_light_found = true
			_check(brazier_light_found, "%s: brazier decor adds teal point lights" % label)
		root.remove_child(room)
		room.queue_free()

	# The atlas tile colour families match the biome palette (dark blue / grey / violet / teal).
	var atlas_texture := RuinsTiles.get_texture()
	if atlas_texture != null:
		_check(atlas_texture.get_width() == 512 and atlas_texture.get_height() == 192, "atlas texture is 512x192 (8x3 cells of 64 px)")
		var image := atlas_texture.get_image()
		if image != null:
			var floor_pixel: Color = image.get_pixel(30, 30)
			var rune_pixel: Color = image.get_pixel(5 * 64 + 32, 31)
			var stone_pixel: Color = image.get_pixel(2 * 64 + 32, 21)
			_check(floor_pixel.b > floor_pixel.r and floor_pixel.b > floor_pixel.g and floor_pixel.b < 0.35,
					"floor tiles are dark blue (blue dominates red/green, value stays low)")
			_check(rune_pixel.g > 0.9 and rune_pixel.b > 0.85, "rune tile carries bright teal energy colours")
			_check(stone_pixel.g > stone_pixel.r and stone_pixel.b > stone_pixel.r, "statue tile is carved from grey-blue stone")


# ============================================================================
# 3. Generator variants
# ============================================================================

func _test_generator_variants() -> void:
	_section("3/11 Generator: enemy archetypes, boss variant, determinism (%d seeds)" % SCAN_SEEDS)
	var tallies: Dictionary = {"scout": 0, "guardian": 0, "hunter": 0, "boss": 0}
	var invalid: int = 0
	var boss_count_errors: int = 0
	var combat_variant_errors: int = 0
	var decor_kind_errors: int = 0
	var room_with_two_types: int = 0
	for seed_value in range(1, SCAN_SEEDS + 1):
		var data: Dictionary = DungeonGenerator.new().generate(seed_value, {})
		if data.is_empty():
			invalid += 1
			continue
		var bosses: int = 0
		for room in data["rooms"]:
			var room_type: String = String(room["type"])
			var enemy_variants: Array = []
			var enemy_index: int = 0
			for spawn in room["spawns"]:
				match String(spawn["kind"]):
					"enemy":
						var variant: String = String(spawn.get("variant", ""))
						if room_type == "boss" and enemy_index == 0:
							if variant != "boss":
								invalid += 1
							bosses += 1
						elif not DungeonGenerator.ENEMY_TYPES.has(variant):
							if room_type == "combat":
								combat_variant_errors += 1
							else:
								invalid += 1
						if tallies.has(variant):
							tallies[variant] = int(tallies[variant]) + 1
						enemy_variants.append(variant)
						enemy_index += 1
					"decor":
						if not RuinsTiles.has_decor(String(spawn.get("decor_kind", ""))):
							decor_kind_errors += 1
			var distinct: Dictionary = {}
			for variant in enemy_variants:
				distinct[variant] = true
			if distinct.size() >= 2:
				room_with_two_types += 1
		if bosses != 1:
			boss_count_errors += 1
	_check(invalid == 0, "all scanned seeds: only scout/guardian/hunter outside the boss slot and the boss variant sits in the first boss-room slot")
	_check(boss_count_errors == 0, "exactly one boss variant per dungeon on every seed")
	_check(combat_variant_errors == 0, "every combat-room enemy uses a Scout/Guardian/Hunter variant")
	_check(decor_kind_errors == 0, "every decor spawn carries a known ruins decor_kind")
	_check(int(tallies["scout"]) > 0 and int(tallies["guardian"]) > 0 and int(tallies["hunter"]) > 0,
			"all three archetypes are rolled across the scanned seeds %s" % str(tallies))
	_check(int(tallies["boss"]) == SCAN_SEEDS, "one boss variant per seed (%d)" % int(tallies["boss"]))
	_check(int(tallies["scout"]) >= 20 and int(tallies["guardian"]) >= 20 and int(tallies["hunter"]) >= 20,
			"archetype distribution is reasonably mixed (each >= 20 spawns)")
	_check(room_with_two_types >= 10, "many rooms mix two different archetypes (%d rooms)" % room_with_two_types)

	# Determinism: same seed -> identical variants; different seeds differ.
	var first: Dictionary = DungeonGenerator.new().generate(TEST_SEED, {})
	var second: Dictionary = DungeonGenerator.new().generate(TEST_SEED, {})
	_check(first == second, "seed %d: two generator calls return identical data including variants" % TEST_SEED)
	_check(_variant_signature(first) == _variant_signature(second), "seed %d: enemy variant list is deterministic" % TEST_SEED)
	var signatures: Dictionary = {}
	for seed_value in range(1, 21):
		signatures[_variant_signature(DungeonGenerator.new().generate(seed_value, {}))] = true
	_check(signatures.size() >= 5, "20 seeds give many different archetype layouts (%d unique)" % signatures.size())


func _variant_signature(data: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for room in data.get("rooms", []):
		for spawn in room["spawns"]:
			if String(spawn["kind"]) == "enemy":
				parts.append("%s:%s" % [str(spawn["tile"]), String(spawn.get("variant", ""))])
	return "|".join(parts)


# ============================================================================
# 4. Scout
# ============================================================================

func _test_scout() -> void:
	_section("4/11 ScoutEnemy: 180 px/s, series of 3 fast strikes, cooldown, slow, loot")
	var arena := _new_arena()
	var player := _spawn_player(arena, Vector2(0, 320))
	var scout := _spawn_enemy(SCOUT_SCENE_PATH, arena, Vector2.ZERO)
	await _physics(3)
	_check(scout is ScoutEnemy and scout is BaseEnemy, "scout_enemy.tscn instantiates as ScoutEnemy (BaseEnemy)")
	_check(scout.max_health == 30 and scout.health == 30 and is_equal_approx(scout.move_speed, 180.0),
			"Scout: 30 HP, 180 px/s")
	_check(scout.state == BaseEnemy.State.CHASE, "Scout detects the player at 320 px (< 380) and enters CHASE")
	var chase_speed_ok := false
	for _i in range(4):
		await physics_frame
		if scout.state == BaseEnemy.State.CHASE and absf(scout.velocity.length() - 180.0) < 2.0:
			chase_speed_ok = true
	_check(chase_speed_ok, "Scout chases at 180 px/s")

	# Time distortion from the RE:CORE "Искажение" slows it to 72 px/s.
	scout.apply_slow(0.4, 2.0)
	await physics_frame
	_check(scout.is_slowed() and absf(scout.get_effective_move_speed() - 72.0) < 0.01
			and absf(scout.velocity.length() - 72.0) < 2.0, "Scout slowed ×0.4: 180 -> 72 px/s")
	var slow_expired := false
	for _i in range(140):
		_pin_now(player, Vector2(0, 320))
		await physics_frame
		if not scout.is_slowed() and scout.state == BaseEnemy.State.CHASE \
				and absf(scout.velocity.length() - 180.0) < 2.0:
			slow_expired = true
			break
	_check(slow_expired, "slow wears off after 2 s and the Scout returns to 180 px/s")

	# Close in and attack.
	var reached_attack := false
	for _i in range(160):
		_pin_now(player, Vector2(0, 320))
		await physics_frame
		if scout.state == BaseEnemy.State.ATTACK:
			reached_attack = true
			break
	_check(reached_attack, "Scout enters ATTACK at its attack range (46 px)")
	var health_before_series: int = player.health
	for _i in range(90):
		_pin_now(player, Vector2(0, 320))
		await physics_frame
		if scout.attack_count >= ScoutEnemy.COMBO_HITS:
			break
	_check(scout.attack_count == ScoutEnemy.COMBO_HITS, "one series is exactly 3 strikes (attack_count == 3)")
	_check(health_before_series - player.health == 12, "3 quick hits × 4 damage = 12 damage (dealt %d)" % (health_before_series - player.health))
	_check(scout.state == BaseEnemy.State.CHASE, "after the 3rd hit the Scout drops to CHASE (cooldown starts)")
	var hits_after_series: int = scout.attack_count
	var health_after_series: int = player.health
	var calm := true
	for _i in range(40):
		_pin_now(player, Vector2(0, 320))
		await physics_frame
		if scout.attack_count != hits_after_series or player.health != health_after_series:
			calm = false
	_check(calm, "short cooldown: no new strikes within 0.65 s after the series")
	var restarted := false
	for _i in range(110):
		_pin_now(player, Vector2(0, 320))
		await physics_frame
		if scout.attack_count >= 4:
			restarted = true
			break
	_check(restarted, "after the cooldown the Scout opens a new series (4th strike)")

	# Loot on death (the player is moved away so drops are not magnetised).
	player.global_position = Vector2(4000, 4000)
	player.velocity = Vector2.ZERO
	await _physics(3)
	_check(scout.state == BaseEnemy.State.IDLE, "Scout returns to IDLE when the player leaves its detection zone")
	var drops_before: int = _loot_drops(arena).size()
	_check(scout.take_damage(1000, Vector2(4000, 4000)) and scout.state == BaseEnemy.State.DEATH and scout.health == 0,
			"Scout dies from lethal damage")
	await physics_frame
	var drops: Array = _loot_drops(arena)
	_check(drops.size() >= drops_before + 1 and _loot_ids_valid(arena), "Scout drops valid loot (scrap_metal guaranteed) on death")
	await _free_arena(arena)


# ============================================================================
# 5. Guardian
# ============================================================================

func _test_guardian() -> void:
	_section("5/11 GuardianEnemy: 80 px/s, 30% armor, red-zone telegraph, slam, stagger cancel")
	var arena := _new_arena()
	var player := _spawn_player(arena, Vector2(400, 0))
	var guardian := _spawn_enemy(GUARDIAN_SCENE_PATH, arena, Vector2.ZERO)
	await _physics(3)
	_check(guardian is GuardianEnemy and guardian.max_health == 80 and is_equal_approx(guardian.move_speed, 80.0),
			"Guardian: 80 HP, 80 px/s")
	_check(guardian.state == BaseEnemy.State.IDLE, "Guardian stays IDLE while the player is outside its 340 px detection zone")

	# Armor: incoming damage reduced by 30% (rounded, at least 1).
	_check(guardian.reduce_incoming_damage(10) == 7 and guardian.reduce_incoming_damage(24) == 17
			and guardian.reduce_incoming_damage(1) == 1, "armor formula: 10 -> 7, 24 -> 17, 1 -> 1")
	_check(guardian.take_damage(10, player.global_position) and guardian.health == 73, "Guardian takes 10 raw damage as 7 (80 -> 73)")
	_check(guardian.state == BaseEnemy.State.HURT, "the first hit staggers the Guardian (HURT)")
	_check(guardian.take_damage(24, player.global_position) and guardian.health == 56, "24 raw damage lands as 17 (73 -> 56)")
	await _physics(20)
	_check(guardian.state == BaseEnemy.State.IDLE, "after HURT the Guardian returns to IDLE without a target")
	var scout_armor_check := _spawn_enemy(SCOUT_SCENE_PATH, arena, Vector2(2000, 0))
	await physics_frame
	_check(scout_armor_check.reduce_incoming_damage(10) == 10, "an enemy without armor takes full damage (Scout: 10 -> 10)")
	scout_armor_check.queue_free()
	await physics_frame

	# Approach at 80 px/s.
	player.global_position = guardian.global_position + Vector2(250, 0)
	player.velocity = Vector2.ZERO
	var speed_ok := false
	for _i in range(5):
		await physics_frame
		if guardian.state == BaseEnemy.State.CHASE and absf(guardian.velocity.length() - 80.0) < 2.0:
			speed_ok = true
	_check(speed_ok, "Guardian chases at 80 px/s")

	# Step next to it: telegraph appears.
	var near_offset := Vector2(0, 66)
	var near_position: Vector2 = guardian.global_position + near_offset
	var telegraph_seen := false
	for _i in range(60):
		_pin_now(player, guardian.global_position + near_offset)
		await physics_frame
		if guardian.is_telegraphing():
			telegraph_seen = true
			break
	_check(telegraph_seen and guardian.state == BaseEnemy.State.ATTACK, "Guardian enters ATTACK and winds up a slam")
	var zones: Array = _telegraphs_in(arena)
	_check(zones.size() == 1, "exactly one red danger zone telegraph is shown, got %d" % zones.size())
	if zones.size() == 1:
		var zone: Node2D = zones[0]
		_check(is_equal_approx(float(zone.get("radius")), 102.0), "danger zone radius is 102 px (attack_range + 24)")
		_check(absf(float(zone.get("duration")) - 0.8) < 0.001, "telegraph duration is 0.8 s (EnemyData.telegraph_time)")
		_check((zone.global_position - guardian.global_position).length() < 1.0, "danger zone is centred on the Guardian")

	# Stay inside the zone: damage lands when the wind-up ends.
	var health_before_slam: int = player.health
	var slam_hit := false
	for _i in range(80):
		_pin_now(player, guardian.global_position + near_offset)
		await physics_frame
		if player.health < health_before_slam:
			slam_hit = true
			break
	_check(slam_hit and health_before_slam - player.health == 18, "slam deals 18 damage after the telegraph (dealt %d)" % (health_before_slam - player.health))
	await _physics(10)
	_check(_telegraphs_in(arena).is_empty(), "the danger zone frees itself after detonation")
	_check(guardian.state == BaseEnemy.State.ATTACK, "Guardian recovers in place after the slam")

	# Second wind-up, then stagger the Guardian: the slam is cancelled.
	var second_telegraph := false
	for _i in range(170):
		_pin_now(player, guardian.global_position + near_offset)
		await physics_frame
		if guardian.is_telegraphing():
			second_telegraph = true
			break
	_check(second_telegraph, "Guardian starts another telegraphed slam while the player stays in reach")
	var health_before_cancel: int = player.health
	_check(guardian.take_damage(5, player.global_position) and guardian.state == BaseEnemy.State.HURT, "a hit staggers the Guardian mid-wind-up")
	await physics_frame
	_check(not guardian.is_telegraphing() and _telegraphs_in(arena).is_empty(), "HURT cancels the slam and removes the red zone")
	# The cancelled wind-up never detonates. The Guardian may start a brand-new
	# wind-up after HURT (the cooldown had already expired), but a full new
	# 0.8 s telegraph is required, so no damage can land within the next 0.4 s.
	var safe := true
	for _i in range(25):
		_pin_now(player, guardian.global_position + near_offset)
		await physics_frame
		if player.health != health_before_cancel:
			safe = false
	_check(safe, "the cancelled slam deals no damage (any new wind-up needs its full 0.8 s telegraph again)")
	await _free_arena(arena)


# ============================================================================
# 6. Hunter
# ============================================================================

func _test_hunter() -> void:
	_section("6/11 HunterEnemy: 120 px/s, keeps 200-300 px, 250 px/s projectiles for 8 damage")
	# --- Stand-off band ---
	var arena := _new_arena()
	var player := _spawn_player(arena, Vector2(0, 250))
	var hunter := _spawn_enemy(HUNTER_SCENE_PATH, arena, Vector2.ZERO)
	await _physics(3)
	_check(hunter is HunterEnemy and hunter.max_health == 50 and is_equal_approx(hunter.move_speed, 120.0),
			"Hunter: 50 HP, 120 px/s")
	_check(hunter.state == BaseEnemy.State.CHASE or hunter.state == BaseEnemy.State.ATTACK,
			"Hunter detects the player at 250 px (< 500) and engages")
	var fired := false
	for _i in range(70):
		_pin_now(player, Vector2(0, 250))
		await physics_frame
		if hunter.projectiles_fired >= 1:
			fired = true
			break
	_check(fired, "inside the 200-300 px band the Hunter aims for 0.24 s and fires")
	_check(hunter.attack_count == 1 and hunter.projectiles_fired == 1, "one projectile per attack (attack_count 1, fired 1)")
	var projectile: Node2D = null
	for child in arena.get_children():
		if child.is_in_group("enemy_projectiles"):
			projectile = child
			break
	_check(projectile != null, "the projectile is spawned in the room container (group 'enemy_projectiles')")
	if projectile != null:
		_check(is_equal_approx(float(projectile.get("speed")), 250.0) and int(projectile.get("damage")) == 8,
				"projectile stats: 250 px/s, 8 damage")
		var shot_direction: Vector2 = projectile.get("direction")
		# The Hunter may strafe a few pixels sideways before aiming, so the
		# shot is checked against its own recorded direction (aimed at the player).
		_check(absf(shot_direction.length() - 1.0) < 0.0001 and shot_direction.y > 0.98 and absf(shot_direction.x) < 0.2,
				"projectile direction is aimed at the player (mostly +Y, unit length): %s" % str(shot_direction))
		var p0: Vector2 = projectile.global_position
		await physics_frame
		if is_instance_valid(projectile):
			var step: Vector2 = projectile.global_position - p0
			_check(absf(step.length() - 250.0 / 60.0) < 0.2 and step.normalized().dot(shot_direction) > 0.9999,
					"projectile flies straight along its direction: 250/60 px per physics tick")
	var health_before: int = player.health
	var hit := false
	for _i in range(90):
		_pin_now(player, Vector2(0, 250))
		await physics_frame
		if player.health < health_before:
			hit = true
			break
	_check(hit and health_before - player.health == 8, "a projectile hit deals exactly 8 damage")
	await _physics(2)
	_check(_projectile_count(arena) == 0, "the projectile is destroyed when it hits the player")
	# Leaving the detection zone stops the attack.
	player.global_position = Vector2(0, 2000)
	player.velocity = Vector2.ZERO
	await _physics(6)
	_check(hunter.state == BaseEnemy.State.IDLE, "Hunter returns to IDLE after the player leaves its detection zone")
	var fired_when_idle: int = hunter.projectiles_fired
	await _physics(30)
	_check(hunter.projectiles_fired == fired_when_idle and hunter.state == BaseEnemy.State.IDLE, "no shots are fired without a target")
	await _free_arena(arena)

	# --- Kiting: hugged closer than MIN_RANGE the Hunter backs off and holds fire ---
	var arena2 := _new_arena()
	var player2 := _spawn_player(arena2, Vector2(0, 40))
	var hunter2 := _spawn_enemy(HUNTER_SCENE_PATH, arena2, Vector2.ZERO)
	await _physics(3)
	var distance_start: float = hunter2.global_position.distance_to(player2.global_position)
	var retreating := false
	for _i in range(40):
		_pin_now(player2, Vector2(0, 40))
		await physics_frame
		if hunter2.state == BaseEnemy.State.CHASE and hunter2.velocity.y < -100.0:
			retreating = true
	var distance_after: float = hunter2.global_position.distance_to(player2.global_position)
	_check(retreating, "hugged at 40 px the Hunter retreats (velocity away from the player)")
	_check(distance_after > distance_start + 50.0, "distance grows while retreating: %.0f -> %.0f px" % [distance_start, distance_after])
	_check(hunter2.projectiles_fired == 0, "no shot while the player is closer than 150 px (MIN_FIRE_DISTANCE)")
	var fired_after_retreat := false
	for _i in range(70):
		_pin_now(player2, Vector2(0, 40))
		await physics_frame
		if hunter2.projectiles_fired >= 1:
			fired_after_retreat = true
			break
	_check(fired_after_retreat, "once the gap is restored the Hunter turns and fires")
	await _free_arena(arena2)

	# --- Far away (inside detection, beyond MAX_RANGE): approaches at 120 px/s ---
	var arena3 := _new_arena()
	var player3 := _spawn_player(arena3, Vector2(0, 420))
	var hunter3 := _spawn_enemy(HUNTER_SCENE_PATH, arena3, Vector2.ZERO)
	await _physics(3)
	var approaching := false
	for _i in range(5):
		_pin_now(player3, Vector2(0, 420))
		await physics_frame
		if hunter3.state == BaseEnemy.State.CHASE and absf(hunter3.velocity.length() - 120.0) < 2.0 and hunter3.velocity.y > 100.0:
			approaching = true
	_check(approaching, "beyond the 300 px band the Hunter approaches the player at 120 px/s")
	await _free_arena(arena3)


# ============================================================================
# 7. Projectile collision rules
# ============================================================================

func _test_projectiles() -> void:
	_section("7/11 Projectile: straight flight, wall collision, player collision, expiry")
	# a) Wall.
	var arena := _new_arena(Rect2(-200, -200, 400, 400))
	var player := _spawn_player(arena, Vector2(3000, 3000))
	await _physics(2)
	var wall_shot := _spawn_projectile(arena, Vector2(0, 0), Vector2.RIGHT, 250.0, 8, 1200.0)
	await _physics(65)
	_check(not is_instance_valid(wall_shot), "a projectile is destroyed when it reaches a World-layer wall (at x = 200)")
	_check(player.health == 100, "wall collision deals no damage to the player (hp=%d)" % player.health)
	# b) Expiry by max_distance (no wall in the way).
	var short_shot := _spawn_projectile(arena, Vector2(0, 0), Vector2.LEFT, 250.0, 8, 70.0)
	await _physics(40)
	_check(not is_instance_valid(short_shot), "a projectile expires after its maximum travel distance")
	await _free_arena(arena)

	# c) Player hit.
	var arena2 := _new_arena()
	var player2 := _spawn_player(arena2, Vector2(150, 0))
	var player_shot := _spawn_projectile(arena2, Vector2(0, 0), Vector2.RIGHT, 250.0, 8, 1200.0)
	await _physics(55)
	_check(not is_instance_valid(player_shot), "a projectile is destroyed when it hits the player")
	_check(player2.health == 92, "the hit deals 8 damage (100 -> 92), got %d" % player2.health)
	await _free_arena(arena2)

	# d) Field sanity: speed 250 covers ~4.17 px per tick; radius shape follows setup().
	var arena3 := _new_arena()
	var probe := _spawn_projectile(arena3, Vector2.ZERO, Vector2.RIGHT, 250.0, 8, 1200.0, 11.0)
	_check(is_equal_approx((probe.get_node("CollisionShape2D") as CollisionShape2D).shape.radius, 11.0),
			"CollisionShape2D radius follows setup()")
	await _free_arena(arena3)


# ============================================================================
# 8. Boss
# ============================================================================

func _test_boss() -> void:
	_section("8/11 RuinGuardianBoss: 500 HP, phase 1 (slam + 2 scouts), phase 2 at 50% (speed, fan, dash), loot")
	var arena_bounds := Rect2(-420, -420, 840, 840)
	var arena := _new_arena(arena_bounds)
	var pinned_position := Vector2(0, 250)
	var player := _spawn_player(arena, pinned_position)
	var boss := (load(BOSS_SCENE_PATH) as PackedScene).instantiate() as RuinGuardianBoss
	boss.arena_rect = arena_bounds
	arena.add_child(boss)
	boss.global_position = Vector2.ZERO
	await _physics(2)
	_check(boss is RuinGuardianBoss and boss is BaseEnemy, "ruin_guardian_boss.tscn instantiates as RuinGuardianBoss (BaseEnemy)")
	_check(boss.max_health == 500 and boss.health == 500, "boss starts with 500 / 500 HP")
	_check(boss.phase == RuinGuardianBoss.PHASE_ONE and is_equal_approx(boss.move_speed, RuinGuardianBoss.PHASE_ONE_SPEED),
			"phase 1: speed 88 px/s")
	_check(not boss.staggerable, "boss is not staggerable (hits never interrupt its actions)")
	var phase_events: Array = []
	var died_count: Array = [0]
	boss.phase_changed.connect(func(new_phase: int) -> void: phase_events.append(new_phase))
	boss.died.connect(func() -> void: died_count[0] += 1)
	_check(boss.state != BaseEnemy.State.IDLE, "the boss detects the player and begins the fight")

	# --- Phase 1: SUMMON first ---
	_check(boss.get_action_name() == "summon" or boss.attack_count == 1, "the first phase-1 action is SUMMON")
	var scouts_spawned := false
	for _i in range(100):
		_pin_now(player, pinned_position)
		await physics_frame
		if boss.summoned_scouts.size() == 2 and boss.count_alive_scouts() == 2:
			scouts_spawned = true
			break
	_check(scouts_spawned, "phase 1 summon creates 2 Scouts")
	var scouts_ok: bool = boss.summoned_scouts.size() == 2
	for scout in boss.summoned_scouts:
		if not (is_instance_valid(scout) and scout is ScoutEnemy and scout.get_parent() == arena and scout.is_in_group("enemies")):
			scouts_ok = false
	_check(scouts_ok, "summoned Scouts are ScoutEnemy nodes in the room container, group 'enemies'")
	for scout in boss.summoned_scouts:
		if is_instance_valid(scout):
			scout.queue_free()
	await _physics(2)
	_check(boss.count_alive_scouts() == 0, "summoned Scouts are gone once removed")
	var non_stagger_hp: int = boss.health
	boss.take_damage(10, player.global_position)
	_check(boss.health == non_stagger_hp - 10 and boss.state != BaseEnemy.State.HURT,
			"a hit damages the boss (no armor: 10 -> 10) but does not stagger it")

	# --- Phase 1: SLAM telegraph ---
	var slam_zone: Node2D = null
	for _i in range(300):
		_pin_now(player, pinned_position)
		await physics_frame
		if boss.get_action_name() == "slam":
			var zones: Array = _telegraphs_in(arena)
			if not zones.is_empty():
				slam_zone = zones[0]
				break
	_check(slam_zone != null and boss.get_action_name() == "slam", "phase-1 SLAM starts with a danger-zone telegraph")
	if slam_zone != null:
		_check(is_equal_approx(float(slam_zone.get("radius")), 135.0), "slam telegraph radius is 135 px")
		_check(absf(float(slam_zone.get("duration")) - 0.8) < 0.001, "slam telegraph lasts 0.8 s")
		_check((boss.get_slam_center() - pinned_position).length() < 1.0, "slam zone is locked onto the player's position")
	var health_before_slam: int = player.health
	var slam_hit := false
	for _i in range(70):
		_pin_now(player, pinned_position)
		await physics_frame
		if player.health < health_before_slam:
			slam_hit = true
			break
	_check(slam_hit and health_before_slam - player.health == 16, "slam hits the player inside the zone for 16 damage (dealt %d)" % (health_before_slam - player.health))
	await _physics(12)
	_check(_telegraphs_in(arena).is_empty(), "the slam danger zone frees itself after detonation")

	# --- Phase 2 at 50% HP ---
	var health_before_phase: int = boss.health
	_check(boss.take_damage(health_before_phase - 250, player.global_position) and boss.health == 250,
			"boss is brought down to exactly 250 / 500 HP (50%)")
	_check(boss.phase == RuinGuardianBoss.PHASE_TWO and phase_events == [2], "at 50% HP the boss enters phase 2 and emits phase_changed(2)")
	_check(is_equal_approx(boss.move_speed, RuinGuardianBoss.PHASE_TWO_SPEED) and is_equal_approx(boss.move_speed, 165.0),
			"phase 2: speed increases 88 -> 165 px/s")
	_check(boss.state != BaseEnemy.State.HURT and not boss.is_dead(), "the phase switch is not a stagger and does not kill the boss")
	await _physics(12)
	_check(_telegraphs_in(arena).is_empty(), "the phase switch cancels the running action and clears its telegraphs")

	# --- Phase 2: FAN then DASH ---
	var fan_seen: bool = boss.get_action_name() == "fan"
	var fan_charge_telegraph_seen := false
	var peak_projectiles: int = 0
	var first_fan_count: int = -1
	var guard_frames: int = 0
	while first_fan_count < 0 and guard_frames < 420:
		_pin_boss_frame(player, pinned_position)
		await physics_frame
		guard_frames += 1
		if boss.get_action_name() == "fan":
			fan_seen = true
			if boss.count_telegraphs() >= 1:
				fan_charge_telegraph_seen = true
		peak_projectiles = maxi(peak_projectiles, _projectile_count(arena))
		if boss.projectiles_fired >= RuinGuardianBoss.FAN_PROJECTILE_COUNT:
			first_fan_count = boss.projectiles_fired
	_check(fan_seen, "phase 2 action FAN is selected")
	_check(first_fan_count == 5, "one FAN fires exactly 5 projectiles (got %d)" % first_fan_count)
	_check(fan_charge_telegraph_seen, "FAN shows a charge-up telegraph before firing")
	_check(peak_projectiles >= 3, "several fan projectiles fly at the same time (peak %d)" % peak_projectiles)
	var fan_shot_ok := _projectile_count(arena) >= 1
	_check(fan_shot_ok, "fan projectiles exist in the room container")

	var dash_seen: bool = false
	var dash_telegraph_max: int = 0
	var dash_travel: float = 0.0
	var dash_start_position := Vector2.ZERO
	var dash_frames: int = 0
	while not dash_seen and guard_frames < 900:
		_pin_boss_frame(player, pinned_position)
		await physics_frame
		guard_frames += 1
		dash_telegraph_max = maxi(dash_telegraph_max, _telegraphs_in(arena).size())
		if boss.is_dashing():
			dash_seen = true
			dash_start_position = boss.global_position
	_check(dash_seen and boss.get_action_name() == "dash", "after FAN the boss starts a DASH")
	_check(dash_telegraph_max >= 2, "DASH telegraphs its lane with several red danger zones (max %d)" % dash_telegraph_max)
	while boss.is_dashing() and dash_frames < 90:
		_pin_boss_frame(player, pinned_position)
		await physics_frame
		dash_frames += 1
	dash_travel = boss.global_position.distance_to(dash_start_position)
	_check(not boss.is_dashing() and dash_frames > 0, "the dash ends after a short burst")
	_check(dash_travel >= 150.0, "DASH covers real ground (%.0f px, DASH_SPEED 620 px/s)" % dash_travel)
	_check(not boss.is_dead() and boss.health == 250, "the boss survived its phase-2 attacks with 250 HP")
	print("  phase 2: first fan after %d frames, dash covered %.0f px in %d frames" % [guard_frames, dash_travel, dash_frames])

	# --- Death: cleanup, loot, corpse timing ---
	player.global_position = Vector2(5000, 5000)
	player.velocity = Vector2.ZERO
	await _physics(4)
	var drops_before: int = _loot_drops(arena).size()
	_check(boss.take_damage(100000, player.global_position) and boss.state == BaseEnemy.State.DEATH and boss.health == 0,
			"boss dies at 0 HP")
	_check(died_count[0] == 1, "died signal is emitted once")
	_check(boss.summoned_scouts.is_empty(), "boss death removes its summoned Scouts from the roster")
	_check(_telegraphs_in(arena).is_empty(), "no telegraphs survive the boss death")
	await _physics(2)
	var loot_totals: Dictionary = {}
	var loot_ok := true
	for drop in _loot_drops(arena):
		var loot_drop := drop as LootDrop
		loot_totals[loot_drop.item_id] = int(loot_totals.get(loot_drop.item_id, 0)) + loot_drop.amount
		if not ItemDatabase.has_item(loot_drop.item_id):
			loot_ok = false
	_check(_loot_drops(arena).size() > drops_before, "the boss spawns loot drops in the room container")
	_check(loot_ok and int(loot_totals.get(BOSS_MODULE_ID, 0)) == 1, "unique loot: module_ruin_guardian ×1")
	_check(int(loot_totals.get("energy_cell", 0)) >= 3 and int(loot_totals.get("energy_cell", 0)) <= 5,
			"boss loot: energy_cell ×3-5 (got %d)" % int(loot_totals.get("energy_cell", 0)))
	_check(int(loot_totals.get("scrap_metal", 0)) >= 4 and int(loot_totals.get("scrap_metal", 0)) <= 6,
			"boss loot: scrap_metal ×4-6 (got %d)" % int(loot_totals.get("scrap_metal", 0)))
	_check(is_instance_valid(boss), "the boss corpse stays for the 1.6 s death animation")
	await _physics(105)
	_check(not is_instance_valid(boss), "the boss node frees itself after the death animation")
	await _free_arena(arena)


# ============================================================================
# 9. Boss module works in the RE:CORE system
# ============================================================================

func _test_boss_module() -> void:
	_section("9/11 Boss loot in the RE:CORE system: the epic module «Гнев Хранителя»")
	var item := ItemDatabase.get_item(BOSS_MODULE_ID)
	var module: ModuleData = item.module if item != null else null
	_check(module != null and _core.available_modules.has(module), "RuinGuardian ModuleData is part of the Core catalog")
	_check(module != null and module.rarity == ModuleData.Rarity.EPIC and module.energy_cost == 60, "module is EPIC and costs 60 energy")
	var arena := _new_arena()
	var player := _spawn_player(arena, Vector2.ZERO)
	var near_scout := _spawn_enemy(SCOUT_SCENE_PATH, arena, Vector2(100, 0))
	var far_scout := _spawn_enemy(SCOUT_SCENE_PATH, arena, Vector2(320, 0))
	await physics_frame
	_core.reset()
	_inventory.call("reset_to_start")
	_check(int(_inventory.call("add_item", BOSS_MODULE_ID, 1)) == 1, "inventory accepts the boss module from a loot drop")
	_check(_core.add_module(module) == 0, "the module installs into the first free slot (Q)")
	var ability: Dictionary = _core.get_ability_for_slot(0)
	_check(ability.get("kind") == &"ruin_guardian" and ability.get("combo") == false, "Q resolves to the base ability 'ruin_guardian'")
	_check(int(ability.get("damage", 0)) == 40 and is_equal_approx(float(ability.get("radius", 0.0)), 200.0) and int(ability.get("cost", 0)) == 60,
			"ability stats: 40 damage, 200 px radius, 60 energy")
	_core.set_energy(100.0)
	var used: Dictionary = _core.try_activate(0)
	_check(not used.is_empty(), "the ability activates with 100 energy")
	if not used.is_empty():
		player.call("_execute_ability", used)
	await physics_frame
	_check(absf(_core.energy - 40.0) < 0.5, "activation spends 60 energy (100 -> ~40, got %.2f)" % _core.energy)
	_check(near_scout.state == BaseEnemy.State.DEATH, "a Scout within 200 px takes 40 damage and dies (30 HP)")
	_check(far_scout.state != BaseEnemy.State.DEATH and far_scout.health == 30, "a Scout outside 200 px takes no damage")
	_core.reset()
	_inventory.call("reset_to_start")
	await _free_arena(arena)


# ============================================================================
# 10. Dungeon integration
# ============================================================================

func _test_dungeon_integration() -> void:
	_section("10/11 Dungeon runtime: archetype nodes, boss arena, BossHealthBar UI, boss loot drops")
	_core.reset()
	_inventory.call("reset_to_start")
	_manager = DUNGEON_SCENE.instantiate() as DungeonManager
	_manager.initial_seed = TEST_SEED
	root.add_child(_manager)
	await process_frame
	await physics_frame
	var data: Dictionary = _manager.dungeon_data
	_check(_manager.current_seed == TEST_SEED, "dungeon built with seed %d" % TEST_SEED)
	var spawns_root: Node = _manager.get_node("Spawns")
	var ambient := _manager.get_node_or_null("CanvasModulate") as CanvasModulate
	_check(ambient != null and ambient.color.r < 0.7 and ambient.color.b > ambient.color.r,
			"ambient CanvasModulate is a dim blue/violet tone")

	# --- Enemy nodes match the generated variants ---
	var expected_variants: Dictionary = {}
	for room in data["rooms"]:
		for spawn in room["spawns"]:
			if String(spawn["kind"]) == "enemy":
				expected_variants[spawn["position"]] = String(spawn["variant"])
	var enemies: Array = []
	var corridor_lights: int = 0
	for child in spawns_root.get_children():
		if child is BaseEnemy:
			enemies.append(child)
		elif child is PointLight2D and String(child.name).begins_with("CorridorLight"):
			corridor_lights += 1
	_check(enemies.size() == expected_variants.size(), "spawned enemy nodes: %d (expected %d)" % [enemies.size(), expected_variants.size()])
	_check(corridor_lights == (data["corridors"] as Array).size() * 2, "corridor lights: 2 per corridor (%d)" % corridor_lights)
	var nodes_ok := true
	var boss_node: RuinGuardianBoss = null
	var archetype_seen: Dictionary = {}
	for enemy in enemies:
		var variant: String = String(expected_variants.get((enemy as BaseEnemy).position, ""))
		if variant == "boss":
			if not (enemy is RuinGuardianBoss) or enemy.name != "Boss":
				nodes_ok = false
			else:
				boss_node = enemy as RuinGuardianBoss
				archetype_seen["boss"] = true
		elif variant == "scout":
			if not (enemy is ScoutEnemy): nodes_ok = false
			archetype_seen["scout"] = true
		elif variant == "guardian":
			if not (enemy is GuardianEnemy): nodes_ok = false
			archetype_seen["guardian"] = true
		elif variant == "hunter":
			if not (enemy is HunterEnemy): nodes_ok = false
			archetype_seen["hunter"] = true
		else:
			nodes_ok = false
	_check(nodes_ok, "every spawned node is the class matching its spawn variant (Scout/Guardian/Hunter/Boss)")
	_check(boss_node != null and boss_node.max_health == 500 and _manager.get_boss() == boss_node, "manager spawned and tracks the 500 HP Ruin Guardian")
	var boss_room: Dictionary = data["rooms"][int(data["boss_room"])]
	if boss_node != null:
		_check(boss_node.arena_rect.is_equal_approx(boss_room["rect"] as Rect2), "boss arena_rect equals the generated boss room floor")
		_check((boss_room["rect"] as Rect2).has_point(boss_node.position), "boss stands on the boss room floor")
		_check(boss_node.get_node_or_null("GlowLight") is PointLight2D, "boss scene carries its own glow PointLight2D")

	# --- BossHealthBar ---
	var bar := _manager.get_node_or_null("BossHealthBar") as BossHealthBar
	_check(bar != null, "BossHealthBar node is part of dungeon_scene.tscn")
	if bar == null or boss_node == null:
		return
	_check(not bar.visible and not bar.is_active(), "boss bar is hidden while the player is in the start room")
	var player := _manager.get_node("Player") as PlayerController
	player.reload_on_death = false
	var room_center: Vector2 = (boss_room["rect"] as Rect2).get_center()
	player.teleport_to(room_center)
	await process_frame
	await process_frame
	_check(_manager.get_current_room_index() == int(data["boss_room"]), "player teleported into the boss room")
	_check(bar.visible and bar.is_active() and bar.get_boss() == boss_node,
			"boss bar appears when the player enters the boss room and is bound to the boss")
	_check(bar.get_displayed_phase() == 1 and bar.get_fill_ratio() > 0.95, "bar shows phase 1 and (almost) full HP")
	# Phase 2 on the bar.
	boss_node.take_damage(250, player.global_position)
	for _i in range(25):
		await process_frame
	_check(bar.get_displayed_phase() == 2, "bar phase label switches to phase 2")
	_check(bar.get_fill_ratio() > 0.4 and bar.get_fill_ratio() < 0.6, "bar fill moves to 50%% (%.2f)" % bar.get_fill_ratio())
	_check(boss_node.phase == 2 and boss_node.health == 250, "boss is in phase 2 with 250 HP")
	# Leaving the room hides the bar.
	player.teleport_to(_manager.get_start_position())
	await process_frame
	await process_frame
	_check(_manager.get_current_room_index() == 0, "player returned to the start room")
	_check(not bar.visible and not bar.is_active(), "boss bar hides when the player leaves the boss room")
	# Re-entering shows it again.
	player.teleport_to(room_center)
	await process_frame
	await process_frame
	_check(bar.visible and bar.is_active(), "boss bar re-appears on re-entering the boss room")
	# Kill the boss from a far corner of the room; its loot drops in Spawns.
	var corner: Vector2 = (boss_room["rect"] as Rect2).position + Vector2(110, 110)
	player.teleport_to(corner)
	boss_node.take_damage(100000, corner)
	await physics_frame
	await physics_frame
	_check(boss_node.is_dead(), "boss is dead in the dungeon")
	var module_drops: int = 0
	var drop_ids_valid := true
	for child in spawns_root.get_children():
		if child is LootDrop:
			var drop := child as LootDrop
			if drop.item_id == BOSS_MODULE_ID:
				module_drops += 1
			if not ItemDatabase.has_item(drop.item_id):
				drop_ids_valid = false
	_check(module_drops == 1 and drop_ids_valid, "the dead boss dropped module_ruin_guardian into Spawns (and all drops are valid items)")
	var hidden_after_death := false
	for _i in range(100):
		await process_frame
		if not bar.visible:
			hidden_after_death = true
			break
	_check(hidden_after_death, "boss bar is hidden after the death delay while the player stays in the room")
	_check(_manager.get_current_room_index() == int(data["boss_room"]), "player stayed in the boss room while the bar hid itself")
	# A dead boss does not bring the bar back on leaving and re-entering.
	player.teleport_to(room_center)
	await process_frame
	await process_frame
	_check(not bar.visible, "dead boss: bar stays hidden on re-entering the boss room")
	_check(bar.get_displayed_phase() == 2, "bar remembered the phase-2 look")
	await _cleanup_manager()


# ============================================================================
# 11. Seed 2025 content smoke (walkthrough helper data)
# ============================================================================

func _test_seed_2025_content() -> void:
	_section("11/11 Seed 2025: what a manual walkthrough meets")
	var data: Dictionary = DungeonGenerator.new().generate(2025, {})
	_check(not data.is_empty(), "seed 2025 generates a dungeon")
	if data.is_empty():
		return
	var counts: Dictionary = data["room_type_counts"]
	print("  seed 2025: rooms=%d (combat %d, treasure %d), corridors=%d, boss_room=%d" % [
		int(data["room_count"]), int(counts["combat"]), int(counts["treasure"]),
		(data["corridors"] as Array).size(), int(data["boss_room"]),
	])
	var enemy_list: PackedStringArray = PackedStringArray()
	for room in data["rooms"]:
		if String(room["type"]) == "combat":
			var variants: PackedStringArray = PackedStringArray()
			for spawn in room["spawns"]:
				if String(spawn["kind"]) == "enemy":
					variants.append(String(spawn["variant"]))
			enemy_list.append("room %d: %s" % [int(room["index"]), ", ".join(variants)])
			_check(variants.size() == 2 and DungeonGenerator.ENEMY_TYPES.has(variants[0]) and DungeonGenerator.ENEMY_TYPES.has(variants[1]),
					"seed 2025 combat room %d contains 2 rolled archetype enemies (%s)" % [int(room["index"]), ", ".join(variants)])
		elif String(room["type"]) == "boss":
			var boss_variant: String = ""
			var guard_variants: PackedStringArray = PackedStringArray()
			for spawn in room["spawns"]:
				if String(spawn["kind"]) == "enemy":
					if boss_variant.is_empty():
						boss_variant = String(spawn["variant"])
					else:
						guard_variants.append(String(spawn["variant"]))
			_check(boss_variant == "boss", "seed 2025 boss room: first enemy is the boss variant")
			_check(guard_variants.size() == 2 and DungeonGenerator.ENEMY_TYPES.has(guard_variants[0]) and DungeonGenerator.ENEMY_TYPES.has(guard_variants[1]),
					"seed 2025 boss room: two rolled guards (%s)" % ", ".join(guard_variants))
			enemy_list.append("boss room %d: boss + %s" % [int(room["index"]), ", ".join(guard_variants)])
	print("  seed 2025 enemies -> " + " | ".join(enemy_list))
	# The same seed is used by the manual run command; the data must be identical.
	_check(DungeonGenerator.new().generate(2025, {}) == data, "seed 2025 is deterministic across generator instances")


# ============================================================================
# Helpers
# ============================================================================

func _new_arena(bounds: Rect2 = Rect2()) -> Node2D:
	var arena := Node2D.new()
	arena.name = "Arena_%d" % _arena_root.get_child_count()
	_arena_root.add_child(arena)
	if bounds.size.x > 0.0 and bounds.size.y > 0.0:
		var thickness: float = 48.0
		_add_wall(arena, Rect2(bounds.position.x - thickness, bounds.position.y - thickness, bounds.size.x + thickness * 2.0, thickness))
		_add_wall(arena, Rect2(bounds.position.x - thickness, bounds.end.y, bounds.size.x + thickness * 2.0, thickness))
		_add_wall(arena, Rect2(bounds.position.x - thickness, bounds.position.y, thickness, bounds.size.y))
		_add_wall(arena, Rect2(bounds.end.x, bounds.position.y, thickness, bounds.size.y))
	return arena


func _add_wall(arena: Node2D, rect: Rect2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	collision.position = rect.get_center()
	body.add_child(collision)
	arena.add_child(body)
	body.position = Vector2.ZERO
	return body


func _free_arena(arena: Node2D) -> void:
	if arena != null and is_instance_valid(arena):
		arena.queue_free()
	await process_frame
	await physics_frame


func _spawn_player(arena: Node2D, position: Vector2) -> PlayerController:
	var player := PLAYER_SCENE.instantiate() as PlayerController
	player.reload_on_death = false
	arena.add_child(player)
	player.global_position = position
	return player


func _spawn_enemy(scene_path: String, arena: Node2D, position: Vector2) -> BaseEnemy:
	var packed := load(scene_path) as PackedScene
	var enemy := packed.instantiate() as BaseEnemy
	arena.add_child(enemy)
	enemy.global_position = position
	return enemy


func _spawn_projectile(arena: Node2D, position: Vector2, direction: Vector2, speed: float, damage: int,
		max_distance: float = 1200.0, radius: float = 8.0) -> Node2D:
	var shot := PROJECTILE_SCENE.instantiate() as Node2D
	shot.call("setup", direction, speed, damage, radius, Color("ff5c9a"), Color("ffe0ee"), position)
	shot.set("max_distance", max_distance)
	arena.add_child(shot)
	shot.global_position = position
	return shot


## Teleports the pinned player to `position` for the next physics tick and
## clears its velocity (keeps knockback from moving it out of measurement).
func _pin_now(player: PlayerController, position: Vector2) -> void:
	if player != null and is_instance_valid(player):
		player.global_position = position
		player.velocity = Vector2.ZERO


## Same as _pin_now but keeps the player topped up so boss attack phases can
## be observed for several seconds without ending the test in a death.
func _pin_boss_frame(player: PlayerController, position: Vector2) -> void:
	if player != null and is_instance_valid(player):
		player.global_position = position
		player.velocity = Vector2.ZERO
		if not player.is_dead():
			player.health = player.max_health


func _loot_drops(arena: Node2D) -> Array:
	var result: Array = []
	for child in arena.get_children():
		if child is LootDrop:
			result.append(child)
	return result


func _loot_ids_valid(arena: Node2D) -> bool:
	for drop in _loot_drops(arena):
		if not ItemDatabase.has_item((drop as LootDrop).item_id):
			return false
	return true


func _telegraphs_in(arena: Node2D) -> Array:
	var result: Array = []
	for child in arena.get_children():
		if child is DangerZone and not child.is_queued_for_deletion():
			result.append(child)
	return result


func _projectile_count(arena: Node2D) -> int:
	var count: int = 0
	for child in arena.get_children():
		if child is Projectile and not (child as Projectile).is_destroyed():
			count += 1
	return count


func _cleanup_manager() -> void:
	if _manager != null and is_instance_valid(_manager):
		if _manager.get_parent() != null:
			_manager.get_parent().remove_child(_manager)
		_manager.queue_free()
	_manager = null
	await process_frame


func _cleanup() -> void:
	paused = false
	if _manager != null and is_instance_valid(_manager):
		await _cleanup_manager()
	if _core != null:
		_core.reset()
	if _inventory != null:
		_inventory.call("reset_to_start")
	if _arena_root != null and is_instance_valid(_arena_root):
		# Free synchronously: everything in the test arenas is disposable now.
		_arena_root.free()
		_arena_root = null
	await process_frame
