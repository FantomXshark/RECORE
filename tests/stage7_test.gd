extends SceneTree
## Automated test for RE:CORE / Part 7 (progression, base hub, save system).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage7_test.gd
##
## Covers:
##   1. Project configuration: main scene = base hub, autoloads, K action, files.
##   2. Skill catalog: 12 SkillData resources, 4 per branch, filled fields.
##   3. Progression rules: XP, multi-level-up, +1 skill point per level, level
##      requirement, prerequisites, max rank, all stat multipliers.
##   4. Progression serialization: to_dict/from_dict, JSON round trip, clamped
##      invalid data.
##   5. Core integration: max energy, regeneration and ability cost multiplier.
##   6. SaveManager: full JSON snapshot, backup, restore, corrupt-file fallback,
##      no dungeon state in the save, autosave gating.
##   7. Player integration: damage multiplier, crit chance/multiplier, overload
##      stacking, dodge cooldown, ability damage scaling, slow scaling (unit +
##      real enemies), XP for kills (scout) and for a boss-strength reward.
##   8. Hub -> dungeon -> base cycle: hub structure, stations, terminal UI
##      validation, expedition launch, XP per kill, exit portal rewards (XP +
##      loot), autosave on returning to the base.
##   9. Death in the dungeon returns to the base: inventory, level, XP and
##      picked-up loot survive, player arrives with full HP.
##  10. Base UIs: progression UI (learn skill via button, autosave, K toggle),
##      pause menu manual save, recipe unlock autosave, "restart" via load_game.
##
## The test never touches the real user://savegame.json: SaveManager.save_path
## is redirected to user://stage7_test_save.json and deleted afterwards.

const HUB_SCENE: PackedScene = preload("res://scenes/base/base_hub.tscn")
const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")
const SCOUT_SCENE: PackedScene = preload("res://scenes/enemies/scout_enemy.tscn")
const BOSS_DATA_PATH: String = "res://resources/enemies/ruin_guardian_boss.tres"
const GUARDIAN_DATA_PATH: String = "res://resources/enemies/guardian.tres"
const HUNTER_DATA_PATH: String = "res://resources/enemies/hunter.tres"
const SCOUT_DATA_PATH: String = "res://resources/enemies/scout.tres"
const TEST_SAVE_PATH: String = "user://stage7_test_save.json"
const REAL_SAVE_PATH: String = "user://savegame.json"
const SKILLS_DIR: String = "res://resources/progression/skills"
const EXPECTED_SKILLS: int = 12
const EXPECTED_STATIONS: Array[String] = ["core", "workshop", "storage", "terminal", "archive"]
## Persistent direct children of dungeon_scene.tscn after Part 7
## (Part 6 had 10; ProgressionUI and PauseMenu were added).
const DUNGEON_PERSISTENT_CHILDREN: int = 12

var _failures: Array[String] = []
var _passed: int = 0
var _progression: ProgressionSystem = null
var _core: CoreSystem = null
var _inventory: Node = null
var _save: Node = null
var _arena: Node2D = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE / Part 7 - progression, base hub and saves test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])
	_progression = root.get_node_or_null("Progression") as ProgressionSystem
	_core = root.get_node_or_null("Core") as CoreSystem
	_inventory = root.get_node_or_null("Inventory")
	_save = root.get_node_or_null("SaveManager")
	_arena = Node2D.new()
	_arena.name = "Stage7Arena"
	root.add_child(_arena)
	if _progression == null or _core == null or _inventory == null or _save == null:
		_failures.append("autoloads Progression / Core / Inventory / SaveManager are missing")
		_finish()
		return
	# Never touch the player's real save file.
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_reset_all()

	_test_project_configuration()
	_test_skill_catalog()
	_test_progression_rules()
	_test_progression_serialization()
	await _test_core_integration()
	await _test_save_manager()
	await _test_player_progression()
	await _test_hub_dungeon_base_cycle()
	await _cleanup()
	_finish()


func _finish() -> void:
	paused = false
	print("")
	if _failures.is_empty():
		print("RESULT: PASS (%d checks)" % _passed)
		quit(0)
		return
	print("RESULT: FAIL (%d passed, %d failed)" % [_passed, _failures.size()])
	for failure in _failures:
		print("  [FAIL] " + failure)
	quit(1)


# ============================================================================
# Helpers
# ============================================================================

func _check(condition: bool, label: String, detail: String = "") -> bool:
	if condition:
		_passed += 1
		return true
	var message: String = label
	if not detail.is_empty():
		message += " (" + detail + ")"
	_failures.append(message)
	print("  [FAIL] " + message)
	return false


func _section(title: String) -> void:
	print("\n[" + title + "]")


func _approx(actual: float, expected: float, tolerance: float = 0.001) -> bool:
	return absf(actual - expected) <= tolerance


## Advances whole physics ticks, then waits for the following idle frame.
func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


## Wipes every runtime system back to a fresh profile (without touching files
## unless a signal handler decides to autosave).
func _reset_all() -> void:
	_progression.reset()
	_inventory.reset_to_start()
	_core.reset()
	_save.opened_recipes.clear()
	_save.settings = {"master_volume": 1.0, "music_volume": 0.8, "sfx_volume": 1.0, "screen_shake": true}


func _total_xp() -> int:
	var total: int = _progression.xp
	for lvl in range(1, _progression.level):
		total += _progression.xp_to_next(lvl)
	return total


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


func _module(module_name: String) -> ModuleData:
	for module in _core.available_modules:
		var data := module as ModuleData
		if data != null and data.name == module_name:
			return data
	return null


func _close_modals() -> void:
	for node in get_nodes_in_group("pause_menus"):
		if node.has_method("is_open") and node.has_method("close") and bool(node.call("is_open")):
			node.call("close")


func _clear_arena() -> void:
	if _arena == null:
		return
	for child in _arena.get_children():
		_arena.remove_child(child)
		child.queue_free()
	await process_frame


func _spawn_player_at(position: Vector2) -> PlayerController:
	var player := PLAYER_SCENE.instantiate() as PlayerController
	_arena.add_child(player)
	player.teleport_to(position)
	return player


func _spawn_scout_at(position: Vector2, data: EnemyData = null) -> BaseEnemy:
	var enemy := SCOUT_SCENE.instantiate() as BaseEnemy
	if data != null:
		enemy.data = data
	_arena.add_child(enemy)
	enemy.global_position = position
	return enemy


# ============================================================================
# 1. Project configuration
# ============================================================================

func _test_project_configuration() -> void:
	_section("1/10 Project configuration: main scene, autoloads, K action, files")
	# Part 8: the game now starts at the main menu; the base hub is still the
	# scene that "Новая игра" / "Продолжить" load.
	_check(String(ProjectSettings.get_setting("application/run/main_scene", "")) == "res://scenes/ui/main_menu.tscn",
			"main scene is the main menu (Part 8)")
	_check(String(ProjectSettings.get_setting("autoload/Progression", "")) == "*res://scripts/progression/progression_system.gd",
			"Progression autoload is registered")
	_check(String(ProjectSettings.get_setting("autoload/SaveManager", "")) == "*res://scripts/save_system/save_manager.gd",
			"SaveManager autoload is registered")
	_check(root.get_node_or_null("Progression") is ProgressionSystem and root.get_node_or_null("SaveManager") != null,
			"both autoloads exist at /root")
	_check(_core != null and _inventory != null, "Core and Inventory autoloads still exist")
	_check(InputMap.has_action("toggle_progression"), "input action toggle_progression exists")
	var has_k: bool = false
	if InputMap.has_action("toggle_progression"):
		for event in InputMap.action_get_events("toggle_progression"):
			if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_K:
				has_k = true
	_check(has_k, "toggle_progression is bound to K")
	for path in [
		"res://scenes/base/base_hub.tscn", "res://scenes/ui/progression_ui.tscn",
		"res://scenes/ui/pause_menu.tscn", "res://scripts/progression/progression_system.gd",
		"res://scripts/save_system/save_manager.gd", "res://resources/progression/skill_data.gd",
	]:
		_check(ResourceLoader.exists(path), "file exists: %s" % path)
	var tres_count: int = 0
	var dir := DirAccess.open(SKILLS_DIR)
	if dir != null:
		for file_name in dir.get_files():
			if file_name.ends_with(".tres"):
				tres_count += 1
	_check(tres_count == EXPECTED_SKILLS, "skills folder holds %d .tres resources (got %d)" % [EXPECTED_SKILLS, tres_count])


# ============================================================================
# 2. Skill catalog
# ============================================================================

