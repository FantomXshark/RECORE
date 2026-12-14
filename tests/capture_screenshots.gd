extends SceneTree
## Captures reference screenshots of the test room for manual visual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_screenshots.gd

const OUTPUT_DIR := "res://tests/output"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var output_abs: String = ProjectSettings.globalize_path(OUTPUT_DIR)
	DirAccess.make_dir_recursive_absolute(output_abs)

	var room := (load("res://scenes/rooms/test_room.tscn") as PackedScene).instantiate() as TestRoom
	root.add_child(room)
	var player := room.get_node("Player") as PlayerController
	var camera := player.get_camera()
	await _settle(20)

	# 1. Gameplay view at spawn (camera at default zoom, HUD visible).
	await _save(OUTPUT_DIR + "/01_spawn.png")

	# 2. Player moving right-down (Walk pose, camera lag, HUD visible).
	Input.action_press("move_right")
	Input.action_press("move_down")
	await _settle(22)
	await _save(OUTPUT_DIR + "/02_walk.png")
	Input.action_release("move_right")
	Input.action_release("move_down")
	await _settle(40)

	# 3. Near the bottom-left area to review walls, lights and obstacles.
	player.teleport_to(Vector2(-760.0, 420.0))
	await _settle(10)
	await _save(OUTPUT_DIR + "/03_southwest.png")

	# 4. Near the right wall to review camera clamping and wall rendering.
	player.teleport_to(Vector2(1200.0, 420.0))
	await _settle(10)
	await _save(OUTPUT_DIR + "/04_east_wall.png")

	# 5. Engineering overview of the whole room (temporary zoom out).
	camera.position_smoothing_enabled = false
	camera.zoom = Vector2(0.5, 0.5)
	camera.limit_left = -100000
	camera.limit_top = -100000
	camera.limit_right = 100000
	camera.limit_bottom = 100000
	player.teleport_to(Vector2.ZERO)
	await _settle(10)
	await _save(OUTPUT_DIR + "/05_overview.png")

	print("Screenshots saved to: " + output_abs)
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
