extends SceneTree
## Automated test for RE:CORE FOUNDATION / Part 4 (inventory, loot, chests).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/inventory_test.gd
##   godot --path . --fixed-fps 60 --script res://tests/inventory_test.gd
##
## Covers: item resources (3 weapons, 2 resources, 3 module items), the
## Inventory autoload (slots, stacking, signals), LootTable rolls, the chest
## (range, one-time loot, lid animation, E-key priority), enemy loot drops and
## their magnet / pickup / "no space" behaviour, weapons affecting the LMB
## attack (damage, speed, reach, radius, visual colour), the inventory UI
## (I / Tab, pause, 20 slots, rarity frame colours, module / weapon / resource
## clicks, "Нет свободных слотов", modal exclusivity) and the room wiring.

const ROOM_SCENE: PackedScene = preload("res://scenes/rooms/test_room.tscn")
const CHEST_SCENE: PackedScene = preload("res://scenes/interactables/chest.tscn")
const LOOT_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")
const LOOT_SCRIPT: Script = preload("res://scripts/effects/loot_drop.gd")

const INPUT_ACTIONS: Array[String] = [
	"move_left", "move_right", "move_up", "move_down", "attack", "dodge",
	"ability_q", "ability_e", "ability_r", "interact", "toggle_inventory", "toggle_core_ui",
]
const SPAWN_FLOOR := Vector2(-200.0, -500.0)
const STARTING_SLOTS: int = 6
const CHEST_POSITION := Vector2(620.0, 560.0)
const MODULE_ITEM_IDS: Array[String] = ["module_pulse", "module_distortion", "module_overload"]

var _core: CoreSystem
## Inventory autoload, kept untyped (Variant) so the test does not depend on the
## global class cache entry of the autoload script.
var _inv = null
var _room: TestRoom
var _player: PlayerController
var _enemy: TestEnemy
var _chest: Chest
var _ui: CanvasLayer
var _core_ui: CanvasLayer

var _failures: Array[String] = []
var _passed: int = 0

var _weapon_log: Array = []
var _ability_log: Array = []
var _added_log: Array = []
var _removed_log: Array = []
var _inv_changed_count: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE FOUNDATION / Part 4 - inventory, loot and chests test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])

	_core = root.get_node_or_null("Core") as CoreSystem
	_inv = root.get_node_or_null("Inventory")
	_check(_core != null, "autoload 'Core' (CoreSystem) is present at /root/Core")
	_check(_inv != null, "autoload 'Inventory' (InventorySystem) is present at /root/Inventory")
	if _core == null or _inv == null:
		_finish()
		return
	_core.ability_activated.connect(_on_ability_used)
	_inv.item_added.connect(_on_item_added)
	_inv.item_removed.connect(_on_item_removed)
	_inv.inventory_changed.connect(_on_inventory_changed)

	_test_item_resources()
	_test_inventory_api()
	_test_loot_table()
	await _test_chest()
	await _test_enemy_loot_and_drops()
	await _test_weapons()
	await _test_inventory_ui()
	await _test_room_wiring()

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


func _tap_action(action: String) -> void:
	Input.action_press(action)
	await _step(1)
	Input.action_release(action)


func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


func _idle(count: int) -> void:
	for _i in range(count):
		await process_frame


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
	_ability_log.append(ability)


func _on_weapon_changed(weapon: WeaponData) -> void:
	_weapon_log.append(weapon)


func _on_item_added(item_id: String, amount: int) -> void:
	_added_log.append([item_id, amount])


func _on_item_removed(item_id: String, amount: int) -> void:
	_removed_log.append([item_id, amount])


func _on_inventory_changed() -> void:
	_inv_changed_count += 1


func _spawn_room() -> void:
	await _free_room()
	_release_all()
	_inv.reset_to_start()
	_core.reset()
	_core.set_energy(100.0)
	_room = ROOM_SCENE.instantiate() as TestRoom
	root.add_child(_room)
	_player = _room.get_node("Player") as PlayerController
	_enemy = _room.get_node("TestEnemy") as TestEnemy
	_chest = _room.get_node_or_null("Chest") as Chest
	_ui = _room.get_node_or_null("InventoryUI") as CanvasLayer
	_core_ui = _room.get_node_or_null("CoreUI") as CanvasLayer
	_weapon_log.clear()
	_ability_log.clear()
	_added_log.clear()
	_removed_log.clear()
	_inv_changed_count = 0
	_player.weapon_changed.connect(_on_weapon_changed)
	await _step(2)


func _free_room() -> void:
	_release_all()
	if _room != null and is_instance_valid(_room):
		for layer in [_ui, _core_ui]:
			if layer != null and is_instance_valid(layer) and layer.has_method("close"):
				layer.call("close")
		_room.queue_free()
		_room = null
		_player = null
		_enemy = null
		_chest = null
		_ui = null
		_core_ui = null
		await _idle(2)
	paused = false


func _loot_drops() -> Array:
	var drops: Array = []
	if _room == null or not is_instance_valid(_room):
		return drops
	for child in _room.get_children():
		if child.get_script() == LOOT_SCRIPT and not child.is_queued_for_deletion():
			drops.append(child)
	return drops


func _slot_index_of(item_id: String) -> int:
	var count: int = int(_ui.call("get_slot_count"))
	for index in range(count):
		var entry: Dictionary = _ui.call("get_slot_entry", index)
		if not entry.is_empty() and String(entry.get("id", "")) == item_id:
			return index
	return -1


func _slot_style(slot_index: int) -> StyleBoxFlat:
	var panel := _ui.call("get_slot_panel", slot_index) as Control
	if panel == null:
		return null
	return panel.get_theme_stylebox("panel") as StyleBoxFlat


func _module_data(module_name: String) -> ModuleData:
	for module in _core.available_modules:
		if module != null and module.name == module_name:
			return module
	return null


# --- 1. Item resources ------------------------------------------------------

