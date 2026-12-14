extends Node
class_name CoreSystem
## RE:CORE System / Part 3: singleton (autoload "Core").
##
## Owns the state of the player's core:
##   - three module slots (slot 0 = Q, slot 1 = E, slot 2 = R);
##   - the Energy Pool (starts at 100, regenerates 5 points per second);
##   - the catalog of modules the player owns (the three base modules);
##   - ability activation: resolve the slot through [Combinator], check and
##     spend energy, then emit [signal ability_activated] for the player.
##
## The node uses the default PAUSABLE process mode, so energy does NOT
## regenerate while the core menu pauses the SceneTree. The UI reads state
## directly and listens to the signals below.
##
## The state survives a scene reload (e.g. after player death) because the
## autoload lives outside the current scene. Call [method reset] to start over.

## Emitted whenever the energy value changes (spending and regeneration).
signal energy_changed(current: float, maximum: float)
## Emitted after a module was equipped, removed or the loadout was cleared.
signal loadout_changed(slots: Array)
## Emitted after an ability was paid for and is ready to be executed.
signal ability_activated(ability: Dictionary)
## Emitted when activation was refused; reason is &"no_energy" or &"empty_slot".
signal ability_rejected(ability_id: StringName, reason: StringName)
signal module_equipped(module: ModuleData, slot_index: int)
signal module_removed(module: ModuleData, slot_index: int)

## Short alias so static combinator calls never depend on the class cache.
const Comb := preload("res://scripts/core/combinator.gd")

const MAX_SLOTS: int = 3
const MAX_ENERGY: float = 100.0
const START_ENERGY: float = 100.0
## Energy restored per second (regeneration stops at MAX_ENERGY).
const ENERGY_REGEN_PER_SECOND: float = 5.0
## Float tolerance for "can I pay this cost" checks.
const ENERGY_EPSILON: float = 0.0001

## Modules the player owns at the start, in inventory display order.
const CATALOG_PATHS: Array[String] = [
	"res://resources/core/modules/pulse.tres",
	"res://resources/core/modules/distortion.tres",
	"res://resources/core/modules/overload.tres",
	# Part 6: boss-exclusive epic module (dropped by the Ruin Guardian).
	"res://resources/core/modules/ruin_guardian.tres",
]

## Modules the player can install into slots (inventory list).
var available_modules: Array[ModuleData] = []
## Slot contents indexed by key (0 = Q, 1 = E, 2 = R); null means empty.
var slots: Array[ModuleData] = []
## Current energy. Never negative; clamped to [member max_energy].
var energy: float = START_ENERGY
var max_energy: float = MAX_ENERGY
var energy_regen_per_second: float = ENERGY_REGEN_PER_SECOND
## Part 7: multiplier of every ability cost, driven by the "Энергия" branch of
## the Progression autoload (1.0 = base costs from ModuleData / Combinator).
var ability_cost_multiplier: float = 1.0
## Minimum cost of any ability after the multiplier is applied.
const MIN_ABILITY_COST: int = 1


func _ready() -> void:
	_load_catalog()
	_init_slots()
	# Default is PROCESS_MODE_INHERIT under the pausable root: while the core
	# menu sets get_tree().paused = true, _process stops and energy freezes.
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _process(delta: float) -> void:
	regenerate(delta)


# --- Catalog and slots ------------------------------------------------------

func _load_catalog() -> void:
	available_modules.clear()
	for path in CATALOG_PATHS:
		if not ResourceLoader.exists(path):
			push_warning("CoreSystem: module resource not found: %s" % path)
			continue
		var module := load(path) as ModuleData
		if module == null:
			push_warning("CoreSystem: %s is not a ModuleData resource" % path)
			continue
		available_modules.append(module)


func _init_slots() -> void:
	slots.clear()
	for _i in range(MAX_SLOTS):
		slots.append(null)


## Module in `slot_index`, or null when the slot is empty or out of range.
func get_slot(slot_index: int) -> ModuleData:
	if slot_index < 0 or slot_index >= slots.size():
		return null
	return slots[slot_index]


