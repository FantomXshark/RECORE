class_name LootTable
extends RefCounted
## RE:CORE / Part 4: loot rolls for defeated enemies and opened chests.
##
## Every roll returns an Array[Dictionary] of { "id": String, "amount": int }.
## The caller turns each entry into a loot_drop.tscn instance.
##
## Enemy (1-2 resources + 50% chance of one module):
##   - 1-2 resource stacks: scrap_metal (1-3) or energy_cell (1-2), randomly;
##   - with ENEMY_MODULE_CHANCE = 0.5 one module: Pulse, Distortion or Overload.
##
## Chest (1-3 items, default):
##   - each item is a resource stack (2-5) with CHEST_RESOURCE_CHANCE, otherwise
##     a random module. At least one item and at most max_items are returned.
##
## All rolls use the global RNG (randi_range / randf), so the standard Godot
## randomisation applies. Tests can call the functions repeatedly.

## Resource item ids dropped by enemies and found in chests.
const RESOURCE_IDS: Array[String] = ["scrap_metal", "energy_cell"]
## Module item ids (Pulse, Distortion, Overload).
const MODULE_IDS: Array[String] = ["module_pulse", "module_distortion", "module_overload"]

## Amount ranges for resource stacks from enemies.
const ENEMY_SCRAP_MIN: int = 1
const ENEMY_SCRAP_MAX: int = 3
const ENEMY_CELL_MIN: int = 1
const ENEMY_CELL_MAX: int = 2
## Minimum and maximum number of resource drops from one enemy.
const ENEMY_RESOURCE_DROPS_MIN: int = 1
const ENEMY_RESOURCE_DROPS_MAX: int = 2
## Chance that a defeated enemy also drops one module.
const ENEMY_MODULE_CHANCE: float = 0.5

## Amount range for resource stacks found in a chest.
const CHEST_RESOURCE_MIN: int = 2
const CHEST_RESOURCE_MAX: int = 5
## Chance that one chest item is a resource (otherwise it is a module).
const CHEST_RESOURCE_CHANCE: float = 0.55
## Default number of items in a chest.
const CHEST_ITEMS_MIN: int = 1
const CHEST_ITEMS_MAX: int = 3


## Loot of one defeated enemy: 1-2 resource stacks and, with 50% chance, a module.
static func roll_enemy_loot() -> Array[Dictionary]:
	var loot: Array[Dictionary] = []
	var resource_drops: int = randi_range(ENEMY_RESOURCE_DROPS_MIN, ENEMY_RESOURCE_DROPS_MAX)
	for _i in range(resource_drops):
		loot.append(_roll_resource(ENEMY_SCRAP_MIN, ENEMY_SCRAP_MAX, ENEMY_CELL_MIN, ENEMY_CELL_MAX))
	if randf() < ENEMY_MODULE_CHANCE:
		loot.append({"id": _random_module_id(), "amount": 1})
	return loot


## Loot of one chest: between `min_items` and `max_items` (clamped to 1-3)
## random entries, resources or modules.
static func roll_chest_loot(min_items: int = CHEST_ITEMS_MIN, max_items: int = CHEST_ITEMS_MAX) -> Array[Dictionary]:
	var low: int = clampi(min_items, 1, CHEST_ITEMS_MAX)
	var high: int = clampi(max_items, low, CHEST_ITEMS_MAX)
	var count: int = randi_range(low, high)
	var loot: Array[Dictionary] = []
	for _i in range(count):
		if randf() < CHEST_RESOURCE_CHANCE:
			loot.append(_roll_resource(CHEST_RESOURCE_MIN, CHEST_RESOURCE_MAX, CHEST_RESOURCE_MIN, CHEST_RESOURCE_MAX))
		else:
			loot.append({"id": _random_module_id(), "amount": 1})
	return loot


## One resource stack: a random resource id with a random amount in range.
static func _roll_resource(scrap_min: int, scrap_max: int, cell_min: int, cell_max: int) -> Dictionary:
	if randi_range(0, 1) == 0:
		return {"id": "scrap_metal", "amount": randi_range(scrap_min, scrap_max)}
	return {"id": "energy_cell", "amount": randi_range(cell_min, cell_max)}


static func _random_module_id() -> String:
	return MODULE_IDS[randi_range(0, MODULE_IDS.size() - 1)]