func _test_item_resources() -> void:
	_section("1/8 Item resources: weapons, resources, module items, rarity")
	var all: Array[ItemData] = ItemDatabase.get_all()
	# Part 6 added the boss-exclusive epic module item (module_ruin_guardian).
	_check(all.size() == 9, "ItemDatabase holds 9 items", "found %d" % all.size())
	for item_id in ["energy_blade", "pulse_pistol", "heavy_hammer", "scrap_metal", "energy_cell",
			"module_pulse", "module_distortion", "module_overload", "module_ruin_guardian"]:
		_check(ItemDatabase.get_item(item_id) != null, "item '%s' is registered" % item_id)
	_check(ItemDatabase.get_item("no_such_item") == null, "unknown item id returns null")

	# Weapons.
	var blade := ItemDatabase.get_item("energy_blade") as WeaponData
	var pistol := ItemDatabase.get_item("pulse_pistol") as WeaponData
	var hammer := ItemDatabase.get_item("heavy_hammer") as WeaponData
	_check(blade != null and pistol != null and hammer != null, "the three weapons are WeaponData resources")
	if blade != null and pistol != null and hammer != null:
		_check(blade.category == ItemData.Category.WEAPON and pistol.category == ItemData.Category.WEAPON
				and hammer.category == ItemData.Category.WEAPON, "weapons have the WEAPON category")
		_check(blade.damage == 10 and _approx(blade.attack_speed, 2.857, 0.001)
				and _approx(blade.reach, 36.0, 0.01) and _approx(blade.hitbox_radius, 26.0, 0.01),
				"energy_blade keeps the tuned base attack (10 dmg, 2.857 a/s, 36 + 26 px)")
		_check(pistol.damage == 7 and _approx(pistol.attack_speed, 5.0, 0.001)
				and _approx(pistol.reach, 200.0, 0.01) and _approx(pistol.hitbox_radius, 14.0, 0.01),
				"pulse_pistol: 7 dmg, 5.0 a/s, reach 200, radius 14")
		_check(hammer.damage == 24 and _approx(hammer.attack_speed, 1.2, 0.001)
				and _approx(hammer.reach, 44.0, 0.01) and _approx(hammer.hitbox_radius, 38.0, 0.01),
				"heavy_hammer: 24 dmg, 1.2 a/s, reach 44, radius 38")
		_check(not blade.stackable and not pistol.stackable and not hammer.stackable
				and blade.get_stack_limit() == 1, "weapons are not stackable (limit 1)")
		_check(not blade.get_title().is_empty() and not blade.get_description().is_empty()
				and not pistol.get_title().is_empty() and not hammer.get_title().is_empty(),
				"weapons have a title and a description")
		_check(blade.get_rarity_color() != pistol.get_rarity_color()
				and pistol.get_rarity_color() != hammer.get_rarity_color()
				and blade.get_rarity_color() != hammer.get_rarity_color(),
				"the three weapons show three different rarity frames")

	# Resources.
	for resource_id in ["scrap_metal", "energy_cell"]:
		var item: ItemData = ItemDatabase.get_item(resource_id)
		_check(item != null and item.category == ItemData.Category.RESOURCE, "%s is a RESOURCE item" % resource_id)
		if item != null:
			_check(item.stackable and item.get_stack_limit() == 99, "%s is stackable up to 99" % resource_id)
			_check(item.icon == null, "%s has no texture yet (ColorRect placeholder)" % resource_id)
			_check(not item.display_name.is_empty() and not item.description.is_empty(),
					"%s has a title and a description" % resource_id)

	# Module items reference the Core catalog ModuleData objects.
	for item_id in MODULE_ITEM_IDS:
		var item: ItemData = ItemDatabase.get_item(item_id)
		_check(item != null and item.category == ItemData.Category.MODULE, "%s is a MODULE item" % item_id)
		if item == null:
			continue
		_check(item.module != null, "%s references a ModuleData" % item_id)
		_check(item.module != null and _core.available_modules.has(item.module),
				"%s references the same ModuleData instance the Core catalog loads" % item_id)
		_check(not item.stackable and item.get_stack_limit() == 1, "%s is a unique item" % item_id)
		if item.module != null:
			_check(item.get_title() == item.module.display_name and item.get_description() == item.module.description,
					"%s takes title and description from its ModuleData" % item_id)
	_check(ItemDatabase.get_item("module_pulse").get_title() == "Импульс"
			and ItemDatabase.get_item("module_distortion").get_title() == "Искажение"
			and ItemDatabase.get_item("module_overload").get_title() == "Перегрузка",
			"module items are named Импульс, Искажение, Перегрузка")

	# Rarity colours and module rarity mapping.
	var c: Dictionary = ItemData.RARITY_COLORS
	_check(c.size() == 5, "five rarity frame colours are defined")
	var common: Color = c[ItemData.Rarity.COMMON]
	var uncommon: Color = c[ItemData.Rarity.UNCOMMON]
	var rare: Color = c[ItemData.Rarity.RARE]
	var epic: Color = c[ItemData.Rarity.EPIC]
	var legendary: Color = c[ItemData.Rarity.LEGENDARY]
	_check(absf(common.r - common.g) < 0.15 and absf(common.g - common.b) < 0.15,
			"Common frame colour is grey", str(common))
	_check(uncommon.g > uncommon.r + 0.15 and uncommon.g > uncommon.b + 0.15,
			"Uncommon frame colour is green", str(uncommon))
	_check(rare.b > rare.r + 0.2 and rare.b > rare.g + 0.1, "Rare frame colour is blue", str(rare))
	_check(epic.r > epic.g + 0.15 and epic.b > epic.g + 0.15, "Epic frame colour is purple", str(epic))
	_check(legendary.r > legendary.b + 0.3 and legendary.g > legendary.b + 0.2,
			"Legendary frame colour is gold", str(legendary))
	_check(ItemDatabase.get_item("scrap_metal").get_rarity() == ItemData.Rarity.COMMON
			and ItemDatabase.get_item("energy_cell").get_rarity() == ItemData.Rarity.UNCOMMON
			and ItemDatabase.get_item("module_pulse").get_rarity() == ItemData.Rarity.COMMON
			and ItemDatabase.get_item("module_distortion").get_rarity() == ItemData.Rarity.RARE
			and ItemDatabase.get_item("module_overload").get_rarity() == ItemData.Rarity.EPIC,
			"item rarities are mapped (resources common/uncommon, modules common/rare/epic)")
	_check(ItemDatabase.get_item("module_pulse").get_rarity_color() == common
			and ItemDatabase.get_item("module_distortion").get_rarity_color() == rare
			and ItemDatabase.get_item("module_overload").get_rarity_color() == epic,
			"module items use their derived rarity colour")
	_check(ItemData.RARITY_TITLES[ItemData.Rarity.COMMON] == "Обычный"
			and ItemData.RARITY_TITLES[ItemData.Rarity.UNCOMMON] == "Необычный"
			and ItemData.RARITY_TITLES[ItemData.Rarity.RARE] == "Редкий"
			and ItemData.RARITY_TITLES[ItemData.Rarity.EPIC] == "Эпический"
			and ItemData.RARITY_TITLES[ItemData.Rarity.LEGENDARY] == "Легендарный",
			"Russian rarity titles are defined")


# --- 2. Inventory API -------------------------------------------------------

