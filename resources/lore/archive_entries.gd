class_name ArchiveEntries
extends RefCounted
## RE:CORE / Part 8: catalog of the Archive lore entries.
##
## Lists every LoreEntry resource in a fixed, explicit order (sorted by
## `order`), knows which ids belong to which unlock condition and which ids a
## fresh profile starts with. Both SaveManager (unlocking / validation) and the
## Archive UI (listing / reading) go through this catalog, so adding a new
## entry only needs a .tres file plus one path in ENTRY_PATHS.
##
## Unlock conditions:
##   start         - unlocked from the very beginning (entry 01);
##   enter_dungeon - unlocked when the player first enters a dungeon (entry 02);
##   defeat_boss   - unlocked after the Ruin Guardian is defeated (entry 03).

const CONDITION_START: String = "start"
const CONDITION_ENTER_DUNGEON: String = "enter_dungeon"
const CONDITION_DEFEAT_BOSS: String = "defeat_boss"

## Entry resources in display order (order field is authoritative after load).
const ENTRY_PATHS: Array[String] = [
	"res://resources/lore/entries/entry_01_the_rift.tres",
	"res://resources/lore/entries/entry_02_the_core.tres",
	"res://resources/lore/entries/entry_03_ruins.tres",
]
## Ids a fresh profile starts with.
const STARTER_IDS: Array[String] = ["entry_01_the_rift"]

static var _cache: Array[LoreEntry] = []
static var _cache_ready: bool = false


## All catalog entries sorted by `order` (a copy; safe to iterate).
static func get_entries() -> Array[LoreEntry]:
	_ensure_loaded()
	return _cache.duplicate()


## Entry by id, or null when the id is unknown.
static func get_entry(entry_id: String) -> LoreEntry:
	_ensure_loaded()
	for entry in _cache:
		if entry != null and entry.id == entry_id:
			return entry
	return null


## Ids of all entries in display order.
static func get_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in get_entries():
		ids.append(entry.id)
	return ids


## True when an entry with this id exists in the catalog.
static func has_entry(entry_id: String) -> bool:
	_ensure_loaded()
	for entry in _cache:
		if entry != null and entry.id == entry_id:
			return true
	return false


## Ids a fresh profile starts with (every entry whose condition is "start").
static func get_starter_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in get_entries():
		if entry.unlock_condition == CONDITION_START and not ids.has(entry.id):
			ids.append(entry.id)
	if ids.is_empty():
		for starter_id in STARTER_IDS:
			if has_entry(starter_id) and not ids.has(starter_id):
				ids.append(starter_id)
	return ids


## Ids unlocked by the given progress condition, in display order.
static func get_ids_for_condition(condition: String) -> Array[String]:
	var ids: Array[String] = []
	for entry in get_entries():
		if entry.unlock_condition == condition and not ids.has(entry.id):
			ids.append(entry.id)
	return ids


## Number of entries in the catalog.
static func count() -> int:
	_ensure_loaded()
	return _cache.size()


## Total number of entries (display helper).
static func total() -> int:
	return count()


## Re-reads the resources on the next access (tests / tools).
static func clear_cache() -> void:
	_cache.clear()
	_cache_ready = false


static func reload() -> void:
	clear_cache()
	_ensure_loaded()


static func _ensure_loaded() -> void:
	if _cache_ready:
		return
	_cache_ready = true
	_cache.clear()
	for path in ENTRY_PATHS:
		if not ResourceLoader.exists(path):
			print("[LORE] Ресурс записи не найден: %s." % path)
			continue
		var resource: Resource = load(path)
		var entry := resource as LoreEntry
		if entry == null:
			print("[LORE] Ресурс %s не является LoreEntry." % path)
			continue
		if entry.id.is_empty():
			print("[LORE] У записи %s не задан id — пропущена." % path)
			continue
		_cache.append(entry)
	_cache.sort_custom(func(a: LoreEntry, b: LoreEntry) -> bool: return a.order < b.order)
