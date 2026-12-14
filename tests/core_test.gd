extends SceneTree
## Automated test for RE:CORE FOUNDATION / Part 3 (RE:CORE system).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/core_test.gd
##   godot --path . --fixed-fps 60 --script res://tests/core_test.gd
##
## Covers: module resources, recipe table / Combinator, CoreSystem autoload
## (slots, energy pool, regeneration, spending, activation), core UI
## (pause, inventory buttons, slots, combinations, close), and gameplay:
## base abilities Q/E/R, Time Rift and Explosive Pulse combos, enemy slow,
## overloaded attack, VFX spawning and rejection when energy is insufficient.

const ROOM_SCENE: PackedScene = preload("res://scenes/rooms/test_room.tscn")
const BURST_SCRIPT: Script = preload("res://scripts/effects/ability_burst.gd")
const Combat := preload("res://resources/combat/combat_constants.gd")

const INPUT_ACTIONS: Array[String] = [
	"move_left", "move_right", "move_up", "move_down", "attack", "dodge",
	"ability_q", "ability_e", "ability_r",
]
const SPAWN_FLOOR := Vector2(-200.0, -500.0)

var _core: CoreSystem
var _room: TestRoom
var _player: PlayerController
var _enemy: TestEnemy
var _ui: CanvasLayer

var _failures: Array[String] = []
var _passed: int = 0

var _ability_used_log: Array = []
var _ability_rejected_log: Array = []
var _enemy_damage_log: Array[int] = []
var _loadout_signals: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE FOUNDATION / Part 3 - core system test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])

	_core = root.get_node_or_null("Core") as CoreSystem
	_check(_core != null, "autoload 'Core' (CoreSystem) is present at /root/Core")
	if _core == null:
		_finish()
		return
	_core.ability_activated.connect(_on_ability_used)
	_core.ability_rejected.connect(_on_ability_rejected)

	_test_module_resources()
	_test_combinator()
	await _test_core_system_api()
	await _test_core_ui()
	await _test_base_impulse_and_distortion()
	await _test_time_rift_combo()
	await _test_explosive_pulse_combo_and_overload()
	await _test_insufficient_energy()
	await _test_ui_pause_freezes_energy()

	await _free_room()
	_finish()


func _finish() -> void:
	_release_all()
	if _room != null and is_instance_valid(_room):
		_room.queue_free()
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


# --- Harness ----------------------------------------------------------------

func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		return
	var message: String = label
	if not detail.is_empty():
		message += " (" + detail + ")"
	_failures.append(message)
	print("  [FAIL] " + message)


func _section(title: String) -> void:
	print("\n[" + title + "]")


func _approx(actual: float, expected: float, tolerance: float) -> bool:
	return absf(actual - expected) <= tolerance


func _release_all() -> void:
	for action in INPUT_ACTIONS:
		if InputMap.has_action(action):
			Input.action_release(action)


func _press(actions: Array) -> void:
	for action in actions:
		Input.action_press(action)


func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


func _idle(count: int) -> void:
	for _i in range(count):
		await process_frame


func _tap_action(action: String) -> void:
	Input.action_press(action)
	await _step(1)
	Input.action_release(action)


## Sends a real action event through the input pipeline (reaches _unhandled_input).
func _send_action(action: String) -> void:
	var press := InputEventAction.new()
	press.action = action
	press.pressed = true
	Input.parse_input_event(press)
	await process_frame
	var release := InputEventAction.new()
	release.action = action
	release.pressed = false
	Input.parse_input_event(release)
	await process_frame


func _wait_until(predicate: Callable, max_ticks: int) -> int:
	for tick in range(max_ticks):
		await _step(1)
		if predicate.call():
			return tick + 1
	return -1


func _aim_at(world_point: Vector2) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var viewport: Viewport = _player.get_viewport()
	var target_viewport: Vector2 = viewport.get_canvas_transform() * world_point
	var viewport_size: Vector2 = _player.get_viewport_rect().size
	var window_size: Vector2 = Vector2(_player.get_window().size)
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		target_viewport *= window_size / viewport_size
	Input.warp_mouse(target_viewport)
	await _step(2)


func _on_ability_used(ability: Dictionary) -> void:
	_ability_used_log.append(ability)


func _on_ability_rejected(ability_id: StringName, reason: StringName) -> void:
	_ability_rejected_log.append([ability_id, reason])


func _on_enemy_damaged(amount: int, _health_left: int) -> void:
	_enemy_damage_log.append(amount)


func _on_loadout_changed(_slots: Array) -> void:
	_loadout_signals += 1


func _spawn_room() -> void:
	await _free_room()
	_release_all()
	_core.reset()
	_ability_used_log.clear()
	_ability_rejected_log.clear()
	_room = ROOM_SCENE.instantiate() as TestRoom
	root.add_child(_room)
	_player = _room.get_node("Player") as PlayerController
	_enemy = _room.get_node("TestEnemy") as TestEnemy
	_ui = _room.get_node_or_null("CoreUI") as CanvasLayer
	_enemy.damaged.connect(_on_enemy_damaged)
	_enemy_damage_log.clear()
	await _step(2)


func _free_room() -> void:
	_release_all()
	if _room != null and is_instance_valid(_room):
		if _ui != null and is_instance_valid(_ui) and _ui.has_method("close"):
			_ui.call("close")
		_room.queue_free()
		_room = null
		_player = null
		_enemy = null
		_ui = null
		await _idle(2)
	paused = false


func _bursts_in_room() -> Array:
	var bursts: Array = []
	if _room == null or not is_instance_valid(_room):
		return bursts
	for child in _room.get_children():
		if child.get_script() == BURST_SCRIPT:
			bursts.append(child)
	return bursts


func _last_burst_kind() -> StringName:
	var bursts: Array = _bursts_in_room()
	if bursts.is_empty():
		return &""
	return bursts.back().get("kind")


func _free_pulse() -> ModuleData:
	return _core.available_modules[0]


func _free_distortion() -> ModuleData:
	return _core.available_modules[1]


func _free_overload() -> ModuleData:
	return _core.available_modules[2]


func _slot_label(slot_index: int, node_path: String) -> Label:
	return _ui.get_node("Root/Panel/Margin/Layout/Slots/Slot%d/Margin/Layout/%s" % [slot_index, node_path]) as Label


