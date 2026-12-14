extends Node
## RE:CORE / Part 7: progress persistence singleton (autoload "SaveManager").
##
## Saves to `user://savegame.json` as pretty-printed UTF-8 JSON. Before every
## save the previous file is copied to `user://savegame.json.bak`, so a failed
## or interrupted write never destroys the last good save. If the main file is
## missing or corrupt, [method load_game] falls back to the backup.
##
## Saved (all JSON-compatible: dictionaries, arrays, strings, numbers):
##   inventory   - { items: { item_id: quantity } };
##   equipment   - { active_weapon: weapon item id, core_slots: [module id|null] };
##   progression - { level, xp, skill_points, skills: { skill_id: rank } };
##   recipes     - [ recipe / upgrade id, ... ] (opened recipes);
##   unlocked_lore - [ archive entry id, ... ] (Part 8: opened Archive entries);
##   settings    - { master_volume, music_volume, sfx_volume, screen_shake }.
## Older saves without "unlocked_lore" load with the starter entry only.
## Resources (.tres) are stored by their stable ids only (item ids, module
## names, skill ids); the resource paths themselves are never written.
##
## NOT saved: the current dungeon (seed, rooms, enemies, chests, pocket loot).
## A dungeon is generated from scratch when the player leaves the base, so
## quitting inside a dungeon is safe: the next launch starts at the base.
##
## Autosave triggers (only while a real game scene is running):
##   - Progression.level_gained  -> "level_up";
##   - Progression.skill_unlocked -> "skill_unlocked";
##   - SaveManager.unlock_recipe -> "recipe_unlocked";
##   - SaveManager.unlock_lore -> "lore_unlocked";
##   - the base hub and the pause menu call [method autosave] / [method save_game].
## [method start_new_game] resets every runtime autoload, restores the starter
## Archive entries, removes the old save and writes a fresh profile (settings
## are kept). The main menu calls it for "Новая игра".
## [member autosave_enabled] and [member save_path] exist for tests; tests run
## with `--script` never auto-load or overwrite the player's real save.

signal game_saved(reason: String)
signal game_loaded
signal save_failed(reason: String)
signal settings_changed(key: String, value: Variant)
signal recipe_unlocked(recipe_id: String)
signal lore_unlocked(entry_id: String)

## Current save format version stored in every file.
const SAVE_VERSION: int = 1
## Default save location (the requirement fixes this path).
const DEFAULT_SAVE_PATH: String = "user://savegame.json"
## Names used by the fallback save (see [method get_fallback_save_path]).
const FALLBACK_DIR_NAME: String = "saves"
const FALLBACK_FILE_NAME: String = "savegame.json"
## Settings written for a fresh profile; unknown saved keys are dropped.
## SFX is intentionally a little quieter than music by default (0.70 vs 0.80).
const DEFAULT_SETTINGS: Dictionary = {
	"master_volume": 1.0,
	"music_volume": 0.8,
	"sfx_volume": 0.7,
	"screen_shake": true,
}

## Save file used by this manager. Change it only in tests/tools.
var save_path: String = DEFAULT_SAVE_PATH
## When true a failed write to [member save_path] is retried in the fallback
## folder (res://saves/ in the editor, <exe folder>/saves/ in exported builds).
var fallback_enabled: bool = true
## When false no automatic saves happen (manual save_game still works).
var autosave_enabled: bool = true
## Player settings (see [constant DEFAULT_SETTINGS]).
var settings: Dictionary = DEFAULT_SETTINGS.duplicate(true)
## Ids of recipes / upgrades the player has opened (workshop stub).
var opened_recipes: Array[String] = []
## Part 8: ids of Archive lore entries unlocked by the player (catalog:
## ArchiveEntries, resources/lore/archive_entries.gd).
var unlocked_lore: Array[String] = []

var _applying_load: bool = false
var _last_save_reason: String = ""
var _last_error: String = ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_connect_progression()
	# A fresh profile starts with the starter Archive entry.
	unlocked_lore = ArchiveEntries.get_starter_ids()
	# Automated test scripts (`--script`) start from clean defaults and must
	# never load or overwrite the player's real save.
	if _is_script_run():
		return
	if has_save() or has_backup():
		load_game()


# --- Paths and queries -------------------------------------------------------

## Backup file: the previous save is copied here before every write.
func get_backup_path() -> String:
	return save_path + ".bak"