func _test_skill_catalog() -> void:
	_section("2/10 Skill catalog: 12 resources, 4 per branch")
	_check(_progression.skills.size() == EXPECTED_SKILLS, "12 SkillData resources loaded (got %d)" % _progression.skills.size())
	for branch in ProgressionSystem.BRANCH_ORDER:
		var branch_skills: Array = _progression.get_branch_skills(branch)
		_check(branch_skills.size() == EXPECTED_SKILLS / 3, "branch '%s' has 4 skills (got %d)" % [branch, branch_skills.size()])
		_check(ProgressionSystem.BRANCH_INFO.has(branch), "branch '%s' has a title" % branch)
		for raw_skill in branch_skills:
			var skill := raw_skill as SkillData
			var label: String = "%s/%s" % [branch, skill.id]
			_check(skill != null and not skill.id.is_empty(), "%s has an id" % label)
			_check(not skill.title.is_empty() and not skill.description.is_empty(), "%s has title and description" % label)
			_check(skill.stat != &"", "%s changes a stat" % label)
			_check(skill.max_rank >= 1 and not _approx(skill.value_per_rank, 0.0), "%s has a rank effect" % label)
			_check(skill.required_level >= 1, "%s has a level requirement" % label)
			_check(ResourceLoader.exists("%s/%s.tres" % [SKILLS_DIR, skill.id]), "%s is stored in its own .tres" % label)
	_check(_progression.get_skill("destr_sharp_edges") != null and _progression.get_skill("destr_sharp_edges").stat == &"damage",
			"sharp edges raises weapon damage")
	_check(_progression.get_skill("destr_weak_point").stat == &"crit_chance"
			and _progression.get_skill("destr_execution").stat == &"crit_damage", "Destruction also covers crit chance and crit damage")
	_check(_progression.get_skill("ctrl_time_weaver").stat == &"slow_power"
			and _progression.get_skill("ctrl_rapid_shift").stat == &"dodge_cooldown", "Control covers slow power and dodge cooldown")
	_check(_progression.get_skill("energy_deep_reservoir").stat == &"max_energy"
			and _progression.get_skill("energy_rapid_flow").stat == &"energy_regen"
			and _progression.get_skill("energy_efficiency").stat == &"ability_cost", "Energy covers pool, regen and cost")
	_check(_progression.get_skill("does_not_exist") == null and _progression.get_branch_skills("nope").is_empty(),
			"unknown skill / branch queries are safe")


# ============================================================================
# 3. Progression rules
# ============================================================================

func _test_progression_rules() -> void:
	_section("3/10 Progression: XP, levels, skill points, unlock rules, multipliers")
	_progression.reset()
	_check(_progression.level == 1 and _progression.xp == 0 and _progression.skill_points == 0,
			"fresh profile: level 1, 0 XP, 0 skill points")
	_check(_progression.xp_to_next() == 50 and _progression.xp_to_next(2) == 80 and _progression.xp_to_next(3) == 110,
			"XP curve: 50 / 80 / 110 for levels 1 -> 2 -> 3 -> 4")

	# Signals: xp_changed, level_gained, skill_points_changed fire.
	var counters: Dictionary = {"xp": 0, "level": 0, "points": 0}
	var on_xp := func(_xp: int, _needed: int, _level: int) -> void: counters["xp"] += 1
	var on_level := func(_level: int, _points: int) -> void: counters["level"] += 1
	var on_points := func(_points: int) -> void: counters["points"] += 1
	_progression.xp_changed.connect(on_xp)
	_progression.level_gained.connect(on_level)
	_progression.skill_points_changed.connect(on_points)
	_check(_progression.add_xp(49) == 0 and _progression.level == 1 and _progression.xp == 49,
			"49 XP is not enough for level 2")
	_check(_progression.add_xp(1) == 1, "the 50th XP grants exactly one level")
	_check(_progression.level == 2 and _progression.xp == 0 and _progression.skill_points == 1,
			"level 2: XP resets to 0, +1 skill point")
	_check(counters["level"] == 1 and counters["points"] == 1 and counters["xp"] == 2,
			"signals fired: 1 level_gained, 1 skill_points_changed (on level-up only), 2 xp_changed",
			"got level=%d points=%d xp=%d" % [counters["level"], counters["points"], counters["xp"]])
	_progression.xp_changed.disconnect(on_xp)
	_progression.level_gained.disconnect(on_level)
	_progression.skill_points_changed.disconnect(on_points)

	_check(_progression.add_xp(200) == 2, "200 XP at level 2 grants two levels at once")
	_check(_progression.level == 4 and _progression.xp == 10 and _progression.skill_points == 3,
			"level 4, 10 XP left (200 - 80 - 110), 3 skill points",
			"level=%d xp=%d points=%d" % [_progression.level, _progression.xp, _progression.skill_points])
	_check(_progression.add_xp(0) == 0 and _progression.add_xp(-50) == 0 and _progression.xp == 10,
			"zero and negative XP are ignored")

	# Direct level_up() and the level cap.
	_progression.reset()
	_check(_progression.level_up() and _progression.level == 2 and _progression.skill_points == 1 and _progression.xp == 0,
			"level_up() raises the level and grants a skill point without touching XP")
	_progression.level = ProgressionSystem.MAX_LEVEL
	_progression.xp = 0
	_check(not _progression.level_up(), "level_up() is refused at MAX_LEVEL")
	_check(_progression.add_xp(9999) == 0 and _progression.xp == 0, "XP is discarded at MAX_LEVEL")

	# Unlock rules.
	_progression.reset()
	_check(not _progression.can_unlock_skill("destr_sharp_edges"), "cannot learn without skill points")
	_check(_progression.get_skill_block_reason("destr_sharp_edges") == "Недостаточно очков навыков",
			"block reason: no skill points")
	_check(not _progression.unlock_skill("destr_sharp_edges") and _progression.get_skill_rank("destr_sharp_edges") == 0,
			"unlock_skill fails cleanly without points")
	_progression.skill_points = 20
	_check(_progression.get_skill_block_reason("destr_weak_point") == "Нужен уровень 2",
			"block reason: character level too low")
	_progression.level = 2
	_check(_progression.can_unlock_skill("destr_weak_point"), "level 2 opens 'Слабое место'")
	_progression.level = 3
	_check(_progression.get_skill_block_reason("destr_execution") == "Нужен навык «Слабое место» (ранг 1)",
			"block reason: missing prerequisite")
	_check(not _progression.unlock_skill("destr_execution"), "prerequisite blocks 'Казнь'")
	_check(_progression.unlock_skill("destr_weak_point"), "'Слабое место' rank 1 learned")
	_check(_progression.skill_points == 19 and _progression.get_skill_rank("destr_weak_point") == 1,
			"one point was spent, rank is 1")
	_check(_approx(_progression.get_crit_chance(), 0.05), "crit chance: 5% after one rank", str(_progression.get_crit_chance()))
	_check(_progression.unlock_skill("destr_execution"), "'Казнь' rank 1 learned after the prerequisite")
	_check(_approx(_progression.get_crit_multiplier(), 1.7), "crit multiplier: 1.5 -> 1.7", str(_progression.get_crit_multiplier()))
	_check(_progression.unlock_skill("destr_sharp_edges") and _progression.unlock_skill("destr_sharp_edges")
			and _progression.unlock_skill("destr_sharp_edges"), "'Заточенные грани' ranks 1-3")
	_check(_approx(_progression.get_stat_multiplier(&"damage"), 1.24), "damage ×1.24 after three ranks of +8%",
			str(_progression.get_stat_multiplier(&"damage")))
	_check(not _progression.unlock_skill("destr_sharp_edges"), "rank 4 of a max-3 skill is refused")
	_check(_progression.get_skill_block_reason("destr_sharp_edges") == "Максимальный ранг", "block reason: max rank")
	_check(not _progression.unlock_skill("unknown_skill") and _progression.get_skill_block_reason("unknown_skill") == "Навык не найден",
			"unknown skill is refused with a clear reason")
	_check(_progression.skill_points == 15, "spent exactly 5 points (20 -> 15)", str(_progression.skill_points))
	_check(_approx(_progression.get_stat_multiplier(&"unrelated_stat"), 1.0) and _approx(_progression.get_stat_bonus(&"crit_chance"), 0.05),
			"unknown stat: multiplier 1.0; additive stats are summed separately")

	# Control and Energy branches.
	_progression.reset()
	_progression.skill_points = 40
	_progression.level = 10
	_check(_progression.unlock_skill("ctrl_time_weaver") and _progression.unlock_skill("ctrl_time_weaver")
			and _progression.unlock_skill("ctrl_time_weaver"), "Control: Ткач времени 3/3")
	_check(_progression.unlock_skill("ctrl_time_chains") and _progression.unlock_skill("ctrl_time_chains"), "Control: Оковы времени 2/3")
	_check(_progression.unlock_skill("ctrl_stasis") and _progression.unlock_skill("ctrl_stasis"), "Control: Стазис 2/2")
	_check(_progression.unlock_skill("ctrl_rapid_shift") and _progression.unlock_skill("ctrl_rapid_shift")
			and _progression.unlock_skill("ctrl_rapid_shift"), "Control: Быстрый сдвиг 3/3")
	_check(_approx(_progression.get_stat_multiplier(&"slow_power"), 1.3), "slow power ×1.3")
	_check(_approx(_progression.get_stat_multiplier(&"slow_duration"), 1.3), "slow duration ×1.3")
	_check(_approx(_progression.get_stat_multiplier(&"slow_radius"), 1.2), "slow radius ×1.2")
	_check(_approx(_progression.get_stat_multiplier(&"dodge_cooldown"), 0.76), "dodge cooldown ×0.76")
	_check(_progression.unlock_skill("energy_deep_reservoir") and _progression.unlock_skill("energy_deep_reservoir"),
			"Energy: Глубокий резервуар 2/3")
	_check(_approx(_progression.get_stat_multiplier(&"max_energy"), 1.2) and _approx(_core.max_energy, 120.0),
			"max energy ×1.2 is applied to the Core (120)", "core max=%.1f" % _core.max_energy)
	_check(_progression.unlock_skill("energy_rapid_flow") and _progression.unlock_skill("energy_rapid_flow"),
			"Energy: Быстрый ток 2/3")
	_check(_approx(_progression.get_stat_multiplier(&"energy_regen"), 1.3)
			and _approx(_core.energy_regen_per_second, 6.5), "energy regen ×1.3 is applied to the Core (6.5/s)",
			"core regen=%.3f" % _core.energy_regen_per_second)
	_check(_progression.unlock_skill("energy_efficiency") and _progression.unlock_skill("energy_efficiency"),
			"Energy: Экономное ядро 2/3")
	_check(_approx(_progression.get_stat_multiplier(&"ability_cost"), 0.88)
			and _approx(_core.ability_cost_multiplier, 0.88), "ability cost ×0.88 is applied to the Core")
	_check(_progression.unlock_skill("energy_surge") and _progression.unlock_skill("energy_surge"), "Energy: Импульс ядра 2/2")
	_check(_approx(_progression.get_stat_multiplier(&"ability_damage"), 1.16), "ability damage ×1.16")
	_check(_progression.get_total_ranks() == 3 + 2 + 2 + 3 + 2 + 2 + 2 + 2, "total learned ranks = 18",
			str(_progression.get_total_ranks()))
	_progression.reset()
	_check(_progression.get_total_ranks() == 0 and _approx(_core.max_energy, 100.0)
			and _approx(_core.energy_regen_per_second, 5.0) and _approx(_core.ability_cost_multiplier, 1.0)
			and _approx(_progression.get_crit_chance(), 0.0) and _approx(_progression.get_crit_multiplier(), 1.5),
			"reset() clears ranks and restores Core and crit defaults")