func _slot_button(slot_index: int) -> Button:
	return _ui.get_node("Root/Panel/Margin/Layout/Slots/Slot%d/Margin/Layout/RemoveButton" % slot_index) as Button


func _combos_text() -> String:
	var box := _ui.get_node("Root/Panel/Margin/Layout/Combos") as VBoxContainer
	var text: String = ""
	for child in box.get_children():
		if child is Label:
			text += (child as Label).text + "\n"
	return text


func _inventory_buttons() -> Array:
	var row := _ui.get_node("Root/Panel/Margin/Layout/Inventory") as HBoxContainer
	var buttons: Array = []
	for child in row.get_children():
		if child is Button:
			buttons.append(child)
	return buttons


func _find_inventory_button(fragment: String) -> Button:
	for button in _inventory_buttons():
		if (button as Button).text.contains(fragment):
			return button as Button
	return null


# --- 1. Module resources ----------------------------------------------------

func _test_module_resources() -> void:
	_section("1/9 Module resources")
	var paths: Array[String] = [
		"res://resources/core/modules/pulse.tres",
		"res://resources/core/modules/distortion.tres",
		"res://resources/core/modules/overload.tres",
		# Part 6: boss-exclusive epic module (dropped by the Ruin Guardian).
		"res://resources/core/modules/ruin_guardian.tres",
	]
	var expected: Array = [
		["Pulse", "Импульс", 20, ModuleData.Category.IMPULSE, ModuleData.Rarity.COMMON],
		["Distortion", "Искажение", 30, ModuleData.Category.DISTORTION, ModuleData.Rarity.RARE],
		["Overload", "Перегрузка", 40, ModuleData.Category.OVERLOAD, ModuleData.Rarity.EPIC],
		["RuinGuardian", "Гнев Хранителя", 60, ModuleData.Category.IMPULSE, ModuleData.Rarity.EPIC],
	]
	_check(ModuleData.Category.size() == 4, "Category enum has 4 values (IMPULSE, DISTORTION, OVERLOAD, ABSORPTION)")
	_check(ModuleData.Rarity.size() == 4, "Rarity enum has 4 values (COMMON, RARE, EPIC, LEGENDARY)")
	_check(ModuleData.Category.has("ABSORPTION") and ModuleData.Rarity.has("LEGENDARY"),
			"Category.ABSORPTION and Rarity.LEGENDARY exist")
	_check(_core.available_modules.size() == 4, "Core catalog contains 4 modules (3 base + boss module)", "found %d" % _core.available_modules.size())

	for index in range(paths.size()):
		var module := load(paths[index]) as ModuleData
		_check(module != null and module is Resource, "%s loads as ModuleData (Resource)" % paths[index])
		if module == null:
			continue
		var row: Array = expected[index]
		_check(module.name == row[0], "%s has name '%s'" % [paths[index], row[0]], module.name)
		_check(module.display_name == row[1], "%s has display_name '%s'" % [paths[index], row[1]], module.display_name)
		_check(module.get_title() == row[1], "%s title is the Russian name" % paths[index], module.get_title())
		_check(module.energy_cost == row[2], "%s costs %d energy" % [paths[index], row[2]], str(module.energy_cost))
		_check(module.category == row[3], "%s has the expected category" % paths[index], str(module.category))
		_check(module.rarity == row[4], "%s has the expected rarity" % paths[index], str(module.rarity))
		_check(not module.description.is_empty(), "%s has a description" % paths[index])
		_check(module.icon_color.a > 0.0, "%s has an icon placeholder colour" % paths[index])
	_check(_core.available_modules[0].name == "Pulse"
			and _core.available_modules[1].name == "Distortion"
			and _core.available_modules[2].name == "Overload"
			and _core.available_modules[3].name == "RuinGuardian",
			"catalog order is Pulse, Distortion, Overload, RuinGuardian")
	_check(_core.available_modules[0] == load(paths[0]), "catalog uses the same cached resource as load()")
	_check(ModuleData.new() is Resource, "ModuleData.new() creates a Resource")


# --- 2. Combinator ----------------------------------------------------------

