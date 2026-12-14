extends SceneTree
## Captures reference screenshots of RE:CORE / Part 6 content for manual review.
##
## Run (windowed, NOT --headless):
##   godot --path . --fixed-fps 60 --script res://tests/capture_stage6.gd
##
## Saves:
##   tests/output/16_ruins_start.png          - start room of the Forgotten Ruins (tiles, decor, lights)
##   tests/output/17_combat_scout_hunter.png  - combat room with Scout + Hunter (seed 2025, room 1)
##   tests/output/18_guardian_telegraph.png   - Guardian winding up a slam (red danger zone) in room 3
##   tests/output/19_boss_phase1.png          - boss room: BossHealthBar, Ruin Guardian summoning Scouts
##   tests/output/20_boss_phase2_fan.png      - phase 2 (50% HP): fan of 5 projectiles, bar shows phase 2
##   tests/output/21_boss_phase2_dash.png     - phase 2: dash lane telegraph
##   tests/output/22_boss_dead_loot.png       - boss dead: unique epic module + resources on the floor

const OUTPUT_DIR := "res://tests/output"
const CAPTURE_SEED: int = 2025
const DUNGEON_SCENE: PackedScene = preload("res://scenes/dungeons/dungeon_scene.tscn")
const BOSS_MODULE_ID: String = "module_ruin_guardian"

var _manager: DungeonManager = null
var _player: PlayerController = null
var _data: Dictionary = {}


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

	_manager = DUNGEON_SCENE.instantiate() as DungeonManager
	_manager.initial_seed = CAPTURE_SEED
	_manager.regenerate_on_exit = false
	root.add_child(_manager)
	await _settle(16)
	_player = _manager.get_node("Player") as PlayerController
	_player.reload_on_death = false
	_data = _manager.dungeon_data
	var rooms: Array = _data["rooms"]
	print("Capture Part 6: seed=%d rooms=%d boss_room=%d" % [_manager.current_seed, int(_data["room_count"]), int(_data["boss_room"])])

	# 1. Start room.
	_player.teleport_to(_manager.get_start_position())
	await _settle(18)
	await _save(OUTPUT_DIR + "/16_ruins_start.png")

	# 2. Combat room with Scout + Hunter (seed 2025: room 1).
	var scout_room_index: int = _find_room_with(["scout", "hunter"])
	if scout_room_index >= 0:
		var scout_room: Dictionary = rooms[scout_room_index]
		var scout_rect: Rect2 = scout_room["rect"]
		_player.teleport_to(scout_rect.get_center() + Vector2(0.0, 128.0))
		await _settle(24)
		_player.health = _player.max_health
		await _settle(2)
		await _save(OUTPUT_DIR + "/17_combat_scout_hunter.png")

	# 3. Guardian winding up a slam: red danger zone half-filled (seed 2025: room 3).
	var guardian_room_index: int = _find_room_with(["guardian"])
	if guardian_room_index >= 0:
		var guardian_room: Dictionary = rooms[guardian_room_index]
		var guardian_rect: Rect2 = guardian_room["rect"]
		_player.teleport_to(guardian_rect.get_center() + Vector2(0.0, 128.0))
		await _settle(2)
		var guardian := _find_enemy_in_rect(guardian_rect, "guardian") as GuardianEnemy
		if guardian != null:
			var telegraph_frames: int = 0
			var zone_frames: int = 0
			for _i in range(260):
				_hold_player(guardian.global_position + Vector2(0.0, 66.0))
				await physics_frame
				if guardian.is_telegraphing():
					if telegraph_frames == 0:
						telegraph_frames = Engine.get_physics_frames()
					zone_frames += 1
					if zone_frames >= 26:  # ~0.43 s into the 0.8 s wind-up
						break
				else:
					zone_frames = 0
			await _save(OUTPUT_DIR + "/18_guardian_telegraph.png")

	# 4. Boss room: phase 1 (bar + scouts).
	var boss_room: Dictionary = rooms[int(_data["boss_room"])]
	var boss_rect: Rect2 = boss_room["rect"]
	var boss := _manager.get_boss() as RuinGuardianBoss
	var boss_target: Vector2 = boss_rect.get_center() + Vector2(0.0, 190.0)
	_hold_player(boss_target)
	for _i in range(30):
		await physics_frame
		_hold_player(boss_target)
	# Wait for the two summoned Scouts (max ~1.2 s) so the shot shows them.
	for _i in range(90):
		if boss != null and is_instance_valid(boss) and boss.count_alive_scouts() >= 2:
			break
		_hold_player(boss_target)
		await physics_frame
	for _i in range(10):
		_hold_player(boss_target)
		await physics_frame
	await _save(OUTPUT_DIR + "/19_boss_phase1.png")

	# 5. Phase 2: fan of projectiles.
	if boss != null and is_instance_valid(boss) and not boss.is_dead():
		boss.take_damage(boss.health - 250, _player.global_position)
		var fan_wait: int = 0
		var fan_frames: int = 0
		var fired_seen: bool = false
		for _i in range(420):
			_hold_player(boss_target)
			await physics_frame
			if boss.projectiles_fired >= RuinGuardianBoss.FAN_PROJECTILE_COUNT:
				fired_seen = true
			if fired_seen:
				fan_frames += 1
				if fan_frames >= 22:  # projectiles have fanned out ~90 px
					break
			fan_wait += 1
		await _save(OUTPUT_DIR + "/20_boss_phase2_fan.png")

		# 6. Phase 2: dash lane telegraph.
		var dash_zone_frames: int = 0
		for _i in range(300):
			_hold_player(boss_target)
			await physics_frame
			if boss.get_action_name() == "dash" and boss.count_telegraphs() >= 2:
				dash_zone_frames += 1
				if dash_zone_frames >= 20:  # ~0.33 s into the 0.6 s dash wind-up
					break
			else:
				dash_zone_frames = 0
		await _save(OUTPUT_DIR + "/21_boss_phase2_dash.png")

		# 7. Boss death: unique loot on the floor, bar gone.
		_hold_player(boss_target)
		await physics_frame
		if boss != null and is_instance_valid(boss) and not boss.is_dead():
			boss.take_damage(100000, _player.global_position)
		# Let the corpse fade a little and the bar hide itself (0.9 s); keep the
		# player far enough so the drops are not magnetised.
		for _i in range(72):
			await process_frame
		await _save(OUTPUT_DIR + "/22_boss_dead_loot.png")
		var on_floor: PackedStringArray = PackedStringArray()
		for child in _manager.get_node("Spawns").get_children():
			if child is LootDrop:
				on_floor.append("%s x%d" % [(child as LootDrop).item_id, (child as LootDrop).amount])
		print("Loot on the floor: " + ", ".join(on_floor) + " (unique module expected: %s)" % BOSS_MODULE_ID)

	print("Part 6 screenshots saved to: " + ProjectSettings.globalize_path(OUTPUT_DIR))
	quit(0)