## Slot-indexed copy including nulls (0 = Q, 1 = E, 2 = R).
func get_slots() -> Array[ModuleData]:
	return slots.duplicate()


## Equipped modules without empty slots, in key order.
func get_active_modules() -> Array[ModuleData]:
	var active: Array[ModuleData] = []
	for module in slots:
		if module != null:
			active.append(module)
	return active


## Identifiers of the equipped modules (e.g. ["Pulse", "Distortion"]).
func get_active_names() -> Array[String]:
	var names: Array[String] = []
	for module in get_active_modules():
		names.append(module.name)
	return names


## Slot index of `module` or -1 when it is not equipped.
func find_module_slot(module: ModuleData) -> int:
	if module == null:
		return -1
	for index in range(slots.size()):
		if slots[index] == module:
			return index
	return -1


## True when a module with the same identifier is currently equipped.
func has_module(module: ModuleData) -> bool:
	if module == null:
		return false
	for equipped in slots:
		if equipped != null and equipped.name == module.name:
			return true
	return false


func has_module_name(module_name: String) -> bool:
	for equipped in slots:
		if equipped != null and equipped.name == module_name:
			return true
	return false


## Puts `module` into `slot_index`. Fails when the slot index is invalid, the
## module is null, or the same module is already equipped in another slot
## (duplicates are not allowed). Emits [signal loadout_changed].
func equip(slot_index: int, module: ModuleData) -> bool:
	if module == null or slot_index < 0 or slot_index >= slots.size():
		return false
	if slots[slot_index] == module:
		return false
	if has_module(module):
		return false
	slots[slot_index] = module
	module_equipped.emit(module, slot_index)
	loadout_changed.emit(get_slots())
	return true


## Installs `module` into the first empty slot. Returns the slot index, or -1
## when the module is null, already equipped, or all slots are occupied.
func add_module(module: ModuleData) -> int:
	if module == null or has_module(module):
		return -1
	for index in range(slots.size()):
		if slots[index] == null:
			if equip(index, module):
				return index
			return -1
	return -1


## Same as [method add_module] but looks the module up by identifier.
func add_module_by_name(module_name: String) -> int:
	return add_module(Comb.get_module_by_name(module_name))


## Removes and returns the module in `slot_index` (null when already empty).
func remove_module(slot_index: int) -> ModuleData:
	if slot_index < 0 or slot_index >= slots.size() or slots[slot_index] == null:
		return null
	var module: ModuleData = slots[slot_index]
	slots[slot_index] = null
	module_removed.emit(module, slot_index)
	loadout_changed.emit(get_slots())
	return module


## Empties all slots.
func clear_slots() -> void:
	var changed: bool = false
	for index in range(slots.size()):
		if slots[index] != null:
			var module: ModuleData = slots[index]
			slots[index] = null
			module_removed.emit(module, index)
			changed = true
	if changed:
		loadout_changed.emit(get_slots())


# --- Energy -----------------------------------------------------------------

## True when the pool can pay `cost` (costs <= 0 are always affordable).
func can_afford(cost: int) -> bool:
	return energy + ENERGY_EPSILON >= float(cost)


## Deducts `cost` when affordable and emits [signal energy_changed].
func spend(cost: int) -> bool:
	if cost < 0 or not can_afford(cost):
		return false
	energy = maxf(energy - float(cost), 0.0)
	energy_changed.emit(energy, max_energy)
	return true


## Regenerates energy; called every frame by [method _process].
func regenerate(delta: float) -> void:
	if delta <= 0.0 or energy >= max_energy or energy_regen_per_second <= 0.0:
		return
	energy = minf(energy + energy_regen_per_second * delta, max_energy)
	energy_changed.emit(energy, max_energy)


## Sets energy directly (clamped to [0, max_energy]) and notifies listeners.
func set_energy(value: float) -> void:
	energy = clampf(value, 0.0, max_energy)
	energy_changed.emit(energy, max_energy)