func _test_combinator() -> void:
	_section("2/9 Combinator: recipe table and ability resolution")
	_check(Combinator.RECIPES[["Pulse", "Distortion"]] == "TimeRift", "recipe table maps Pulse+Distortion to TimeRift")
	_check(Combinator.RECIPES[["Pulse", "Overload"]] == "ExplosivePulse", "recipe table maps Pulse+Overload to ExplosivePulse")
	_check(Combinator.RECIPES.size() == 2, "recipe table has exactly 2 recipes")

	_check(Combinator.check_combinations(["Pulse", "Distortion"]) == [&"TimeRift"],
			"check_combinations(['Pulse','Distortion']) -> [TimeRift]")
	_check(Combinator.check_combinations(["Distortion", "Pulse"]) == [&"TimeRift"],
			"recipe matching is order-independent")
	_check(Combinator.check_combinations([_free_pulse(), _free_distortion()]) == [&"TimeRift"],
			"check_combinations accepts ModuleData resources")
	_check(Combinator.check_combinations([_free_pulse(), null, _free_distortion()]) == [&"TimeRift"],
			"null (empty slot) entries are ignored")
	_check(Combinator.check_combinations(["Pulse", "Overload"]) == [&"ExplosivePulse"],
			"check_combinations(['Pulse','Overload']) -> [ExplosivePulse]")
	_check(Combinator.check_combinations(["Pulse", "Distortion", "Overload"]) == [&"TimeRift", &"ExplosivePulse"],
			"all three modules unlock both combinations in table order")
	_check(Combinator.check_combinations(["Pulse"]) == [], "Pulse alone unlocks nothing")
	_check(Combinator.check_combinations(["Distortion", "Overload"]) == [], "Distortion+Overload is not a recipe")
	_check(Combinator.check_combinations([]) == [], "empty loadout unlocks nothing")
	_check(Combinator.check_combinations([_free_pulse(), _free_pulse(), _free_distortion()]) == [&"TimeRift"],
			"duplicate entries do not break matching")

	_check(Combinator.get_combo_cost(&"TimeRift") == 50, "TimeRift cost is the sum 20+30=50")
	_check(Combinator.get_combo_cost(&"ExplosivePulse") == 60, "ExplosivePulse cost is the sum 20+40=60")
	_check(Combinator.get_combo_cost(&"Missing") == 0, "unknown combo cost is 0")
	_check(Combinator.get_combo_ability(&"Missing").is_empty(), "unknown combo id returns {}")
	_check(Combinator.get_combo_list().size() == 2, "get_combo_list returns both recipes")

	# Slot resolution: slots are [Q, E, R].
	var impulse := Combinator.get_ability_for_slot([_free_pulse(), null, null], 0)
	_check(impulse.get("id", &"") == &"impulse" and impulse.get("cost", 0) == 20 and not impulse.get("combo", true),
			"Q with Pulse alone -> base impulse, cost 20")
	_check(impulse.get("damage", 0) == 15 and _approx(float(impulse.get("radius", 0.0)), 150.0, 0.01),
			"impulse ability: 15 damage in a 150 px radius")
	_check(Combinator.get_ability_for_slot([_free_pulse(), null, null], 1).is_empty(),
			"empty slot E returns {}")
	_check(Combinator.get_ability_for_slot([_free_pulse(), null, null], 3).is_empty(),
			"out-of-range slot returns {}")
	_check(Combinator.get_ability_for_slot([_free_pulse(), null, null], -1).is_empty(),
			"negative slot returns {}")

	var distortion := Combinator.get_ability_for_slot([_free_pulse(), _free_distortion(), null], 1)
	_check(distortion.get("id", &"") == &"distortion" and distortion.get("cost", 0) == 30,
			"E with Distortion -> base distortion, cost 30")
	_check(distortion.get("kind", &"") == &"distortion" and _approx(float(distortion.get("slow_duration", 0.0)), 2.0, 0.001)
			and _approx(float(distortion.get("slow_factor", 0.0)), 0.4, 0.001),
			"distortion ability: slow factor 0.4 for 2.0 s")
	_check(distortion.get("damage", -1) == 0, "distortion alone deals no damage")

	var overload := Combinator.get_ability_for_slot([null, null, _free_overload()], 2)
	_check(overload.get("id", &"") == &"overload" and overload.get("cost", 0) == 40
			and _approx(float(overload.get("multiplier", 0.0)), 1.5, 0.001),
			"R with Overload -> base overload, cost 40, x1.5 multiplier")

	var rift := Combinator.get_ability_for_slot([_free_pulse(), _free_distortion(), null], 0)
	_check(rift.get("id", &"") == &"TimeRift" and rift.get("combo", false) and rift.get("cost", 0) == 50,
			"Q with Pulse+Distortion -> combo TimeRift, cost 50")
	_check(rift.get("damage", 0) == 15 and float(rift.get("radius", 0.0)) >= 150.0
			and float(rift.get("slow_radius", 0.0)) >= 200.0 and _approx(float(rift.get("slow_duration", 0.0)), 2.5, 0.001),
			"TimeRift combines damage wave and slow (2.5 s)")
	_check(Combinator.get_ability_for_slot([_free_pulse(), _free_distortion(), null], 1).get("id", &"") == &"distortion",
			"E keeps the base Distortion while the combo overrides Q")

	var explosive := Combinator.get_ability_for_slot([_free_pulse(), null, _free_overload()], 0)
	_check(explosive.get("id", &"") == &"ExplosivePulse" and explosive.get("cost", 0) == 60,
			"Q with Pulse+Overload (slot 1 empty) -> ExplosivePulse, cost 60")
	_check(explosive.get("damage", 0) > impulse.get("damage", 0), "ExplosivePulse damage is greater than base impulse",
			"%s vs %s" % [str(explosive.get("damage", 0)), str(impulse.get("damage", 0))])
	_check(Combinator.get_ability_for_slot([_free_pulse(), null, _free_overload()], 2).get("id", &"") == &"overload",
			"R keeps the base Overload while the combo overrides Q")
	_check(Combinator.get_ability_for_slot([null, _free_overload(), _free_pulse()], 0).get("id", &"") == &"ExplosivePulse",
			"combo also fires on Q when Q itself is empty but its recipe modules are equipped")
	_check(Combinator.check_combinations([_free_overload(), _free_pulse()]) == [&"ExplosivePulse"],
			"recipe matching ignores slot order")

	# Base abilities read the cost from the module resource itself.
	var custom := ModuleData.new()
	custom.name = "Pulse"
	custom.display_name = "Тестовый импульс"
	custom.energy_cost = 7
	var custom_ability := Combinator.get_base_ability(custom)
	_check(custom_ability.get("cost", 0) == 7 and custom_ability.get("title", "") == "Тестовый импульс",
			"base ability cost/title come from the module resource")
	var unknown := ModuleData.new()
	unknown.name = "Mystery"
	_check(Combinator.get_base_ability(unknown).is_empty(), "module without an ability mapping returns {}")
	_check(Combinator.get_base_ability(null).is_empty(), "null module returns {}")

	# The constant tables must not be mutated by callers.
	rift["damage"] = 999
	_check(Combinator.get_combo_ability(&"TimeRift").get("damage", 0) == 15,
			"returned ability dictionaries are copies of the table")


# --- 3. CoreSystem API ------------------------------------------------------

