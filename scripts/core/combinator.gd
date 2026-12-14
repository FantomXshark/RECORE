class_name Combinator
extends RefCounted
## RE:CORE System / Part 3: recipe table and ability resolution.
##
## The combinator is stateless: it never stores modules, energy or cooldowns.
## [CoreSystem] calls its static functions with the current slot contents and
## receives plain ability dictionaries that the player executes.
##
## Data flow:
##   module names / ModuleData -> [method check_combinations] -> combo ids
##   slot contents + key       -> [method get_ability_for_slot] -> ability dict
##
## Ability dictionary keys used by the player:
##   id (StringName), title (String), kind (StringName), cost (int), slot (int),
##   combo (bool), description (String), radius, damage, slow_radius,
##   slow_duration, slow_factor, multiplier.
##
## Key bindings: slot 0 = Q, slot 1 = E, slot 2 = R. A recognized combination
## always overrides slot 0 (Q); base modules keep working on their own slots.

## Primary ability key that combinations override (0 -> Q).
const COMBO_SLOT_INDEX: int = 0

## Recipe table: a set of module names -> combination id.
## Both orders of a pair are equivalent ("Pulse"+"Distortion" == "Distortion"+"Pulse").
const RECIPES: Dictionary = {
	["Pulse", "Distortion"]: "TimeRift",
	["Pulse", "Overload"]: "ExplosivePulse",
}

## Module identifier -> base ability id.
const MODULE_ABILITIES: Dictionary = {
	"Pulse": &"impulse",
	"Distortion": &"distortion",
	"Overload": &"overload",
	# Part 6: boss-exclusive epic module.
	"RuinGuardian": &"ruin_guardian",
}

## Catalog used for recipes (titles and energy costs). Costs of combinations
## are the sum of the energy_cost values of their recipe modules.
const MODULE_RESOURCES: Dictionary = {
	"Pulse": preload("res://resources/core/modules/pulse.tres"),
	"Distortion": preload("res://resources/core/modules/distortion.tres"),
	"Overload": preload("res://resources/core/modules/overload.tres"),
	"RuinGuardian": preload("res://resources/core/modules/ruin_guardian.tres"),
}

## Base abilities. The energy cost is not stored here: it comes from the
## equipped module ([member ModuleData.energy_cost]).
const BASE_ABILITIES: Dictionary = {
	&"impulse": {
		"title": "Импульс",
		"kind": &"impulse",
		"description": "Волна урона вокруг игрока: 15 урона врагам в радиусе 150 px.",
		"radius": 150.0,
		"damage": 15,
		"slow_radius": 0.0,
		"slow_duration": 0.0,
		"slow_factor": 1.0,
	},
	&"distortion": {
		"title": "Искажение",
		"kind": &"distortion",
		"description": "Замедляет врагов в радиусе 220 px на 60% в течение 2 секунд.",
		"radius": 0.0,
		"damage": 0,
		"slow_radius": 220.0,
		"slow_duration": 2.0,
		"slow_factor": 0.4,
	},
	&"overload": {
		"title": "Перегрузка",
		"kind": &"overload",
		"description": "Следующая обычная атака наносит на 50% больше урона (15 вместо 10).",
		"radius": 0.0,
		"damage": 0,
		"slow_radius": 0.0,
		"slow_duration": 0.0,
		"slow_factor": 1.0,
		"multiplier": 1.5,
	},
	&"ruin_guardian": {
		"title": "Гнев Хранителя",
		"kind": &"ruin_guardian",
		"description": "Выброс энергии древних руин: 40 урона всем врагам в радиусе 200 px вокруг игрока.",
		"radius": 200.0,
		"damage": 40,
		"slow_radius": 0.0,
		"slow_duration": 0.0,
		"slow_factor": 1.0,
	},
}

## Combination abilities keyed by combination id (the values of RECIPES).
const COMBOS: Dictionary = {
	&"TimeRift": {
		"title": "Временной разлом",
		"kind": &"time_rift",
		"recipe": ["Pulse", "Distortion"],
		"recipe_title": "Импульс + Искажение",
		"slot": COMBO_SLOT_INDEX,
		"description": "Волна урона (15 в радиусе 170 px) и замедление врагов на 60% в радиусе 220 px на 2,5 секунды. Активируется на Q.",
		"radius": 170.0,
		"damage": 15,
		"slow_radius": 220.0,
		"slow_duration": 2.5,
		"slow_factor": 0.4,
	},
	&"ExplosivePulse": {
		"title": "Взрывной импульс",
		"kind": &"explosive_pulse",
		"recipe": ["Pulse", "Overload"],
		"recipe_title": "Импульс + Перегрузка",
		"slot": COMBO_SLOT_INDEX,
		"description": "Усиленная волна: 30 урона врагам в радиусе 190 px (вдвое больше обычного «Импульса»). Активируется на Q.",
		"radius": 190.0,
		"damage": 30,
		"slow_radius": 0.0,
		"slow_duration": 0.0,
		"slow_factor": 1.0,
	},
}


