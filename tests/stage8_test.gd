extends SceneTree
## Automated test for RE:CORE / Part 8 (main menu, AudioManager, Archive lore).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage8_test.gd
##
## Covers:
##   1. Project configuration: main scene = main_menu.tscn, AudioManager
##      autoload, every Part 8 file exists.
##   2. Audio: generated music / SFX WAV assets, Music + SFX buses, BGM
##      switching + cross-fade + loop settings, SFX pool and counters,
##      settings -> bus volume mapping (0 mutes), unknown names rejected.
##   3. Lore catalog: 3 entries, order, titles, bodies, unlock conditions,
##      starter ids.
##   4. SaveManager: unlocked_lore in the JSON save, unlock_lore /
##      unlock_lore_by_condition / signals, backup-safe load, invalid ids
##      filtered, old saves without unlocked_lore upgraded, start_new_game()
##      resets progress + Archive, keeps settings.
##   5. Main menu: button states with / without savegame.json, settings panel
##      (sliders -> settings -> buses, no save created by sliders), Новая игра
##      (with confirmation when a save exists), Продолжить.
##   6. Archive UI: list of open entries, reader text, locked-entry hints,
##      pause integration with the base hub, other menus close it.
##   7. Base -> dungeon -> boss room -> base: BGM "base" -> "dungeon" ->
##      "boss" -> "dungeon" -> "base"; entry 02 unlocks on entering a dungeon
##      and entry 03 after defeating the boss; both autosaved.
##   8. SFX hooks: attack swing, enemy hit, dodge, player hurt, ability
##      activation, chest opening, loot pickup.
##   9. Relaunch: the menu shows the saved profile, Продолжить restores level,
##      inventory, Archive entries and volume settings (applied to the buses).
##
## The test never touches the real user://savegame.json: SaveManager.save_path
## is redirected to user://stage8_test_save.json and deleted afterwards.

const MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const HUB_SCENE: PackedScene = preload("res://scenes/base/base_hub.tscn")
const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")
const SCOUT_SCENE: PackedScene = preload("res://scenes/enemies/scout_enemy.tscn")
const CHEST_SCENE: PackedScene = preload("res://scenes/interactables/chest.tscn")
const LOOT_DROP_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")
const AUDIO_SCRIPT: Script = preload("res://scripts/audio/audio_manager.gd")
const TEST_SAVE_PATH: String = "user://stage8_test_save.json"
const DEFAULT_SETTINGS: Dictionary = {
	"master_volume": 1.0,
	"music_volume": 0.8,
	"sfx_volume": 0.7,
	"screen_shake": true,
}
const EXPECTED_TRACKS: Array[String] = ["menu", "base", "dungeon", "boss"]
const EXPECTED_SFX: Array[String] = [
	"attack_swing", "enemy_hit", "dodge", "player_hurt",
	"chest_open", "loot_pickup", "ability_activate", "ui_click",
]
const ENTRY_IDS: Array[String] = ["entry_01_the_rift", "entry_02_the_core", "entry_03_ruins"]
const ENTRY_TITLES: Array[String] = ["Запись 01: Раскол", "Запись 02: RE:CORE", "Запись 03: Забытые руины"]
const SETTINGS_ROWS: Dictionary = {
	"master_volume": "MasterRow/MasterSlider",
	"music_volume": "MusicRow/MusicSlider",
	"sfx_volume": "SfxRow/SfxSlider",
}

var _failures: Array[String] = []
var _passed: int = 0
var _progression: ProgressionSystem = null
var _core: CoreSystem = null
var _inventory: Node = null
var _save: Node = null
var _audio: Node = null
var _arena: Node2D = null

var _bgm_events: Array[String] = []
var _bgm_stopped_events: int = 0
var _sfx_events: Array[String] = []
var _lore_events: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE / Part 8 - main menu, audio and Archive test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])
	_progression = root.get_node_or_null("Progression") as ProgressionSystem
	_core = root.get_node_or_null("Core") as CoreSystem
	_inventory = root.get_node_or_null("Inventory")
	_save = root.get_node_or_null("SaveManager")
	_audio = root.get_node_or_null("AudioManager")
	_arena = Node2D.new()
	_arena.name = "Stage8Arena"
	root.add_child(_arena)
	if _progression == null or _core == null or _inventory == null or _save == null or _audio == null:
		_failures.append("autoloads Progression / Core / Inventory / SaveManager / AudioManager are missing")
		_finish()
		return
	# Never touch the player's real save file.
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.autosave_enabled = true
	_connect_signals()
	_reset_all()

	_test_project_configuration()
	await _test_audio_assets_and_manager()
	_test_lore_catalog()
	await _test_lore_save_and_new_game()
	await _test_main_menu_and_new_game()
	await _test_archive_ui()
	await _test_dungeon_audio_and_lore()
	await _test_persistence_and_restart()
	await _test_sfx_hooks()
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


func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


func _wait(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	if typeof(json.data) == TYPE_DICTIONARY:
		return json.data as Dictionary
	return {}


func _write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))
		file.close()


func _connect_signals() -> void:
	_audio.bgm_changed.connect(_on_bgm_changed)
	_audio.bgm_stopped.connect(_on_bgm_stopped)
	_audio.sfx_played.connect(_on_sfx_played)
	_save.lore_unlocked.connect(_on_lore_unlocked)


func _on_bgm_changed(track_name: String) -> void:
	_bgm_events.append(track_name)


func _on_bgm_stopped() -> void:
	_bgm_stopped_events += 1


func _on_sfx_played(sfx_name: String) -> void:
	_sfx_events.append(sfx_name)


func _on_lore_unlocked(entry_id: String) -> void:
	_lore_events.append(entry_id)


## Wipes every runtime system back to a fresh profile (no files touched).
func _reset_all() -> void:
	_progression.reset()
	_inventory.reset_to_start()
	_core.reset()
	_save.opened_recipes.clear()
	_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	_save.settings = DEFAULT_SETTINGS.duplicate(true)
	if _audio != null:
		_audio.apply_settings()
		_audio.reset_counters()
	_bgm_events.clear()
	_bgm_stopped_events = 0
	_sfx_events.clear()
	_lore_events.clear()


func _close_modals() -> void:
	for node in get_nodes_in_group("pause_menus"):
		if node.has_method("is_open") and node.has_method("close") and bool(node.call("is_open")):
			node.call("close")


## Removes the current scene without a transition (test isolation).
func _free_current_scene() -> void:
	_close_modals()
	if paused:
		paused = false
	if current_scene != null and is_instance_valid(current_scene):
		var old: Node = current_scene
		current_scene = null
		if old.get_parent() != null:
			old.get_parent().remove_child(old)
		old.queue_free()
	await process_frame


## Waits (idle frames) until current_scene satisfies the predicate.
func _wait_for_scene(predicate: Callable, max_frames: int = 120) -> Node:
	for _i in range(max_frames):
		await process_frame
		if current_scene != null and is_instance_valid(current_scene) and bool(predicate.call(current_scene)):
			return current_scene
	return null


func _clear_arena() -> void:
	for child in _arena.get_children():
		_arena.remove_child(child)
		child.queue_free()
	await process_frame


func _find_module(module_name: String) -> ModuleData:
	for module in _core.available_modules:
		var module_data := module as ModuleData
		if module_data != null and module_data.name == module_name:
			return module_data
	return null


