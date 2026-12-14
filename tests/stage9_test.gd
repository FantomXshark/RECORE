extends SceneTree
## Automated test for RE:CORE / Part 9 (final Vertical Slice polish).
##
## Run from the project folder:
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage9_test.gd
##
## Covers:
##   1. Project / export configuration: version, new autoloads, cursor and
##      icon assets, Windows Desktop export preset.
##   2. Bulletproof SaveManager: auto-created save directory, no leftover .tmp
##      on success or failure, fallback folder when the primary location is
##      blocked, loading from the fallback, cleanup of both locations.
##   3. AudioManager: fade_out_bgm / fade_in_bgm, balanced SFX default.
##   4. SceneTransition: fade-to-black delays the scene swap, music fades out,
##      fade-in completes and releases the transition, missing scene rejected.
##   5. PlayerController: damage screen shake (2-4 px, decays to zero),
##      "screen_shake" setting respected, i-frame shield ring blinks.
##   6. CursorManager: four cursor textures loaded, custom reticle installed.

const TEST_SAVE_PATH: String = "user://stage9_test_save.json"
const BLOCKER_PATH: String = "user://stage9_blocker"
const MENU_SCENE_PATH: String = "res://scenes/ui/main_menu.tscn"
const HUB_SCENE_PATH: String = "res://scenes/base/base_hub.tscn"
const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")

var _failures: Array[String] = []
var _passed: int = 0
var _save: Node = null
var _audio: Node = null
var _transition: Node = null
var _cursor: Node = null
var _progression: ProgressionSystem = null
var _inventory: Node = null
var _core: CoreSystem = null

var _transition_finished: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE / Part 9 - final polish test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])
	_progression = root.get_node_or_null("Progression") as ProgressionSystem
	_inventory = root.get_node_or_null("Inventory")
	_core = root.get_node_or_null("Core") as CoreSystem
	_save = root.get_node_or_null("SaveManager")
	_audio = root.get_node_or_null("AudioManager")
	_transition = root.get_node_or_null("SceneTransition")
	_cursor = root.get_node_or_null("CursorManager")
	if _progression == null or _inventory == null or _core == null or _save == null or _audio == null \
			or _transition == null or _cursor == null:
		_failures.append("required autoloads are missing")
		_finish()
		return
	_save.save_path = TEST_SAVE_PATH
	_save.delete_save(true)
	_save.settings = _save.DEFAULT_SETTINGS.duplicate(true)
	_progression.reset()
	_inventory.reset_to_start()
	_core.reset()

	_test_configuration()
	_test_save_manager()
	await _test_audio()
	await _test_scene_transition()
	await _test_player_polish()
	_test_cursor()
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


# --- Helpers -----------------------------------------------------------------

func _check(condition: bool, label: String, detail: String = "") -> bool:
	if condition:
		_passed += 1
		return true
	var message: String = label + ((" (" + detail + ")") if not detail.is_empty() else "")
	_failures.append(message)
	print("  [FAIL] " + message)
	return false


func _section(title: String) -> void:
	print("\n[" + title + "]")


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


