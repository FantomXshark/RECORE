extends Node
## RE:CORE / Part 4: player inventory singleton (autoload "Inventory").
##
## Registered in project.godot as Inventory="*res://scripts/inventory/inventory_system.gd"
## (no class_name on purpose: the autoload is the only way to reach it).
##
## Stores { item_id: quantity } in insertion order. One entry = one slot:
##   - resources are stackable and occupy one slot per resource id (up to 99);
##   - modules and weapons are unique: one slot per item id, quantity 1.
## [constant MAX_SLOTS] limits the number of distinct item ids (20).
##
## The singleton owns the list of owned items and the id of the active weapon.
## [CoreSystem] keeps its own slot state; the inventory only stores the
## ModuleData reference of a module item and hands it to Core.add_module() when
## the player equips it.
##
## Signals fire after every change so UI layers can re-render:
##   [signal inventory_changed]      - any add / remove / clear;
##   [signal item_added]             - add_item actually stored something;
##   [signal item_removed]           - remove_item took something;
##   [signal active_weapon_changed]  - set_active_weapon switched the weapon.
##
## The state lives outside the current scene and survives a reload after death.
## Call [method reset_to_start] to restore the starting kit.

signal inventory_changed
signal item_added(item_id: String, amount: int)
signal item_removed(item_id: String, amount: int)
signal active_weapon_changed(item_id: String)

## Maximum number of occupied slots (distinct item ids).
const MAX_SLOTS: int = 20
## Default stack limit for stackable items.
const DEFAULT_STACK_LIMIT: int = 99
## Weapon equipped when no other choice was made.
const DEFAULT_WEAPON_ID: String = "energy_blade"

## Starting kit: the three base weapons (the blade is active) and the three
## base core modules, so every Part 3 and Part 4 flow works from a fresh start.
const STARTING_ITEMS: Array[Dictionary] = [
	{"id": "energy_blade", "amount": 1},
	{"id": "pulse_pistol", "amount": 1},
	{"id": "heavy_hammer", "amount": 1},
	{"id": "module_pulse", "amount": 1},
	{"id": "module_distortion", "amount": 1},
	{"id": "module_overload", "amount": 1},
]


## item_id -> quantity. Only ids with quantity > 0 are stored.
var items: Dictionary = {}
## Id of the weapon selected in the inventory (see [method get_active_weapon]).
var active_weapon_id: String = DEFAULT_WEAPON_ID


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	reset_to_start()


## Empties the inventory and restores the starting kit.
func reset_to_start() -> void:
	items.clear()
	active_weapon_id = DEFAULT_WEAPON_ID
	for entry in STARTING_ITEMS:
		_add_silent(String(entry["id"]), int(entry["amount"]))
	active_weapon_changed.emit(active_weapon_id)
	inventory_changed.emit()


## Removes every item and resets the active weapon to the default id.
func clear() -> void:
	items.clear()
	active_weapon_id = DEFAULT_WEAPON_ID
	active_weapon_changed.emit(active_weapon_id)
	inventory_changed.emit()


# --- Queries ----------------------------------------------------------------

## Item resource for `item_id` (null when the id is unknown).
func get_item_data(item_id: String) -> ItemData:
	return ItemDatabase.get_item(item_id)


## Stored quantity of `item_id` (0 when the item is not owned).
func get_quantity(item_id: String) -> int:
	return int(items.get(item_id, 0))


## True when at least `amount` of `item_id` is stored.
func has_item(item_id: String, amount: int = 1) -> bool:
	if amount <= 0:
		return true
	return get_quantity(item_id) >= amount


## Number of occupied slots.
func get_used_slots() -> int:
	return items.size()


## Number of still free slots.
func get_free_slots() -> int:
	return maxi(MAX_SLOTS - items.size(), 0)


func is_full() -> bool:
	return items.size() >= MAX_SLOTS


## How many units of `item_id` [method add_item] would accept right now
## (0 for unknown ids, for full stacks or when the inventory is full).
func get_addable_amount(item_id: String, amount: int = 1) -> int:
	if amount <= 0:
		return 0
	var item: ItemData = get_item_data(item_id)
	if item == null:
		return 0
	var limit: int = item.get_stack_limit()
	var current: int = get_quantity(item_id)
	if current > 0:
		return clampi(limit - current, 0, amount)
	if is_full():
		return 0
	return mini(limit, amount)