# --- Recipe checks ----------------------------------------------------------

## Returns the combination ids whose recipe is fully covered by
## `active_modules`. The array may contain ModuleData resources, module name
## strings, or nulls for empty slots (order and duplicates do not matter).
## For the current recipe table the result is a subset of
## [&"TimeRift", &"ExplosivePulse"], in table order.
static func check_combinations(active_modules: Array) -> Array[StringName]:
	var available: Array[StringName] = []
	var names: Array[String] = _collect_names(active_modules)
	for recipe_key in RECIPES.keys():
		var recipe: Array = recipe_key
		var complete: bool = true
		for required in recipe:
			if not names.has(_entry_name(required)):
				complete = false
				break
		if complete:
			available.append(StringName(RECIPES[recipe_key]))
	return available


## Resolves what a key press does for the given slot layout.
## `slots` is indexed by key (0 = Q, 1 = E, 2 = R) and may contain nulls.
## Slot 0 returns the first satisfied combination, otherwise the base ability
## of the module placed in that slot. An empty dictionary means "nothing".
static func get_ability_for_slot(slots: Array, slot_index: int) -> Dictionary:
	if slot_index < 0:
		return {}
	if slot_index == COMBO_SLOT_INDEX:
		var combos: Array[StringName] = check_combinations(slots)
		if not combos.is_empty():
			return get_combo_ability(combos[0])
	if slot_index >= slots.size():
		return {}
	var entry = slots[slot_index]
	if entry is ModuleData:
		return get_base_ability(entry as ModuleData)
	return {}


# --- Ability construction ---------------------------------------------------

## Base ability of an equipped module (cost = module.energy_cost).
static func get_base_ability(module: ModuleData) -> Dictionary:
	if module == null:
		return {}
	var ability_id: StringName = MODULE_ABILITIES.get(module.name, &"")
	if ability_id == &"" or not BASE_ABILITIES.has(ability_id):
		return {}
	var ability: Dictionary = (BASE_ABILITIES[ability_id] as Dictionary).duplicate(true)
	ability["id"] = ability_id
	ability["combo"] = false
	ability["cost"] = module.energy_cost
	ability["module"] = module.name
	ability["title"] = module.get_title()
	return ability


## Combination ability by id; {} when the id is unknown.
static func get_combo_ability(combo_id: StringName) -> Dictionary:
	if not COMBOS.has(combo_id):
		return {}
	var ability: Dictionary = (COMBOS[combo_id] as Dictionary).duplicate(true)
	ability["id"] = combo_id
	ability["combo"] = true
	ability["cost"] = get_combo_cost(combo_id)
	return ability


## Energy cost of a combination: sum of its recipe modules' energy_cost.
static func get_combo_cost(combo_id: StringName) -> int:
	if not COMBOS.has(combo_id):
		return 0
	var cost: int = 0
	for module_name in (COMBOS[combo_id]["recipe"] as Array):
		var module: ModuleData = get_module_by_name(_entry_name(module_name))
		if module != null:
			cost += module.energy_cost
	return cost


## All known combinations for UI lists: [{id, title, recipe_title, cost, slot,
## description, recipe}] in table order.
static func get_combo_list() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for combo_id in COMBOS.keys():
		var def: Dictionary = COMBOS[combo_id]
		result.append({
			"id": combo_id,
			"title": def["title"],
			"recipe": (def["recipe"] as Array).duplicate(),
			"recipe_title": def["recipe_title"],
			"cost": get_combo_cost(combo_id),
			"slot": int(def["slot"]),
			"description": def["description"],
		})
	return result


# --- Catalog helpers --------------------------------------------------------

## Module resource from the built-in catalog, or null.
static func get_module_by_name(module_name: String) -> ModuleData:
	var key: String = module_name
	if MODULE_RESOURCES.has(key):
		return MODULE_RESOURCES[key] as ModuleData
	return null


# --- Internal ---------------------------------------------------------------

static func _entry_name(entry) -> String:
	if entry == null:
		return ""
	if entry is ModuleData:
		return (entry as ModuleData).name
	if entry is StringName:
		return String(entry)
	if entry is String:
		return entry
	return ""


static func _collect_names(entries: Array) -> Array[String]:
	var names: Array[String] = []
	for entry in entries:
		var entry_name: String = _entry_name(entry)
		if not entry_name.is_empty() and not names.has(entry_name):
			names.append(entry_name)
	return names