## Empties slots, refills energy and emits the change signals. The module
## catalog (inventory) stays the same.
func reset() -> void:
	var had_modules: bool = not get_active_modules().is_empty()
	if had_modules:
		for index in range(slots.size()):
			if slots[index] != null:
				var module: ModuleData = slots[index]
				slots[index] = null
				module_removed.emit(module, index)
		loadout_changed.emit(get_slots())
	energy = minf(START_ENERGY, max_energy)
	energy_changed.emit(energy, max_energy)


# --- Combinations and activation -------------------------------------------

## Combination ids currently available to the player.
func get_active_combos() -> Array[StringName]:
	return Comb.check_combinations(get_slots())


## What pressing the key of `slot_index` would currently activate
## ({} when the slot is empty and no combination overrides it). Does not spend
## energy. Useful for UI labels and tests.
func get_ability_for_slot(slot_index: int) -> Dictionary:
	return Comb.get_ability_for_slot(get_slots(), slot_index)


## Resolves the ability for `slot_index`; if it is affordable, pays its energy
## cost and emits [signal ability_activated]. Returns the ability dictionary to
## execute, or {} when nothing was activated (no module, no energy).
func try_activate(slot_index: int) -> Dictionary:
	var ability: Dictionary = get_ability_for_slot(slot_index)
	if ability.is_empty():
		ability_rejected.emit(&"", &"empty_slot")
		print("[CORE] Слот %d пуст — нет способности для активации." % (slot_index + 1))
		return {}
	var ability_id: StringName = ability["id"]
	var cost: int = get_effective_cost(int(ability["cost"]))
	if not can_afford(cost):
		ability_rejected.emit(ability_id, &"no_energy")
		print("[CORE] Недостаточно энергии для «%s»: нужно %d, доступно %.0f." % [
			ability["title"], cost, energy
		])
		return {}
	spend(cost)
	ability_activated.emit(ability)
	if ability["combo"]:
		print("[CORE] Комбо «%s» активировано на %s: -%d энергии (осталось %.0f / %d)." % [
			ability["title"], _slot_key_name(slot_index), cost, energy, int(max_energy)
		])
	else:
		print("[CORE] Способность «%s» активирована на %s: -%d энергии (осталось %.0f / %d)." % [
			ability["title"], _slot_key_name(slot_index), cost, energy, int(max_energy)
		])
	return ability


# --- Part 7: progression bonuses --------------------------------------------

## Applies the energy bonuses of the Progression autoload: maximum pool,
## regeneration per second and the ability cost multiplier. The current energy
## is clamped to the new maximum and [signal energy_changed] is emitted.
func apply_progression(max_energy_multiplier: float, energy_regen_multiplier: float,
		cost_multiplier: float = 1.0) -> void:
	max_energy = maxf(roundf(MAX_ENERGY * maxf(max_energy_multiplier, 0.01)), 1.0)
	energy_regen_per_second = ENERGY_REGEN_PER_SECOND * maxf(energy_regen_multiplier, 0.0)
	ability_cost_multiplier = clampf(cost_multiplier, 0.1, 1.0)
	if energy > max_energy:
		energy = max_energy
	energy_changed.emit(energy, max_energy)


## Cost of an ability after the progression cost multiplier (rounded, at
## least [constant MIN_ABILITY_COST]; a zero base cost stays free).
func get_effective_cost(base_cost: int) -> int:
	if base_cost <= 0:
		return 0
	return maxi(int(round(float(base_cost) * ability_cost_multiplier)), MIN_ABILITY_COST)


## Effective cost of the ability currently bound to `slot_index` (0 when the
## slot is empty). Used by the core UI to show the real price.
func get_effective_cost_for_slot(slot_index: int) -> int:
	var ability: Dictionary = get_ability_for_slot(slot_index)
	if ability.is_empty():
		return 0
	return get_effective_cost(int(ability["cost"]))


## Human-readable key name for a slot (Q / E / R).
func get_slot_key_name(slot_index: int) -> String:
	return _slot_key_name(slot_index)


func _slot_key_name(slot_index: int) -> String:
	match slot_index:
		0:
			return "Q"
		1:
			return "E"
		2:
			return "R"
	return "?"