## Fallback save location used when the primary save cannot be written:
##   - editor / tools: `res://saves/savegame.json` (the project folder);
##   - exported build: `<folder of the .exe>/saves/savegame.json`.
## The folder is created on demand, so the game never loses progress because
## the user:// directory is missing or read-only.
func get_fallback_save_path() -> String:
	if OS.has_feature("editor"):
		return "res://%s/%s" % [FALLBACK_DIR_NAME, FALLBACK_FILE_NAME]
	return OS.get_executable_path().get_base_dir().path_join(FALLBACK_DIR_NAME).path_join(FALLBACK_FILE_NAME)


## Backup file of the fallback save.
func get_fallback_backup_path() -> String:
	return get_fallback_save_path() + ".bak"


## True when the fallback save is usable and differs from [member save_path].
func has_fallback() -> bool:
	return fallback_enabled and get_fallback_save_path() != save_path


## True when the main save file exists (primary or fallback location).
func has_save() -> bool:
	if FileAccess.file_exists(save_path):
		return true
	return has_fallback() and FileAccess.file_exists(get_fallback_save_path())


## True when a backup of a previous save exists (primary or fallback location).
func has_backup() -> bool:
	if FileAccess.file_exists(get_backup_path()):
		return true
	return has_fallback() and FileAccess.file_exists(get_fallback_backup_path())


## Path the last successful write went to (empty before the first save).
## Equals the fallback path when the primary location was not writable.
var _last_saved_path: String = ""


## Path of the last successful save (primary or fallback), "" before any save.
func get_last_saved_path() -> String:
	return _last_saved_path


## True when the last successful save was written to the fallback location.
func is_using_fallback() -> bool:
	return _last_saved_path != "" and _last_saved_path != save_path


## Reason passed to the last successful [method save_game].
func get_last_save_reason() -> String:
	return _last_save_reason


## Text of the last failure (empty after a success).
func get_last_error() -> String:
	return _last_error


# --- Autosave wiring ---------------------------------------------------------

func _connect_progression() -> void:
	var progression: Node = get_node_or_null("/root/Progression")
	if progression == null:
		return
	if not progression.level_gained.is_connected(_on_progression_level_up):
		progression.level_gained.connect(_on_progression_level_up)
	if not progression.skill_unlocked.is_connected(_on_progression_skill_unlocked):
		progression.skill_unlocked.connect(_on_progression_skill_unlocked)


func _on_progression_level_up(_new_level: int, _points: int) -> void:
	autosave("level_up")


func _on_progression_skill_unlocked(_skill_id: String, _rank: int) -> void:
	autosave("skill_unlocked")


## True when an automatic save is allowed right now: enabled, not in the middle
## of loading, and a real game scene is running (current_scene != null). This
## keeps `--script` tests that instantiate scenes under /root from touching the
## save file.
func can_autosave() -> bool:
	if not autosave_enabled or _applying_load:
		return false
	var tree: SceneTree = get_tree()
	return tree != null and tree.current_scene != null


## Saves only when [method can_autosave] is true. Returns true when a save was
## actually written.
func autosave(reason: String = "auto") -> bool:
	if not can_autosave():
		return false
	return save_game(reason)


## Marks an opened recipe / upgrade. The first opening of an id unlocks it and
## triggers an autosave ("recipe_unlocked"); repeats return false.
func unlock_recipe(recipe_id: String) -> bool:
	if recipe_id.is_empty() or opened_recipes.has(recipe_id):
		return false
	opened_recipes.append(recipe_id)
	print("[SAVE] Открыт рецепт: %s." % recipe_id)
	recipe_unlocked.emit(recipe_id)
	autosave("recipe_unlocked")
	return true


## True when the recipe / upgrade with this id has been opened.
func has_recipe(recipe_id: String) -> bool:
	return opened_recipes.has(recipe_id)


# --- Part 8: Archive lore ------------------------------------------------------

## Unlocks an Archive entry. The first unlocking of an id stores it in
## [member unlocked_lore], prints a line, emits [signal lore_unlocked] and
## autosaves ("lore_unlocked"). Unknown ids and repeats return false.
func unlock_lore(entry_id: String) -> bool:
	if entry_id.is_empty() or unlocked_lore.has(entry_id):
		return false
	var entry: LoreEntry = ArchiveEntries.get_entry(entry_id)
	if entry == null:
		print("[LORE] Неизвестная запись Архива: «%s»." % entry_id)
		return false
	unlocked_lore.append(entry_id)
	print("[LORE] Открыта запись Архива: «%s»." % entry.title)
	lore_unlocked.emit(entry_id)
	autosave("lore_unlocked")
	return true


