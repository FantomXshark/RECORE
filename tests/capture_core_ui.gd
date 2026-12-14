extends SceneTree
## Captures reference screenshots of the Part 3 core system for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_core_ui.gd
##
## Saves:
##   tests/output/06_core_ui.png     - core menu open (paused) with Pulse + Distortion
##   tests/output/07_time_rift.png   - Time Rift combo VFX on Q (slowed enemy tinted)
##   tests/output/08_explosive.png   - Explosive Pulse combo VFX on Q

const OUTPUT_DIR := "res://tests/output"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var core := root.get_node_or_null("Core") as CoreSystem
	if core == null:
		push_error("Core autoload not found")
		quit(1)
		return
	core.reset()

	var room := (load("res://scenes/rooms/test_room.tscn") as PackedScene).instantiate() as TestRoom
	root.add_child(room)
	var player := room.get_node("Player") as PlayerController
	var enemy := room.get_node("TestEnemy") as TestEnemy
	var ui := room.get_node("CoreUI") as CanvasLayer
	await _settle(20)

	# Put the pair on open floor near the centre of the room.
	player.teleport_to(Vector2(240.0, 80.0))
	enemy.global_position = Vector2(420.0, 80.0)
	await _settle(20)

	# 1. Core menu with Pulse and Distortion installed -> Time Rift available.
	core.equip(0, core.available_modules[0])
	core.equip(1, core.available_modules[1])
	ui.call("open")
	await _settle(4)
	await _save(OUTPUT_DIR + "/06_core_ui.png")
	ui.call("close")
	await _settle(2)

	# 2. Time Rift on Q.
	Input.action_press("ability_q")
	await process_frame
	await process_frame
	Input.action_release("ability_q")
	await _settle(9)
	await _save(OUTPUT_DIR + "/07_time_rift.png")
	await _settle(60)

	# 3. Explosive Pulse: replace Distortion with Overload in slot 1.
	core.clear_slots()
	core.equip(0, core.available_modules[0])
	core.equip(1, core.available_modules[2])
	core.set_energy(100.0)
	player.teleport_to(Vector2(240.0, 80.0))
	enemy.global_position = Vector2(420.0, 80.0)
	await _settle(20)
	Input.action_press("ability_q")
	await process_frame
	await process_frame
	Input.action_release("ability_q")
	await _settle(8)
	await _save(OUTPUT_DIR + "/08_explosive.png")

	print("Core UI screenshots saved to: " + ProjectSettings.globalize_path(OUTPUT_DIR))
	quit(0)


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