func _write_text(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return true


# --- 1. Configuration --------------------------------------------------------

func _test_configuration() -> void:
	_section("1/6 Project and export configuration")
	_check(String(ProjectSettings.get_setting("application/config/version", "")) == "0.9.0",
			"project version is 0.9.0")
	for autoload_name in ["SceneTransition", "CursorManager"]:
		_check(ProjectSettings.has_setting("autoload/" + autoload_name), "autoload '%s' is registered" % autoload_name)
	_check(String(ProjectSettings.get_setting("application/run/main_scene", "")) == MENU_SCENE_PATH,
			"main scene is still the main menu")
	for path in ["res://assets/ui/cursor_arrow.png", "res://assets/ui/cursor_point.png",
			"res://assets/ui/cursor_cross.png", "res://assets/ui/cursor_ibeam.png",
			"res://assets/ui/icon.png", "res://assets/ui/icon.ico", "res://assets/ui/icon.svg",
			"res://scripts/core/scene_transition.gd", "res://scripts/ui/cursor_manager.gd",
			"res://export_presets.cfg", "res://tools/generate_ui_assets.py"]:
		_check(ResourceLoader.exists(path) or FileAccess.file_exists(path), "file exists: %s" % path)
	var text: String = FileAccess.get_file_as_string("res://export_presets.cfg") if FileAccess.file_exists("res://export_presets.cfg") else ""
	_check(text.contains("name=\"Windows Desktop\"") and text.contains("platform=\"Windows Desktop\""),
			"export preset 'Windows Desktop' exists")
	_check(text.contains("export_path=\"build/windows/RE_CORE.exe\"") and text.contains("binary_format/architecture=\"x86_64\""),
			"preset exports a 64-bit Windows .exe")
	_check(text.contains("export_filter=\"all_resources\"") and text.contains("application/icon=\"res://assets/ui/icon.ico\""),
			"preset includes all resources and sets the application icon")
	_check(text.contains("exclude_filter=\"tests/*,tools/*") and not text.contains("assets/*"),
			"tests/tools are excluded while game assets stay in the build")
	_check(ResourceLoader.exists(String(ProjectSettings.get_setting("application/config/icon", ""))),
			"project icon setting points to an existing resource")


# --- 2. SaveManager ----------------------------------------------------------

func _test_save_manager() -> void:
	_section("2/6 Bulletproof SaveManager")
	_check(_save.fallback_enabled, "fallback is enabled by default")
	_check(_save.get_fallback_save_path() != TEST_SAVE_PATH and String(_save.get_fallback_save_path()).ends_with("saves/savegame.json"),
			"fallback save path ends with saves/savegame.json", str(_save.get_fallback_save_path()))
	_save.delete_save(true)

	# Auto-created nested directory.
	_save.fallback_enabled = false
	_save.save_path = "user://stage9_nested/deep/save.json"
	var nested_abs: String = ProjectSettings.globalize_path("user://stage9_nested/deep")
	_check(_save.save_game("stage9_nested") and FileAccess.file_exists("user://stage9_nested/deep/save.json"),
			"missing nested save directory is created automatically")
	_check(DirAccess.dir_exists_absolute(nested_abs) and not FileAccess.file_exists("user://stage9_nested/deep/save.json.tmp"),
			"save directory exists and no .tmp is left behind")
	_save.delete_save(true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://stage9_nested/deep"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://stage9_nested"))

	# Blocked primary -> clean failure without fallback, .tmp removed.
	_check(_write_text(BLOCKER_PATH, "blocker"), "blocker file created")
	_save.save_path = BLOCKER_PATH + "/save.json"
	_save.fallback_enabled = false
	var failed: Array = []
	var on_failed := func(reason: String) -> void: failed.append(reason)
	_save.save_failed.connect(on_failed)
	_check(not _save.save_game("stage9_blocked") and failed.size() == 1 and not _save.get_last_error().is_empty(),
			"blocked primary path fails cleanly and emits save_failed")
	_check(not FileAccess.file_exists(BLOCKER_PATH + "/save.json.tmp") and not FileAccess.file_exists(BLOCKER_PATH + "/save.json"),
			"no .tmp / target file survives the failed write")
	_save.save_failed.disconnect(on_failed)

	# Blocked primary + fallback -> saved into res://saves/savegame.json.
	_save.fallback_enabled = true
	_inventory.add_item("scrap_metal", 3)
	_progression.add_xp(10)
	_check(_save.save_game("stage9_fallback") and _save.has_save() and _save.is_using_fallback(),
			"blocked primary path falls back to the fallback save folder")
	var fallback_path: String = _save.get_fallback_save_path()
	_check(FileAccess.file_exists(fallback_path) and not FileAccess.file_exists(fallback_path + ".tmp"),
			"fallback save exists and leaves no .tmp", fallback_path)
	var fallback_json: Dictionary = _read_json(fallback_path)
	_check(int(fallback_json.get("inventory", {}).get("items", {}).get("scrap_metal", 0)) == 3
			and String(fallback_json.get("reason", "")) == "stage9_fallback",
			"fallback save contains the current progress")
	# Second save creates the fallback backup.
	_inventory.add_item("scrap_metal", 1)
	_check(_save.save_game("stage9_fallback_2") and FileAccess.file_exists(fallback_path + ".bak"),
			"second fallback save creates a backup in the fallback folder")
	_progression.reset()
	_inventory.reset_to_start()
	_check(_save.load_game() and _progression.xp == 10 and _inventory.get_quantity("scrap_metal") == 4,
			"load_game() reads the fallback save when the primary location is blocked")
	_save.delete_save(true)
	_check(not FileAccess.file_exists(fallback_path) and not FileAccess.file_exists(fallback_path + ".bak"),
			"delete_save() removes the fallback save and its backup")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BLOCKER_PATH))

	# Primary save/load still works and stays in user://.
	_save.save_path = TEST_SAVE_PATH
	_check(_save.save_game("stage9_primary") and FileAccess.file_exists(TEST_SAVE_PATH) and not _save.is_using_fallback()
			and not FileAccess.file_exists(TEST_SAVE_PATH + ".tmp"),
			"primary save works, no .tmp, is_using_fallback() is false")
	_save.delete_save(true)


