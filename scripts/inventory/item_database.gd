class_name ItemDatabase
extends RefCounted
## RE:CORE / Part 4: catalog of every ItemData resource, keyed by item id.
##
## Resources are loaded once (lazily) and cached, so every system receives the
## same object: [CoreSystem.has_module] and [method CoreSystem.find_module_slot]
## compare modules by identity, which is why module items must reference the
## same ModuleData resource that the Core catalog loads.
##
## Usage:
##   var item := ItemDatabase.get_item("scrap_metal")
##   for entry in ItemDatabase.get_all(): ...

const ITEM_PATHS: Array[String] = [
	# Weapons.
	"res://resources/items/weapons/energy_blade.tres",
	"res://resources/items/weapons/pulse_pistol.tres",
	"res://resources/items/weapons/heavy_hammer.tres",
	# Crafting resources.
	"res://resources/items/resources/scrap_metal.tres",
	"res://resources/items/resources/energy_cell.tres",
	# Module items (each references one ModuleData from resources/core/modules).
	"res://resources/items/modules/pulse_module.tres",
	"res://resources/items/modules/distortion_module.tres",
	"res://resources/items/modules/overload_module.tres",
	# Part 6: unique epic module dropped by the Ruin Guardian boss.
	"res://resources/items/modules/ruin_guardian_module.tres",
]

static var _items: Dictionary = {}
static var _order: Array[String] = []
static var _loaded: bool = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_items.clear()
	_order.clear()
	for path in ITEM_PATHS:
		if not ResourceLoader.exists(path):
			push_warning("ItemDatabase: item resource not found: %s" % path)
			continue
		var item := load(path) as ItemData
		if item == null:
			push_warning("ItemDatabase: %s is not an ItemData resource" % path)
			continue
		var item_id: String = item.get_id()
		if item_id.is_empty():
			push_warning("ItemDatabase: %s has an empty id" % path)
			continue
		_items[item_id] = item
		_order.append(item_id)


## Drops the cache; the next call reloads every resource (useful for tests).
static func reload() -> void:
	_loaded = false
	_ensure_loaded()


## Item resource by id, or null when the id is unknown.
static func get_item(item_id: String) -> ItemData:
	_ensure_loaded()
	return _items.get(item_id, null)


static func has_item(item_id: String) -> bool:
	_ensure_loaded()
	return _items.has(item_id)


## Every known item in catalog order (weapons, resources, modules).
static func get_all() -> Array[ItemData]:
	_ensure_loaded()
	var result: Array[ItemData] = []
	for item_id in _order:
		result.append(_items[item_id])
	return result


## Every known item id in catalog order.
static func get_ids() -> Array[String]:
	_ensure_loaded()
	return _order.duplicate()