## Unlocks every entry whose unlock_condition equals `condition` (for example
## "enter_dungeon" or "defeat_boss"). Returns the ids unlocked right now.
func unlock_lore_by_condition(condition: String) -> Array[String]:
	var newly_unlocked: Array[String] = []
	for entry_id in ArchiveEntries.get_ids_for_condition(condition):
		if unlock_lore(entry_id):
			newly_unlocked.append(entry_id)
	return newly_unlocked


## True when the Archive entry with this id is open for the player.
func has_lore(entry_id: String) -> bool:
	return unlocked_lore.has(entry_id)


## Unlocked entry ids in catalog (display) order, unknown ids dropped.
func get_unlocked_lore() -> Array[String]:
	var result: Array[String] = []
	for entry_id in ArchiveEntries.get_ids():
		if unlocked_lore.has(entry_id):
			result.append(entry_id)
	return result


## Changes one setting and (optionally) writes an autosave.
func set_setting(key: String, value: Variant, save_now: bool = true) -> void:
	settings[key] = value
	settings_changed.emit(key, value)
	if save_now:
		autosave("settings")


# --- Collect / apply ---------------------------------------------------------

## Builds the full JSON-compatible snapshot written by [method save_game].
## The dungeon state is deliberately absent from it.
func collect_save_data(reason: String = "manual") -> Dictionary:
	var inventory: Node = get_node_or_null("/root/Inventory")
	var core: Node = get_node_or_null("/root/Core")
	var progression: Node = get_node_or_null("/root/Progression")

	var inventory_items: Dictionary = {}
	var active_weapon: String = ""
	if inventory != null:
		for item_id in inventory.items:
			inventory_items[String(item_id)] = int(inventory.items[item_id])
		active_weapon = String(inventory.active_weapon_id)

	var core_slots: Array = []
	if core != null:
		for slot_index in range(int(core.MAX_SLOTS)):
			var module: ModuleData = core.get_slot(slot_index)
			core_slots.append(module.name if module != null else null)

	var progression_data: Dictionary = {}
	if progression != null:
		progression_data = progression.to_dict()

	return {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"reason": reason,
		"inventory": {"items": inventory_items},
		"equipment": {"active_weapon": active_weapon, "core_slots": core_slots},
		"progression": progression_data,
		"recipes": opened_recipes.duplicate(),
		"unlocked_lore": unlocked_lore.duplicate(),
		"settings": settings.duplicate(true),
	}


## Pushes saved data into the autoloads. Every section is validated separately,
## so a damaged section falls back to defaults without breaking the others.
func _apply_data(data: Dictionary) -> void:
	var inventory: Node = get_node_or_null("/root/Inventory")
	var core: Node = get_node_or_null("/root/Core")
	var progression: Node = get_node_or_null("/root/Progression")

	# 1. Progression first: it recalculates Core's energy bonuses. A missing or
	#    damaged section is skipped (the current progression is kept).
	var saved_progression = data.get("progression", null)
	if progression != null and typeof(saved_progression) == TYPE_DICTIONARY:
		progression.from_dict(saved_progression)

	# 2. Equipment (core modules by id, active weapon).
	var equipment = data.get("equipment", {})
	if typeof(equipment) != TYPE_DICTIONARY:
		equipment = {}
	var saved_slots = equipment.get("core_slots", null)
	if core != null and typeof(saved_slots) == TYPE_ARRAY:
		core.clear_slots()
		var slots: Array = saved_slots
		for slot_index in range(mini(slots.size(), int(core.MAX_SLOTS))):
			var module_id = slots[slot_index]
			if module_id == null:
				continue
			var module: ModuleData = _find_module(String(module_id))
			if module != null:
				core.equip(slot_index, module)

	# 3. Inventory (items + active weapon, limited to 20 slots by import_state).
	if inventory != null:
		var items_state = data.get("inventory", {})
		if typeof(items_state) == TYPE_DICTIONARY:
			items_state = items_state.get("items", {})
		else:
			items_state = {}
		inventory.import_state({
			"items": items_state,
			"active_weapon_id": String(equipment.get("active_weapon", "")),
		})

	# 4. Opened recipes.
	opened_recipes.clear()
	var saved_recipes = data.get("recipes", null)
	if typeof(saved_recipes) == TYPE_ARRAY:
		for recipe_id in saved_recipes:
			var text: String = String(recipe_id)
			if not text.is_empty() and not opened_recipes.has(text):
				opened_recipes.append(text)

	# 4b. Part 8: unlocked Archive entries, validated against the catalog.
	unlocked_lore.clear()
	var saved_lore = data.get("unlocked_lore", null)
	if typeof(saved_lore) == TYPE_ARRAY:
		for entry_id in saved_lore:
			var lore_id: String = String(entry_id)
			if ArchiveEntries.has_entry(lore_id) and not unlocked_lore.has(lore_id):
				unlocked_lore.append(lore_id)
	# Starter entries are always open (also upgrades saves made before Part 8).
	for starter_id in ArchiveEntries.get_starter_ids():
		if not unlocked_lore.has(starter_id):
			unlocked_lore.append(starter_id)
	var ordered_lore: Array[String] = []
	for known_id in ArchiveEntries.get_ids():
		if unlocked_lore.has(known_id):
			ordered_lore.append(known_id)
	unlocked_lore = ordered_lore

	# 5. Settings: defaults overlaid with the saved values.
	var merged: Dictionary = DEFAULT_SETTINGS.duplicate(true)
	var saved_settings = data.get("settings", {})
	if typeof(saved_settings) == TYPE_DICTIONARY:
		for key in saved_settings:
			if merged.has(key):
				merged[key] = saved_settings[key]
	settings = merged
	# Let AudioManager (and any other listener) apply the loaded volumes.
	for volume_key in ["master_volume", "music_volume", "sfx_volume"]:
		settings_changed.emit(volume_key, settings[volume_key])


