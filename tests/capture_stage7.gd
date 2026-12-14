extends SceneTree
## Captures reference screenshots of RE:CORE / Part 7 for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_stage7.gd
##
## Saves:
##   tests/output/23_base_hub_overview.png  - whole base hub (zoomed-out camera): stations, rugs, lights
##   tests/output/24_base_terminal_prompt.png - player next to the terminal, "[E] Терминал — ..." prompt
##   tests/output/25_terminal_ui.png        - expedition terminal form
##   tests/output/26_progression_ui.png     - progression UI with three branches and learned skills
##   tests/output/27_pause_menu_manual_save.png - pause menu with a successful manual save
##
## The capture never writes a save file: the hub is not the SceneTree.current_scene
## and SaveManager autosaves only while a real game scene is running.

const OUTPUT_DIR := "res://tests/output"
const HUB_SCENE: PackedScene = preload("res://scenes/base/base_hub.tscn")

var _hub: BaseHub = null
var _player: PlayerController = null
var _progression: ProgressionSystem = null


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	_progression = root.get_node_or_null("Progression") as ProgressionSystem
	var core := root.get_node_or_null("Core") as CoreSystem
	var inventory: Node = root.get_node_or_null("Inventory")
	var save_manager: Node = root.get_node_or_null("SaveManager")
	if save_manager != null:
		save_manager.autosave_enabled = false
	if core != null:
		core.reset()
	if inventory != null:
		inventory.call("reset_to_start")
	if _progression != null:
		_progression.reset()

	_hub = HUB_SCENE.instantiate() as BaseHub
	root.add_child(_hub)
	await _settle(12)
	_player = _hub.get_node("Player") as PlayerController
	_player.health = _player.max_health

	# 1. Overview: camera zoomed out, player at the room centre.
	var camera := _player.get_camera()
	camera.zoom = Vector2(0.76, 0.76)
	_player.teleport_to(Vector2(768.0, 560.0))
	await _settle(16)
	await _save(OUTPUT_DIR + "/23_base_hub_overview.png")

	# 2. Player at the terminal, prompt visible, normal zoom.
	camera.zoom = Vector2.ONE
	var terminal: HubStation = _hub.get_station("terminal")
	_player.teleport_to(terminal.global_position + Vector2(0.0, 88.0))
	await _settle(14)
	_player.health = _player.max_health
	await _save(OUTPUT_DIR + "/24_base_terminal_prompt.png")

	# 3. Terminal form.
	_hub.activate_station("terminal")
	await _settle(6)
	var terminal_ui = _hub.get_node("TerminalUI")
	terminal_ui.set_seed_text("2025")
	terminal_ui.select_room_count(6)
	await _settle(4)
	await _save(OUTPUT_DIR + "/25_terminal_ui.png")
	_close_modals()
	await _settle(2)

	# 4. Progression UI with a showcase build.
	_progression.add_xp(50 + 80 + 110 + 20)
	_progression.unlock_skill("destr_sharp_edges")
	_progression.unlock_skill("destr_weak_point")
	_progression.unlock_skill("destr_execution")
	_progression.unlock_skill("destr_sharp_edges")
	_progression.unlock_skill("ctrl_time_weaver")
	_progression.unlock_skill("ctrl_rapid_shift")
	_progression.unlock_skill("energy_deep_reservoir")
	_progression.unlock_skill("energy_rapid_flow")
	_progression.unlock_skill("energy_surge")
	_progression.add_xp(60)
	var progression_ui = _hub.get_node("ProgressionUI")
	progression_ui.open()
	await _settle(6)
	await _save(OUTPUT_DIR + "/26_progression_ui.png")
	progression_ui.close()
	await _settle(2)

	# 5. Pause menu with a manual save (the save path is redirected, so the real
	#    savegame.json is untouched even if the button handler runs).
	var save_manager_real: Node = root.get_node_or_null("SaveManager")
	if save_manager_real != null:
		save_manager_real.save_path = "user://capture_stage7_save.json"
		save_manager_real.delete_save(true)
	var pause_menu = _hub.get_node("PauseMenu")
	pause_menu.open()
	await _settle(4)
	pause_menu._on_save_pressed()
	await _settle(4)
	await _save(OUTPUT_DIR + "/27_pause_menu_manual_save.png")
	pause_menu.close()
	if save_manager_real != null:
		save_manager_real.delete_save(true)
		save_manager_real.save_path = "user://savegame.json"
		save_manager_real.autosave_enabled = true
	await _settle(2)
	if _progression != null:
		_progression.reset()
	print("Capture Part 7 finished.")
	quit(0)


func _close_modals() -> void:
	for node in get_nodes_in_group("pause_menus"):
		if node.has_method("is_open") and node.has_method("close") and bool(node.call("is_open")):
			node.call("close")


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame


func _save(res_path: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var error: Error = image.save_png(ProjectSettings.globalize_path(res_path))
	if error != OK:
		print("Failed to save %s: error %d" % [res_path, error])
	else:
		print("Saved %s (%dx%d)" % [res_path, image.get_width(), image.get_height()])