# --- 3. Audio ------------------------------------------------------------------

func _test_audio() -> void:
	_section("3/6 Audio: transition fades and balanced defaults")
	_check(_audio.has_method("fade_out_bgm") and _audio.has_method("fade_in_bgm"),
			"AudioManager exposes fade_out_bgm / fade_in_bgm")
	_check(float(_save.DEFAULT_SETTINGS["sfx_volume"]) < float(_save.DEFAULT_SETTINGS["music_volume"]),
			"default SFX volume is quieter than default music volume",
			"%s vs %s" % [_save.DEFAULT_SETTINGS["sfx_volume"], _save.DEFAULT_SETTINGS["music_volume"]])
	_check(absf(float(_save.DEFAULT_SETTINGS["sfx_volume"]) - 0.7) < 0.001, "default SFX volume is 0.70")
	_save.settings = _save.DEFAULT_SETTINGS.duplicate(true)
	_audio.apply_settings()
	_check(absf(float(_audio.get_bus_volume("SFX")) - 0.7) < 0.001 and absf(float(_audio.get_bus_volume("Music")) - 0.8) < 0.001,
			"default buses apply 0.80 music / 0.70 SFX")
	_audio.stop_bgm(0.0)
	_audio.play_bgm("base", 0.0)
	_audio.fade_out_bgm(0.2)
	await _wait(0.45)
	_check(not _audio.is_bgm_playing() and _audio.get_current_bgm() == "", "fade_out_bgm() fades the track to silence")
	_check(_audio.fade_in_bgm("menu", 0.2), "fade_in_bgm() starts a track")
	_check(_audio.is_bgm_playing() and _audio.get_current_bgm() == "menu", "faded-in track is playing")
	await _wait(0.35)
	_audio.stop_bgm(0.0)


# --- 4. SceneTransition ----------------------------------------------------------

func _test_scene_transition() -> void:
	_section("4/6 SceneTransition: fade to black, music fade, fade-in")
	_transition.transition_finished.connect(_on_transition_finished)
	# Start from the real menu scene (instant change for test setup only).
	change_scene_to_file(MENU_SCENE_PATH)
	await _step(4)
	_check(current_scene != null, "menu scene is loaded for the transition test")
	_audio.play_bgm("menu", 0.0)
	_transition_finished.clear()
	_check(int(_transition.call("change_scene", "res://scenes/does_not_exist.tscn")) != OK
			and not _transition.is_transitioning(), "missing scene is rejected without starting a transition")
	var start_error: int = int(_transition.call("change_scene", HUB_SCENE_PATH))
	_check(start_error == OK and _transition.is_transitioning(), "change_scene() starts a fade-to-black transition")
	_check(int(_transition.call("change_scene", HUB_SCENE_PATH)) == ERR_BUSY,
			"a second change_scene() during the fade-out is rejected (ERR_BUSY)")
	_check(_audio.get_current_bgm() == "" or not _audio.is_bgm_playing(), "music fades out with the transition")
	# During the fade the old scene is still current and the overlay is visible.
	await _step(6)
	_check(current_scene != null and not (current_scene is BaseHub), "scene swap waits for the fade (0.35 s)")
	_check(bool(_transition.get_node("FadeOverlay").visible), "fade overlay is visible during the transition")
	var max_frames: int = 120
	for _i in range(max_frames):
		await process_frame
		if current_scene is BaseHub:
			break
	_check(current_scene is BaseHub, "the base hub is loaded after the fade-out")
	for _i in range(max_frames):
		await process_frame
		if not _transition.is_transitioning():
			break
	_check(not _transition.is_transitioning() and not bool(_transition.get_node("FadeOverlay").visible),
			"fade-in finishes and hides the overlay")
	_check(_transition_finished == [HUB_SCENE_PATH], "transition_finished fired once with the target scene",
			str(_transition_finished))
	_check(_audio.get_current_bgm() == "base" and _audio.is_bgm_playing(), "base music fades in after the transition")
	_transition.transition_finished.disconnect(_on_transition_finished)