## Owned items of one [enum ItemData.Category], in catalog order. Every entry
## is a dictionary: { id, quantity, item } (item is the ItemData resource).
func get_items_by_category(category: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in ItemDatabase.get_all():
		if int(item.category) != category:
			continue
		var quantity: int = get_quantity(item.get_id())
		if quantity <= 0:
			continue
		result.append({"id": item.get_id(), "quantity": quantity, "item": item})
	return result


## Owned items of every category, in catalog order. Same entry format as
## [method get_items_by_category].
func get_all_items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in ItemDatabase.get_all():
		var quantity: int = get_quantity(item.get_id())
		if quantity <= 0:
			continue
		result.append({"id": item.get_id(), "quantity": quantity, "item": item})
	return result


## Active weapon resource, or null when the active id is not a weapon.
func get_active_weapon() -> WeaponData:
	var item: ItemData = get_item_data(active_weapon_id)
	if item == null:
		return null
	return item.as_weapon()


# --- Mutations --------------------------------------------------------------

## Stores up to `amount` units of `item_id`. Returns how many units were
## actually stored (0 when the item is unknown, the stack is full or the
## inventory has no free slot). Emits [signal item_added] and
## [signal inventory_changed] when something was stored.
func add_item(item_id: String, amount: int = 1) -> int:
	if amount <= 0:
		return 0
	var accepted: int = get_addable_amount(item_id, amount)
	if accepted <= 0:
		return 0
	items[item_id] = get_quantity(item_id) + accepted
	item_added.emit(item_id, accepted)
	inventory_changed.emit()
	return accepted


## Removes `amount` units of `item_id`. Returns false (and changes nothing)
## when fewer than `amount` are stored. Emits [signal item_removed] and
## [signal inventory_changed] on success. Removing the active weapon falls
## back to [constant DEFAULT_WEAPON_ID] when it is still owned.
func remove_item(item_id: String, amount: int = 1) -> bool:
	if amount <= 0 or not has_item(item_id, amount):
		return false
	var left: int = get_quantity(item_id) - amount
	if left > 0:
		items[item_id] = left
	else:
		items.erase(item_id)
	item_removed.emit(item_id, amount)
	if item_id == active_weapon_id and left <= 0:
		active_weapon_id = DEFAULT_WEAPON_ID
		active_weapon_changed.emit(active_weapon_id)
	inventory_changed.emit()
	return true


## Selects an owned weapon as the active one. Returns false when the item is
## not owned or is not a weapon.
func set_active_weapon(item_id: String) -> bool:
	if item_id == active_weapon_id and get_item_data(item_id) != null:
		return true
	if not has_item(item_id, 1):
		return false
	var item: ItemData = get_item_data(item_id)
	if item == null or item.as_weapon() == null:
		return false
	active_weapon_id = item_id
	active_weapon_changed.emit(active_weapon_id)
	return true


# --- Part 7: persistence ------------------------------------------------------

## JSON-compatible snapshot of the inventory: items are stored by item id.
func export_state() -> Dictionary:
	return {
		"items": items.duplicate(true),
		"active_weapon_id": active_weapon_id,
	}


## Restores the inventory from [method export_state] / save data. Unknown item
## ids and non-positive amounts are skipped; stack and slot limits are enforced
## by the normal add rules. Emits [signal active_weapon_changed] and
## [signal inventory_changed]. Returns false when `state` is not a dictionary.
func import_state(state: Dictionary) -> bool:
	var incoming = state.get("items", {})
	if typeof(incoming) != TYPE_DICTIONARY:
		return false
	items.clear()
	for key in incoming:
		var item_id: String = String(key)
		var quantity: int = int(incoming[key])
		if quantity <= 0 or get_item_data(item_id) == null:
			continue
		_add_silent(item_id, quantity)
	var weapon_id: String = String(state.get("active_weapon_id", DEFAULT_WEAPON_ID))
	var weapon_item: ItemData = get_item_data(weapon_id)
	if weapon_item == null or weapon_item.as_weapon() == null or not has_item(weapon_id, 1):
		weapon_id = DEFAULT_WEAPON_ID
	active_weapon_id = weapon_id
	active_weapon_changed.emit(active_weapon_id)
	inventory_changed.emit()
	return true


## Adds without emitting signals (used while building the starting kit).
func _add_silent(item_id: String, amount: int) -> void:
	var accepted: int = get_addable_amount(item_id, amount)
	if accepted <= 0:
		return
	items[item_id] = get_quantity(item_id) + accepted