# ============================================================================
# 4. Progression serialization
# ============================================================================

func _test_progression_serialization() -> void:
	_section("4/10 Progression serialization: to_dict / from_dict / JSON")
	_progression.reset()
	_progression.level = 3
	_progression.xp = 17
	_progression.skill_points = 2
	_progression.skill_ranks = {"destr_sharp_edges": 2, "ctrl_rapid_shift": 1}
	var data: Dictionary = _progression.to_dict()
	_check(data.has("level") and data.has("xp") and data.has("skill_points") and data.has("skills"),
			"to_dict has level, xp, skill_points, skills")
	_check(typeof(data["skills"]) == TYPE_DICTIONARY and int(data["skills"]["destr_sharp_edges"]) == 2,
			"skills are stored by id -> rank")
	var json_text: String = JSON.stringify(data)
	_check(JSON.parse_string(json_text) != null, "snapshot is valid JSON")
	var parsed = JSON.parse_string(json_text) as Dictionary
	_progression.reset()
	_progression.from_dict(parsed)
	_check(_progression.level == 3 and _progression.xp == 17 and _progression.skill_points == 2,
			"JSON round trip restores level, XP, points",
			"level=%d xp=%d points=%d" % [_progression.level, _progression.xp, _progression.skill_points])
	_check(_progression.get_skill_rank("destr_sharp_edges") == 2 and _progression.get_skill_rank("ctrl_rapid_shift") == 1,
			"JSON round trip restores skill ranks")
	_check(_approx(_progression.get_stat_multiplier(&"damage"), 1.16) and _approx(_progression.get_stat_multiplier(&"dodge_cooldown"), 0.92),
			"restored ranks produce the right multipliers")

	# Invalid data is clamped / ignored.
	_progression.from_dict({
		"level": 999, "xp": 999999, "skill_points": -5,
		"skills": {"unknown_skill": 3, "destr_sharp_edges": 99, "ctrl_rapid_shift": -2, "ctrl_time_weaver": 2},
	})
	_check(_progression.level == ProgressionSystem.MAX_LEVEL, "level is clamped to MAX_LEVEL")
	_check(_progression.xp == 0, "XP is 0 at MAX_LEVEL")
	_check(_progression.skill_points == 0, "negative skill points are clamped to 0")
	_check(_progression.get_skill_rank("destr_sharp_edges") == 3, "rank above max is clamped to max_rank")
	_check(_progression.get_skill_rank("ctrl_rapid_shift") == 0, "negative rank is ignored")
	_check(_progression.get_skill_rank("ctrl_time_weaver") == 2, "valid ranks survive")
	_check(_progression.get_skill_rank("unknown_skill") == 0, "unknown skill ids are dropped")

	_progression.from_dict({})
	_check(_progression.level == 1 and _progression.xp == 0 and _progression.skill_points == 0
			and _progression.get_total_ranks() == 0, "empty data restores the fresh profile")
	_progression.from_dict({"level": 2, "xp": 999})
	_check(_progression.level == 2 and _progression.xp == _progression.xp_to_next(2) - 1,
			"XP is clamped below the next-level threshold")
	_progression.reset()


# ============================================================================
# 5. Core integration
# ============================================================================

func _test_core_integration() -> void:
	_section("5/10 Core integration: energy pool, regeneration, ability cost")
	_reset_all()
	_core.equip(0, _module("Pulse"))
	await _step(1)
	var base_ability: Dictionary = _core.get_ability_for_slot(0)
	_check(not base_ability.is_empty() and int(base_ability["cost"]) == 20, "Pulse is in slot 0 with base cost 20")
	_check(_approx(_core.max_energy, 100.0) and _approx(_core.energy_regen_per_second, 5.0) and _core.get_effective_cost(20) == 20,
			"without skills: pool 100, regen 5.0, cost 20")

	_core.set_energy(_core.max_energy)
	var energy_before: float = _core.energy
	var ability: Dictionary = _core.try_activate(0)
	_check(not ability.is_empty() and _approx(_core.energy, energy_before - 20.0), "base activation spends 20 energy",
			"energy=%.2f" % _core.energy)
	# Regeneration can be checked deterministically without waiting for frames.
	_core.set_energy(50.0)
	_core.regenerate(1.0)
	_check(_approx(_core.energy, 55.0), "regenerate(1.0) adds the base 5 energy/s", str(_core.energy))

	_progression.skill_points = 20
	_progression.level = 6
	_check(_progression.unlock_skill("energy_deep_reservoir") and _progression.unlock_skill("energy_deep_reservoir"),
			"reservoir 2/3 learned")
	_check(_precise(_core.max_energy, 120.0), "Core pool grew to 120", str(_core.max_energy))
	_check(_progression.unlock_skill("energy_rapid_flow"), "rapid flow 1/3 learned")
	_check(_precise(_core.energy_regen_per_second, 5.75), "Core regeneration grew to 5.75/s", str(_core.energy_regen_per_second))
	_core.set_energy(50.0)
	_core.regenerate(1.0)
	_check(_precise(_core.energy, 55.75), "regenerate(1.0) now adds 5.75", str(_core.energy))
	_check(_progression.unlock_skill("energy_efficiency"), "efficiency 1/3 learned")
	# cost 20 * 0.94 = 18.8 -> 19
	_check(_core.get_effective_cost(20) == 19 and _core.get_effective_cost_for_slot(0) == 19,
			"effective cost of Pulse is 19 (20 × 0.94, rounded)")
	_check(_core.get_effective_cost(0) == 0 and _core.get_effective_cost(2) == 2 and _core.get_effective_cost(1) == 1,
			"zero-cost stays free; any paid ability costs at least 1")
	_core.set_energy(_core.max_energy)
	energy_before = _core.energy
	ability = _core.try_activate(0)
	_check(not ability.is_empty() and _precise(_core.energy, 120.0 - 19.0), "activation now spends the discounted 19 energy",
			"energy=%.2f" % _core.energy)
	_check(int(_core.get_ability_for_slot(0)["cost"]) == 20,
			"the ability dictionary still exposes the base cost (UI shows the effective one)")

	# The pool is clamped when the bonus disappears.
	_core.set_energy(120.0)
	_progression.reset()
	_check(_approx(_core.max_energy, 100.0) and _approx(_core.energy, 100.0) and _core.get_effective_cost(20) == 20,
			"losing the skills clamps energy to 100 and restores base costs")
	_core.clear_slots()
	await _step(1)


func _precise(actual: float, expected: float) -> bool:
	return absf(actual - expected) < 0.0001


# ============================================================================
# 6. SaveManager
# ============================================================================