func _test_inventory_api() -> void:
	_section("2/8 Inventory autoload: slots, stacking, queries, signals")
	_inv.reset_to_start()
	_check(_inv.MAX_SLOTS == 20, "inventory has 20 slots")
	_check(_inv.get_used_slots() == STARTING_SLOTS and _inv.get_free_slots() == 14,
			"starting kit occupies 6 of 20 slots", "used=%d" % _inv.get_used_slots())
	_check(_inv.active_weapon_id == "energy_blade" and _inv.get_active_weapon() != null
			and _inv.get_active_weapon().get_id() == "energy_blade",
			"energy_blade is the starting active weapon")
	_check(_inv.has_item("energy_blade") and _inv.has_item("pulse_pistol") and _inv.has_item("heavy_hammer")
			and _inv.has_item("module_pulse") and _inv.has_item("module_distortion") and _inv.has_item("module_overload"),
			"starting kit contains the three weapons and the three modules")
	_check(not _inv.has_item("scrap_metal") and not _inv.has_item("energy_cell"),
			"resources are not part of the starting kit")

	var by_category: Array[Dictionary] = _inv.get_items_by_category(ItemData.Category.MODULE)
	_check(by_category.size() == 3, "get_items_by_category(MODULE) returns 3 entries")
	_check(_inv.get_items_by_category(ItemData.Category.WEAPON).size() == 3, "three weapon entries")
	_check(_inv.get_items_by_category(ItemData.Category.RESOURCE).is_empty(), "no resource entries yet")

	# Signal bookkeeping for the rest of this section.
	_added_log.clear()
	_removed_log.clear()
	_inv_changed_count = 0

	# Stacking resources.
	_check(_inv.add_item("scrap_metal", 5) == 5, "add_item(scrap_metal, 5) stores 5")
	_check(_inv.get_quantity("scrap_metal") == 5 and _inv.has_item("scrap_metal", 5)
			and not _inv.has_item("scrap_metal", 6), "has_item / get_quantity reflect the stack")
	_check(_inv.get_used_slots() == 7, "a new resource takes one slot")
	_check(_added_log == [["scrap_metal", 5]], "item_added(scrap_metal, 5) emitted", str(_added_log))
	_check(_inv_changed_count == 1, "inventory_changed emitted on add_item", "count=%d" % _inv_changed_count)
	_check(_inv.add_item("scrap_metal", 94) == 94, "add_item(scrap_metal, 94) fills the stack to 99")
	_check(_inv.get_quantity("scrap_metal") == 99, "resource stack is capped at 99")
	_check(_inv.add_item("scrap_metal", 1) == 0, "a full stack rejects more units")
	_check(_inv.get_addable_amount("scrap_metal", 1) == 0, "get_addable_amount reports a full stack")
	_check(_inv.get_used_slots() == 7, "a full stack does not open a second slot")
	_check(_inv.add_item("energy_cell", 2) == 2 and _inv.get_quantity("energy_cell") == 2,
			"the second resource is stored independently")
	_check(_inv.get_used_slots() == 8 and _inv.get_free_slots() == 12, "8 of 20 slots are occupied")
	_check(_inv.get_items_by_category(ItemData.Category.RESOURCE).size() == 2, "two resource entries are listed")

	# Unique items never stack.
	_check(_inv.add_item("pulse_pistol", 1) == 0, "a duplicate unique weapon is rejected")
	_check(_inv.get_quantity("pulse_pistol") == 1, "unique weapon quantity stays 1")

	# Invalid input.
	_check(_inv.add_item("no_such_item", 3) == 0, "unknown ids are rejected")
	_check(_inv.add_item("scrap_metal", 0) == 0 and _inv.add_item("scrap_metal", -3) == 0,
			"non-positive amounts are rejected")
	_check(_inv.remove_item("no_such_item", 1) == false, "removing an unknown item returns false")

	# remove_item.
	_removed_log.clear()
	_inv_changed_count = 0
	_check(_inv.remove_item("scrap_metal", 4) == true, "remove_item(scrap_metal, 4) succeeds")
	_check(_inv.get_quantity("scrap_metal") == 95, "95 scrap remains")
	_check(_removed_log == [["scrap_metal", 4]], "item_removed(scrap_metal, 4) emitted", str(_removed_log))
	_check(_inv_changed_count == 1, "inventory_changed emitted on remove_item")
	_check(_inv.remove_item("scrap_metal", 100) == false and _inv.get_quantity("scrap_metal") == 95,
			"removing more than stored fails and changes nothing")
	_check(_inv.remove_item("scrap_metal", 95) == true and not _inv.has_item("scrap_metal"),
			"removing the whole stack frees the slot")
	_check(_inv.get_used_slots() == 7, "slot count drops back to 7")

	# Weapon selection.
	_check(_inv.set_active_weapon("heavy_hammer") == true and _inv.active_weapon_id == "heavy_hammer",
			"set_active_weapon switches to heavy_hammer")
	_check(_inv.set_active_weapon("scrap_metal") == false and _inv.set_active_weapon("unknown") == false,
			"non-weapons and unknown ids are rejected")
	_inv.set_active_weapon("energy_blade")
	_inv.add_item("heavy_hammer", 1)
	_inv.set_active_weapon("heavy_hammer")
	_inv.remove_item("heavy_hammer", 1)
	_check(_inv.active_weapon_id == "energy_blade", "removing the active weapon falls back to energy_blade")

	# clear() and reset_to_start().
	_inv.clear()
	_check(_inv.get_used_slots() == 0 and _inv.get_free_slots() == 20 and not _inv.is_full(),
			"clear() empties the inventory")
	_check(_inv.get_all_items().is_empty() and _inv.get_active_weapon() == null or _inv.get_quantity("energy_blade") == 0,
			"cleared inventory has no items")
	_inv.reset_to_start()
	_check(_inv.get_used_slots() == STARTING_SLOTS, "reset_to_start() restores the 6-slot starting kit")


# --- 3. Loot table ----------------------------------------------------------