func _find_module(module_id: String) -> ModuleData:
	var core: Node = get_node_or_null("/root/Core")
	if core == null:
		return null
	for module in core.available_modules:
		var module_data := module as ModuleData
		if module_data != null and module_data.name == module_id:
			return module_data
	return null


# --- Save --------------------------------------------------------------------

## Writes the current state to [member save_path]. Steps:
##   1. make sure the target directory exists (created recursively if needed);
##   2. copy the existing save to `<save_path>.bak`;
##   3. write the JSON to `<save_path>.tmp` and verify it;
##   4. replace the main file with the temp file (direct write as fallback).
## If the primary location cannot be written (missing / read-only user://),
## the same procedure is retried in [method get_fallback_save_path] with a
## console warning. The game never crashes because of the file system.
## Returns true on success; on failure emits [signal save_failed].
func save_game(reason: String = "manual") -> bool:
	_last_error = ""
	var data: Dictionary = collect_save_data(reason)
	var json: String = JSON.stringify(data, "\t")
	# Guard: never replace a good save with something that does not parse.
	if _parse_json_object(json).is_empty():
		return _fail("сформированные данные не сериализуются в JSON")
	# Remove leftovers of an interrupted write before touching anything else.
	_remove_file(save_path + ".tmp")

	if _try_write_save(save_path, json):
		_on_save_success(save_path, reason)
		return true

	var primary_error: String = _last_error
	var fallback_path: String = get_fallback_save_path()
	if has_fallback():
		push_warning("[SAVE] Не удалось записать %s (%s). Пробую резервную папку: %s." % [
			save_path, primary_error, fallback_path
		])
		print("[SAVE] Основная папка сохранений недоступна — переключаюсь на резервную: %s." % fallback_path)
		if _try_write_save(fallback_path, json):
			_on_save_success(fallback_path, reason, true)
			return true
		return _fail("не удалось записать ни %s, ни %s (%s)" % [save_path, fallback_path, _last_error])
	return _fail("не удалось записать %s (%s)" % [save_path, primary_error])


## Writes `json` to `path` atomically-by-meaning and reports success. Any
## error is stored in [member _last_error] (without emitting save_failed).
## The `.tmp` file is always removed or renamed, even on failure.
func _try_write_save(path: String, json: String) -> bool:
	var temp_path: String = path + ".tmp"
	if not _ensure_parent_dir(path):
		_last_error = "не удалось создать папку для %s" % path
		_remove_file(temp_path)
		return false

	# 1. Backup of the previous save (only when there is something to back up).
	if FileAccess.file_exists(path):
		var previous: String = FileAccess.get_file_as_string(path)
		if not previous.is_empty() and not _write_text(path + ".bak", previous):
			_last_error = "не удалось создать резервную копию %s" % (path + ".bak")
			_remove_file(temp_path)
			return false

	# 2. Temp file + read-back verification.
	if not _write_text(temp_path, json):
		_last_error = "не удалось записать %s" % temp_path
		_remove_file(temp_path)
		return false
	if FileAccess.get_file_as_string(temp_path) != json:
		_last_error = "записанный файл %s не совпал с данными" % temp_path
		_remove_file(temp_path)
		return false

	# 3. Replace. On some platforms rename cannot overwrite, so the old file is
	#    removed first; if that still fails the temp file is written directly.
	var temp_abs: String = ProjectSettings.globalize_path(temp_path)
	var target_abs: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		_remove_file(path)
	var rename_error: int = DirAccess.rename_absolute(temp_abs, target_abs)
	if rename_error != OK or not FileAccess.file_exists(path):
		if not _write_text(path, json):
			_last_error = "не удалось заменить %s (код %d)" % [path, rename_error]
			_remove_file(temp_path)
			return false
	# A successful rename already moved the file; a failed one left the temp
	# file behind - either way it must not survive a save attempt.
	_remove_file(temp_path)
	if not FileAccess.file_exists(path):
		_last_error = "файл %s отсутствует после записи" % path
		return false
	return true