func _test_core_system_api() -> void:
	_section("3/9 CoreSystem: slots, energy pool, regeneration, activation")
	_core.reset()
	_check(_core.MAX_SLOTS == 3, "MAX_SLOTS is 3")
	_check(_core.max_energy == 100.0 and _core.energy == 100.0, "energy starts at 100 / 100")
	_check(_core.energy_regen_per_second == 5.0, "regeneration is 5 energy per second")
	_check(_core.get_slots() == [null, null, null], "three empty slots at start")
	_check(_core.get_active_modules().is_empty() and _core.get_active_names().is_empty(),
			"no active modules at start")
	_check(_core.get_active_combos().is_empty(), "no combinations available at start")

	_loadout_signals = 0
	if not _core.loadout_changed.is_connected(_on_loadout_changed):
		_core.loadout_changed.connect(_on_loadout_changed)

	# add_module fills the first free slot.
	_check(_core.add_module(_free_pulse()) == 0, "add_module(Pulse) -> slot 0 (Q)")
	_check(_core.add_module(_free_pulse()) == -1, "the same module cannot be equipped twice")
	_check(_core.add_module(_free_distortion()) == 1, "add_module(Distortion) -> slot 1 (E)")
	_check(_core.add_module_by_name("Overload") == 2, "add_module_by_name('Overload') -> slot 2 (R)")
	_check(_core.add_module(_free_pulse()) == -1, "add_module fails when all 3 slots are occupied")
	_check(_loadout_signals == 3, "loadout_changed fired once per successful add", "count=%d" % _loadout_signals)
	_check(_core.get_active_names() == ["Pulse", "Distortion", "Overload"], "get_active_names lists equipped modules")
	_check(_core.has_module_name("Distortion") and not _core.has_module_name("Absorption"),
			"has_module_name works")
	_check(_core.find_module_slot(_free_overload()) == 2, "find_module_slot(Overload) == 2")
	_check(_core.get_active_combos() == [&"TimeRift", &"ExplosivePulse"],
			"all three modules unlock both combinations")

	# equip(): move a module to a specific slot, refusing duplicates and bad input.
	_core.clear_slots()
	_check(_core.get_slots() == [null, null, null], "clear_slots empties all slots")
	_check(_core.equip(2, _free_distortion()), "equip(Distortion) into slot 2")
	_check(_core.get_slot(2) == _free_distortion() and _core.get_slot(0) == null, "slot 2 holds Distortion, Q empty")
	_check(not _core.equip(0, _free_distortion()), "equip refuses the same module in a second slot")
	_check(not _core.equip(0, null), "equip refuses null")
	_check(not _core.equip(-1, _free_pulse()) and not _core.equip(3, _free_pulse()), "equip refuses invalid slot indices")
	_check(_core.equip(0, _free_pulse()), "equip(Pulse) into the free slot 0")
	_check(_core.equip(0, _free_overload()), "equip(Overload) replaces Pulse in slot 0")
	_check(_core.get_active_names() == ["Overload", "Distortion"] and _core.get_active_combos().is_empty(),
			"replacing a module re-evaluates combinations")
	_check(_core.remove_module(0) == _free_overload(), "remove_module returns the removed module")
	_check(_core.remove_module(0) == null, "removing an empty slot returns null")
	_check(_core.remove_module(9) == null, "removing an invalid slot returns null")
	_check(_core.get_slot(0) == null and _core.get_slot(2) == _free_distortion(), "only slot 0 was cleared")
	_check(_core.has_module(_free_distortion()) and _core.add_module(_free_distortion()) == -1,
			"add_module refuses a module that is already equipped")
	_check(_core.add_module(_free_pulse()) == 0, "add_module finds the first free slot (slot 0)")

	# preview (no spending) then activation.
	_core.clear_slots()
	_core.equip(0, _free_pulse())
	_core.equip(1, _free_distortion())
	_core.set_energy(100.0)
	_ability_used_log.clear()
	_ability_rejected_log.clear()
	var preview: Dictionary = _core.get_ability_for_slot(0)
	_check(preview.get("id", &"") == &"TimeRift" and _core.energy == 100.0,
			"get_ability_for_slot previews TimeRift without spending energy")
	var ability: Dictionary = _core.try_activate(0)
	_check(ability.get("id", &"") == &"TimeRift", "try_activate(0) returns the TimeRift ability")
	_check(_approx(_core.energy, 50.0, 0.0001), "TimeRift costs 50 energy (100 -> 50)", "energy=%.4f" % _core.energy)
	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"TimeRift",
			"ability_activated emitted with the ability")
	_check(not _core.try_activate(1).is_empty() and _approx(_core.energy, 20.0, 0.0001),
			"E still activates base Distortion for 30 (50 -> 20)")
	_check(_core.try_activate(0).is_empty(), "Q is rejected when 50 energy is needed but only 20 is left")
	_check(_approx(_core.energy, 20.0, 0.0001), "rejected activation does not change energy")
	_check(_ability_used_log.size() == 2, "rejected activation does not emit ability_activated")
	_check(_ability_rejected_log.size() == 1 and _ability_rejected_log[0] == [&"TimeRift", &"no_energy"],
			"ability_rejected emitted with (TimeRift, no_energy)")
	_check(_core.try_activate(2).is_empty() and _ability_rejected_log.back() == [&"", &"empty_slot"],
			"empty slot activates nothing and reports empty_slot")
	_check(not _core.can_afford(21) and _core.can_afford(20), "can_afford checks the pool boundary")
	_check(not _core.spend(25) and _approx(_core.energy, 20.0, 0.0001), "spend refuses more energy than available")
	_check(_core.spend(20) and _approx(_core.energy, 0.0, 0.0001), "spend deducts energy and clamps at 0")

	# regeneration (direct call: deterministic, independent of frames).
	_core.set_energy(50.0)
	_core.regenerate(1.0)
	_check(_approx(_core.energy, 55.0, 0.0001), "regenerate(1 s) adds 5 energy (50 -> 55)")
	_core.regenerate(2.0)
	_check(_approx(_core.energy, 65.0, 0.0001), "regenerate(2 s) adds 10 energy (55 -> 65)")
	_core.set_energy(99.0)
	_core.regenerate(10.0)
	_check(_approx(_core.energy, 100.0, 0.0001), "regeneration clamps at max energy 100")
	_core.regenerate(1.0)
	_check(_approx(_core.energy, 100.0, 0.0001), "full pool stays at 100")
	_core.set_energy(-5.0)
	_check(_approx(_core.energy, 0.0, 0.0001), "set_energy clamps to [0, max]")

	# real-time regeneration via the frame loop: 5 energy per second.
	_core.set_energy(50.0)
	await _step(60)
	_check(_approx(_core.energy, 55.0, 0.25), "60 frames (1 s) regenerate ~5 energy in the frame loop",
			"energy=%.3f" % _core.energy)
	_core.set_energy(50.0)
	await _step(30)
	_check(_approx(_core.energy, 52.5, 0.2), "30 frames (0.5 s) regenerate ~2.5 energy",
			"energy=%.3f" % _core.energy)

	# reset()
	_core.reset()
	_check(_core.energy == 100.0 and _core.get_active_modules().is_empty(),
			"reset() refills energy and empties slots")
	_check(_core.available_modules.size() == 4, "reset() keeps the module catalog")
	if _core.loadout_changed.is_connected(_on_loadout_changed):
		_core.loadout_changed.disconnect(_on_loadout_changed)