func _test_loot_table() -> void:
	_section("3/8 LootTable: enemy and chest rolls")
	var valid_ids: Array[String] = []
	valid_ids.append_array(LootTable.RESOURCE_IDS)
	valid_ids.append_array(LootTable.MODULE_IDS)

	var enemy_rolls: int = 600
	var module_rolls: int = 0
	var enemy_ok: bool = true
	var enemy_detail: String = ""
	for _i in range(enemy_rolls):
		var loot: Array[Dictionary] = LootTable.roll_enemy_loot()
		if loot.size() < 1 or loot.size() > 3:
			enemy_ok = false
			enemy_detail = "size=%d" % loot.size()
		var resources: int = 0
		var modules: int = 0
		for entry in loot:
			var item_id: String = String(entry.get("id", ""))
			var amount: int = int(entry.get("amount", 0))
			if not valid_ids.has(item_id):
				enemy_ok = false
				enemy_detail = "bad id " + item_id
			elif item_id in LootTable.RESOURCE_IDS:
				resources += 1
				var max_amount: int = 2 if item_id == "energy_cell" else 3
				if amount < 1 or amount > max_amount:
					enemy_ok = false
					enemy_detail = "%s amount %d" % [item_id, amount]
			else:
				modules += 1
				if amount != 1:
					enemy_ok = false
					enemy_detail = "module amount %d" % amount
		if resources < 1 or resources > 2 or modules > 1:
			enemy_ok = false
			enemy_detail = "resources=%d modules=%d" % [resources, modules]
		if modules > 0:
			module_rolls += 1
	_check(enemy_ok, "600 enemy rolls: 1-2 resources + at most one module, valid ids and amounts", enemy_detail)
	var module_rate: float = float(module_rolls) / float(enemy_rolls)
	_check(module_rate > 0.38 and module_rate < 0.62, "enemy module drop rate is about 50%",
			"rate=%.3f" % module_rate)

	var chest_ok: bool = true
	var chest_detail: String = ""
	for _i in range(300):
		var loot: Array[Dictionary] = LootTable.roll_chest_loot(1, 3)
		if loot.size() < 1 or loot.size() > 3:
			chest_ok = false
			chest_detail = "size=%d" % loot.size()
		for entry in loot:
			var item_id: String = String(entry.get("id", ""))
			var amount: int = int(entry.get("amount", 0))
			if not valid_ids.has(item_id):
				chest_ok = false
				chest_detail = "bad id " + item_id
			elif item_id in LootTable.RESOURCE_IDS and (amount < 2 or amount > 5):
				chest_ok = false
				chest_detail = "chest resource amount %d" % amount
			elif item_id in LootTable.MODULE_IDS and amount != 1:
				chest_ok = false
				chest_detail = "chest module amount %d" % amount
	_check(chest_ok, "300 chest rolls: 1-3 valid entries, resources 2-5, modules x1", chest_detail)
	_check(LootTable.roll_chest_loot(1, 1).size() == 1, "roll_chest_loot(1, 1) always returns one item")
	_check(LootTable.roll_chest_loot(3, 3).size() == 3, "roll_chest_loot(3, 3) always returns three items")
	_check(LootTable.roll_chest_loot(5, 9).size() <= 3 and LootTable.roll_chest_loot(5, 9).size() >= 1,
			"out-of-range chest bounds are clamped to 1-3 items")


# --- 4. Chest ---------------------------------------------------------------

func _test_chest() -> void:
	_section("4/8 Chest: 60 px range, one-time loot, lid animation, E-key priority")
	await _spawn_room()
	_check(_chest != null, "room contains one Chest node")
	if _chest == null:
		return
	_check(_chest.get_state() == Chest.State.CLOSED, "the chest starts CLOSED")
	_check(_chest.global_position.distance_to(CHEST_POSITION) < 0.01, "chest is placed at (620, 560)")
	_check(_chest.is_in_group("interactables"), "chest joins the 'interactables' group")
	var prompt := _chest.get_node("Prompt") as Label
	_check(prompt != null and not prompt.visible, "the interaction prompt is hidden while the player is far")
	_check(_loot_drops().is_empty(), "no loot drops exist before opening")

	# Out of range: interact does nothing, open() refuses.
	_player.teleport_to(_chest.global_position + Vector2(0.0, 200.0))
	await _step(3)
	await _send_action("interact")
	_check(_chest.get_state() == Chest.State.CLOSED, "the interact action does nothing beyond 60 px")
	_check(not _chest.open(), "open() returns false when the player is farther than 60 px")
	_check(_loot_drops().is_empty(), "a refused open spawns no loot")

	# In range: prompt appears.
	_player.teleport_to(_chest.global_position + Vector2(45.0, 0.0))
	await _step(3)
	_check(_chest.is_player_in_range(), "is_player_in_range() is true at 45 px")
	_check(prompt.visible, "the '[E] Открыть' prompt is shown in range")
	_check(prompt.text == "[E] Открыть", "prompt text is '[E] Открыть'")

	# Remove the starting modules so every module drop can be stored by the pickup test.
	for item_id in MODULE_ITEM_IDS:
		_inv.remove_item(item_id, 1)

	var opened_log: Array = []
	var at_open: Dictionary = {"drops": -1, "state": -1, "loot": []}
	_chest.opened.connect(func(loot: Array) -> void:
		opened_log.append(loot)
		at_open["drops"] = _loot_drops().size()
		at_open["state"] = _chest.get_state()
		at_open["loot"] = loot.duplicate(true)
	)

	await _send_action("interact")
	_check(_chest.get_state() == Chest.State.OPENED, "the interact action opens the chest in range")
	_check(opened_log.size() == 1, "the opened signal is emitted once", "count=%d" % opened_log.size())
	_check(int(at_open["state"]) == Chest.State.OPENED, "the chest is already OPENED when the signal fires")
	var drop_count: int = int(at_open["drops"])
	_check(drop_count >= 1 and drop_count <= 3, "opening spawns 1-3 loot drops around the chest", "count=%d" % drop_count)
	var loot_ids: Array = []
	var valid_loot: bool = true
	for entry in at_open["loot"]:
		var item_id: String = String(entry.get("id", ""))
		loot_ids.append(item_id)
		if not (item_id in LootTable.RESOURCE_IDS or item_id in LootTable.MODULE_IDS):
			valid_loot = false
	_check(valid_loot, "chest loot entries use known resource / module ids", str(loot_ids))
	_check(not prompt.visible, "the prompt disappears after opening")
	var lid := _chest.get_node("Visual/Lid") as Node2D
	var lock_plate := _chest.get_node("Visual/LockPlate") as ColorRect
	_check(_chest.get_node("Visual/Interior").visible and not lock_plate.visible,
			"the open chest shows its interior and hides the lock")

	# One-time: second interact and second open() give nothing.
	await _send_action("interact")
	_check(not _chest.open(), "open() returns false once the chest is OPENED")
	await _step(2)
	_check(opened_log.size() == 1, "the opened signal is not emitted again")
	_check(_chest.get_state() == Chest.State.OPENED, "the chest stays OPENED")

	# Lid animation reaches the open angle.
	await _step(30)
	_check(absf(lid.rotation - Chest.OPEN_LID_ANGLE) < 0.05, "the lid rotates to the open angle",
			"rotation=%.3f" % lid.rotation)

	# Drops inside 50 px are magnetised and stored.
	await _wait_until(func() -> bool: return _inv.get_used_slots() > 0, 240)
	_check(_inv.get_used_slots() > 0, "at least one chest drop flew to the player and was collected",
			"used=%d" % _inv.get_used_slots())
	await _step(30)

	# E-key priority: physical E triggers both "interact" and "ability_e".
	await _spawn_room()
	_core.equip(1, _module_data("Distortion"))
	_core.set_energy(100.0)
	_ability_log.clear()
	_player.teleport_to(_chest.global_position + Vector2(40.0, 0.0))
	await _step(3)
	# A physical E press sets BOTH actions and delivers an input event: emulate
	# it with a polled "ability_e" press plus an "interact" action event.
	Input.action_press("ability_e")
	var interact_press := InputEventAction.new()
	interact_press.action = "interact"
	interact_press.pressed = true
	Input.parse_input_event(interact_press)
	await _step(1)
	Input.action_release("ability_e")
	var interact_release := InputEventAction.new()
	interact_release.action = "interact"
	interact_release.pressed = false
	Input.parse_input_event(interact_release)
	await _step(2)
	_check(_chest.get_state() == Chest.State.OPENED, "physical E (interact + ability_e) opens the chest")
	_check(_ability_log.is_empty(), "E next to a chest does not cast the slot-1 ability", str(_ability_log.size()))
	_check(_core.get_slot(1) != null and _core.get_slot(1).name == "Distortion", "the Distortion module stays installed")

	var energy_before: float = _core.energy
	_ability_log.clear()
	await _tap_action("ability_e")
	_check(_ability_log.size() == 1 and _ability_log[0].get("id", &"") == &"distortion",
			"'ability_e' alone still activates the slot-1 ability near an opened chest")
	_check(_core.energy < energy_before - 25.0, "the slot-1 ability paid its energy",
			"before=%.2f after=%.2f" % [energy_before, _core.energy])

	# A chest opened by one interact cannot be farmed by repeated presses.
	await _send_action("interact")
	_check(_chest.get_state() == Chest.State.OPENED, "repeated interact keeps the chest OPENED")

	# A fresh chest instance far from the player refuses to open.
	var extra := CHEST_SCENE.instantiate() as Chest
	_room.add_child(extra)
	extra.global_position = _player.global_position + Vector2(400.0, 0.0)
	await _step(2)
	_check(not extra.open() and extra.get_state() == Chest.State.CLOSED, "an extra chest out of range stays CLOSED")
	extra.queue_free()
	await _idle(1)