func _strings(values: Array) -> Array[String]:
	var result: Array[String] = []
	for value in values:
		result.append(String(value))
	return result


func _bus_linear(bus_name: String) -> float:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index < 0 or AudioServer.is_bus_mute(index):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))


# ============================================================================
# 1. Project configuration
# ============================================================================

func _test_project_configuration() -> void:
	_section("1/9 Project configuration: main scene, autoloads, Part 8 files")
	_check(String(ProjectSettings.get_setting("application/run/main_scene", "")) == "res://scenes/ui/main_menu.tscn",
			"main scene is the main menu")
	_check(String(ProjectSettings.get_setting("autoload/AudioManager", "")) == "*res://scripts/audio/audio_manager.gd",
			"AudioManager autoload is registered")
	_check(String(ProjectSettings.get_setting("autoload/SaveManager", "")) == "*res://scripts/save_system/save_manager.gd",
			"SaveManager autoload is still registered")
	for autoload_name in ["Core", "Inventory", "Progression", "SaveManager", "AudioManager"]:
		_check(root.get_node_or_null(autoload_name) != null, "autoload /root/%s exists" % autoload_name)
	_check(String(ProjectSettings.get_setting("application/config/version", "")) == "0.9.0",
			"project version is 0.9.0")
	for path in [
		"res://scenes/ui/main_menu.tscn", "res://scripts/ui/main_menu.gd",
		"res://scripts/ui/menu_background.gd", "res://scripts/ui/recore_ui_theme.gd",
		"res://scripts/audio/audio_manager.gd",
		"res://scenes/ui/archive_ui.tscn", "res://scripts/ui/archive_ui.gd",
		"res://resources/lore/lore_entry.gd", "res://resources/lore/archive_entries.gd",
		"res://resources/lore/entries/entry_01_the_rift.tres",
		"res://resources/lore/entries/entry_02_the_core.tres",
		"res://resources/lore/entries/entry_03_ruins.tres",
		"res://tools/generate_audio_assets.py",
	]:
		_check(ResourceLoader.exists(path) or FileAccess.file_exists(path), "file exists: %s" % path)


# ============================================================================
# 2. AudioManager
# ============================================================================

func _test_audio_assets_and_manager() -> void:
	_section("2/9 AudioManager: generated assets, buses, BGM switching, SFX, volumes")
	_check(_audio.has_method("play_bgm") and _audio.has_method("play_sfx") and _audio.has_method("stop_bgm"),
			"AudioManager exposes play_bgm / play_sfx / stop_bgm")
	_check(DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/audio/music"))
			and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/audio/sfx")),
			"assets/audio/music and assets/audio/sfx folders exist")

	# --- Assets ---------------------------------------------------------------
	for key in EXPECTED_TRACKS:
		_check(AUDIO_SCRIPT.TRACKS.has(key), "music track '%s' is registered" % key)
		var path: String = String(AUDIO_SCRIPT.TRACKS.get(key, ""))
		var stream := load(path) as AudioStreamWAV if ResourceLoader.exists(path) else null
		_check(stream != null and stream.get_length() > 8.0, "music track '%s' loads and lasts > 8 s" % key,
				path)
	for key in EXPECTED_SFX:
		_check(AUDIO_SCRIPT.SFX.has(key), "sound effect '%s' is registered" % key)
		var path: String = String(AUDIO_SCRIPT.SFX.get(key, ""))
		var stream := load(path) as AudioStreamWAV if ResourceLoader.exists(path) else null
		_check(stream != null and stream.get_length() > 0.05 and stream.get_length() < 1.5,
				"sound effect '%s' loads and is short" % key, path)

	# --- Buses ----------------------------------------------------------------
	var music_index: int = AudioServer.get_bus_index("Music")
	var sfx_index: int = AudioServer.get_bus_index("SFX")
	_check(music_index >= 0 and sfx_index >= 0, "Music and SFX audio buses exist")
	_check(music_index >= 0 and AudioServer.get_bus_send(music_index) == "Master", "Music bus sends to Master")
	_check(sfx_index >= 0 and AudioServer.get_bus_send(sfx_index) == "Master", "SFX bus sends to Master")

	# --- BGM ------------------------------------------------------------------
	_audio.stop_bgm(0.0)
	_audio.reset_counters()
	_bgm_events.clear()
	_bgm_stopped_events = 0
	_check(_audio.play_bgm("base", 0.0) == true, "play_bgm('base') starts the base track")
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "the base track is playing")
	var first_player: AudioStreamPlayer = _audio.get_active_music_player()
	var first_stream := first_player.stream as AudioStreamWAV
	_check(first_stream != null and first_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD
			and first_stream.loop_begin == 0 and first_stream.loop_end > 1000,
			"music streams are switched to LOOP_FORWARD over the whole file")
	_check(_audio.play_bgm("base", 0.0) == false, "playing the current track again is a no-op")
	_check(_audio.play_bgm("base_ambient", 0.0) == false, "the alias 'base_ambient' resolves to the playing track")
	_check(_audio.get_bgm_switch_count() == 1, "track switch count stays 1 after the no-ops")
	_check(_audio.play_bgm("dungeon", 0.0) == true, "play_bgm('dungeon') switches the track")
	var second_player: AudioStreamPlayer = _audio.get_active_music_player()
	_check(second_player != first_player and second_player.playing and not first_player.playing,
			"instant switch swaps the two music players")
	_check(_audio.get_current_bgm() == "dungeon", "current track is 'dungeon'")
	_check(_audio.play_bgm("unknown_track") == false and _audio.get_current_bgm() == "dungeon",
			"unknown track name is rejected and the current track keeps playing")
	_check(_audio.play_bgm("boss", 0.25) == true, "cross-fade to 'boss' starts")
	var incoming: AudioStreamPlayer = _audio.get_active_music_player()
	_check(incoming == first_player and incoming.playing and incoming.volume_db < -20.0,
			"incoming track starts silent for the cross-fade", "db=%.1f" % incoming.volume_db)
	await _wait(0.5)
	_check(_approx(incoming.volume_db, 0.0, 0.05), "incoming track reaches full volume after the fade",
			"db=%.2f" % incoming.volume_db)
	_check(not second_player.playing, "outgoing track is stopped when the cross-fade finishes")
	_check(_audio.get_current_bgm() == "boss", "current track is 'boss'")
	_check(_audio.resolve_track_name("boss_epic") == "boss" and _audio.resolve_track_name("nope") == "",
			"track name aliases resolve correctly")
	_audio.stop_bgm(0.0)
	_check(_audio.get_current_bgm() == "" and not _audio.is_bgm_playing(), "stop_bgm() stops the music")
	_check(_bgm_events == ["base", "dungeon", "boss"], "bgm_changed fired for each switch", str(_bgm_events))
	_check(_bgm_stopped_events == 1, "bgm_stopped fired once")
	_audio.play_bgm("base", 0.0)
	_audio.stop_bgm(0.2)
	await _wait(0.4)
	_check(not _audio.is_bgm_playing() and _audio.get_current_bgm() == "", "fading stop_bgm() ends in silence")
	_check(_bgm_stopped_events == 2, "bgm_stopped fired again after the fading stop")

	# --- SFX ------------------------------------------------------------------
	_audio.reset_counters()
	_sfx_events.clear()
	for sfx_name in EXPECTED_SFX:
		_check(_audio.play_sfx(sfx_name) == true, "play_sfx('%s') returns true" % sfx_name)
		_check(_audio.get_sfx_play_count(sfx_name) == 1, "play_sfx('%s') counted once" % sfx_name)
	_check(_audio.get_sfx_count() == EXPECTED_SFX.size(), "all 8 sound effects were started")
	_check(_audio.get_last_sfx() == "ui_click", "last played SFX is 'ui_click'")
	_check(_sfx_events == EXPECTED_SFX, "sfx_played fired once per effect in order", str(_sfx_events))
	_check(_audio.play_sfx("no_such_sound") == false and _audio.get_sfx_count() == EXPECTED_SFX.size(),
			"unknown SFX name is rejected without changing counters")

	# --- Settings -> bus volumes ------------------------------------------------
	_save.set_setting("master_volume", 0.5, false)
	_check(_approx(_bus_linear("Master"), 0.5, 0.002) and _approx(float(_audio.get_bus_volume("Master")), 0.5, 0.0001),
			"master_volume 0.5 is applied to the Master bus")
	_save.set_setting("music_volume", 0.25, false)
	_check(_approx(_bus_linear("Music"), 0.25, 0.002) and _approx(float(_audio.get_bus_volume("Music")), 0.25, 0.0001),
			"music_volume 0.25 is applied to the Music bus")
	_save.set_setting("sfx_volume", 0.75, false)
	_check(_approx(_bus_linear("SFX"), 0.75, 0.002) and _approx(float(_audio.get_bus_volume("SFX")), 0.75, 0.0001),
			"sfx_volume 0.75 is applied to the SFX bus")
	_save.set_setting("music_volume", 0.0, false)
	_check(AudioServer.is_bus_mute(music_index) and float(_audio.get_bus_volume("Music")) == 0.0,
			"volume 0 mutes the Music bus")
	_check(_audio.play_sfx("dodge") == true, "SFX still plays while the Music bus is muted")
	_save.set_setting("music_volume", 0.8, false)
	_check(not AudioServer.is_bus_mute(music_index) and _approx(_bus_linear("Music"), 0.8, 0.002),
			"raising the Music volume unmutes the bus")
	_check(_audio.set_bus_volume("NoSuchBus", 1.0) == false, "unknown bus name is rejected")
	_reset_all()
	_check(_approx(_bus_linear("Music"), 0.8, 0.002) and _approx(_bus_linear("SFX"), 0.7, 0.002),
			"defaults (music 0.8, sfx 0.7 — SFX a little quieter than music) are applied again")