func _on_save_success(path: String, reason: String, used_fallback: bool = false) -> void:
	_last_error = ""
	_last_save_reason = reason
	_last_saved_path = path
	if used_fallback:
		print("[SAVE] Прогресс сохранён в резервную папку: %s (причина: %s)." % [path, reason])
	else:
		print("[SAVE] Прогресс сохранён: %s (причина: %s)." % [path, reason])
	game_saved.emit(reason)


## Creates the directory that contains `path` (recursively) when it is missing.
## Returns true when the directory exists afterwards.
func _ensure_parent_dir(path: String) -> bool:
	var dir_path: String = path.get_base_dir()
	if dir_path.is_empty() or dir_path == "." or dir_path == "/":
		return true
	var probe_path: String = dir_path
	if not probe_path.ends_with("/"):
		probe_path += "/"
	var abs_dir: String = ProjectSettings.globalize_path(probe_path)
	# globalize_path() returns the argument unchanged for unknown schemes; for
	# plain relative folders keep them relative to the executable / CWD.
	if abs_dir.is_empty():
		abs_dir = dir_path
	if DirAccess.dir_exists_absolute(abs_dir):
		return true
	var error: int = DirAccess.make_dir_recursive_absolute(abs_dir)
	if error != OK and not DirAccess.dir_exists_absolute(abs_dir):
		return false
	return DirAccess.dir_exists_absolute(abs_dir)


## Writes UTF-8 text and verifies the file size after closing. Removes a
## partially written file so a failed write never leaves garbage behind.
func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	var write_error: int = file.get_error()
	file.close()
	if write_error != OK:
		_remove_file(path)
		return false
	var check := FileAccess.open(path, FileAccess.READ)
	if check == null:
		_remove_file(path)
		return false
	var size_ok: bool = check.get_length() == text.to_utf8_buffer().size()
	check.close()
	if not size_ok:
		_remove_file(path)
		return false
	return true


## Removes a file if it exists; returns true when it is gone afterwards.
func _remove_file(path: String) -> bool:
	if path.is_empty():
		return true
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return not FileAccess.file_exists(path)


func _fail(message: String) -> bool:
	_last_error = message
	push_warning("[SAVE] Ошибка сохранения: %s" % message)
	save_failed.emit(message)
	return false


# --- Load --------------------------------------------------------------------