# --- 5. Enemy loot and loot drops -------------------------------------------

func _test_enemy_loot_and_drops() -> void:
	_section("5/8 Enemy loot drops: spawn, scatter, magnet, pickup, no space")
	await _spawn_room()
	_player.teleport_to(SPAWN_FLOOR)
	await _step(3)
	_enemy.global_position = _player.global_position + Vector2(150.0, 0.0)
	await _step(2)

	_enemy.take_damage(100000, _player.global_position)
	_check(_enemy.is_dead() and _enemy.get_state() == TestEnemy.State.DEATH, "the enemy enters DEATH")
	var drops: Array = _loot_drops()
	_check(drops.size() >= 1 and drops.size() <= 3, "the dying enemy spawned 1-3 drops", "count=%d" % drops.size())
	var resource_drops: int = 0
	var module_drops: int = 0
	var ids_valid: bool = true
	var amounts_valid: bool = true
	var parented_to_room: bool = true
	for drop in drops:
		var item_id: String = String(drop.item_id)
		if item_id in LootTable.RESOURCE_IDS:
			resource_drops += 1
			if int(drop.amount) < 1 or int(drop.amount) > 3:
				amounts_valid = false
		elif item_id in LootTable.MODULE_IDS:
			module_drops += 1
			if int(drop.amount) != 1:
				amounts_valid = false
		else:
			ids_valid = false
		if drop.get_parent() != _room:
			parented_to_room = false
	_check(resource_drops >= 1 and resource_drops <= 2, "the enemy dropped 1-2 resource stacks", "count=%d" % resource_drops)
	_check(module_drops <= 1, "the enemy dropped at most one module", "count=%d" % module_drops)
	_check(ids_valid, "every enemy drop uses a known resource / module id")
	_check(amounts_valid, "enemy drop amounts are in range")
	_check(parented_to_room, "drops are parented to the room, not to the corpse")

	# Drops scatter: they move away from the death spot during the first ticks.
	var scatter_ok: bool = true
	for drop in drops:
		if (drop as LootDrop).velocity.length() < 50.0:
			scatter_ok = false
	_check(scatter_ok, "fresh drops receive a scatter velocity")

	# The corpse frees itself after death_duration; drops survive.
	await _step(75)
	_check(not is_instance_valid(_enemy), "the enemy corpse freed itself after the death animation")
	_check(_loot_drops().size() == drops.size(), "drops outlive the enemy corpse",
			"before=%d after=%d" % [drops.size(), _loot_drops().size()])

	# Pick the first resource drop up by approaching it.
	var target: LootDrop = null
	for drop in drops:
		if is_instance_valid(drop) and String(drop.item_id) in LootTable.RESOURCE_IDS:
			target = drop
			break
	_check(target != null, "a resource drop is available for the pickup test")
	if target != null:
		var item_id: String = String(target.item_id)
		var amount: int = int(target.amount)
		var before: int = _inv.get_quantity(item_id)
		_player.teleport_to(target.global_position + Vector2(40.0, 0.0))
		# The lambda captures a WeakRef, so it stays safe when the drop frees itself.
		var target_ref: WeakRef = weakref(target)
		var ticks: int = await _wait_until(
				func() -> bool: return target_ref.get_ref() == null, 150)
		await _idle(1)
		_check(ticks > 0, "walking next to a drop magnetises and collects it", "ticks=%d" % ticks)
		_check(not is_instance_valid(target), "the collected drop removes itself from the room")
		_check(_inv.get_quantity(item_id) >= before + amount,
				"the collected drop added %s ×%d to the inventory" % [item_id, amount],
				"before=%d after=%d" % [before, _inv.get_quantity(item_id)])
		_check(_inv.has_item(item_id), "the picked resource is listed in the inventory")
	await _step(60)

	# Magnet radius: outside 50 px the drop stays, inside it is collected.
	var inv_before: int = _inv.get_quantity("scrap_metal")
	var probe := LOOT_SCENE.instantiate() as LootDrop
	probe.setup("scrap_metal", 3)
	_room.add_child(probe)
	probe.global_position = _player.global_position + Vector2(90.0, 0.0)
	probe.velocity = Vector2.ZERO
	await _step(40)
	_check(is_instance_valid(probe) and probe.velocity.length() < 1.0,
			"a drop 90 px away is outside the 50 px magnet radius and stays put")
	if is_instance_valid(probe):
		probe.global_position = _player.global_position + Vector2(45.0, 0.0)
		probe.velocity = Vector2.ZERO
		var probe_ticks: int = await _wait_until(
				func() -> bool: return _inv.get_quantity("scrap_metal") == inv_before + 3, 90)
		await _idle(1)
		_check(probe_ticks > 0, "a drop 45 px away is inside the magnet radius and flies to the player")
		_check(not is_instance_valid(probe), "the collected probe drop removes itself from the room")
		_check(_inv.get_quantity("scrap_metal") == inv_before + 3,
				"the magnetised probe added 3 scrap", "before=%d after=%d" % [inv_before, _inv.get_quantity("scrap_metal")])

	# A full stack is not magnetised and stays on the floor.
	_inv.add_item("scrap_metal", 200)
	_check(_inv.get_quantity("scrap_metal") == 99, "scrap stack is full at 99")
	var full_drop := LOOT_SCENE.instantiate() as LootDrop
	full_drop.setup("scrap_metal", 2)
	_room.add_child(full_drop)
	full_drop.global_position = _player.global_position + Vector2(30.0, 0.0)
	full_drop.velocity = Vector2.ZERO
	await _step(60)
	_check(is_instance_valid(full_drop), "a drop that does not fit stays on the floor")
	_check(is_instance_valid(full_drop) and full_drop.velocity.length() < 1.0, "an uncollectable drop is not magnetised")
	_check(_inv.get_quantity("scrap_metal") == 99, "the full scrap stack is unchanged")
	if is_instance_valid(full_drop):
		full_drop.queue_free()

	# Partial pickup: 97 stored + a drop of 3 -> 2 stored, 1 stays.
	_inv.remove_item("scrap_metal", 2)
	_check(_inv.get_quantity("scrap_metal") == 97, "scrap stack reset to 97 for the partial pickup test")
	var partial := LOOT_SCENE.instantiate() as LootDrop
	partial.setup("scrap_metal", 3)
	_room.add_child(partial)
	partial.global_position = _player.global_position + Vector2(30.0, 0.0)
	partial.velocity = Vector2.ZERO
	await _step(30)
	_check(_inv.get_quantity("scrap_metal") == 99, "a partial pickup fills the stack up to 99")
	_check(is_instance_valid(partial) and int(partial.amount) == 1, "the remainder (1 scrap) stays on the floor")
	if is_instance_valid(partial):
		partial.queue_free()
	await _idle(1)


