extends SceneTree
## Manual-style input check for RE:CORE / Part 7: drives the base hub with real
## InputEventKey events (E / K / Esc / I) to verify that keyboard interaction
## with stations and modal menus works end to end.
##   godot --headless --path . --fixed-fps 60 --script res://tests/stage7_input_check.gd

const HUB: PackedScene = preload("res://scenes/base/base_hub.tscn")
const TEST_SAVE: String = "user://stage7_input_check_save.json"

var _failures: Array[String] = []
var _passed: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
		print("  OK   " + label)
	else:
		_failures.append(label)
		print("  FAIL " + label)


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap(code: Key) -> void:
	_key(code, true)
	await process_frame
	await physics_frame
	await process_frame
	_key(code, false)
	await process_frame
	await physics_frame
	await process_frame


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame
		await physics_frame


func _run() -> void:
	var save_manager: Node = root.get_node_or_null("SaveManager")
	if save_manager != null:
		save_manager.save_path = TEST_SAVE
		save_manager.delete_save(true)
		save_manager.autosave_enabled = false
	var progression := root.get_node_or_null("Progression") as ProgressionSystem
	if progression != null:
		progression.reset()
	var core := root.get_node_or_null("Core") as CoreSystem
	if core != null:
		core.reset()
	var inventory: Node = root.get_node_or_null("Inventory")
	if inventory != null:
		inventory.reset_to_start()

	var hub := HUB.instantiate() as BaseHub
	root.add_child(hub)
	current_scene = hub
	await _settle(6)
	var player := hub.get_node("Player") as PlayerController
	var terminal_ui = hub.get_node("TerminalUI")
	var popup = hub.get_node("PopupUI")
	var progression_ui = hub.get_node("ProgressionUI")
	var pause_menu = hub.get_node("PauseMenu")
	var inventory_ui = hub.get_node("InventoryUI")
	var core_ui = hub.get_node("CoreUI")

	player.teleport_to(hub.get_station("terminal").global_position + Vector2(0.0, 86.0))
	await _settle(4)
	await _tap(KEY_E)
	_check(terminal_ui.is_open() and paused, "E at the terminal opens the expedition form and pauses")
	_check(not player._has_interactable_in_range() == false, "player is still within the station range")
	await _tap(KEY_ESCAPE)
	_check(not terminal_ui.is_open() and not paused, "Esc closes the terminal form")

	player.teleport_to(hub.get_station("workshop").global_position + Vector2(0.0, 86.0))
	await _settle(4)
	await _tap(KEY_E)
	_check(popup.is_open() and paused, "E at the workshop opens the stub popup")
	await _tap(KEY_E)
	_check(not popup.is_open() and not paused, "the same E closes the stub popup")
	await _settle(10)
	_check(not popup.is_open() and not paused, "the popup does not reopen from the closing E press")

	player.teleport_to(hub.get_station("archive").global_position + Vector2(0.0, 86.0))
	await _settle(4)
	var archive_ui = hub.get_node("ArchiveUI")
	await _tap(KEY_E)
	_check(archive_ui.is_open() and paused, "E at the archive opens the Archive UI (Part 8)")
	await _tap(KEY_ESCAPE)
	_check(not archive_ui.is_open() and not paused, "Esc closes the Archive UI")
	# The Archive also closes on E; that same E press must not reopen it.
	await _tap(KEY_E)
	_check(archive_ui.is_open() and paused, "E at the archive opens it again")
	await _tap(KEY_E)
	_check(not archive_ui.is_open() and not paused, "E closes the Archive UI")
	await _settle(10)
	_check(not archive_ui.is_open() and not paused, "the Archive does not reopen from the closing E press")

	await _tap(KEY_K)
	_check(progression_ui.is_open() and paused, "K opens the progression UI")
	await _tap(KEY_ESCAPE)
	_check(not progression_ui.is_open() and not paused, "Esc closes the progression UI")

	await _tap(KEY_ESCAPE)
	_check(pause_menu.is_open() and paused, "Esc opens the pause menu")
	await _tap(KEY_K)
	_check(progression_ui.is_open() and not pause_menu.is_open() and paused, "K over the pause menu switches to progression (still paused)")
	await _tap(KEY_ESCAPE)
	_check(not progression_ui.is_open() and not paused, "Esc closes the switched menu and resumes")

	player.teleport_to(hub.get_station("storage").global_position + Vector2(0.0, 86.0))
	await _settle(4)
	await _tap(KEY_E)
	_check(inventory_ui.is_open() and paused, "E at the storage opens the inventory")
	await _tap(KEY_I)
	_check(not inventory_ui.is_open() and not paused, "I closes the inventory")
	await _settle(4)
	await _tap(KEY_E)
	_check(inventory_ui.is_open() and paused, "E opens the inventory again")
	await _tap(KEY_I)
	await _settle(4)

	player.teleport_to(hub.get_station("core").global_position + Vector2(0.0, 90.0))
	await _settle(4)
	await _tap(KEY_E)
	_check(core_ui.is_open() and paused, "E at the core station opens the core UI")
	await _tap(KEY_C)
	_check(not core_ui.is_open() and not paused, "C closes the core UI")

	# The player must not cast an ability with E at a station: put a module into
	# slot 1 (E), remember the energy, then press E next to the storage station.
	core.equip(1, core.available_modules[0] as ModuleData)
	await _settle(2)
	core.set_energy(100.0)
	player.teleport_to(hub.get_station("storage").global_position + Vector2(0.0, 86.0))
	await _settle(4)
	await _tap(KEY_E)
	_check(inventory_ui.is_open(), "E at the station still opens the inventory with a module in slot E")
	await _tap(KEY_I)
	await _settle(4)
	var energy_after: float = core.energy
	_check(energy_after > 99.0, "the slot-1 ability was not cast by the station E press (energy %.1f)" % energy_after)

	# E in the open field (no station in range) still casts the slot-1 ability.
	player.teleport_to(BaseHub.PLAYER_START)
	await _settle(4)
	core.set_energy(100.0)
	await _tap(KEY_E)
	_check(core.energy < 100.0, "E away from stations casts the slot-1 ability (energy %.1f)" % core.energy)

	await _tap(KEY_ESCAPE)
	_check(pause_menu.is_open(), "pause menu opens again")
	pause_menu.close()
	await _settle(2)

	save_manager.delete_save(true)
	save_manager.save_path = "user://savegame.json"
	save_manager.autosave_enabled = true
	print("")
	if _failures.is_empty():
		print("RESULT: PASS (%d checks)" % _passed)
		quit(0)
	else:
		print("RESULT: FAIL (%d passed, %d failed)" % [_passed, _failures.size()])
		for failure in _failures:
			print("  [FAIL] " + failure)
		quit(1)