# ============================================================================
# 3. Lore catalog
# ============================================================================

func _test_lore_catalog() -> void:
	_section("3/9 Lore catalog: three entries, order, text, unlock conditions")
	ArchiveEntries.reload()
	_check(ArchiveEntries.count() == 3, "catalog holds 3 entries (got %d)" % ArchiveEntries.count())
	_check(ArchiveEntries.get_ids() == ENTRY_IDS, "catalog ids are in display order", str(ArchiveEntries.get_ids()))
	_check(ArchiveEntries.get_starter_ids() == ["entry_01_the_rift"], "only entry 01 is a starter entry")
	_check(ArchiveEntries.get_ids_for_condition(ArchiveEntries.CONDITION_ENTER_DUNGEON) == ["entry_02_the_core"],
			"entry 02 is unlocked by enter_dungeon")
	_check(ArchiveEntries.get_ids_for_condition(ArchiveEntries.CONDITION_DEFEAT_BOSS) == ["entry_03_ruins"],
			"entry 03 is unlocked by defeat_boss")
	_check(ArchiveEntries.get_entry("no_such_entry") == null and ArchiveEntries.has_entry("entry_01_the_rift")
			and not ArchiveEntries.has_entry("no_such_entry"), "unknown ids are rejected by the catalog")

	var expected_conditions: Array[String] = ["start", "enter_dungeon", "defeat_boss"]
	var expected_keywords: Array[String] = ["Раскол", "RE:CORE", "Хранитель Руин"]
	var expected_categories: Array[String] = ["Хроника Раскола", "Технический журнал", "Полевые заметки"]
	for index in range(ENTRY_IDS.size()):
		var entry: LoreEntry = ArchiveEntries.get_entry(ENTRY_IDS[index])
		_check(entry != null, "entry %s loads" % ENTRY_IDS[index])
		if entry == null:
			continue
		_check(entry.id == ENTRY_IDS[index] and entry.title == ENTRY_TITLES[index],
				"entry %d has the expected id and title" % (index + 1), entry.title)
		_check(entry.order == index + 1 and entry.category == expected_categories[index],
				"entry %d has order %d and category '%s'" % [index + 1, index + 1, expected_categories[index]])
		_check(entry.body.length() > 300 and entry.body.contains("\n\n"),
				"entry %d has a multi-paragraph body" % (index + 1), "len=%d" % entry.body.length())
		_check(entry.body.contains(expected_keywords[index]), "entry %d mentions '%s'" % [index + 1, expected_keywords[index]])
		_check(entry.unlock_condition == expected_conditions[index], "entry %d unlock condition is '%s'" % [index + 1, expected_conditions[index]])
		_check(not entry.summary.is_empty() and not entry.unlock_hint.is_empty() and not entry.get_condition_title().is_empty(),
				"entry %d has summary, unlock hint and condition title" % (index + 1))
	_check(ArchiveEntries.get_entries()[0].body.contains("трещина"), "entry 01 describes the rift (Раскол)")
	_check(ArchiveEntries.get_entries()[1].body.contains("модули"), "entry 02 describes the RE:CORE modules")
	_check(ArchiveEntries.get_entries()[2].body.contains("Забытые руины"), "entry 03 describes the Forgotten Ruins")


# ============================================================================
# 4. SaveManager: unlocked_lore + start_new_game
# ============================================================================