# --- 6. Weapons -------------------------------------------------------------

func _test_weapons() -> void:
	_section("6/8 Weapons: LMB damage, attack speed, reach, radius, slash colour")
	await _spawn_room()
	_check(_player.current_weapon != null and _player.current_weapon.get_id() == "energy_blade",
			"the player starts with the energy_blade")
	_check(_player.get_weapon_damage() == 10 and _player.get_next_attack_damage() == 10,
			"blade damage is 10")
	_check(_approx(_player.get_weapon_cooldown(), 0.35, 0.001), "blade cooldown is 0.35 s")
	var hitbox := _player.get_node("Hitbox") as Area2D
	var hit_shape := hitbox.get_node("CollisionShape2D") as CollisionShape2D
	var circle := hit_shape.shape as CircleShape2D
	_check(hitbox.position.is_equal_approx(Vector2(36.0, 0.0)) and _approx(circle.radius, 26.0, 0.01),
			"blade hitbox sits at 36 px with radius 26 px")

	var pistol := ItemDatabase.get_item("pulse_pistol") as WeaponData
	var hammer := ItemDatabase.get_item("heavy_hammer") as WeaponData
	_weapon_log.clear()
	_check(_player.equip_weapon(pistol), "equip_weapon(pulse_pistol) succeeds")
	_check(_player.current_weapon == pistol, "current_weapon is the pulse pistol")
	_check(_inv.active_weapon_id == "pulse_pistol", "the inventory remembers the pulse pistol as active")
	_check(_weapon_log.size() == 1 and _weapon_log[0] == pistol, "weapon_changed(pulse_pistol) is emitted")
	_check(_player.get_weapon_damage() == 7 and _player.get_next_attack_damage() == 7, "pistol damage is 7")
	_check(_approx(_player.get_weapon_cooldown(), 0.2, 0.001), "pistol cooldown is 0.2 s (5 attacks/s)")
	_check(hitbox.position.is_equal_approx(Vector2(200.0, 0.0)) and _approx(circle.radius, 14.0, 0.01),
			"pistol hitbox moves to 200 px with radius 14 px")
	var edge := _player.get_node("Visual/Slash/Edge") as ColorRect
	var expected_edge: Color = pistol.effect_color.lightened(0.55)
	expected_edge.a = 0.9
	_check(edge.color.is_equal_approx(expected_edge), "the slash edge takes the pistol effect colour", str(edge.color))
	_check(edge.offset_left > 200.0, "the slash visual stretches to the pistol reach", "left=%.1f" % edge.offset_left)

	# Real LMB attack with the pistol: 7 damage at ~200 px.
	_player.teleport_to(SPAWN_FLOOR)
	await _step(4)
	var aim: Vector2 = _player.get_global_mouse_position() - _player.global_position
	if aim.length() <= 1.0:
		aim = Vector2.RIGHT
	_enemy.global_position = _player.global_position + aim.normalized() * 200.0
	await _step(1)
	await _aim_at(_enemy.global_position)
	await _tap_action("attack")
	var hit_ticks: int = await _wait_until(func() -> bool: return _enemy.health < 50, 12)
	_check(hit_ticks > 0, "the pistol swing connects with an enemy 200 px away", "ticks=%d" % hit_ticks)
	_check(_enemy.health == 43, "the pistol swing deals 7 damage (50 -> 43)", "hp=%d" % _enemy.health)

	# Move away from the chasing enemy before testing the hammer.
	_player.teleport_to(SPAWN_FLOOR + Vector2(-500.0, 200.0))
	await _step(4)

	_weapon_log.clear()
	_check(_player.equip_weapon(hammer), "equip_weapon(heavy_hammer) succeeds")
	_check(_player.get_weapon_damage() == 24 and _inv.active_weapon_id == "heavy_hammer", "hammer damage is 24")
	_check(_approx(_player.get_weapon_cooldown(), 1.0 / 1.2, 0.001), "hammer cooldown is 1 / 1.2 s")
	_check(hitbox.position.is_equal_approx(Vector2(44.0, 0.0)) and _approx(circle.radius, 38.0, 0.01),
			"hammer hitbox sits at 44 px with radius 38 px")
	_check(_weapon_log.size() == 1 and _weapon_log[0] == hammer, "weapon_changed(heavy_hammer) is emitted")

	# Overload scales the weapon's own damage: 24 * 1.5 = 36.
	_core.equip(2, _module_data("Overload"))
	_core.set_energy(100.0)
	await _step(3)
	await _tap_action("ability_r")
	_check(_player.is_overload_charged(), "Overload charges the next attack")
	_check(_player.get_next_attack_damage() == 36, "overloaded hammer attack is 36 (24 + 50%)",
			"damage=%d" % _player.get_next_attack_damage())

	# Switching the weapon back restores the blade profile.
	_player.equip_weapon(ItemDatabase.get_item("energy_blade") as WeaponData)
	_check(_player.get_weapon_damage() == 10 and hitbox.position.is_equal_approx(Vector2(36.0, 0.0))
			and _approx(circle.radius, 26.0, 0.01), "switching back to the blade restores its profile")
	_check(_approx(_player.get_weapon_cooldown(), 0.35, 0.001), "blade cooldown is restored")