# --- 4. Core UI -------------------------------------------------------------

func _test_core_ui() -> void:
	_section("4/9 Core UI: open/pause, slots, inventory, combinations, close")
	await _spawn_room()
	_release_all()
	_check(_ui != null, "room contains the CoreUI CanvasLayer")
	if _ui == null:
		return
	_check(_ui.process_mode == Node.PROCESS_MODE_ALWAYS, "CoreUI keeps processing while the tree is paused")
	var root_control := _ui.get_node("Root") as Control
	_check(not _ui.call("is_open") and root_control.visible == false, "core menu is closed at start")
	_check(not paused, "tree is not paused at start")
	_check(_room.get_node_or_null("HUD/EnergyLabel") != null, "HUD has an EnergyLabel")
	var hint := _room.get_node_or_null("HUD/ControlsHint") as Label
	_check(hint != null and hint.text.contains("Q / E / R") and hint.text.contains("— ядро"),
			"HUD controls hint mentions abilities and the core menu")

	# Input map bindings.
	for action in ["ability_q", "ability_e", "ability_r", "toggle_core_ui"]:
		_check(InputMap.has_action(action), "InputMap has action '%s'" % action)
	var key_checks: Dictionary = {"ability_q": KEY_Q, "ability_e": KEY_E, "ability_r": KEY_R}
	for action in key_checks.keys():
		var bound: bool = false
		for event in InputMap.action_get_events(action):
			if event is InputEventKey and (event as InputEventKey).physical_keycode == key_checks[action]:
				bound = true
		_check(bound, "'%s' is bound to %s" % [action, OS.get_keycode_string(key_checks[action])])
	var toggle_keys: Array = []
	for event in InputMap.action_get_events("toggle_core_ui"):
		if event is InputEventKey:
			toggle_keys.append((event as InputEventKey).physical_keycode)
	# Part 4: the core menu is C only; I / Tab now open the inventory UI.
	_check(toggle_keys.has(KEY_C) and not toggle_keys.has(KEY_I),
			"'toggle_core_ui' is bound to C only (I / Tab belong to the inventory)")

	# Open with the action event (C uses this action).
	await _send_action("toggle_core_ui")
	_check(_ui.call("is_open"), "toggle action opens the core menu")
	_check(paused, "opening the core menu pauses the SceneTree (get_tree().paused = true)")
	_check(root_control.visible, "menu root becomes visible")
	var energy_label := _ui.get_node("Root/Panel/Margin/Layout/Header/EnergyLabel") as Label
	var energy_bar := _ui.get_node("Root/Panel/Margin/Layout/EnergyBar") as ProgressBar
	_check(energy_label.text == "ЭНЕРГИЯ 100 / 100", "energy label shows 100 / 100", energy_label.text)
	_check(_approx(energy_bar.value, 100.0, 0.001), "energy bar shows full energy")
	for slot_index in range(3):
		_check(_slot_label(slot_index, "Top/KeyLabel").text == ["Q", "E", "R"][slot_index],
				"slot %d is labelled %s" % [slot_index, ["Q", "E", "R"][slot_index]])
		_check(_slot_label(slot_index, "ModuleName").text == "— пусто —", "slot %d starts empty" % slot_index)
		_check(_slot_button(slot_index).visible == false, "remove button of empty slot %d is hidden" % slot_index)
	_check(_inventory_buttons().size() == 4, "inventory lists 4 modules (3 base + boss module)",
			"found %d" % _inventory_buttons().size())
	var names_ok: bool = true
	for fragment in ["Импульс", "Искажение", "Перегрузка", "Гнев Хранителя"]:
		names_ok = names_ok and _find_inventory_button(fragment) != null
	_check(names_ok, "inventory lists Импульс, Искажение, Перегрузка and Гнев Хранителя")
	_check(_combos_text().contains("Временной разлом") and _combos_text().contains("Взрывной импульс"),
			"combinations list shows both recipes even when unavailable")
	_check(not _combos_text().contains("ДОСТУПНО"), "no combination is marked available with empty slots")
	_check(_room.get_node("HUD/EnergyLabel").text.contains("Q: —"), "HUD energy line shows empty Q slot")

	# Energy must not regenerate while the menu keeps the tree paused.
	var energy_paused: float = _core.energy
	for _i in range(10):
		await process_frame
	_check(_core.energy == energy_paused, "energy does not regenerate while the menu pauses the game")

	# Click "Импульс" -> first free slot (Q).
	var pulse_button := _find_inventory_button("Импульс")
	_check(pulse_button != null and not pulse_button.disabled, "Импульс inventory button is enabled")
	pulse_button.pressed.emit()
	await _idle(1)
	_check(_core.get_slot(0) == _free_pulse(), "clicking Импульс installs it into slot 0 (Q)")
	_check(_slot_label(0, "ModuleName").text == "Импульс", "slot 0 shows Импульс")
	_check(_slot_label(0, "Top/CostLabel").text == "20 эн.", "slot 0 shows the 20 energy cost")
	_check(_slot_button(0).visible == true, "remove button appears in the occupied slot")
	_check(_find_inventory_button("Импульс").disabled, "equipped module button becomes disabled")

	# Click "Искажение" -> next free slot (E); combination becomes available.
	var distortion_button := _find_inventory_button("Искажение")
	_check(distortion_button != null and not distortion_button.disabled, "Искажение inventory button is enabled")
	distortion_button.pressed.emit()
	await _idle(1)
	_check(_core.get_slot(1) == _free_distortion(), "clicking Искажение installs it into slot 1 (E)")
	_check(_slot_label(1, "ModuleName").text == "Искажение", "slot 1 shows Искажение")
	_check(_combos_text().contains("Временной разлом") and _combos_text().contains("ДОСТУПНО"),
			"Временной разлом is marked available after Pulse + Distortion")
	var explosive_line: String = ""
	for line in _combos_text().split("\n"):
		if line.contains("Взрывной импульс"):
			explosive_line = line
	_check(not explosive_line.is_empty() and not explosive_line.contains("ДОСТУПНО"),
			"ExplosivePulse stays unavailable without Overload", explosive_line)
	_check(_slot_label(0, "ModuleInfo").text.contains("Временной разлом")
			and _slot_label(0, "ModuleInfo").text.contains("комбо"),
			"slot Q previews the active combination (Временной разлом)", _slot_label(0, "ModuleInfo").text)
	_check(_slot_label(0, "Top/CostLabel").text == "50 эн.", "slot Q shows the combination cost 50",
			_slot_label(0, "Top/CostLabel").text)
	_check(_room.get_node("HUD/EnergyLabel").text.contains("Q: Временной разлом"),
			"HUD energy line previews Временной разлом on Q", _room.get_node("HUD/EnergyLabel").text)

	# Remove Pulse from Q -> combination disappears.
	_slot_button(0).pressed.emit()
	await _idle(1)
	_check(_core.get_slot(0) == null, "remove button clears slot 0")
	_check(_slot_label(0, "ModuleName").text == "— пусто —", "slot 0 returns to the empty label")
	_check(not _combos_text().contains("ДОСТУПНО"), "combination is no longer available after removing Pulse")
	_check(not _find_inventory_button("Импульс").disabled, "removed module becomes installable again")

	# Esc closes the menu and resumes the game.
	await _send_action("ui_cancel")
	_check(not _ui.call("is_open") and not paused, "ui_cancel (Esc) closes the menu and unpauses the tree")
	_check(not root_control.visible, "menu root is hidden after closing")

	# Reopen with I (same action) and close with the same action.
	await _send_action("toggle_core_ui")
	_check(_ui.call("is_open") and paused, "menu reopens")
	await _send_action("toggle_core_ui")
	_check(not _ui.call("is_open") and not paused, "toggle action closes the menu and unpauses the tree")

	# Move the player/camera while closed: opening must still work under pause.
	await _step(2)
	_check(_ui.call("is_open") == false, "menu stays closed while gameplay continues")