func _test_lore_save_and_new_game() -> void:
	_section("4/9 SaveManager: unlocked_lore, autosave gating, old saves, start_new_game")
	await _free_current_scene()
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.autosave_enabled = true
	_reset_all()
	_lore_events.clear()

	_check(_save.get_unlocked_lore() == ["entry_01_the_rift"], "a fresh profile starts with entry 01 only")
	_check(_save.has_lore("entry_01_the_rift") and not _save.has_lore("entry_02_the_core"), "has_lore reflects the starter state")
	_check(_save.unlock_lore("") == false and _save.unlock_lore("no_such_entry") == false,
			"empty and unknown entry ids are rejected")
	_check(_save.unlock_lore("entry_02_the_core") == true, "unlock_lore('entry_02_the_core') opens the entry")
	_check(_save.unlock_lore("entry_02_the_core") == false, "unlocking the same entry twice returns false")
	_check(_save.has_lore("entry_02_the_core") and _lore_events == ["entry_02_the_core"],
			"lore_unlocked fired exactly once", str(_lore_events))
	_check(not FileAccess.file_exists(TEST_SAVE_PATH),
			"autosave from unlock_lore is gated while no game scene is current (test mode)")

	_check(_save.save_game("stage8_lore") == true, "manual save succeeds")
	var saved: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(saved.has("unlocked_lore") and saved["unlocked_lore"] == ["entry_01_the_rift", "entry_02_the_core"],
			"savegame.json contains unlocked_lore in catalog order", str(saved.get("unlocked_lore", [])))
	_check(String(saved.get("reason", "")) == "stage8_lore" and saved.has("settings") and saved.has("progression"),
			"the save keeps its usual sections next to unlocked_lore")

	# Round trip.
	_save.unlocked_lore.clear()
	_check(_save.load_game() == true, "load_game() reads the save back")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift", "entry_02_the_core"], "unlocked_lore is restored after load")

	# Unlock by condition.
	var newly: Array[String] = _save.unlock_lore_by_condition(ArchiveEntries.CONDITION_DEFEAT_BOSS)
	_check(newly == ["entry_03_ruins"], "unlock_lore_by_condition('defeat_boss') unlocks entry 03")
	_check(_save.unlock_lore_by_condition(ArchiveEntries.CONDITION_DEFEAT_BOSS).is_empty(),
			"unlocking the same condition again unlocks nothing")
	_check(_save.get_unlocked_lore() == ENTRY_IDS, "all three entries are open in order")
	_save.save_game("stage8_lore_all")
	_save.unlocked_lore.clear()
	_check(_save.load_game() and _save.get_unlocked_lore() == ENTRY_IDS, "all three entries survive a save/load round trip")

	# Unknown / duplicate ids in a save are filtered; the starter entry is added.
	_write_json(TEST_SAVE_PATH, {
		"version": 1,
		"unlocked_lore": ["entry_02_the_core", "ghost_entry", "entry_02_the_core"],
	})
	_save.unlocked_lore.clear()
	_check(_save.load_game() == true, "a save with unknown lore ids still loads")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift", "entry_02_the_core"],
			"unknown ids are dropped, duplicates removed and the starter entry restored",
			str(_save.get_unlocked_lore()))

	# Old Part 7 save without the unlocked_lore key.
	_write_json(TEST_SAVE_PATH, {"version": 1, "recipes": ["old_recipe"], "settings": {"music_volume": 0.5}})
	_save.unlocked_lore = _strings(ENTRY_IDS)
	_check(_save.load_game() == true, "an old save without unlocked_lore loads")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift"], "old saves start with the starter Archive entry only",
			str(_save.get_unlocked_lore()))
	_check(_save.has_recipe("old_recipe") and _approx(float(_save.settings["music_volume"]), 0.5),
			"the rest of the old save is loaded as before")

	# start_new_game(): resets the runtime systems, keeps settings, writes a new save.
	_reset_all()
	_save.delete_save(true)
	var starter_items: Dictionary = _inventory.items.duplicate(true)
	_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	_inventory.add_item("scrap_metal", 3)
	_core.equip(0, _find_module("Pulse"))
	_progression.add_xp(60)
	_save.opened_recipes.append("old_recipe")
	_check(_save.unlock_lore("entry_02_the_core") and _save.unlock_lore("entry_03_ruins"), "entries 02 and 03 are open before the reset")
	_save.set_setting("music_volume", 0.3, false)
	_save.save_game("before_new_game")
	_check(_save.start_new_game() == true, "start_new_game() succeeds")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift"], "new game resets the Archive to the starter entry")
	_check(_inventory.items == starter_items and _inventory.get_quantity("scrap_metal") == 0, "new game resets the inventory")
	_check(_progression.level == 1 and _progression.xp == 0 and _progression.skill_points == 0, "new game resets progression")
	_check(_core.get_slot(0) == null and _core.energy == _core.max_energy, "new game clears the core slots and refills energy")
	_check(_save.opened_recipes.is_empty(), "new game clears opened recipes")
	_check(_approx(float(_save.settings["music_volume"]), 0.3), "new game keeps the volume settings")
	_check(_save.has_save() and not _save.has_backup(), "new game leaves a fresh save and no backup of the old one")
	var fresh: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(fresh.get("reason", "")) == "new_game" and fresh.get("unlocked_lore", []) == ["entry_01_the_rift"],
			"the fresh save is written with reason 'new_game' and the starter entry", str(fresh.get("reason", "")))


# ============================================================================
# 5. Main menu
# ============================================================================