func _test_save_manager() -> void:
	_section("6/10 SaveManager: snapshot, backup, restore, corrupt fallback, autosave gates")
	_reset_all()
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_check(_save.save_path == TEST_SAVE_PATH and _save.get_backup_path() == TEST_SAVE_PATH + ".bak",
			"save path and backup path (<save>.bak) are derived correctly")
	_check(not _save.has_save() and not _save.has_backup(), "no save files after delete_save()")
	_check(not _save.can_autosave() and not _save.autosave("test"), "no autosave while no game scene is running (test mode safety)")

	# Build a non-trivial profile.
	_inventory.add_item("scrap_metal", 7)
	_inventory.add_item("energy_cell", 3)
	_inventory.set_active_weapon("heavy_hammer")
	_core.clear_slots()
	_core.equip(0, _module("Pulse"))
	_core.equip(2, _module("Distortion"))
	_progression.reset()
	_check(_progression.add_xp(50 + 80 + 20) == 2, "profile: level 3 with 20 XP and 2 skill points")
	_check(_progression.unlock_skill("destr_sharp_edges") and _progression.unlock_skill("ctrl_rapid_shift"),
			"profile: two skills learned")
	_check(_progression.skill_points == 0 and _progression.level == 3 and _progression.xp == 20, "profile: 0 points left")
	_check(_save.unlock_recipe("recipe_alpha"), "recipe_alpha unlocked")
	_check(not _save.unlock_recipe("recipe_alpha"), "unlocking the same recipe twice returns false")
	_save.set_setting("sfx_volume", 0.5, false)
	_check(not FileAccess.file_exists(TEST_SAVE_PATH), "unlock_recipe / set_setting did not autosave outside a game scene")

	# Snapshot structure.
	var snapshot: Dictionary = _save.collect_save_data("manual")
	_check(snapshot.has("version") and snapshot.has("saved_at") and snapshot.has("saved_at_unix"), "snapshot has version and timestamps")
	for key in ["inventory", "equipment", "progression", "recipes", "settings"]:
		_check(snapshot.has(key), "snapshot contains '%s'" % key)
	_check(not snapshot.has("dungeon") and not snapshot.has("dungeon_state") and not snapshot.has("rooms"),
			"snapshot contains no dungeon state")
	_check(String(snapshot["equipment"]["core_slots"][0]) == "Pulse",
			"core modules are serialized by id (slot 0 = Pulse)")
	_check(snapshot["equipment"]["core_slots"][1] == null and String(snapshot["equipment"]["core_slots"][2]) == "Distortion",
			"empty core slot is null, slot 2 = Distortion")
	_check(String(snapshot["equipment"]["active_weapon"]) == "heavy_hammer", "active weapon id is saved")

	# First save.
	_check(_save.save_game("manual"), "save_game('manual') succeeds")
	_check(_save.has_save(), "save file exists at %s" % TEST_SAVE_PATH)
	_check(_save.get_last_save_reason() == "manual" and _save.get_last_error().is_empty(), "last save reason / error are tracked")
	var first: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(not first.is_empty(), "savegame.json is valid JSON")
	_check(int(first.get("version", 0)) == 1, "save version is 1")
	_check(int(first["inventory"]["items"]["scrap_metal"]) == 7 and int(first["inventory"]["items"]["energy_cell"]) == 3,
			"inventory saved: scrap 7, energy cells 3")
	_check(not (first["inventory"]["items"] as Dictionary).has("heavy_hammer") or int(first["inventory"]["items"]["heavy_hammer"]) == 1,
			"weapons are saved by item id")
	_check(String(first["equipment"]["active_weapon"]) == "heavy_hammer", "equipment.active_weapon = heavy_hammer")
	_check(String(first["equipment"]["core_slots"][0]) == "Pulse" and first["equipment"]["core_slots"][1] == null
			and String(first["equipment"]["core_slots"][2]) == "Distortion", "equipment.core_slots = [Pulse, null, Distortion]")
	_check(int(first["progression"]["level"]) == 3 and int(first["progression"]["xp"]) == 20
			and int(first["progression"]["skill_points"]) == 0, "progression saved: level 3, 20 XP, 0 points")
	_check(int(first["progression"]["skills"]["destr_sharp_edges"]) == 1
			and int(first["progression"]["skills"]["ctrl_rapid_shift"]) == 1, "skills saved by id -> rank")
	_check((first["recipes"] as Array) == ["recipe_alpha"], "recipes saved as an array of ids")
	_check(_approx(float(first["settings"]["sfx_volume"]), 0.5) and first["settings"].has("master_volume"),
			"settings saved (sfx_volume 0.5)")
	_check(String(first.get("reason", "")) == "manual" and not first.has("dungeon"), "reason recorded, no dungeon data in the file")
	# No resource paths are persisted.
	var raw_text: String = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	_check(not raw_text.contains("res://"), "save file stores ids, not res:// resource paths")

	# Second save -> the first file becomes the backup.
	_inventory.add_item("scrap_metal", 2)
	_progression.add_xp(5)
	_check(_save.save_game("second"), "second save succeeds")
	_check(_save.has_backup(), "backup was created before the second save")
	var main_second: Dictionary = _read_json(TEST_SAVE_PATH)
	var backup: Dictionary = _read_json(TEST_SAVE_PATH + ".bak")
	_check(int(main_second["inventory"]["items"]["scrap_metal"]) == 9 and int(main_second["progression"]["xp"]) == 25,
			"main file holds the new state (scrap 9, XP 25)")
	_check(int(backup["inventory"]["items"]["scrap_metal"]) == 7 and int(backup["progression"]["xp"]) == 20
			and String(backup.get("reason", "")) == "manual", "backup holds the previous save (scrap 7, XP 20)")

	# Wipe runtime state and load.
	_reset_all()
	_check(_progression.level == 1 and _inventory.get_quantity("scrap_metal") == 0 and _core.get_slot(0) == null,
			"runtime state was wiped before loading")
	var load_signal_count: Array = [0]
	var on_loaded := func() -> void: load_signal_count[0] += 1
	_save.game_loaded.connect(on_loaded)
	_check(_save.load_game(), "load_game() succeeds")
	_save.game_loaded.disconnect(on_loaded)
	_check(load_signal_count[0] == 1, "game_loaded signal fired once")
	_check(_inventory.get_quantity("scrap_metal") == 9 and _inventory.get_quantity("energy_cell") == 3,
			"inventory restored: scrap 9, energy cells 3")
	var active_weapon = _inventory.get_active_weapon()
	_check(active_weapon != null and active_weapon.get_id() == "heavy_hammer", "active weapon heavy_hammer restored")
	_check(_core.get_slot(0) != null and _core.get_slot(0).name == "Pulse" and _core.get_slot(1) == null
			and _core.get_slot(2) != null and _core.get_slot(2).name == "Distortion", "core slots restored by module id")
	_check(_progression.level == 3 and _progression.xp == 25 and _progression.skill_points == 0,
			"progression restored: level 3, 25 XP, 0 points")
	_check(_progression.get_skill_rank("destr_sharp_edges") == 1 and _progression.get_skill_rank("ctrl_rapid_shift") == 1,
			"learned skills restored by id")
	_check(_save.has_recipe("recipe_alpha") and _save.opened_recipes.size() == 1, "opened recipes restored")
	_check(_approx(float(_save.settings["sfx_volume"]), 0.5) and _approx(float(_save.settings["master_volume"]), 1.0),
			"settings restored (and missing defaults are filled in)")
	_check(_save.get_last_error().is_empty(), "no load error")
	# Loading does not write.
	var after_load_text: String = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	_check(after_load_text.contains("\"reason\": \"second\""),
			"loading does not rewrite the save file (reason is still 'second')")

	# Corrupt main file -> fallback to the backup.
	_check(_write_text(TEST_SAVE_PATH, "{ this is not valid json ]["), "main save corrupted on purpose")
	_reset_all()
	_check(_save.load_game(), "load_game() falls back to the backup when the main file is corrupt")
	_check(_inventory.get_quantity("scrap_metal") == 7 and _progression.level == 3 and _progression.xp == 20,
			"backup state loaded: scrap 7, XP 20")
	_check(_progression.get_skill_rank("destr_sharp_edges") == 1 and _save.has_recipe("recipe_alpha"),
			"backup restored skills and recipes")
	_check(FileAccess.get_file_as_string(TEST_SAVE_PATH).begins_with("{ this is not"), "fallback does not overwrite the corrupt main file")

	# Corrupt main file and no backup -> clean failure, runtime state untouched.
	_save.delete_save(true)
	_check(_write_text(TEST_SAVE_PATH, "broken"), "only a corrupt main file remains")
	_reset_all()
	_progression.add_xp(10)
	_check(not _save.load_game(), "load_game() returns false when neither file is usable")
	_check(_progression.xp == 10 and _progression.level == 1 and not _save.get_last_error().is_empty(),
			"failed load keeps the current state and reports an error")
	# Version newer than supported.
	_write_text(TEST_SAVE_PATH, "{\"version\": 99, \"progression\": {\"level\": 7}}")
	_check(not _save.load_game() and _progression.level == 1, "unsupported save version is rejected")
	# Missing files.
	_save.delete_save(true)
	_check(not _save.load_game(), "load_game() returns false when no save exists")
	_check(not _save.has_save() and not _save.has_backup(), "delete_save() removes both files")

	# A missing save directory is created automatically (Part 9).
	_save.delete_save(true)
	_save.fallback_enabled = false
	_save.save_path = "user://stage7_nested_dir/sub/savegame.json"
	_check(_save.save_game("manual") and _save.has_save()
			and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("user://stage7_nested_dir/sub"))
			and not FileAccess.file_exists("user://stage7_nested_dir/sub/savegame.json.tmp"),
			"a missing save directory is created and the save succeeds without leftover .tmp")
	_save.delete_save(true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://stage7_nested_dir/sub"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://stage7_nested_dir"))

	# Save failure path (target directory blocked by a file) reports through save_failed.
	var failed_reasons: Array = []
	var on_failed := func(reason: String) -> void: failed_reasons.append(reason)
	_save.save_failed.connect(on_failed)
	_check(_write_text("user://stage7_blocker", "not a directory"), "blocker file created for the failure test")
	_save.fallback_enabled = false
	_save.save_path = "user://stage7_blocker/savegame.json"
	_check(not _save.save_game("manual") and failed_reasons.size() == 1 and not _save.get_last_error().is_empty(),
			"unwritable path fails cleanly and emits save_failed")
	_check(not FileAccess.file_exists("user://stage7_blocker/savegame.json.tmp"), "no .tmp file survives a failed save")
	# Part 9: with the fallback enabled the same blocked primary path still saves.
	failed_reasons.clear()
	_save.fallback_enabled = true
	_save.delete_save(true)
	_check(_save.save_game("manual") and _save.has_save() and _save.is_using_fallback(),
			"blocked primary path falls back to the fallback save folder")
	var fallback_path: String = _save.get_fallback_save_path()
	_check(FileAccess.file_exists(fallback_path) and not FileAccess.file_exists(fallback_path + ".tmp"),
			"fallback save exists and leaves no .tmp behind")
	_reset_all()
	_check(_save.load_game(), "the fallback save can be loaded when the primary location is unavailable")
	_save.save_failed.disconnect(on_failed)
	_save.delete_save(true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://stage7_blocker"))
	_save.save_path = TEST_SAVE_PATH
	_save.fallback_enabled = true

	# Empty inventory / zero values round trip.
	_reset_all()
	_inventory.clear()
	_progression.skill_ranks.clear()
	_save.opened_recipes.clear()
	_check(_save.save_game("empty_profile"), "empty profile can be saved")
	_reset_all()
	_check(_save.load_game() and _inventory.get_used_slots() == 0 and _progression.get_total_ranks() == 0,
			"empty profile is restored as empty (no fallback to the starting kit when the save says so)")
	_save.delete_save(true)
	_reset_all()


# ============================================================================
# 7. Player progression integration
# ============================================================================

func _test_player_progression() -> void:
	_section("7/10 Player: damage, crit, dodge cooldown, abilities, slow, XP for kills")
	_reset_all()
	await _clear_arena()
	var player: PlayerController = _spawn_player_at(Vector2(4000.0, 4000.0))
	await _step(2)
	_check(player.get_next_attack_damage() == 10 and _precise(player.get_damage_multiplier(), 1.0),
			"base weapon damage stays 10 without skills")
	_check(_precise(player.get_crit_chance(), 0.0) and _precise(player.get_crit_multiplier(), 1.5),
			"no crit chance by default; crit multiplier is 1.5")
	player._try_start_dodge()
	_check(absf(player.get_dodge_cooldown_left() - 1.5) < 0.05, "base dodge cooldown is 1.5 s",
			str(player.get_dodge_cooldown_left()))

	# Destruction branch.
	_progression.skill_points = 30
	_progression.level = 6
	_progression.unlock_skill("destr_sharp_edges")
	_check(_precise(player.get_damage_multiplier(), 1.08) and player.get_next_attack_damage() == 11,
			"1 rank of sharp edges: ×1.08, 10 -> 11 damage")
	_progression.unlock_skill("destr_sharp_edges")
	_check(_precise(player.get_damage_multiplier(), 1.16) and player.get_next_attack_damage() == 12,
			"2 ranks: ×1.16, 10 -> 12 damage (11.6 rounded)")
	_progression.unlock_skill("destr_weak_point")
	_progression.unlock_skill("destr_weak_point")
	_progression.unlock_skill("destr_execution")
	_check(_precise(player.get_crit_chance(), 0.10) and _precise(player.get_crit_multiplier(), 1.7),
			"player reads crit chance 10% and crit multiplier 1.7")
	player._overload_charged = true
	player._overload_multiplier = 1.5
	_check(player.get_next_attack_damage() == 17, "overload stacks with skills: 10 × 1.16 × 1.5 = 17.4 -> 17",
			str(player.get_next_attack_damage()))
	player._overload_charged = false
	player._overload_multiplier = PlayerController.DEFAULT_OVERLOAD_MULTIPLIER

	# Control branch: dodge cooldown.
	_progression.unlock_skill("ctrl_rapid_shift")
	_progression.unlock_skill("ctrl_rapid_shift")
	_progression.unlock_skill("ctrl_rapid_shift")
	player._dodge_cooldown_left = 0.0
	player._dodge_time_left = 0.0
	player._invulnerable_time_left = 0.0
	player._try_start_dodge()
	_check(absf(player.get_dodge_cooldown_left() - 1.5 * 0.76) < 0.05, "3 ranks of rapid shift: dodge cooldown ×0.76 = 1.14 s",
			str(player.get_dodge_cooldown_left()))
	await _step(1)
	player._dodge_time_left = 0.0
	player._dodge_cooldown_left = 0.0
	player._invulnerable_time_left = 0.0

	# Energy branch: ability damage scaling ("Импульс ядра" needs "Быстрый ток").
	_progression.unlock_skill("energy_rapid_flow")
	_progression.unlock_skill("energy_surge")
	_progression.unlock_skill("energy_surge")
	_check(_precise(player.get_ability_damage_multiplier(), 1.16), "ability damage multiplier ×1.16")
	_check(player._scaled_ability_damage(15) == 17 and player._scaled_ability_damage(0) == 0,
			"ability damage 15 -> 17 (15 × 1.16), 0 stays 0")

	# Slow scaling.
	_progression.unlock_skill("ctrl_time_weaver")
	_progression.unlock_skill("ctrl_time_weaver")
	_progression.unlock_skill("ctrl_time_weaver")
	_progression.unlock_skill("ctrl_time_chains")
	_progression.unlock_skill("ctrl_time_chains")
	_progression.unlock_skill("ctrl_stasis")
	_progression.unlock_skill("ctrl_stasis")
	var scaled: Dictionary = player._scaled_slow(220.0, 0.4, 2.0)
	_check(_approx(float(scaled["radius"]), 264.0) and _approx(float(scaled["factor"]), 0.22) and _approx(float(scaled["duration"]), 2.6),
			"scaled slow: radius 264, factor 0.22, duration 2.6",
			"radius=%.2f factor=%.3f duration=%.2f" % [float(scaled["radius"]), float(scaled["factor"]), float(scaled["duration"])])

	# End-to-end: real abilities on real enemies.
	player.teleport_to(Vector2(0.0, 0.0))
	var near_scout: BaseEnemy = _spawn_scout_at(Vector2(36.0, 0.0))
	var far_scout: BaseEnemy = _spawn_scout_at(Vector2(282.0, 0.0))
	await _step(2)
	# Stop them from moving toward the player during the check.
	near_scout.set_physics_process(false)
	far_scout.set_physics_process(false)
	var health_before: int = near_scout.get_health()
	var far_health_before: int = far_scout.get_health()
	player._execute_ability({"kind": &"impulse", "title": "Импульс", "radius": 150.0, "damage": 15})
	_check(near_scout.get_health() == health_before - 17, "real Pulse hits the near scout for 17 (15 × 1.16)",
			"%d -> %d" % [health_before, near_scout.get_health()])
	_check(far_scout.get_health() == far_health_before, "the far scout outside the radius is untouched")
	player._execute_ability({"kind": &"distortion", "title": "Искажение", "slow_radius": 220.0, "slow_factor": 0.4, "slow_duration": 2.0})
	_check(near_scout.is_slowed() and absf(near_scout.get_slow_factor() - 0.22) < 0.01,
			"real Distortion slows the near scout to factor 0.22", str(near_scout.get_slow_factor()))
	_check(absf(near_scout.get_slow_time_left() - 2.6) < 0.06, "slow duration 2.6 s is applied",
			str(near_scout.get_slow_time_left()))
	_check(not far_scout.is_slowed(), "the scout at 282 px is outside the enlarged 264 px slow radius")
	# Unequipped overload still behaves: the charged core multiplies the next swing.
	player._execute_ability({"kind": &"overload", "title": "Перегрузка", "multiplier": 1.5})
	_check(player.is_overload_charged() and player.get_next_attack_damage() == 17, "overload charge: next swing = 17")
	player._overload_charged = false
	await _clear_arena()

	# XP for kills (scouts) and for a boss-strength reward.
	_reset_all()
	_progression.level = 1
	var hunter: PlayerController = _spawn_player_at(Vector2(6000.0, 4000.0))
	await _step(2)
	var gained: Array = []
	var on_gained := func(amount: int, enemy_name: String) -> void: gained.append([amount, enemy_name])
	hunter.xp_gained.connect(on_gained)
	var scout_a: BaseEnemy = _spawn_scout_at(hunter.global_position + Vector2(70.0, 0.0))
	await _step(2)
	_check(scout_a.get_xp_reward() == 12, "Scout grants 12 XP")
	scout_a.take_damage(999, hunter.global_position)
	await _step(1)
	_check(_progression.level == 1 and _progression.xp == 12, "killing a scout grants +12 XP", "xp=%d" % _progression.xp)
	_check(gained.size() == 1 and int(gained[0][0]) == 12, "xp_gained(12, 'Разведчик') was emitted", str(gained))
	for index in range(3):
		var extra: BaseEnemy = _spawn_scout_at(hunter.global_position + Vector2(80.0 + float(index) * 10.0, 0.0))
		await _step(2)
		extra.take_damage(999, hunter.global_position)
		await _step(1)
	_check(_progression.level == 1 and _progression.xp == 48, "4 scouts: 48 XP, still level 1", "xp=%d" % _progression.xp)
	var fifth: BaseEnemy = _spawn_scout_at(hunter.global_position + Vector2(80.0, 0.0))
	await _step(2)
	fifth.take_damage(999, hunter.global_position)
	await _step(1)
	_check(_progression.level == 2 and _progression.xp == 10 and _progression.skill_points == 1,
			"5th scout (60 XP) reaches level 2: 10 XP left, 1 skill point",
			"level=%d xp=%d points=%d" % [_progression.level, _progression.xp, _progression.skill_points])

	# Reward values of the other archetypes and the boss.
	_check((load(SCOUT_DATA_PATH) as EnemyData).xp_reward == 12, "scout.tres xp_reward = 12")
	_check((load(GUARDIAN_DATA_PATH) as EnemyData).xp_reward == 22, "guardian.tres xp_reward = 22")
	_check((load(HUNTER_DATA_PATH) as EnemyData).xp_reward == 18, "hunter.tres xp_reward = 18")
	var boss_data := (load(BOSS_DATA_PATH) as EnemyData).duplicate() as EnemyData
	_check(boss_data.xp_reward == 150 and boss_data.is_boss(), "ruin_guardian_boss.tres xp_reward = 150")
	# A scout carrying the boss reward goes through the same kill path.
	var boss_like: BaseEnemy = _spawn_scout_at(hunter.global_position + Vector2(90.0, 0.0), boss_data)
	await _step(2)
	_check(boss_like.get_xp_reward() == 150, "enemy stat copy carries the 150 XP boss reward")
	var total_before_boss: int = _total_xp()
	boss_like.take_damage(9999, hunter.global_position)
	await _step(1)
	_check(_total_xp() == total_before_boss + 150, "boss-strength kill grants +150 XP",
			"%d -> %d" % [total_before_boss, _total_xp()])
	_check(_progression.level == 3 and _progression.xp == 80 and _progression.skill_points == 2,
			"after the boss reward: level 3, 80 XP, 2 skill points",
			"level=%d xp=%d points=%d" % [_progression.level, _progression.xp, _progression.skill_points])
	hunter.xp_gained.disconnect(on_gained)
	await _clear_arena()
	_reset_all()


# ============================================================================
# 8/9. Hub -> dungeon -> base cycle and death -> base
# ============================================================================

func _test_hub_dungeon_base_cycle() -> void:
	_section("8/10 Base hub: structure, stations, terminal validation, expedition start")
	_close_modals()
	_reset_all()
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.autosave_enabled = true
	current_scene = null
	var hub := HUB_SCENE.instantiate() as BaseHub
	root.add_child(hub)
	current_scene = hub
	await _step(2)

	# Hub autosaves on entry.
	_check(FileAccess.file_exists(TEST_SAVE_PATH), "entering the base autosaves to the save file")
	var saved_on_enter: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_on_enter.get("reason", "")) == "base_enter", "autosave reason is 'base_enter'")
	_check(not saved_on_enter.has("dungeon"), "base autosave contains no dungeon state")

	# Structure.
	_check(hub.is_in_group("base_hub"), "hub joins the 'base_hub' group")
	var stations: Array[HubStation] = hub.get_stations()
	_check(stations.size() == EXPECTED_STATIONS.size(), "hub has 5 stations (got %d)" % stations.size())
	for station_id in EXPECTED_STATIONS:
		var station: HubStation = hub.get_station(station_id)
		_check(station != null and station.title != "" and station.subtitle != "", "station '%s' exists with title and subtitle" % station_id)
		if station != null:
			_check(station.is_in_group("interactables"), "station '%s' is interactable" % station_id)
			_check(station.get_node_or_null("Solid") != null, "station '%s' has a solid collider" % station_id)
			_check(station.get_node_or_null("Solid/CollisionShape2D") != null, "station '%s' collider has a shape" % station_id)
	_check(get_nodes_in_group("enemies").is_empty(), "the base has no enemies (safe zone)")
	var hub_player := hub.get_node("Player") as PlayerController
	_check(hub_player != null and hub_player.is_inside_tree(), "the player exists in the base")
	_check(hub_player.global_position.distance_to(BaseHub.PLAYER_START) < 1.5, "player spawns at the hub start position")
	_check(hub_player.health == hub_player.max_health and not hub_player.is_dead(), "player starts with full HP")
	_check(hub_player.get_camera().limit_right == 1536 and hub_player.get_camera().limit_bottom == 1024,
			"camera is clamped to the hub room")
	_check(hub.get_node_or_null("Walls") != null and hub.get_node("Walls").get_child_count() == 8,
			"hub walls: 4 perimeter + 4 pillar colliders")
	_check(hub.get_node_or_null("CoreUI") != null and hub.get_node_or_null("InventoryUI") != null
			and hub.get_node_or_null("ProgressionUI") != null and hub.get_node_or_null("PauseMenu") != null,
			"core, inventory, progression and pause menus are part of the hub scene")

	# Walking up to the terminal shows the prompt and reserves E.
	var terminal: HubStation = hub.get_station("terminal")
	hub_player.teleport_to(terminal.global_position + Vector2(0.0, 86.0))
	await _step(2)
	_check(hub.get_nearest_station() == terminal, "nearest station is the terminal near it")
	await process_frame
	_check(hub_player._has_interactable_in_range(), "PlayerController reserves E next to a station (no ability cast)")
	_check(hub_player._try_use_ability(PlayerController.INTERACT_ABILITY_SLOT) == false, "E does not cast the slot-1 ability at a station")
	var prompt_label := hub.get_node("HUD/PromptLabel") as Label
	_check(prompt_label.text.begins_with("[E] Терминал"), "HUD prompt shows '[E] Терминал ...'", prompt_label.text)
	_check(hub.get_node("HUD/ProgressLabel") is Label and String((hub.get_node("HUD/ProgressLabel") as Label).text).contains("Ур. 1"),
			"HUD shows the character level")

	# Every station opens its UI and pauses the game; closing resumes.
	for station_id in EXPECTED_STATIONS:
		_check(hub.activate_station(station_id), "activate_station('%s') is handled" % station_id)
		await process_frame
		_check(hub.is_modal_open() and paused, "station '%s' opens a modal and pauses the tree" % station_id)
		_close_modals()
		await process_frame
		_check(not hub.is_modal_open() and not paused, "closing the '%s' modal resumes the game" % station_id)
	_check(not hub.activate_station("no_such_station"), "unknown station id is rejected")

	# Workshop is still a stub with an explanatory popup; since Part 8 the
	# archive opens the real Archive UI with the first lore entry.
	hub.activate_station("workshop")
	await process_frame
	var popup := hub.get_node("PopupUI")
	_check(String(popup.get_title_text()) == "Мастерская" and String(popup.get_body_text()).contains("Мастерская"),
			"workshop opens a stub popup")
	_close_modals()
	await process_frame
	hub.activate_station("archive")
	await process_frame
	var archive_ui: CanvasLayer = hub.get_node("ArchiveUI")
	_check(archive_ui.is_open() and paused, "archive opens the Archive UI (Part 8) and pauses the game")
	_check(String(archive_ui.get_reading_title()).contains("Раскол") and String(archive_ui.get_reading_text()).length() > 100,
			"the Archive shows the first lore entry")
	_close_modals()
	await process_frame

	# Terminal validation.
	hub.activate_station("terminal")
	await process_frame
	var terminal_ui: CanvasLayer = hub.get_node("TerminalUI")
	_check(terminal_ui.is_open() and paused, "terminal opens the expedition form")
	var started: Array = []
	var on_started := func(seed_value: int, room_count: int) -> void: started.append([seed_value, room_count])
	hub.expedition_started.connect(on_started)
	terminal_ui.set_seed_text("abc")
	_check(not terminal_ui.start_expedition(), "non-numeric seed is rejected")
	_check(terminal_ui.get_status_text().contains("Seed"), "the form explains the invalid seed", terminal_ui.get_status_text())
	_check(started.is_empty() and terminal_ui.is_open() and paused and current_scene == hub, "invalid input keeps the form open")
	terminal_ui.set_seed_text("0")
	_check(not terminal_ui.start_expedition(), "seed 0 is rejected (empty field means random)")
	terminal_ui.set_seed_text("2000000001")
	_check(not terminal_ui.start_expedition(), "seed above 2 000 000 000 is rejected")
	_check(terminal_ui.parse_seed_text("") == 0 and terminal_ui.parse_seed_text(" 2025 ") == 2025, "seed parser: empty = random, spaces trimmed")
	_check(terminal_ui.select_room_count(6) and terminal_ui.get_selected_room_count() == 6, "room count option 6 can be selected")
	terminal_ui.set_seed_text("2025")
	_check(terminal_ui.start_expedition(), "valid seed + room count starts the expedition")
	_check(not paused and not terminal_ui.is_open(), "the form closes and unpauses before the scene change")
	_check(started.size() == 1 and int(started[0][0]) == 2025 and int(started[0][1]) == 6, "expedition_requested(2025, 6) emitted")
	hub.expedition_started.disconnect(on_started)
	# The expedition start was autosaved (with the old base scene still current).
	var saved_on_start: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_on_start.get("reason", "")) == "expedition_start", "starting an expedition autosaves ('expedition_start')")

	# Scene switch to the dungeon (Part 9: fade-to-black takes ~0.35 s).
	var hub_ref: WeakRef = weakref(hub)
	for _i in range(120):
		await process_frame
		if current_scene != null and current_scene is DungeonManager:
			break
	var dungeon := current_scene as DungeonManager
	_check(dungeon != null, "terminal switches to the dungeon scene")
	if dungeon == null:
		return
	_check(dungeon.current_seed == 2025 and int(dungeon.dungeon_data.get("seed", -1)) == 2025,
			"the dungeon uses the seed from the terminal (2025)")
	_check(dungeon.room_count == 6 and int(dungeon.dungeon_data["room_count"]) == 6, "room count from the terminal is applied (6)")
	_check(not DungeonManager.pending_launch and DungeonManager.pending_seed == 0 and DungeonManager.pending_room_count == 0,
			"pending launch request is consumed exactly once")
	_check(dungeon.get_child_count() == DUNGEON_PERSISTENT_CHILDREN, "dungeon has %d persistent children (no runtime leak)" % DUNGEON_PERSISTENT_CHILDREN)
	_check(hub_ref.get_ref() == null, "the old hub scene was freed after the transition")
	_check(dungeon.get_node_or_null("ProgressionUI") != null and dungeon.get_node_or_null("PauseMenu") != null
			and dungeon.get_node_or_null("HUD/LevelLabel") != null, "dungeon scene has ProgressionUI, PauseMenu and the level HUD line")
	_check(get_nodes_in_group("enemies").size() == _count_enemy_spawns(dungeon.dungeon_data),
			"all dungeon enemies are present and none leaked from elsewhere")
	await _step(2)
	var dungeon_player := dungeon.get_node("Player") as PlayerController
	_check(dungeon_player.global_position.distance_to(dungeon.get_start_position()) < 2.0, "player is in the dungeon start room")

	# XP for a kill inside the real dungeon (spawned enemies are watched by the player).
	var enemies := get_nodes_in_group("enemies")
	_check(not enemies.is_empty(), "the dungeon contains enemies")
	if not enemies.is_empty():
		var victim := enemies[0] as BaseEnemy
		var reward: int = victim.get_xp_reward()
		var total_before_kill: int = _total_xp()
		victim.die()
		await _step(1)
		_check(reward > 0 and _total_xp() == total_before_kill + reward, "killing a dungeon enemy grants its XP (%d)" % reward,
				"%d -> %d" % [total_before_kill, _total_xp()])

	# Exit portal: completion XP + loot, then back to the base.
	_section("9/10 Exit portal -> rewards -> base; death -> base without losing progress")
	var total_before_exit: int = _total_xp()
	var scrap_before_exit: int = _inventory.get_quantity("scrap_metal")
	var cells_before_exit: int = _inventory.get_quantity("energy_cell")
	var level_before_exit: int = _progression.level
	var skills_before_exit: Dictionary = _progression.skill_ranks.duplicate(true)
	dungeon_player.teleport_to(dungeon.get_exit_position())
	var returned: bool = false
	for _i in range(60):
		await process_frame
		if current_scene != null and current_scene is BaseHub:
			returned = true
			break
	_check(returned, "reaching the exit portal returns the player to the base")
	_check(not is_instance_valid(dungeon), "the dungeon scene was freed after the portal transition")
	_check(_total_xp() == total_before_exit + DungeonManager.COMPLETION_XP, "the portal grants the completion XP (+%d)" % DungeonManager.COMPLETION_XP)
	_check(_inventory.get_quantity("scrap_metal") == scrap_before_exit + 4, "completion loot: +4 scrap metal",
			"%d -> %d" % [scrap_before_exit, _inventory.get_quantity("scrap_metal")])
	_check(_inventory.get_quantity("energy_cell") == cells_before_exit + 2, "completion loot: +2 energy cells",
			"%d -> %d" % [cells_before_exit, _inventory.get_quantity("energy_cell")])
	_check(_progression.level >= level_before_exit, "level never decreases after an expedition")
	_check(_progression.skill_ranks == skills_before_exit, "learned skills are untouched by the expedition")
	for _i in range(20):
		await process_frame
		if _read_json(TEST_SAVE_PATH).get("reason", "") == "base_enter":
			break
	var hub2 := current_scene as BaseHub
	_check(hub2 != null, "the current scene is the base hub again")
	if hub2 == null:
		return
	await _step(2)
	var player2 := hub2.get_node("Player") as PlayerController
	_check(not player2.is_dead() and player2.health == player2.max_health, "player arrives at the base with full HP")
	_check(get_nodes_in_group("enemies").is_empty(), "no enemies leak into the base")
	_check(hub2.get_child_count() >= 8, "hub scene rebuilt cleanly")
	var saved_after_exit: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_after_exit.get("reason", "")) == "base_enter", "the base autosaves after returning from the dungeon")
	_check(int(saved_after_exit["progression"]["level"]) == _progression.level
			and int(saved_after_exit["progression"]["xp"]) == _progression.xp, "autosave stores the current level and XP")
	_check(int(saved_after_exit["inventory"]["items"]["scrap_metal"]) == _inventory.get_quantity("scrap_metal")
			and int(saved_after_exit["inventory"]["items"]["energy_cell"]) == _inventory.get_quantity("energy_cell"),
			"autosave stores the inventory including the completion loot and picked-up items")

	# --- Second expedition: death returns to the base ---
	hub2.activate_station("terminal")
	await process_frame
	var terminal_ui2: CanvasLayer = hub2.get_node("TerminalUI")
	terminal_ui2.set_seed_text("777")
	terminal_ui2.select_room_count(0)
	_check(terminal_ui2.start_expedition(), "second expedition starts with seed 777 and random room count")
	var dungeon2: DungeonManager = null
	for _i in range(120):
		await process_frame
		if current_scene is DungeonManager:
			dungeon2 = current_scene as DungeonManager
			break
	_check(dungeon2 != null and dungeon2.current_seed == 777, "dungeon scene loaded with seed 777")
	if dungeon2 == null:
		return
	await _step(2)
	var player_d := dungeon2.get_node("Player") as PlayerController
	# Emulate loot picked up in the dungeon: it lives in the Inventory autoload.
	_inventory.add_item("scrap_metal", 3)
	var scrap_before_death: int = _inventory.get_quantity("scrap_metal")
	var cells_before_death: int = _inventory.get_quantity("energy_cell")
	var total_before_death: int = _total_xp()
	var level_before_death: int = _progression.level
	var points_before_death: int = _progression.skill_points
	var ranks_before_death: Dictionary = _progression.skill_ranks.duplicate(true)
	_check(player_d.take_damage(player_d.max_health + 50, player_d.global_position + Vector2(24.0, 0.0)), "lethal damage is accepted")
	_check(player_d.is_dead(), "player is dead in the dungeon")
	var back_home: bool = false
	for _i in range(150):
		await physics_frame
		await process_frame
		if current_scene != null and current_scene is BaseHub:
			back_home = true
			break
	_check(back_home, "death in the dungeon returns the player to the base")
	_check(not is_instance_valid(dungeon2), "the dungeon scene was freed after death")
	_check(_total_xp() == total_before_death and _progression.level == level_before_death
			and _progression.skill_points == points_before_death and _progression.skill_ranks == ranks_before_death,
			"death loses no global progress (level, XP, points, skills unchanged)")
	_check(_inventory.get_quantity("scrap_metal") == scrap_before_death and _inventory.get_quantity("energy_cell") == cells_before_death,
			"death keeps the inventory and the loot picked up in the dungeon")
	var hub3 := current_scene as BaseHub
	_check(hub3 != null, "current scene is the base hub after death")
	if hub3 == null:
		return
	for _i in range(20):
		await process_frame
		if _read_json(TEST_SAVE_PATH).get("reason", "") == "base_enter":
			break
	await _step(2)
	var player3 := hub3.get_node("Player") as PlayerController
	_check(not player3.is_dead() and player3.health == player3.max_health, "the player is alive with full HP at the base")
	_check(get_nodes_in_group("enemies").is_empty(), "no enemies in the base after death")
	var saved_after_death: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_after_death.get("reason", "")) == "base_enter", "the base autosaves after a death return")
	_check(int(saved_after_death["inventory"]["items"]["scrap_metal"]) == scrap_before_death, "autosave keeps loot picked up before death")
	_check(int(saved_after_death["progression"]["level"]) == level_before_death
			and int(saved_after_death["progression"]["xp"]) == _progression.xp, "autosave keeps the level and XP after death")

	# SaveManager autosaves on level-up while a game scene is running.
	var needed: int = _progression.xp_to_next()
	_progression.add_xp(needed)
	await process_frame
	var saved_levelup: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_levelup.get("reason", "")) == "level_up" and int(saved_levelup["progression"]["level"]) == _progression.level,
			"level-up in a running scene autosaves ('level_up')")

	# --- UI checks on the base (section 10) ---
	_section("10/10 Base UIs: progression UI, pause menu manual save, recipe autosave, reload")
	await _test_hub_uis(hub3)
	await _step(1)