# --- Helpers ----------------------------------------------------------------

func _find_room_with(variants: Array) -> int:
	var rooms: Array = _data.get("rooms", [])
	for room in rooms:
		if String(room["type"]) != "combat":
			continue
		var found: Dictionary = {}
		for spawn in room["spawns"]:
			if String(spawn["kind"]) == "enemy":
				found[String(spawn.get("variant", ""))] = true
		var ok: bool = true
		for variant in variants:
			if not found.has(variant):
				ok = false
		if ok:
			return int(room["index"])
	return -1


func _find_enemy_in_rect(rect: Rect2, variant: String) -> BaseEnemy:
	for child in _manager.get_node("Spawns").get_children():
		if child is BaseEnemy and rect.has_point((child as BaseEnemy).global_position):
			var script_name: String = (child as BaseEnemy).get_script().resource_path.get_file()
			if script_name == "%s_enemy.gd" % variant:
				return child
	return null


## Keeps the player pinned at `position` with full HP for the next physics tick.
func _hold_player(position: Vector2) -> void:
	if _player != null and is_instance_valid(_player):
		_player.global_position = position
		_player.velocity = Vector2.ZERO
		if not _player.is_dead():
			_player.health = _player.max_health


func _settle(frames: int) -> void:
	for _i in range(frames):
		if _player != null and is_instance_valid(_player):
			_player.health = _player.max_health
		await process_frame


func _save(res_path: String) -> void:
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	var error: Error = image.save_png(ProjectSettings.globalize_path(res_path))
	if error != OK:
		print("Failed to save %s: error %d" % [res_path, error])
	else:
		print("Saved %s (%dx%d)" % [res_path, image.get_width(), image.get_height()])