func _on_transition_finished(scene_path: String) -> void:
	_transition_finished.append(scene_path)


# --- 5. Player polish ---------------------------------------------------------------

func _test_player_polish() -> void:
	_section("5/6 Player: screen shake, i-frame ring, hurt blink")
	var player := PLAYER_SCENE.instantiate() as PlayerController
	root.add_child(player)
	await _step(3)
	_check(player.is_screen_shake_enabled(), "screen shake is enabled by default")
	_check(player.max_shake_strength <= 4.0 and player.hurt_shake_strength <= 4.0 and player.hurt_shake_strength >= 2.0,
			"shake amplitude is in the comfortable 2-4 px range", "%s / %s" % [player.hurt_shake_strength, player.max_shake_strength])
	player.health = player.max_health
	var camera := player.get_camera()
	_check(camera != null and camera.offset == Vector2.ZERO, "camera starts centred")
	_check(player.take_damage(5, player.global_position + Vector2(10, 0)), "player accepts a hit")
	_check(player.is_shaking() and player.get_screen_shake_strength() >= 2.0, "taking damage starts a screen shake")
	await _step(2)
	_check(camera.offset != Vector2.ZERO and camera.offset.length() <= player.max_shake_strength + 0.01,
			"camera offset is applied within the 4 px limit", str(camera.offset))
	await _wait(0.5)
	_check(not player.is_shaking() and camera.offset == Vector2.ZERO, "shake decays quickly and the camera recentres")
	# Strong boss request is clamped to max_shake_strength.
	player.add_screen_shake(99.0, 0.3)
	_check(absf(player.get_screen_shake_strength() - player.max_shake_strength) < 0.001,
			"boss-strength shake requests are clamped to max_shake_strength")
	# Setting off disables the shake.
	_save.settings["screen_shake"] = false
	player.add_screen_shake(3.0, 0.2)
	await _step(2)
	_check(not player.is_shaking() and camera.offset == Vector2.ZERO, "screen_shake = false disables the shake")
	_save.settings["screen_shake"] = true
	# I-frame shield ring.
	player._dodge_time_left = 0.2
	player._invulnerable_time_left = 0.4
	player._update_visual_tint()
	player._update_iframe_shield()
	_check(player._iframe_shield != null and player._iframe_shield.visible, "i-frame shield ring is visible while invulnerable")
	var alpha_a: float = player._iframe_shield.modulate.a
	player._invulnerable_time_left = 0.4 - 0.08
	player._update_iframe_shield()
	_check(not is_equal_approx(player._iframe_shield.modulate.a, alpha_a), "i-frame shield blinks between two opacities")
	player._dodge_time_left = 0.0
	player._invulnerable_time_left = 0.0
	player._update_visual_tint()
	player._update_iframe_shield()
	_check(not player._iframe_shield.visible and player._visual.modulate == Color.WHITE,
			"shield hides and the sprite is restored when i-frames end")
	# Strong hurt blink contrast: the off-phase is almost transparent.
	player._hurt_blink_left = 0.06
	player._update_visual_tint()
	_check(player._visual.modulate.a <= 0.16, "hurt blink off-phase is strongly faded", str(player._visual.modulate))
	player._hurt_blink_left = 0.0
	player._update_visual_tint()
	player.queue_free()
	await _step(2)


# --- 6. Cursor ------------------------------------------------------------------------

func _test_cursor() -> void:
	_section("6/6 CursorManager: custom neon reticle")
	_check(_cursor.get_cursor_count() == 4, "all four cursor textures are loaded", str(_cursor.get_cursor_count()))
	_check(_cursor.is_custom_cursor_active(), "the custom reticle is installed as the default cursor")
	_check(_cursor.apply_cursors(), "apply_cursors() is idempotent and reports success")
	var settings_cursor: String = String(ProjectSettings.get_setting("display/mouse_cursor/custom_image", ""))
	_check(settings_cursor == "res://assets/ui/cursor_arrow.png", "project settings also provide the custom cursor image")


func _cleanup() -> void:
	_save.delete_save(true)
	_save.save_path = "user://savegame.json"
	_save.settings = _save.DEFAULT_SETTINGS.duplicate(true)
	if FileAccess.file_exists(BLOCKER_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(BLOCKER_PATH))
	for dir_path in ["res://saves", "user://stage9_nested/deep", "user://stage9_nested"]:
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir_path)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path))
	if _audio != null:
		_audio.stop_bgm(0.0)