# --- 5. Base abilities: Импульс and Искажение --------------------------------

func _test_base_impulse_and_distortion() -> void:
	_section("5/9 Base abilities: Импульс (Q) and Искажение (E)")
	await _spawn_room()
	_core.equip(0, _free_pulse())

	# --- Импульс: damage wave around the player ---
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(120.0, 0.0)
	await _step(2)
	_enemy_damage_log.clear()
	_ability_used_log.clear()
	await _tap_action("ability_q")
	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"impulse",
			"with Pulse only, Q activates the base impulse ability")
	_check(_enemy.health == 35, "Импульс deals 15 damage (50 -> 35)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [15], "enemy received exactly one 15-damage hit", str(_enemy_damage_log))
	_check(not _enemy.is_slowed(), "Импульс alone does not slow the enemy")
	_check(_approx(_core.energy, 80.0, 0.2), "Импульс costs 20 energy (100 -> ~80)", "energy=%.2f" % _core.energy)
	_check(_last_burst_kind() == &"wave", "a wave VFX was spawned in the room", String(_last_burst_kind()))
	_check(_enemy.state == TestEnemy.State.HURT, "enemy is staggered by the wave hit")
	await _step(30)
	_check(_bursts_in_room().is_empty(), "ability VFX frees itself after its lifetime")

	# --- Искажение: slow only, no damage ---
	await _spawn_room()
	_core.equip(1, _free_distortion())
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(150.0, 0.0)
	await _step(2)
	_enemy_damage_log.clear()
	_ability_used_log.clear()
	await _tap_action("ability_e")
	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"distortion",
			"with Distortion in E, E activates the base distortion ability")
	_check(_enemy.health == 50 and _enemy_damage_log.is_empty(), "Искажение deals no damage")
	_check(_enemy.is_slowed(), "enemy inside 220 px becomes slowed")
	_check(_approx(_enemy.get_slow_factor(), 0.4, 0.001), "slow factor is 0.4 (-60% speed)", "factor=%.3f" % _enemy.get_slow_factor())
	_check(_enemy.get_slow_time_left() > 1.8 and _enemy.get_slow_time_left() <= 2.0,
			"slow lasts 2.0 s", "left=%.3f" % _enemy.get_slow_time_left())
	_check(_approx(_core.energy, 70.0, 0.2), "Искажение costs 30 energy (100 -> ~70)", "energy=%.2f" % _core.energy)
	_check(_last_burst_kind() == &"distortion", "a distortion field VFX was spawned", String(_last_burst_kind()))
	_check(_enemy.get_node("Visual").self_modulate != Color.WHITE, "slowed enemy is tinted")
	_check(_enemy.state == TestEnemy.State.CHASE, "undamaged enemy keeps chasing")

	# Measure real chase speed while slowed: 120 * 0.4 = 48 px/s.
	var from: Vector2 = _enemy.global_position
	await _step(6)
	var moved: float = _enemy.global_position.distance_to(from)
	var speed: float = moved / (6.0 / 60.0)
	_check(_approx(speed, 48.0, 1.5), "slowed enemy chases at 48 px/s instead of 120", "measured=%.2f px/s" % speed)

	# Q is empty (no Pulse, no recipe): nothing happens, no energy spent.
	var energy_before_q: float = _core.energy
	await _tap_action("ability_q")
	_check(_ability_used_log.size() == 1 and _approx(_core.energy, energy_before_q, 0.2),
			"Q with an empty slot does nothing and spends nothing")

	# Leave the detection zone and wait out the slow (2.0 s).
	_player.teleport_to(Vector2(-1100.0, 600.0))
	var slow_waited: int = await _wait_until(func() -> bool: return not _enemy.is_slowed(), 140)
	_check(slow_waited > 0, "slow expires after its 2.0 s duration", "waited %d ticks" % slow_waited)
	_check(not _enemy.is_slowed() and _approx(_enemy.get_slow_factor(), 1.0, 0.0001),
			"enemy speed returns to normal after the slow ends")
	_check(_enemy.get_node("Visual").self_modulate == Color.WHITE, "slow tint is removed when the slow ends")
	_check(_approx(_enemy.get_effective_move_speed(), 120.0, 0.001), "effective move speed is 120 px/s again")

	# Enemy outside the slow radius is not affected.
	await _spawn_room()
	_core.equip(1, _free_distortion())
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(240.0, 0.0)
	await _step(2)
	await _tap_action("ability_e")
	_check(not _enemy.is_slowed(), "enemy outside 220 px is not slowed")
	_check(_approx(_core.energy, 70.0, 0.2), "the ability still costs energy when nobody is in range",
			"energy=%.2f" % _core.energy)