func _test_main_menu_and_new_game() -> void:
	_section("5/9 Main menu: buttons, settings, new game (with confirmation), continue")
	await _free_current_scene()
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.autosave_enabled = true
	_reset_all()
	_check(not FileAccess.file_exists(TEST_SAVE_PATH), "no savegame.json before the first game")

	var menu := MENU_SCENE.instantiate() as Control
	root.add_child(menu)
	current_scene = menu
	await _step(2)
	_check(not menu.is_continue_available() and (menu.get_node("MenuColumn/ContinueButton") as Button).disabled,
			"without savegame.json 'Продолжить' is disabled")
	_check((menu.get_node("MenuColumn/NewGameButton") as Button).text == "Новая игра"
			and (menu.get_node("MenuColumn/ContinueButton") as Button).text == "Продолжить"
			and (menu.get_node("MenuColumn/SettingsButton") as Button).text == "Настройки"
			and (menu.get_node("MenuColumn/QuitButton") as Button).text == "Выход",
			"the menu has the four required buttons with the required labels")
	_check(menu.theme != null and menu.theme.default_font is SystemFont,
			"the menu uses the shared monospace RE:CORE theme")
	_check((menu.get_node("MenuColumn/TitleBlock/LogoLabel") as Label).text == "RE:CORE", "the RE:CORE logo is shown")
	var background: Control = menu.get_node("Background") as Control
	_check(background != null and background.get_script() != null
			and (background.get("_stars") as Array).size() > 50
			and (background.get("_motes") as Array).size() > 30
			and (background.get("_rift_line") as PackedVector2Array).size() > 5,
			"the animated background built stars, motes, hills and the rift")
	_check(not menu.is_settings_open() and not menu.is_confirm_open(), "overlays are hidden on start")
	_check(_audio.get_current_bgm() == "menu" and _audio.is_bgm_playing(), "menu music 'menu' plays")
	_sfx_events.clear()
	_check(menu.continue_game() == false and current_scene == menu, "continue_game() without a save is rejected")
	_check(not paused and not menu.is_confirm_open(), "a rejected continue keeps the menu state")
	_check(menu.get_status_text().contains("не найдено"), "status line explains that there is no save", menu.get_status_text())

	# --- Settings overlay ---------------------------------------------------------
	var settings_root: String = "SettingsOverlay/Panel/Margin/Layout/"
	menu.call("_on_settings_pressed")
	await _step(1)
	_check(menu.is_settings_open(), "Настройки opens the settings panel")
	_check(_sfx_events.has("ui_click"), "UI buttons play the 'ui_click' sound")
	var sliders: Dictionary = {}
	for key in SETTINGS_ROWS:
		sliders[key] = menu.get_node(settings_root + String(SETTINGS_ROWS[key])) as HSlider
	_check(_approx(sliders["master_volume"].value, 100.0, 0.01) and _approx(sliders["music_volume"].value, 80.0, 0.01)
			and _approx(sliders["sfx_volume"].value, 70.0, 0.01),
			"sliders show the current volumes (100 / 80 / 70)", "%s / %s / %s" % [sliders["master_volume"].value, sliders["music_volume"].value, sliders["sfx_volume"].value])
	sliders["master_volume"].value = 40.0
	sliders["music_volume"].value = 55.0
	sliders["sfx_volume"].value = 65.0
	await _step(1)
	_check(_approx(float(_save.settings["master_volume"]), 0.4) and _approx(float(_save.settings["music_volume"]), 0.55)
			and _approx(float(_save.settings["sfx_volume"]), 0.65),
			"sliders write 0.40 / 0.55 / 0.65 into SaveManager.settings")
	_check(_approx(_bus_linear("Master"), 0.4, 0.002) and _approx(_bus_linear("Music"), 0.55, 0.002)
			and _approx(_bus_linear("SFX"), 0.65, 0.002),
			"all three buses follow the sliders immediately",
			"%.3f / %.3f / %.3f" % [_bus_linear("Master"), _bus_linear("Music"), _bus_linear("SFX")])
	_check((menu.get_node(settings_root + "MasterRow/MasterValue") as Label).text == "40%"
			and (menu.get_node(settings_root + "MusicRow/MusicValue") as Label).text == "55%"
			and (menu.get_node(settings_root + "SfxRow/SfxValue") as Label).text == "65%",
			"value labels show the new percentages")
	_check(not FileAccess.file_exists(TEST_SAVE_PATH),
			"moving sliders without a profile does not create savegame.json")
	sliders["music_volume"].value = 0.0
	await _step(1)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")) and float(_audio.get_bus_volume("Music")) == 0.0,
			"Music slider at 0% mutes the Music bus")
	sliders["music_volume"].value = 55.0
	await _step(1)
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Music"))
			and _approx(_bus_linear("Music"), 0.55, 0.002), "raising the Music slider unmutes the bus")
	var cancel_event := InputEventAction.new()
	cancel_event.action = "ui_cancel"
	cancel_event.pressed = true
	menu.call("_unhandled_input", cancel_event)
	await _step(1)
	_check(not menu.is_settings_open(), "Esc closes the settings panel")
	_check(_audio.get_current_bgm() == "menu", "the menu music keeps playing behind the settings panel")

	# --- Новая игра without a save starts immediately -------------------------------
	_bgm_events.clear()
	_check(menu.start_new_game() == true, "start_new_game() is accepted")
	var hub := await _wait_for_scene(func(node: Node) -> bool: return node is BaseHub) as BaseHub
	_check(hub != null, "Новая игра opens the base hub")
	if hub == null:
		return
	await _step(3)
	_check(not is_instance_valid(menu), "the menu scene was freed after the transition")
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music starts in the hub")
	_check(_bgm_events.has("base"), "bgm_changed('base') was emitted")
	_check(_save.has_save(), "Новая игра wrote a savegame.json")
	var new_save: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(new_save.get("reason", "")) == "base_enter", "the hub autosaved on entering ('base_enter')",
			str(new_save.get("reason", "")))
	_check(new_save.get("unlocked_lore", []) == ["entry_01_the_rift"], "the new save contains only the starter Archive entry")
	_check(_approx(float(new_save["settings"]["master_volume"]), 0.4, 0.002)
			and _approx(float(new_save["settings"]["music_volume"]), 0.55, 0.002)
			and _approx(float(new_save["settings"]["sfx_volume"]), 0.65, 0.002),
			"volume settings chosen in the menu are stored in the new save",
			str(new_save.get("settings", {})))
	_check(_approx(float(_audio.get_bus_volume("Music")), 0.55, 0.0001), "menu volume changes stay active after starting")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift"] and _progression.level == 1 and _inventory.get_quantity("scrap_metal") == 0,
			"the new profile is fresh (starter lore, level 1, starting inventory)")

	# Make some progress in the base, then save a continue point.
	_inventory.add_item("scrap_metal", 3)
	_progression.add_xp(20)
	_check(_save.unlock_lore("entry_02_the_core") == true, "unlock_lore in the base opens entry 02")
	await _step(1)
	var after_unlock: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(String(after_unlock.get("reason", "")) == "lore_unlocked", "unlocking lore inside a running scene autosaves ('lore_unlocked')",
			str(after_unlock.get("reason", "")))
	_check(after_unlock.get("unlocked_lore", []) == ["entry_01_the_rift", "entry_02_the_core"],
			"unlocked_lore is written to savegame.json by the autosave", str(after_unlock.get("unlocked_lore", [])))

	# --- "Relaunch": the menu sees the save; Новая игра asks for confirmation ---------
	await _free_current_scene()
	var menu2 := MENU_SCENE.instantiate() as Control
	root.add_child(menu2)
	current_scene = menu2
	await _step(2)
	_check(menu2.is_continue_available() and not (menu2.get_node("MenuColumn/ContinueButton") as Button).disabled,
			"with savegame.json present 'Продолжить' is enabled")
	_check(menu2.get_status_text().contains("уровень 1") and menu2.get_status_text().contains("2 / 3"),
			"the menu shows the saved profile summary", menu2.get_status_text())
	_check(_audio.get_current_bgm() == "menu", "menu music plays in the relaunched menu")
	menu2.call("_on_new_game_pressed")
	await _step(1)
	_check(menu2.is_confirm_open() and current_scene == menu2, "Новая игра with an existing save asks for confirmation")
	(menu2.get_node("ConfirmOverlay/Panel/Margin/Layout/Buttons/CancelButton") as Button).pressed.emit()
	await _step(1)
	_check(not menu2.is_confirm_open() and _save.has_lore("entry_02_the_core")
			and _inventory.get_quantity("scrap_metal") == 3, "Отмена keeps the save and the progress")
	menu2.call("_on_new_game_pressed")
	await _step(1)
	(menu2.get_node("ConfirmOverlay/Panel/Margin/Layout/Buttons/ConfirmButton") as Button).pressed.emit()
	var hub2 := await _wait_for_scene(func(node: Node) -> bool: return node is BaseHub) as BaseHub
	_check(hub2 != null, "confirming Новая игра opens the base hub")
	if hub2 == null:
		return
	await _step(3)
	_check(not is_instance_valid(menu2), "the menu scene was freed after the confirmed new game")
	_check(_save.get_unlocked_lore() == ["entry_01_the_rift"], "confirmed new game resets the Archive to the starter entry")
	_check(_inventory.get_quantity("scrap_metal") == 0, "confirmed new game resets the inventory")
	_check(_progression.level == 1 and _progression.xp == 0, "confirmed new game resets progression")
	_check(_save.opened_recipes.is_empty(), "confirmed new game clears opened recipes")
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music plays after the confirmed new game")
	var reset_save: Dictionary = _read_json(TEST_SAVE_PATH)
	_check(reset_save.get("unlocked_lore", []) == ["entry_01_the_rift"] and String(reset_save.get("reason", "")) == "base_enter",
			"the reset profile is on disk (reason 'base_enter')", str(reset_save.get("reason", "")))
	_check(_approx(float(_save.settings["music_volume"]), 0.55, 0.002) and _approx(float(_audio.get_bus_volume("Music")), 0.55, 0.0001),
			"volume settings survive Новая игра")

	# --- Продолжить restores a saved profile -------------------------------------------
	_inventory.add_item("energy_cell", 2)
	_progression.add_xp(70)
	_save.unlock_lore("entry_02_the_core")
	_save.set_setting("music_volume", 0.35)
	_save.save_game("stage8_continue_point")
	await _step(1)
	var expected_level: int = _progression.level
	var expected_xp: int = _progression.xp
	var expected_cells: int = _inventory.get_quantity("energy_cell")
	var expected_unlocked: Array = _save.get_unlocked_lore()
	_check(expected_level == 2 and expected_xp == 20, "the continue point has level 2 / 20 XP", "level=%d xp=%d" % [expected_level, expected_xp])
	await _free_current_scene()
	_audio.stop_bgm(0.0)
	await _step(1)
	var menu3 := MENU_SCENE.instantiate() as Control
	root.add_child(menu3)
	current_scene = menu3
	await _step(2)
	_check(menu3.is_continue_available() and menu3.get_status_text().contains("уровень 2"), "the reloaded menu shows the level 2 profile", menu3.get_status_text())
	_check(_audio.get_current_bgm() == "menu", "menu music plays before continuing")
	_check(menu3.continue_game() == true, "continue_game() is accepted")
	var hub3 := await _wait_for_scene(func(node: Node) -> bool: return node is BaseHub) as BaseHub
	_check(hub3 != null, "Продолжить opens the base hub")
	if hub3 == null:
		return
	await _step(3)
	_check(not is_instance_valid(menu3), "the menu scene was freed after continuing")
	_check(_inventory.get_quantity("energy_cell") == expected_cells and _inventory.get_quantity("scrap_metal") == 0,
			"Продолжить restores the inventory")
	_check(_progression.level == expected_level and _progression.xp == expected_xp, "Продолжить restores level and XP")
	_check(_save.get_unlocked_lore() == expected_unlocked and _save.has_lore("entry_02_the_core"),
			"Продолжить restores the unlocked Archive entries")
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music plays after continuing")
	_check(_approx(float(_save.settings["music_volume"]), 0.35, 0.002) and _approx(_bus_linear("Music"), 0.35, 0.002),
			"the saved music volume is loaded and applied to the Music bus")
	_check(String(_read_json(TEST_SAVE_PATH).get("reason", "")) == "base_enter", "continuing autosaves 'base_enter'")


