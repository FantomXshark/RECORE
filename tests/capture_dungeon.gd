extends SceneTree
## Captures reference screenshots of the Part 5 procedural dungeon for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_dungeon.gd
##
## Saves:
##   tests/output/12_dungeon_start.png      - start room, HUD with seed, minimap (start only)
##   tests/output/13_dungeon_combat.png     - a combat room with enemies, visited rooms on the minimap
##   tests/output/14_dungeon_boss.png       - boss room with guards and the exit portal
##   tests/output/15_dungeon_overview.png   - zoomed-out camera: whole generated dungeon

const OUTPUT_DIR := "res://tests/output"
const CAPTURE_SEED: int = 2025
const DUNGEON_SCENE: PackedScene = preload("res://scenes/dungeons/dungeon_scene.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var core := root.get_node_or_null("Core") as CoreSystem
	var inventory := root.get_node_or_null("Inventory")
	if core != null:
		core.reset()
	if inventory != null:
		inventory.call("reset_to_start")

	var manager := DUNGEON_SCENE.instantiate() as DungeonManager
	manager.initial_seed = CAPTURE_SEED
	root.add_child(manager)
	await _settle(16)
	var player := manager.get_node("Player") as PlayerController
	var data: Dictionary = manager.dungeon_data
	print("Capture dungeon: seed=%d rooms=%d corridors=%d boss_room=%d" % [
		manager.current_seed, int(data["room_count"]), (data["corridors"] as Array).size(), int(data["boss_room"]),
	])

	# 1. Start room.
	player.teleport_to(manager.get_start_position())
	await _settle(14)
	await _save(OUTPUT_DIR + "/12_dungeon_start.png")

	# 2. Visit every room (marking the minimap), then stand in a combat room.
	var rooms: Array = data["rooms"]
	var combat_room_index: int = -1
	var boss_room_index: int = int(data["boss_room"])
	for room in rooms:
		var index: int = int(room["index"])
		if index == 0:
			continue
		if String(room["type"]) == "combat" and combat_room_index < 0:
			combat_room_index = index
		player.teleport_to((room["rect"] as Rect2).get_center())
		await _settle(2)
	# Stand a little south of the combat room centre so both enemies are in view.
	if combat_room_index >= 0:
		var combat_room: Dictionary = rooms[combat_room_index]
		var combat_rect: Rect2 = combat_room["rect"]
		player.teleport_to(Vector2(combat_rect.get_center().x, combat_rect.position.y + 120.0))
	else:
		player.teleport_to(manager.get_start_position())
	await _settle(8)
	await _save(OUTPUT_DIR + "/13_dungeon_combat.png")

	# 3. Boss room: stand just north of the portal (inside the room, off the portal).
	var boss_room: Dictionary = rooms[boss_room_index]
	var boss_rect: Rect2 = boss_room["rect"]
	var exit_position: Vector2 = manager.get_exit_position()
	player.teleport_to(exit_position + Vector2(0.0, -150.0))
	await _settle(8)
	await _save(OUTPUT_DIR + "/14_dungeon_boss.png")

	# 4. Whole-dungeon overview via the player's camera.
	var camera: Camera2D = player.get_camera()
	var bounds: Rect2 = data["bounds"]
	camera.limit_left = -100000
	camera.limit_top = -100000
	camera.limit_right = 100000
	camera.limit_bottom = 100000
	camera.position_smoothing_enabled = false
	var view_size: Vector2 = root.get_visible_rect().size
	var zoom_factor: float = minf(view_size.x / (bounds.size.x * 1.08), view_size.y / (bounds.size.y * 1.08))
	camera.zoom = Vector2(zoom_factor, zoom_factor)
	camera.global_position = bounds.get_center()
	await _settle(2)
	camera.reset_smoothing()
	await _settle(4)
	await _save(OUTPUT_DIR + "/15_dungeon_overview.png")

	print("Dungeon screenshots saved to: " + ProjectSettings.globalize_path(OUTPUT_DIR))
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