func _test_hub_uis(hub: BaseHub) -> void:
	var ui: CanvasLayer = hub.get_node("ProgressionUI")
	var points_before: int = _progression.skill_points
	_check(points_before >= 1, "a skill point is available for the UI test", str(points_before))
	ui.open()
	await process_frame
	_check(ui.is_open() and paused, "progression UI opens and pauses the tree")
	_check(hub_player_alive(hub), "the hub player still exists while the menu is open")
	var button: Button = ui.get_skill_button("destr_sharp_edges")
	_check(button != null and not button.disabled and button.text.begins_with("Изучить"), "learn button is enabled for an affordable skill")
	var locked_button: Button = ui.get_skill_button("destr_ruin_slayer")
	_check(locked_button != null and locked_button.disabled, "a locked skill shows a disabled button with the reason")
	button.pressed.emit()
	await process_frame
	_check(_progression.get_skill_rank("destr_sharp_edges") == 1, "clicking the button learned 'Заточенные грани' rank 1")
	_check(_progression.skill_points == points_before - 1, "the click spent exactly one skill point")
	_check(ui.get_skill_rank_label("destr_sharp_edges").text == "1 / 3", "the card shows rank 1 / 3")
	_check(String((hub.get_node("HUD/ProgressLabel") as Label).text).contains("Ур. %d" % _progression.level),
			"the hub HUD shows the level")
	var saved_skill: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_skill.get("reason", "")) == "skill_unlocked", "learning a skill autosaves ('skill_unlocked')")
	_check(int(saved_skill["progression"]["skills"]["destr_sharp_edges"]) == 1, "the autosave stores the new skill rank")
	_check(int(saved_skill["progression"]["skill_points"]) == _progression.skill_points, "the autosave stores the remaining points")
	ui.close()
	await process_frame
	_check(not ui.is_open() and not paused, "closing the progression UI resumes the game")

	# K toggles the menu (same code path as the unhandled input action).
	var key_event := InputEventAction.new()
	key_event.action = "toggle_progression"
	key_event.pressed = true
	ui._unhandled_input(key_event)
	await process_frame
	_check(ui.is_open() and paused, "the toggle_progression action opens the UI")
	ui._unhandled_input(key_event)
	await process_frame
	_check(not ui.is_open() and not paused, "pressing it again closes the UI")
	# Opening progression closes the pause menu first (only one modal at a time).
	var pause_menu: CanvasLayer = hub.get_node("PauseMenu")
	pause_menu.open()
	await process_frame
	_check(pause_menu.is_open() and paused, "pause menu opens on Esc and pauses the game")
	ui.open()
	await process_frame
	_check(ui.is_open() and not pause_menu.is_open() and paused, "opening progression closes the pause menu, pause is kept")
	ui.close()
	await process_frame
	_check(not paused, "the tree is resumed after both menus were involved")

	# Pause menu: manual save.
	pause_menu.open()
	await process_frame
	var location_label := pause_menu.get_node("Root/Panel/Margin/Layout/LocationLabel") as Label
	_check(pause_menu.is_open() and paused, "pause menu is open")
	_check(location_label.text.contains("База"), "pause menu shows the current location", location_label.text)
	_inventory.add_item("energy_cell", 1)
	var cells_now: int = _inventory.get_quantity("energy_cell")
	pause_menu._on_save_pressed()
	await process_frame
	var status_label := pause_menu.get_node("Root/Panel/Margin/Layout/StatusLabel") as Label
	_check(status_label.text.begins_with("Сохранено"), "pause menu reports a successful manual save", status_label.text)
	var saved_manual: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_manual.get("reason", "")) == "manual", "manual save is written with reason 'manual'")
	_check(int(saved_manual["inventory"]["items"]["energy_cell"]) == cells_now, "manual save contains the latest inventory")
	_check(int(saved_manual["progression"]["skills"]["destr_sharp_edges"]) == 1, "manual save contains the learned skill")
	pause_menu.close()
	await process_frame
	_check(not pause_menu.is_open() and not paused, "closing the pause menu resumes the game")

	# Recipe unlock autosave.
	_check(_save.unlock_recipe("test_upgrade_alpha"), "unlock_recipe adds a new recipe")
	await process_frame
	var saved_recipe: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_recipe.get("reason", "")) == "recipe_unlocked", "opening a recipe autosaves ('recipe_unlocked')")
	_check((saved_recipe["recipes"] as Array).has("test_upgrade_alpha"), "the autosave lists the opened recipe")
	_check(not _save.unlock_recipe("test_upgrade_alpha"), "the same recipe cannot be unlocked twice")
	_save.set_setting("master_volume", 0.3, true)
	await process_frame
	var saved_settings: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(saved_settings.get("reason", "")) == "settings" and _approx(float(saved_settings["settings"]["master_volume"]), 0.3),
			"settings change autosaves ('settings')")

	# "Close and reopen the game": wipe runtime state, then load from the file.
	var text_before_load: String = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	var level_before: int = _progression.level
	var xp_before: int = _progression.xp
	var points_before_reload: int = _progression.skill_points
	var scrap_before_reload: int = _inventory.get_quantity("scrap_metal")
	var cells_before_reload: int = _inventory.get_quantity("energy_cell")
	_reset_all()
	_progression.add_xp(7)  # prove load_game() replaces not only defaults
	_check(_save.load_game(), "load_game() restores the profile saved above")
	_check(_progression.level == level_before and _progression.xp == xp_before and _progression.skill_points == points_before_reload,
			"reload: level, XP and skill points match",
			"level=%d xp=%d points=%d" % [_progression.level, _progression.xp, _progression.skill_points])
	_check(_progression.get_skill_rank("destr_sharp_edges") == 1, "reload: the learned skill is restored")
	_check(_inventory.get_quantity("scrap_metal") == scrap_before_reload and _inventory.get_quantity("energy_cell") == cells_before_reload,
			"reload: inventory quantities match")
	_check(_save.has_recipe("test_upgrade_alpha"), "reload: opened recipes are restored")
	_check(_approx(float(_save.settings["master_volume"]), 0.3), "reload: settings are restored")
	_check(FileAccess.get_file_as_string(TEST_SAVE_PATH) == text_before_load, "loading did not modify the save file")


func hub_player_alive(hub: BaseHub) -> bool:
	var player := hub.get_node_or_null("Player") as PlayerController
	return player != null and is_instance_valid(player) and not player.is_dead()


func _count_enemy_spawns(data: Dictionary) -> int:
	var count: int = 0
	for room in data.get("rooms", []):
		for spawn in room.get("spawns", []):
			if String(spawn.get("kind", "")) == "enemy":
				count += 1
	return count


# ============================================================================
# Cleanup
# ============================================================================

func _cleanup() -> void:
	_close_modals()
	paused = false
	current_scene = null
	await _clear_arena()
	if _arena != null and is_instance_valid(_arena):
		_arena.queue_free()
		_arena = null
	for _i in range(3):
		await process_frame
	# Remove the private test save files; the real save was never used.
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.save_path = REAL_SAVE_PATH
	_save.opened_recipes.clear()
	_save.settings = {"master_volume": 1.0, "music_volume": 0.8, "sfx_volume": 1.0, "screen_shake": true}
	_reset_all()