# ============================================================================
# 6. Archive UI
# ============================================================================

func _test_archive_ui() -> void:
	_section("6/9 Archive UI: open entries list, reader, locked hints, pause integration")
	var hub := current_scene as BaseHub
	_check(hub != null, "the base hub is the current scene for the Archive tests")
	if hub == null:
		return
	var archive := hub.get_node_or_null("ArchiveUI")
	_check(archive != null and archive.is_in_group("pause_menus"), "ArchiveUI is part of the hub and joins pause_menus")
	if archive == null:
		return
	_check(not archive.is_open() and not (archive.get_node("Root") as Control).visible, "the Archive is closed by default")
	_check(hub.get_station("archive") != null and hub.get_station("archive").subtitle == "Записи о Расколе",
			"the Archive station subtitle describes the lore reader")
	var archive_button := archive.get_node("Root/Panel/Margin/Layout/Footer/CloseButton") as Button
	_check(archive_button != null and archive_button.text == "Закрыть", "the Archive has a close button")

	# Unlock the third entry through the boss condition and open the station.
	var newly: Array[String] = _save.unlock_lore_by_condition(ArchiveEntries.CONDITION_DEFEAT_BOSS)
	_check(newly == ["entry_03_ruins"], "defeat_boss unlocks entry 03")
	await _step(1)
	_check(_read_json(TEST_SAVE_PATH).get("unlocked_lore", []) == ENTRY_IDS, "all three entries are now in the save")
	_check(hub.activate_station("archive") == true, "activate_station('archive') is handled")
	await process_frame
	_check(archive.is_open() and paused and hub.is_modal_open() and (archive.get_node("Root") as Control).visible,
			"the Archive station opens the Archive UI and pauses the game")
	var listed: Array[String] = archive.get_listed_ids()
	_check(listed == ENTRY_IDS, "the list shows all open entries in catalog order", str(listed))
	var entry_list := archive.get_node("Root/Panel/Margin/Layout/Body/LeftColumn/ListScroll/EntryList") as Node
	_check(archive.get_entry_button_count() == 3 and entry_list.get_child_count() == 3, "three entry buttons were created")
	_check((archive.get_node("Root/Panel/Margin/Layout/Header/CounterLabel") as Label).text == "Открыто: 3 / 3",
			"the counter shows 'Открыто: 3 / 3'")
	_check(archive.get_selected_entry_id() == "entry_01_the_rift" and archive.get_reading_title() == "Запись 01: Раскол",
			"the first entry is selected when the Archive opens")
	_check(archive.get_reading_text() == ArchiveEntries.get_entry("entry_01_the_rift").body,
			"the reader shows the full body text of the selected entry")
	_check(archive.get_reading_meta().contains("ХРОНИКА РАСКОЛА") and archive.get_reading_meta().contains("Запись 1 из 3"),
			"the reader meta line shows the category and position", archive.get_reading_meta())
	_check(archive.get_locked_note_text() == "Все записи Архива открыты.", "with everything unlocked the note says so")

	# Click the third entry button.
	var button_03 := entry_list.get_node_or_null("Entry_entry_03_ruins") as Button
	_check(button_03 != null, "entry 03 has a button in the list")
	if button_03 != null:
		button_03.pressed.emit()
		await process_frame
		_check(archive.get_selected_entry_id() == "entry_03_ruins" and archive.get_reading_title() == "Запись 03: Забытые руины",
				"pressing an entry button shows that entry in the reader")
		_check(archive.get_reading_text().contains("Хранитель Руин") and archive.get_reading_meta().contains("Запись 3 из 3"),
				"the reader shows entry 03 text and position")
	_check(archive.select_entry("entry_02_the_core") == true and archive.get_reading_title() == "Запись 02: RE:CORE",
			"select_entry('entry_02_the_core') switches the reader")
	_check(archive.get_reading_text().contains("RE:CORE") and archive.get_reading_text().contains("модули"),
			"entry 02 text is readable in the reader")
	_check(archive.select_entry("missing_entry") == false and archive.get_selected_entry_id() == "entry_02_the_core",
			"selecting an unknown entry is rejected")
	archive.close()
	await _step(1)
	_check(not archive.is_open() and not paused and not hub.is_modal_open(), "closing the Archive resumes the game")

	# Locked entries: only the starter entry is listed, locked hints explain the rest.
	_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	_save.save_game("stage8_archive_locked")
	archive.open()
	await process_frame
	_check(archive.get_listed_ids() == ["entry_01_the_rift"] and archive.get_entry_button_count() == 1,
			"locked entries are absent from the list")
	_check((archive.get_node("Root/Panel/Margin/Layout/Header/CounterLabel") as Label).text == "Открыто: 1 / 3",
			"the counter shows 'Открыто: 1 / 3'")
	var note: String = archive.get_locked_note_text()
	_check(note.contains("Закрыто записей: 2") and note.contains("Запись 02: RE:CORE") and note.contains("первом входе")
			and note.contains("Запись 03: Забытые руины") and note.contains("после победы над Хранителем Руин"),
			"the reader lists the locked entries with their unlock hints", note)
	_check(archive.select_entry("entry_02_the_core") == false and archive.get_reading_title() == "Запись 01: Раскол",
			"a locked entry cannot be selected")
	# Opening another modal closes the Archive (pause_menus group).
	hub.activate_station("core")
	await process_frame
	_check(not archive.is_open() and paused and (hub.get_node("CoreUI") as CanvasLayer).is_open(),
			"opening the Core menu closes the Archive")
	_close_modals()
	await process_frame
	_check(not archive.is_open() and not paused, "closing the Core menu resumes the game")
	# Restore the starter-only profile as the starting point for the dungeon test.
	_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	_save.save_game("stage8_dungeon_start")
	await _step(1)