# --- 6. Time Rift combo -----------------------------------------------------

func _test_time_rift_combo() -> void:
	_section("6/9 Combo «Временной разлом» (Pulse + Distortion on Q)")
	await _spawn_room()
	_core.equip(0, _free_pulse())
	_core.equip(1, _free_distortion())
	_check(_core.get_active_combos() == [&"TimeRift"], "Pulse + Distortion unlocks TimeRift")
	_check(_core.get_ability_for_slot(0).get("id", &"") == &"TimeRift", "Q is overridden by TimeRift")

	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(150.0, 0.0)
	await _step(2)
	_enemy_damage_log.clear()
	_ability_used_log.clear()
	await _tap_action("ability_q")

	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"TimeRift",
			"Q activates the combination TimeRift, not the base impulse")
	_check(_ability_used_log[0].get("combo", false), "the activated ability is flagged as a combo")
	_check(_enemy.health == 35, "TimeRift wave deals 15 damage (50 -> 35)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [15], "damage log is one 15-damage hit", str(_enemy_damage_log))
	_check(_enemy.is_slowed(), "TimeRift also slows the enemy")
	_check(_approx(_enemy.get_slow_factor(), 0.4, 0.001), "TimeRift slow factor is 0.4")
	_check(_enemy.get_slow_time_left() > 2.3, "TimeRift slow lasts 2.5 s", "left=%.3f" % _enemy.get_slow_time_left())
	_check(_approx(_core.energy, 50.0, 0.2), "TimeRift costs 50 energy (100 -> ~50)", "energy=%.2f" % _core.energy)
	_check(_last_burst_kind() == &"time_rift", "a time_rift VFX was spawned", String(_last_burst_kind()))

	# The enemy is staggered by the hit (0.2 s) and then chases slowly.
	_check(_enemy.state == TestEnemy.State.HURT, "wave hit staggers the enemy")
	await _step(15)
	_check(_enemy.state == TestEnemy.State.CHASE or _enemy.state == TestEnemy.State.ATTACK,
			"enemy recovers from the stagger and resumes its AI", "state=%d" % _enemy.state)
	_check(_enemy.is_slowed(), "enemy is still slowed after the stagger")
	var from: Vector2 = _enemy.global_position
	await _step(10)
	var speed: float = _enemy.global_position.distance_to(from) / (10.0 / 60.0)
	_check(_approx(speed, 48.0, 2.0), "TimeRift-slowed enemy chases at 48 px/s", "measured=%.2f px/s" % speed)

	# The Rift VFX covers the slow radius and outlives a few frames.
	var bursts: Array = _bursts_in_room()
	if not bursts.is_empty():
		_check(_approx(float(bursts.back().get("radius")), 220.0, 0.01), "TimeRift VFX radius matches the 220 px slow zone")

	# Keep the player away; slow ends after 2.5 s from the cast.
	_player.teleport_to(Vector2(-1100.0, 600.0))
	var slow_waited: int = await _wait_until(func() -> bool: return not _enemy.is_slowed(), 170)
	_check(slow_waited > 0, "TimeRift slow expires (2.5 s)", "waited %d ticks" % slow_waited)

	# Re-casting: Q is rejected when the pool cannot pay 50, even though the
	# base impulse alone (20) would be affordable.
	await _spawn_room()
	_core.equip(0, _free_pulse())
	_core.equip(1, _free_distortion())
	_core.set_energy(30.0)
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(120.0, 0.0)
	await _step(2)
	_ability_used_log.clear()
	_ability_rejected_log.clear()
	await _tap_action("ability_q")
	_check(_ability_used_log.is_empty(), "with 30 energy Q does not fall back to the base impulse")
	_check(_enemy.health == 50 and not _enemy.is_slowed(), "rejected TimeRift deals no damage and no slow")
	_check(_ability_rejected_log.size() == 1 and _ability_rejected_log[0] == [&"TimeRift", &"no_energy"],
			"rejection is reported as (TimeRift, no_energy)")
	_check(_core.energy < 30.7 and _core.energy >= 30.0, "energy is not spent on the rejected cast",
			"energy=%.2f" % _core.energy)


# --- 7. Explosive Pulse combo + Overload ------------------------------------

func _test_explosive_pulse_combo_and_overload() -> void:
	_section("7/9 Combo «Взрывной импульс» (Pulse + Overload on Q) and Перегрузка (R)")
	await _spawn_room()
	_core.equip(0, _free_pulse())
	_core.equip(2, _free_overload())
	_check(_core.get_active_combos() == [&"ExplosivePulse"], "Pulse + Overload unlocks ExplosivePulse")
	_check(_core.get_ability_for_slot(0).get("id", &"") == &"ExplosivePulse", "Q is overridden by ExplosivePulse")
	_check(_core.get_ability_for_slot(1).is_empty(), "empty middle slot E stays empty")
	_check(_core.get_ability_for_slot(2).get("id", &"") == &"overload", "R stays base Overload")

	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(150.0, 0.0)
	await _step(2)
	_enemy_damage_log.clear()
	_ability_used_log.clear()
	await _tap_action("ability_q")
	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"ExplosivePulse",
			"Q activates the ExplosivePulse combination")
	_check(_enemy.health == 20, "ExplosivePulse deals 30 damage (50 -> 20)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [30], "damage log is one 30-damage hit", str(_enemy_damage_log))
	_check(not _enemy.is_slowed(), "ExplosivePulse does not slow")
	_check(_approx(_core.energy, 40.0, 0.2), "ExplosivePulse costs 60 energy (100 -> ~40)", "energy=%.2f" % _core.energy)
	_check(_last_burst_kind() == &"explosive", "an explosive VFX was spawned", String(_last_burst_kind()))

	# R still activates the base Overload after the combo.
	_ability_used_log.clear()
	await _tap_action("ability_r")
	_check(_ability_used_log.size() == 1 and _ability_used_log[0].get("id", &"") == &"overload",
			"R activates the base Overload even while the combo is available")
	_check(_player.is_overload_charged(), "Overload charges the next normal attack")
	_check(_player.get_next_attack_damage() == 15, "charged attack damage is 15 (10 + 50%)")
	_check(_approx(_core.energy, 0.0, 0.25), "Overload costs 40 energy (~40 -> ~0)", "energy=%.2f" % _core.energy)
	_check(_last_burst_kind() == &"overload", "an overload VFX was spawned", String(_last_burst_kind()))

	# --- Overload + normal attack: 15 damage once, then back to 10 ---
	await _spawn_room()
	_core.equip(2, _free_overload())
	_release_all()
	_player.teleport_to(SPAWN_FLOOR)
	await _step(6)
	var aim: Vector2 = _player.get_global_mouse_position() - _player.global_position
	if aim.length() <= 1.0:
		aim = Vector2.RIGHT
	_enemy.global_position = _player.global_position + aim.normalized() * 46.0
	await _step(2)
	await _aim_at(_enemy.global_position)
	_enemy_damage_log.clear()
	await _tap_action("ability_r")
	_check(_player.is_overload_charged(), "R charges the player's next attack")
	var energy_after_r: float = _core.energy
	_check(_approx(energy_after_r, 60.0, 0.25), "Overload alone costs 40 energy (100 -> ~60)", "energy=%.2f" % energy_after_r)

	await _tap_action("attack")
	_check(not _player.is_overload_charged(), "starting the swing consumes the Overload charge")
	var hit_ticks: int = await _wait_until(func() -> bool: return _enemy.health < 50, 10)
	_check(hit_ticks > 0, "the charged swing connects with the enemy", "ticks=%d" % hit_ticks)
	_check(_enemy.health == 35, "charged attack deals 15 damage (50 -> 35)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [15], "damage log for the charged hit is [15]", str(_enemy_damage_log))

	# Second swing (after cooldown and when the enemy is back in reach) deals 10.
	await _step(24)
	await _wait_until(func() -> bool:
		return _player.global_position.distance_to(_enemy.global_position) <= 55.0, 90)
	await _aim_at(_enemy.global_position)
	await _tap_action("attack")
	var hit2_ticks: int = await _wait_until(func() -> bool: return _enemy.health < 35, 12)
	var swings2: int = 0
	while hit2_ticks <= 0 and swings2 < 4 and _enemy.health == 35:
		swings2 += 1
		await _step(24)
		await _wait_until(func() -> bool:
			return _player.global_position.distance_to(_enemy.global_position) <= 55.0, 90)
		await _aim_at(_enemy.global_position)
		await _tap_action("attack")
		hit2_ticks = await _wait_until(func() -> bool: return _enemy.health < 35, 12)
	_check(_enemy.health == 25, "the next, uncharged swing deals 10 damage (35 -> 25)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [15, 10], "damage log is [15, 10]", str(_enemy_damage_log))


# --- 8. Insufficient energy -------------------------------------------------

func _test_insufficient_energy() -> void:
	_section("8/9 Ability rejected when energy is insufficient")
	await _spawn_room()
	_core.equip(0, _free_pulse())
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(100.0, 0.0)
	await _step(2)
	_ability_used_log.clear()
	_ability_rejected_log.clear()
	_enemy_damage_log.clear()

	_core.set_energy(19.9)
	await _tap_action("ability_q")
	_check(_ability_used_log.is_empty(), "Q with 19.9 < 20 energy does not activate")
	_check(_ability_rejected_log.size() == 1 and _ability_rejected_log[0] == [&"impulse", &"no_energy"],
			"rejection is reported as (impulse, no_energy)")
	_check(_enemy.health == 50 and _enemy_damage_log.is_empty(), "rejected impulse deals no damage")
	_check(_core.energy < 20.0 and _core.energy >= 19.9, "energy is not deducted and never goes negative",
			"energy=%.3f" % _core.energy)
	_check(_bursts_in_room().is_empty(), "no ability VFX is spawned for a rejected activation")

	# Once regeneration lifts the pool over the cost, the same key works.
	await _step(6)
	_check(_core.energy >= 20.0, "regeneration brings the pool back over 20", "energy=%.3f" % _core.energy)
	await _tap_action("ability_q")
	_check(_ability_used_log.size() == 1 and _enemy.health == 35, "Q works again after enough energy regenerates",
			"hp=%d" % _enemy.health)
	_check(_core.energy < 1.0, "the successful cast leaves almost no energy", "energy=%.3f" % _core.energy)

	# Zero energy: no activation at all.
	_core.set_energy(0.0)
	_ability_used_log.clear()
	await _tap_action("ability_q")
	_check(_ability_used_log.is_empty(), "Q with 0 energy does not activate")
	_check(_enemy.health == 35, "enemy health is unchanged at 0 energy")

	# Overload R (cost 40) is also rejected when too expensive.
	await _spawn_room()
	_core.equip(2, _free_overload())
	_core.set_energy(10.0)
	await _tap_action("ability_r")
	_check(not _player.is_overload_charged(), "Overload R is rejected with only 10 energy")
	_check(_player.get_next_attack_damage() == 10, "next attack damage stays 10 after the rejected Overload")


# --- 9. Pause and energy ----------------------------------------------------

func _test_ui_pause_freezes_energy() -> void:
	_section("9/9 Menu pause freezes energy and blocks ability keys")
	await _spawn_room()
	_core.equip(0, _free_pulse())
	_core.set_energy(40.0)
	await _step(3)
	await _send_action("toggle_core_ui")
	_check(paused and _ui.call("is_open"), "menu opened and paused the tree")
	var frozen_energy: float = _core.energy
	Input.action_press("ability_q")
	await process_frame
	Input.action_release("ability_q")
	for _i in range(20):
		await process_frame
	_check(_approx(_core.energy, frozen_energy, 0.0001),
			"energy is frozen while paused (no regeneration)", "energy=%.3f frozen=%.3f" % [_core.energy, frozen_energy])
	_check(_ability_used_log.is_empty(), "ability keys are not processed while the menu is open")

	# Closing resumes regeneration and gameplay input.
	await _send_action("toggle_core_ui")
	_check(not paused, "menu closed and unpaused the tree")
	await _step(30)
	_check(_core.energy > frozen_energy + 2.0, "energy regenerates again after closing the menu",
			"energy=%.3f" % _core.energy)
	await _tap_action("ability_q")
	_check(_ability_used_log.size() == 1, "Q works again after closing the menu")