# --- 7. Inventory UI --------------------------------------------------------

func _test_inventory_ui() -> void:
	_section("7/8 Inventory UI: I / Tab, pause, slots, rarity frames, click actions")
	await _spawn_room()
	_check(_ui != null, "room contains the InventoryUI CanvasLayer")
	if _ui == null:
		return
	_check(_ui.process_mode == Node.PROCESS_MODE_ALWAYS, "InventoryUI keeps processing while paused")
	_check(_ui.is_in_group("pause_menus"), "InventoryUI joins the 'pause_menus' group")
	var root_control := _ui.get_node("Root") as Control
	_check(not _ui.call("is_open") and not root_control.visible, "the inventory is closed at start")
	_check(not paused, "the tree is not paused at start")

	# Input map.
	for action in ["toggle_inventory", "interact", "toggle_core_ui"]:
		_check(InputMap.has_action(action), "InputMap has action '%s'" % action)
	var inventory_keys: Array = []
	if InputMap.has_action("toggle_inventory"):
		for event in InputMap.action_get_events("toggle_inventory"):
			if event is InputEventKey:
				inventory_keys.append((event as InputEventKey).physical_keycode)
	_check(inventory_keys.has(KEY_I) and inventory_keys.has(KEY_TAB), "'toggle_inventory' is bound to I and Tab")
	var interact_keys: Array = []
	if InputMap.has_action("interact"):
		for event in InputMap.action_get_events("interact"):
			if event is InputEventKey:
				interact_keys.append((event as InputEventKey).physical_keycode)
	_check(interact_keys.has(KEY_E) and interact_keys.has(KEY_F), "'interact' is bound to E (and F)")
	var core_keys: Array = []
	for event in InputMap.action_get_events("toggle_core_ui"):
		if event is InputEventKey:
			core_keys.append((event as InputEventKey).physical_keycode)
	_check(core_keys.has(KEY_C) and not core_keys.has(KEY_I), "the core menu stays on C only")

	# Open through the real action event.
	await _send_action("toggle_inventory")
	_check(_ui.call("is_open"), "the toggle_inventory action opens the inventory")
	_check(paused, "opening the inventory pauses the SceneTree")
	_check(root_control.visible, "the inventory root becomes visible")
	var capacity_label := _ui.get_node("Root/Panel/Margin/Layout/Header/CapacityLabel") as Label
	_check(capacity_label.text == "СЛОТЫ 6 / 20", "capacity label shows 6 / 20", capacity_label.text)
	var grid := _ui.get_node("Root/Panel/Margin/Layout/Grid") as GridContainer
	_check(grid != null and grid.columns == 5, "the slot grid is a GridContainer with 5 columns")
	_check(grid != null and grid.get_child_count() == 20, "the grid shows 20 slots",
			"count=%d" % (grid.get_child_count() if grid != null else -1))
	_check(int(_ui.call("get_slot_count")) == 20, "get_slot_count() is 20")
	_check(String(_ui.call("get_slot_entry", 0).get("id", "")) == "energy_blade", "slot 0 holds energy_blade")
	_check(String(_ui.call("get_slot_entry", 3).get("id", "")) == "module_pulse"
			and String(_ui.call("get_slot_entry", 4).get("id", "")) == "module_distortion"
			and String(_ui.call("get_slot_entry", 5).get("id", "")) == "module_overload",
			"slots 3-5 hold the three module items")
	_check(String(_ui.call("get_slot_entry", 6).get("id", "")) == "", "slot 6 is empty")
	_check(String(_ui.call("get_slot_entry", 19).get("id", "")) == "", "slot 19 is empty")

	# Rarity frame colours.
	var common_color: Color = ItemData.RARITY_COLORS[ItemData.Rarity.COMMON]
	var uncommon_color: Color = ItemData.RARITY_COLORS[ItemData.Rarity.UNCOMMON]
	var rare_color: Color = ItemData.RARITY_COLORS[ItemData.Rarity.RARE]
	var epic_color: Color = ItemData.RARITY_COLORS[ItemData.Rarity.EPIC]
	var active_color := Color("ffe2a8")
	var blade_style := _slot_style(0)
	var pistol_style := _slot_style(1)
	var hammer_style := _slot_style(2)
	var pulse_style := _slot_style(3)
	var distortion_style := _slot_style(4)
	var overload_style := _slot_style(5)
	_check(blade_style != null and blade_style.border_color.is_equal_approx(active_color),
			"the active weapon slot has the bright gold frame", str(blade_style.border_color) if blade_style != null else "")
	_check(pistol_style != null and pistol_style.border_color.is_equal_approx(uncommon_color),
			"pulse_pistol slot has the Uncommon (green) frame", str(pistol_style.border_color) if pistol_style != null else "")
	_check(hammer_style != null and hammer_style.border_color.is_equal_approx(epic_color),
			"heavy_hammer slot has the Epic (purple) frame", str(hammer_style.border_color) if hammer_style != null else "")
	_check(pulse_style != null and pulse_style.border_color.is_equal_approx(common_color),
			"module_pulse slot has the Common (grey) frame", str(pulse_style.border_color) if pulse_style != null else "")
	_check(distortion_style != null and distortion_style.border_color.is_equal_approx(rare_color),
			"module_distortion slot has the Rare (blue) frame", str(distortion_style.border_color) if distortion_style != null else "")
	_check(overload_style != null and overload_style.border_color.is_equal_approx(epic_color),
			"module_overload slot has the Epic (purple) frame", str(overload_style.border_color) if overload_style != null else "")

	# Click weapon -> active weapon changes for the player.
	_ui.call("activate_slot", 1)
	await _idle(1)
	_check(_inv.active_weapon_id == "pulse_pistol", "clicking the pistol slot selects it in the inventory")
	_check(_player.current_weapon != null and _player.current_weapon.get_id() == "pulse_pistol",
			"clicking the pistol slot equips it in the player controller")
	_check(_player.get_next_attack_damage() == 7, "the player's LMB damage is now 7")
	_check(String(_ui.call("get_status_text")).contains("Активное оружие"), "the status line reports the active weapon",
			String(_ui.call("get_status_text")))
	var new_blade_style := _slot_style(0)
	var new_pistol_style := _slot_style(1)
	_check(new_pistol_style != null and new_pistol_style.border_color.is_equal_approx(active_color)
			and new_pistol_style.border_width_left == 3, "the pistol slot now has the gold frame")
	_check(new_blade_style != null and new_blade_style.border_color.is_equal_approx(common_color)
			and new_blade_style.border_width_left == 2, "the blade slot falls back to its Common grey frame")

	# Click modules -> first free core slots.
	var pulse_index: int = _slot_index_of("module_pulse")
	_ui.call("activate_slot", pulse_index)
	await _idle(1)
	_check(_core.get_slot(0) != null and _core.get_slot(0).name == "Pulse",
			"clicking the Pulse module installs it into the first free slot (Q)")
	_check(String(_ui.call("get_status_text")).contains("установлен в слот Q"), "status reports the installed slot Q",
			String(_ui.call("get_status_text")))
	_ui.call("activate_slot", _slot_index_of("module_pulse"))
	await _idle(1)
	_check(String(_ui.call("get_status_text")).contains("уже установлен"), "clicking an installed module reports it",
			String(_ui.call("get_status_text")))
	_ui.call("activate_slot", _slot_index_of("module_distortion"))
	await _idle(1)
	_ui.call("activate_slot", _slot_index_of("module_overload"))
	await _idle(1)
	_check(_core.get_slot(1) != null and _core.get_slot(1).name == "Distortion"
			and _core.get_slot(2) != null and _core.get_slot(2).name == "Overload",
			"the next clicks fill E and R in order")

	# Core full: "Нет свободных слотов".
	_check(_core.get_active_modules().size() == 3, "all three core slots are occupied")
	_ui.call("activate_slot", _slot_index_of("module_pulse"))
	_check(String(_ui.call("get_status_text")) == "Нет свободных слотов", "a full core shows «Нет свободных слотов»",
			String(_ui.call("get_status_text")))

	# Free Q -> the module installs again into the first free slot.
	_core.remove_module(0)
	await _idle(1)
	_ui.call("activate_slot", _slot_index_of("module_pulse"))
	await _idle(1)
	_check(_core.get_slot(0) != null and _core.get_slot(0).name == "Pulse",
			"after freeing Q, clicking Pulse installs it there again")

	# Inventory changes refresh the grid while open.
	_inv.add_item("scrap_metal", 12)
	await _idle(1)
	_check(_inv.get_used_slots() == 7, "scrap_metal ×12 added while the UI is open")
	_check(capacity_label.text == "СЛОТЫ 7 / 20", "capacity label refreshes to 7 / 20", capacity_label.text)
	var scrap_index: int = _slot_index_of("scrap_metal")
	_check(scrap_index >= 0 and int(_ui.call("get_slot_entry", scrap_index).get("quantity", 0)) == 12,
			"the grid lists scrap_metal ×12", "index=%d" % scrap_index)
	_ui.call("activate_slot", scrap_index)
	_check(String(_ui.call("get_status_text")).contains("Ресурс") and String(_ui.call("get_status_text")).contains("×12"),
			"clicking a resource shows its description and quantity", String(_ui.call("get_status_text")))
	_ui.call("activate_slot", 19)
	_check(paused and _ui.call("is_open"), "clicking an empty slot changes nothing")
	_check(_loot_drops().is_empty(), "no loot drops were created by UI clicks")

	# Pause freezes energy.
	_core.set_energy(50.0)
	var energy_paused: float = _core.energy
	for _i in range(10):
		await process_frame
	_check(_core.energy == energy_paused, "energy does not regenerate while the inventory pauses the game")

	# Close with the toggle action.
	await _send_action("toggle_inventory")
	_check(not _ui.call("is_open") and not root_control.visible, "the toggle action closes the inventory")
	_check(not paused, "closing the inventory unpauses the game")

	# Open with Tab-like action, close with Esc.
	await _send_action("toggle_inventory")
	_check(_ui.call("is_open") and paused, "the inventory opens again")
	await _send_action("ui_cancel")
	_check(not _ui.call("is_open") and not paused, "Esc closes the inventory and unpauses")

	# Modal exclusivity with the core menu.
	await _send_action("toggle_inventory")
	_check(_ui.call("is_open") and not _core_ui.call("is_open"), "only the inventory is open")
	await _send_action("toggle_core_ui")
	_check(_core_ui.call("is_open") and not _ui.call("is_open"), "opening the core menu closes the inventory")
	_check(paused, "the game stays paused after switching menus")
	await _send_action("toggle_inventory")
	_check(_ui.call("is_open") and not _core_ui.call("is_open"), "opening the inventory closes the core menu")
	_check(paused, "the game stays paused after switching back")
	await _send_action("toggle_inventory")
	_check(not paused and not _ui.call("is_open") and not _core_ui.call("is_open"),
			"closing the inventory leaves both menus closed and the game running")