## Reads and applies the save. Checks the primary save, its backup, the
## fallback save and its backup, newest file first (so a newer fallback save is
## never shadowed by a stale primary file). Returns false (and keeps the
## current state) when none of them contains valid JSON.
func load_game() -> bool:
	var primary_backup: String = get_backup_path()
	var fallback_main: String = get_fallback_save_path() if has_fallback() else ""
	var fallback_backup: String = get_fallback_backup_path() if has_fallback() else ""
	var candidates: Array[String] = [save_path, primary_backup, fallback_main, fallback_backup]
	# Newest file first: after the fallback took over, its save may be newer
	# than a stale primary file left from before the permissions broke.
	var existing: Array[String] = []
	for candidate in candidates:
		if not candidate.is_empty() and FileAccess.file_exists(candidate) and not existing.has(candidate):
			existing.append(candidate)
	existing.sort_custom(func(a: String, b: String) -> bool:
		return FileAccess.get_modified_time(a) > FileAccess.get_modified_time(b))
	var loaded: Dictionary = {}
	var source_path: String = ""
	for candidate in existing:
		loaded = _read_save_file(candidate)
		if not loaded.is_empty():
			source_path = candidate
			break
	if loaded.is_empty():
		_last_error = "файл сохранения не найден или повреждён"
		push_warning("[SAVE] Загрузка не выполнена: %s." % _last_error)
		return false
	if source_path == primary_backup:
		push_warning("[SAVE] Основной файл сохранения недоступен, загружается резервная копия.")
	elif source_path == fallback_main or source_path == fallback_backup:
		push_warning("[SAVE] Основной файл сохранения недоступен, загружается файл из резервной папки: %s." % source_path)
	if source_path == save_path or source_path == fallback_main:
		_last_saved_path = source_path
	loaded.erase("__source")
	_applying_load = true
	_apply_data(loaded)
	_applying_load = false
	_last_error = ""
	var progression_data = loaded.get("progression", {})
	var inventory_data = loaded.get("inventory", {})
	var items_data = inventory_data.get("items", {}) if typeof(inventory_data) == TYPE_DICTIONARY else {}
	var level_text: int = int(progression_data.get("level", 1)) if typeof(progression_data) == TYPE_DICTIONARY else 1
	var recipes_data = loaded.get("recipes", null)
	var recipes_text: int = (recipes_data as Array).size() if typeof(recipes_data) == TYPE_ARRAY else 0
	print("[SAVE] Прогресс загружен из %s: уровень %d, предметов %d, рецептов %d, записей Архива %d." % [
		source_path, level_text,
		items_data.size() if typeof(items_data) == TYPE_DICTIONARY else 0,
		recipes_text, unlocked_lore.size(),
	])
	game_loaded.emit()
	return true


## Parses one file into a Dictionary; returns {} when the file is missing,
## not valid JSON, not a JSON object or written by an incompatible version.
func _read_save_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {}
	# JSON.new().parse() reports errors through the return code only, so a
	# corrupt save does not spam the engine error log; the caller gets a clean
	# warning and falls back to the backup.
	var parsed: Dictionary = _parse_json_object(text)
	if parsed.is_empty():
		push_warning("[SAVE] Файл %s повреждён: ожидался JSON-объект." % path)
		return {}
	var version: int = int(parsed.get("version", SAVE_VERSION))
	if version < 1 or version > SAVE_VERSION:
		push_warning("[SAVE] Файл %s имеет неподдерживаемую версию %d." % [path, version])
		return {}
	parsed["__source"] = path
	return parsed


## Parses `text` as a JSON object. Returns {} for invalid JSON or a non-object
## value without printing engine errors (JSON.parse() only returns a code).
func _parse_json_object(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return {}
	if typeof(json.data) == TYPE_DICTIONARY:
		return json.data as Dictionary
	return {}


# --- Delete / utilities ------------------------------------------------------

## Part 8: starts a fresh profile for "Новая игра" in the main menu.
## Resets progression, inventory, core slots, recipes and Archive entries to
## their starting state, removes the old save and its backup, then writes a
## new save immediately. Volume settings are intentionally kept. Returns true
## when the fresh save was written.
func start_new_game() -> bool:
	_applying_load = true
	var progression: Node = get_node_or_null("/root/Progression")
	if progression != null and progression.has_method("reset"):
		progression.call("reset")
	var inventory: Node = get_node_or_null("/root/Inventory")
	if inventory != null and inventory.has_method("reset_to_start"):
		inventory.call("reset_to_start")
	var core: Node = get_node_or_null("/root/Core")
	if core != null and core.has_method("reset"):
		core.call("reset")
	opened_recipes.clear()
	unlocked_lore = ArchiveEntries.get_starter_ids()
	_applying_load = false
	delete_save(true)
	var saved: bool = save_game("new_game")
	if saved:
		print("[SAVE] Новая игра: профиль создан заново (записей Архива: %d)." % unlocked_lore.size())
	return saved


## Removes the main save and (by default) its backup - in both the primary and
## the fallback location - together with any stale `.tmp` files.
func delete_save(include_backup: bool = true) -> void:
	var bases: Array[String] = [save_path]
	if has_fallback():
		bases.append(get_fallback_save_path())
	for base in bases:
		_remove_file(base + ".tmp")
		_remove_file(base)
		if include_backup:
			_remove_file(base + ".bak")
	_last_saved_path = ""


## Points the manager at another save file (tests/tools). Does not touch either
## file until a save/load/delete call is made.
func set_save_path(path: String) -> void:
	save_path = path
	_last_saved_path = ""


func _is_script_run() -> bool:
	for arg in OS.get_cmdline_args():
		if arg == "--script" or arg == "-s":
			return true
	return false