# ============================================================================
# 7. Base -> dungeon -> boss -> base: BGM zones + lore unlocks
# ============================================================================

func _test_dungeon_audio_and_lore() -> void:
	_section("7/9 Base -> dungeon -> boss room -> base: music zones and Archive unlocks")
	var hub := current_scene as BaseHub
	_check(hub != null and _audio.get_current_bgm() == "base", "the base hub is playing the 'base' track")
	if hub == null:
		return
	_audio.reset_counters()
	_bgm_events.clear()
	_check(hub.activate_station("terminal") == true, "the terminal station opens its form")
	await process_frame
	var terminal: CanvasLayer = hub.get_node("TerminalUI")
	terminal.set_seed_text("2025")
	_check(terminal.select_room_count(6) == true, "room count 6 can be selected")
	_check(terminal.start_expedition() == true, "a valid expedition form starts the expedition")
	var dungeon := await _wait_for_scene(func(node: Node) -> bool: return node is DungeonManager) as DungeonManager
	_check(dungeon != null, "the expedition opens the dungeon scene")
	if dungeon == null:
		return
	await _step(4)
	_check(dungeon.current_seed == 2025 and int(dungeon.dungeon_data.get("room_count", 0)) == 6,
			"the dungeon uses seed 2025 and 6 rooms")
	_check(_audio.get_current_bgm() == "dungeon" and _audio.is_bgm_playing(), "dungeon music plays in the dungeon",
			_audio.get_current_bgm())
	_check(_bgm_events.has("dungeon"), "bgm_changed('dungeon') was emitted")
	_check(_save.has_lore("entry_02_the_core") and not _save.has_lore("entry_03_ruins"),
			"entering the dungeon unlocks 'Запись 02: RE:CORE' (and not entry 03 yet)")
	await _step(3)
	var saved_after_enter: Dictionary = _read_json(TEST_SAVE_PATH)
	_check((saved_after_enter.get("unlocked_lore", []) as Array).has("entry_02_the_core"),
			"the entry 02 unlock is autosaved right after entering the dungeon", str(saved_after_enter.get("reason", "")))

	# Boss room: boss music while the Ruin Guardian lives.
	var boss_room_index: int = int(dungeon.dungeon_data["boss_room"])
	var boss_room: Dictionary = dungeon.dungeon_data["rooms"][boss_room_index]
	var boss_center: Vector2 = (boss_room["rect"] as Rect2).get_center()
	var boss := dungeon.get_boss()
	_check(boss != null and boss is RuinGuardianBoss, "the dungeon contains the Ruin Guardian boss")
	if boss == null:
		return
	var player := dungeon.get_node("Player") as PlayerController
	player.teleport_to(boss_center)
	await _step(2)
	_check(dungeon.get_current_room_index() == boss_room_index, "the player is tracked inside the boss room")
	_check(_audio.get_current_bgm() == "boss" and _audio.is_bgm_playing(), "boss music plays in the boss room",
			_audio.get_current_bgm())
	_check(dungeon.get_current_bgm_track() == "boss", "DungeonManager reports the boss zone")
	player.teleport_to(dungeon.get_start_position())
	await _step(2)
	_check(dungeon.get_current_room_index() == int(dungeon.dungeon_data["start_room"]), "the player is back in the start room")
	_check(_audio.get_current_bgm() == "dungeon", "leaving the boss room returns to the dungeon track", _audio.get_current_bgm())
	player.teleport_to(boss_center)
	await _step(2)
	_check(_audio.get_current_bgm() == "boss", "boss music resumes when the boss room is entered again", _audio.get_current_bgm())

	# Defeating the boss unlocks entry 03 and ends the boss music.
	boss.die()
	await _step(2)
	_check(boss.is_dead(), "the boss is dead")
	_check(_save.has_lore("entry_03_ruins") and _save.get_unlocked_lore() == ENTRY_IDS,
			"defeating the boss unlocks 'Запись 03: Забытые руины'")
	_check(_audio.get_current_bgm() == "dungeon", "boss music ends when the boss dies", _audio.get_current_bgm())
	var saved_after_boss: Dictionary = _read_json(TEST_SAVE_PATH)
	_check((saved_after_boss.get("unlocked_lore", []) as Array) == ENTRY_IDS,
			"the entry 03 unlock is autosaved", str(saved_after_boss.get("reason", "")))
	_check((saved_after_boss.get("equipment", {}) as Dictionary).size() > 0 and saved_after_boss.has("progression"),
			"the lore autosave is a full valid save")

	# Exit portal: back to the base, base track, all entries listed in the Archive.
	player.teleport_to(dungeon.get_exit_position())
	var hub_back := await _wait_for_scene(func(node: Node) -> bool: return node is BaseHub) as BaseHub
	_check(hub_back != null, "the exit portal returns the player to the base hub")
	if hub_back == null:
		return
	await _step(3)
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music returns after the expedition",
			_audio.get_current_bgm())
	_check(_save.get_unlocked_lore() == ENTRY_IDS, "all three entries stay unlocked after the expedition")
	var archive := hub_back.get_node("ArchiveUI")
	archive.open()
	await process_frame
	_check(archive.get_listed_ids() == ENTRY_IDS, "the Archive on the base lists all three entries after the expedition",
			str(archive.get_listed_ids()))
	_check(archive.select_entry("entry_03_ruins") and archive.get_reading_text() == ArchiveEntries.get_entry("entry_03_ruins").body,
			"entry 03 unlocked by the boss can be read in the base Archive")
	archive.close()
	await _step(1)


# ============================================================================
# 8. SFX hooks
# ============================================================================