# --- 8. Room wiring ---------------------------------------------------------

func _test_room_wiring() -> void:
	_section("8/8 Room wiring: HUD hint, chest, inventory UI, starting state")
	await _spawn_room()
	var hint := _room.get_node_or_null("HUD/ControlsHint") as Label
	_check(hint != null and hint.text.contains("инвентарь") and hint.text.contains("взаимодействие"),
			"HUD hint mentions the inventory and interaction")
	_check(hint != null and hint.text.contains("C — ядро"), "HUD hint still mentions the core menu on C")
	var chests: int = 0
	for child in _room.get_children():
		if child is Chest:
			chests += 1
	_check(chests == 1, "test room contains exactly one Chest", "found %d" % chests)
	_check(_ui != null and _core_ui != null, "test room contains both the InventoryUI and the CoreUI")
	_check(_inv.get_used_slots() == STARTING_SLOTS and _inv.active_weapon_id == "energy_blade",
			"a fresh room starts with the 6-slot kit and the blade")
	_check(_player.current_weapon != null and _player.current_weapon.get_id() == "energy_blade",
			"the fresh player holds the energy_blade")
	_check(_enemy != null and not _enemy.is_dead(), "the test enemy is alive at room start")
	# The chest stays closed while the player spawns at the room center.
	await _step(30)
	_check(_chest != null and _chest.get_state() == Chest.State.CLOSED, "the chest stays CLOSED at room start")
	_check(_loot_drops().is_empty(), "no loot lies on the floor at room start")
