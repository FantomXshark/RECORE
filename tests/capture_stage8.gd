extends SceneTree
## Captures reference screenshots of RE:CORE / Part 8 for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_stage8.gd
##
## Saves:
##   tests/output/28_main_menu.png        - main menu: logo, buttons, animated ruins background
##   tests/output/29_main_menu_settings.png - settings overlay with volume sliders
##   tests/output/30_archive_ui.png       - Archive UI with all three entries, entry 02 open
##   tests/output/31_archive_locked.png   - Archive UI with one open entry and locked hints
##
## The capture never writes the player's real savegame.json: SaveManager gets a
## temporary path that is deleted at the end, and the menu is not the current
## scene (autosaves are gated by SaveManager).

const OUTPUT_DIR := "res://tests/output"
const MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const ARCHIVE_SCENE: PackedScene = preload("res://scenes/ui/archive_ui.tscn")
const TEMP_SAVE_PATH: String = "user://capture_stage8_save.json"

var _save: Node = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	_save = root.get_node_or_null("SaveManager")
	var audio: Node = root.get_node_or_null("AudioManager")
	var original_path: String = "user://savegame.json"
	if _save != null:
		original_path = String(_save.save_path)
		_save.save_path = TEMP_SAVE_PATH
		_save.delete_save(true)
		_save.autosave_enabled = false
		_save.unlocked_lore = ArchiveEntries.get_starter_ids()
		_save.settings = _save.DEFAULT_SETTINGS.duplicate(true)
	if audio != null and audio.has_method("apply_settings"):
		audio.call("apply_settings")

	# 1. Main menu (no save: "Продолжить" is disabled).
	var menu := MENU_SCENE.instantiate() as Control
	root.add_child(menu)
	await _settle(30)
	await _save_png(OUTPUT_DIR + "/28_main_menu.png")

	# 2. Settings overlay.
	menu.call("_on_settings_pressed")
	await _settle(8)
	await _save_png(OUTPUT_DIR + "/29_main_menu_settings.png")
	menu.call("_close_settings")
	await _settle(2)

	# 3. Archive UI with all three entries unlocked.
	if _save != null:
		_save.unlocked_lore = ArchiveEntries.get_ids()
	var archive := ARCHIVE_SCENE.instantiate() as CanvasLayer
	root.add_child(archive)
	await _settle(2)
	archive.call("open")
	await _settle(4)
	archive.call("select_entry", "entry_02_the_core")
	await _settle(6)
	await _save_png(OUTPUT_DIR + "/30_archive_ui.png")
	archive.call("close")
	await _settle(2)

	# 4. Archive UI with only the starter entry: locked entries show their hints.
	if _save != null:
		_save.unlocked_lore = ArchiveEntries.get_starter_ids()
	archive.call("open")
	await _settle(6)
	await _save_png(OUTPUT_DIR + "/31_archive_locked.png")
	archive.call("close")
	await _settle(2)

	# Cleanup: the temporary save never existed; restore the manager defaults.
	archive.queue_free()
	menu.queue_free()
	if _save != null:
		_save.delete_save(true)
		_save.save_path = original_path
		_save.autosave_enabled = true
		_save.unlocked_lore = ArchiveEntries.get_starter_ids()
		_save.settings = _save.DEFAULT_SETTINGS.duplicate(true)
	if audio != null and audio.has_method("apply_settings"):
		audio.call("apply_settings")
	await _settle(2)
	print("Capture Part 8 finished.")
	quit(0)


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame


func _save_png(res_path: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var error: Error = image.save_png(ProjectSettings.globalize_path(res_path))
	if error != OK:
		print("Failed to save %s: error %d" % [res_path, error])
	else:
		print("Saved %s (%dx%d)" % [res_path, image.get_width(), image.get_height()])