func _test_sfx_hooks() -> void:
	_section("9/9 SFX hooks: attack, enemy hit, dodge, damage, ability, chest, loot")
	await _free_current_scene()
	await _clear_arena()
	_reset_all()
	_audio.reset_counters()
	var player := PLAYER_SCENE.instantiate() as PlayerController
	_arena.add_child(player)
	player.teleport_to(Vector2(600.0, 400.0))
	await _step(3)

	# Melee swing + hit on a real Scout placed along the player's facing line.
	var facing: Vector2 = Vector2.RIGHT.rotated(player.rotation)
	_check(facing.length() > 0.99, "the player has a valid facing direction")
	var scout := SCOUT_SCENE.instantiate() as BaseEnemy
	_arena.add_child(scout)
	await _step(1)
	facing = Vector2.RIGHT.rotated(player.rotation)
	scout.global_position = player.global_position + facing * 42.0
	await _step(1)
	player._try_start_attack()
	_check(_audio.get_sfx_play_count("attack_swing") == 1 and _audio.get_last_sfx() == "attack_swing",
			"starting an attack plays 'attack_swing'")
	await _step(6)
	_check(scout.health < scout.get_max_health(), "the melee swing hit the Scout", "hp=%d / %d" % [scout.health, scout.get_max_health()])
	_check(_audio.get_sfx_play_count("enemy_hit") >= 1, "hitting an enemy plays 'enemy_hit'",
			"count=%d" % _audio.get_sfx_play_count("enemy_hit"))

	# Dodge.
	await _step(24)
	player._try_start_dodge()
	_check(player.is_dodging() and _audio.get_sfx_play_count("dodge") == 1 and _audio.get_last_sfx() == "dodge",
			"dodging plays 'dodge'")
	await _step(40)

	# Taking damage.
	var health_before: int = player.health
	_check(player.take_damage(5) == true and player.health == health_before - 5, "the player took 5 damage")
	_check(_audio.get_sfx_play_count("player_hurt") == 1 and _audio.get_last_sfx() == "player_hurt",
			"taking damage plays 'player_hurt'")

	# Ability activation (slot Q with the Pulse module installed).
	var pulse: ModuleData = _find_module("Pulse")
	_check(pulse != null, "the Pulse module is available")
	_core.reset()
	_core.equip(0, pulse)
	_check(player._try_use_ability(0) == true, "the slot-0 ability activates")
	_check(_audio.get_sfx_play_count("ability_activate") == 1 and _audio.get_last_sfx() == "ability_activate",
			"activating an ability plays 'ability_activate'")
	_core.reset()
	var ability_sounds: int = _audio.get_sfx_play_count("ability_activate")
	_check(player._try_use_ability(1) == false and _audio.get_sfx_play_count("ability_activate") == ability_sounds,
			"an empty / rejected ability plays no activation sound")

	# Chest opening.
	var chest := CHEST_SCENE.instantiate() as Chest
	_arena.add_child(chest)
	chest.position = player.global_position + Vector2(34.0, 0.0)
	await _step(2)
	_check(chest.open() == true and _audio.get_sfx_play_count("chest_open") == 1 and _audio.get_last_sfx() == "chest_open",
			"opening a chest plays 'chest_open'")
	_check(chest.open() == false and _audio.get_sfx_play_count("chest_open") == 1, "an already opened chest plays no second sound")

	# Loot pickup.
	var scrap_before: int = _inventory.get_quantity("scrap_metal")
	var pickup_before: int = _audio.get_sfx_play_count("loot_pickup")
	var drop := LOOT_DROP_SCENE.instantiate() as LootDrop
	drop.setup("scrap_metal", 1)
	_arena.add_child(drop)
	drop.global_position = player.global_position
	await _step(4)
	_check(_inventory.get_quantity("scrap_metal") >= scrap_before + 1, "the loot drop was collected")
	_check(_audio.get_sfx_play_count("loot_pickup") > pickup_before and _audio.get_last_sfx() == "loot_pickup",
			"picking up loot plays 'loot_pickup'", "last=%s" % _audio.get_last_sfx())
	_check(_audio.get_sfx_count() >= 7, "all hooked sound effects were started at least once", "total=%d" % _audio.get_sfx_count())

	await _clear_arena()
	_reset_all()


# ============================================================================
# 9. Relaunch / persistence
# ============================================================================

func _test_persistence_and_restart() -> void:
	_section("8/9 Relaunch: menu shows the saved profile, Продолжить restores everything")
	var hub := current_scene as BaseHub
	_check(hub != null, "the base hub is current after the dungeon run")
	if hub == null:
		return
	await _step(2)
	# Change a volume through the settings API: it is applied and autosaved.
	_save.set_setting("music_volume", 0.35, true)
	await _step(1)
	_check(_approx(_bus_linear("Music"), 0.35, 0.002), "changing music_volume inside the base applies immediately")
	_check(String(_read_json(TEST_SAVE_PATH).get("reason", "")) == "settings", "changing a setting inside the base autosaves ('settings')")
	var expected_unlocked: Array = _save.get_unlocked_lore()
	var expected_level: int = _progression.level
	var expected_xp: int = _progression.xp
	var expected_items: Dictionary = _inventory.items.duplicate(true)
	_check(expected_unlocked == ENTRY_IDS and expected_unlocked.size() == 3, "three Archive entries are unlocked before the relaunch")

	# Simulate a relaunch: drop the running scene, stop the music, open the menu.
	await _free_current_scene()
	_audio.stop_bgm(0.0)
	await _step(1)
	var menu := MENU_SCENE.instantiate() as Control
	root.add_child(menu)
	current_scene = menu
	await _step(2)
	_check(menu.is_continue_available() and not (menu.get_node("MenuColumn/ContinueButton") as Button).disabled,
			"after the relaunch 'Продолжить' is available")
	_check(menu.get_status_text().contains("уровень %d" % expected_level) and menu.get_status_text().contains("3 / 3"),
			"the menu summary shows the saved level and 3 / 3 Archive entries", menu.get_status_text())
	_check(_audio.get_current_bgm() == "menu" and _audio.is_bgm_playing(), "menu music plays after the relaunch")
	_check(menu.continue_game() == true, "continue_game() is accepted after the relaunch")
	var hub2 := await _wait_for_scene(func(node: Node) -> bool: return node is BaseHub) as BaseHub
	_check(hub2 != null, "Продолжить opens the base hub after the relaunch")
	if hub2 == null:
		return
	await _step(3)
	_check(_save.get_unlocked_lore() == expected_unlocked and _save.get_unlocked_lore().size() == 3,
			"all unlocked Archive entries survive a relaunch")
	_check(_progression.level == expected_level and _progression.xp == expected_xp, "level and XP survive a relaunch")
	_check(_inventory.items == expected_items, "the inventory survives a relaunch")
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music plays after continuing")
	_check(_approx(float(_save.settings["music_volume"]), 0.35, 0.002) and _approx(_bus_linear("Music"), 0.35, 0.002),
			"the music volume saved before the relaunch is restored and applied to the Music bus",
			"setting=%.3f bus=%.3f" % [float(_save.settings["music_volume"]), _bus_linear("Music")])
	var archive := hub2.get_node("ArchiveUI")
	archive.open()
	await process_frame
	_check(archive.get_listed_ids() == ENTRY_IDS, "after the relaunch the Archive still lists all three entries")
	_check(archive.select_entry("entry_03_ruins") and archive.get_reading_text() == ArchiveEntries.get_entry("entry_03_ruins").body,
			"entry 03 is still readable after the relaunch")
	archive.close()
	await _step(1)


# ============================================================================
# Cleanup
# ============================================================================

func _cleanup() -> void:
	print("\n[cleanup]")
	await _free_current_scene()
	await _clear_arena()
	if _audio.bgm_changed.is_connected(_on_bgm_changed):
		_audio.bgm_changed.disconnect(_on_bgm_changed)
	if _audio.bgm_stopped.is_connected(_on_bgm_stopped):
		_audio.bgm_stopped.disconnect(_on_bgm_stopped)
	if _audio.sfx_played.is_connected(_on_sfx_played):
		_audio.sfx_played.disconnect(_on_sfx_played)
	if _save.lore_unlocked.is_connected(_on_lore_unlocked):
		_save.lore_unlocked.disconnect(_on_lore_unlocked)
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.autosave_enabled = true
	_save.settings = DEFAULT_SETTINGS.duplicate(true)
	_save.opened_recipes.clear()
	_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	_progression.reset()
	_inventory.reset_to_start()
	_core.reset()
	_audio.stop_bgm(0.0)
	_audio.stop_all_sfx()
	_audio.apply_settings()
	_audio.reset_counters()
	# --fixed-fps makes simulated time pass much faster than real time, while
	# the audio thread releases stopped playbacks in real time; give it a
	# moment so the engine exits without "resources still in use" warnings.
	OS.delay_msec(200)
	await _step(2)
	# The real save must be untouched by this test.
	_check(not FileAccess.file_exists(TEST_SAVE_PATH), "the temporary test save was removed")
