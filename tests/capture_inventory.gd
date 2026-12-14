extends SceneTree
## Captures reference screenshots of the Part 4 inventory / loot / chest for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_inventory.gd
##
## Saves:
##   tests/output/09_inventory_ui.png      - inventory open: resources, rarity frames,
##                                           active weapon, Pulse installed in the core
##   tests/output/10_chest_closed.png      - player next to the closed chest (prompt)
##   tests/output/11_chest_opened_loot.png - opened chest with loot drops on the floor

const OUTPUT_DIR := "res://tests/output"
const LOOT_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var core := root.get_node_or_null("Core") as CoreSystem
	var inventory := root.get_node_or_null("Inventory")
	if core == null or inventory == null:
		push_error("Core / Inventory autoloads not found")
		quit(1)
		return
	core.reset()
	inventory.call("reset_to_start")
	inventory.call("add_item", "scrap_metal", 14)
	inventory.call("add_item", "energy_cell", 6)

	var room := (load("res://scenes/rooms/test_room.tscn") as PackedScene).instantiate() as TestRoom
	root.add_child(room)
	var player := room.get_node("Player") as PlayerController
	var chest := room.get_node("Chest") as Chest
	var inventory_ui := room.get_node("InventoryUI") as CanvasLayer
	await _settle(20)

	# 1. Inventory UI: Pulse installed in Q, pulse pistol selected as the active weapon.
	core.equip(0, core.available_modules[0])
	var pistol := ItemDatabase.get_item("pulse_pistol") as WeaponData
	player.equip_weapon(pistol)
	inventory_ui.call("open")
	await _settle(4)
	await _save(OUTPUT_DIR + "/09_inventory_ui.png")
	inventory_ui.call("close")
	await _settle(2)

	# 2. Closed chest with the player in interaction range (prompt visible).
	player.teleport_to(chest.global_position + Vector2(0.0, 56.0))
	await _settle(8)
	await _save(OUTPUT_DIR + "/10_chest_closed.png")

	# 3. Open the chest, then put a few readable drops on the floor next to it.
	player.teleport_to(chest.global_position + Vector2(56.0, 0.0))
	await _settle(3)
	chest.open()
	for existing in room.get_children():
		if existing is LootDrop:
			existing.queue_free()
	await _settle(1)
	var spread: Array = [
		{"id": "module_pulse", "amount": 1, "offset": Vector2(-78.0, 30.0)},
		{"id": "energy_cell", "amount": 2, "offset": Vector2(96.0, 34.0)},
		{"id": "scrap_metal", "amount": 5, "offset": Vector2(16.0, 78.0)},
		{"id": "module_overload", "amount": 1, "offset": Vector2(-52.0, 74.0)},
	]
	for entry in spread:
		var drop := LOOT_SCENE.instantiate() as LootDrop
		drop.setup(String(entry["id"]), int(entry["amount"]))
		room.add_child(drop)
		drop.global_position = chest.global_position + (entry["offset"] as Vector2)
		drop.velocity = Vector2.ZERO
	await _settle(24)
	await _save(OUTPUT_DIR + "/11_chest_opened_loot.png")

	print("Inventory / chest screenshots saved to: " + ProjectSettings.globalize_path(OUTPUT_DIR))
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
