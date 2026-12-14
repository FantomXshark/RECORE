extends SceneTree
## Automated test for RE:CORE FOUNDATION / Part 2 (combat).
##
## Run from the project folder (headless or windowed):
##   godot --headless --path . --fixed-fps 60 --script res://tests/combat_test.gd
##   godot --path . --fixed-fps 60 --script res://tests/combat_test.gd
##
## Covers: constants/input/layers, scene structure, enemy FSM (IDLE/CHASE/
## ATTACK/HURT/DEATH), enemy attack cadence, player attack + hitbox + VFX,
## dodge (dash, i-frames, cooldown, alpha), player damage/blink/knockback,
## i-frames against a real enemy strike, player death and enemy cleanup.
##
## The player aims with the mouse; tests never assume where the cursor is.
## Instead they place the enemy along the current aim direction, which works
## headless and windowed alike.

const ROOM_SCENE: PackedScene = preload("res://scenes/rooms/test_room.tscn")
const SPARK_SCENE: PackedScene = preload("res://scenes/effects/hit_spark.tscn")
const SPARK_SCRIPT: Script = preload("res://scripts/effects/hit_spark.gd")
const Combat := preload("res://resources/combat/combat_constants.gd")

const INPUT_ACTIONS: Array[String] = [
	"move_left", "move_right", "move_up", "move_down", "attack", "dodge",
]

var _room: TestRoom
var _player: PlayerController
var _enemy: TestEnemy
var _failures: Array[String] = []
var _passed: int = 0

var _enemy_state_log: Array[int] = []
var _enemy_damage_log: Array[int] = []
var _enemy_died_count: int = 0
var _enemy_death_tick: int = 0
var _player_damage_log: Array[int] = []
var _player_died_count: int = 0
var _player_dodge_count: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE FOUNDATION / Part 2 - combat test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])

	_test_constants_and_input()

	await _spawn_room()
	_test_scene_structure()

	await _test_enemy_idle_chase()
	await _test_enemy_attack_cadence()
	await _test_enemy_hurt_direct()
	await _test_player_attack_and_enemy_death()
	await _test_dodge_mechanics_and_iframes()
	await _test_iframes_against_real_enemy_strike()
	await _test_player_death()
	await _test_hit_spark_standalone()

	await _free_room()
	_finish()


func _finish() -> void:
	_release_all()
	print("")
	if _failures.is_empty():
		print("RESULT: PASS (%d checks)" % _passed)
		quit(0)
		return
	print("RESULT: FAIL (%d passed, %d failed)" % [_passed, _failures.size()])
	for failure in _failures:
		print("  [FAIL] " + failure)
	quit(1)


# --- Harness ----------------------------------------------------------------

func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		return
	var message: String = label
	if not detail.is_empty():
		message += " (" + detail + ")"
	_failures.append(message)
	print("  [FAIL] " + message)


func _section(title: String) -> void:
	print("\n[" + title + "]")


func _approx(actual: float, expected: float, tolerance: float) -> bool:
	return absf(actual - expected) <= tolerance


func _current_ticks() -> int:
	return Engine.get_physics_frames()


func _release_all() -> void:
	for action in INPUT_ACTIONS:
		if InputMap.has_action(action):
			Input.action_release(action)


func _press(actions: Array) -> void:
	for action in actions:
		Input.action_press(action)


## Advances whole physics ticks and waits for the following idle frame.
func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


## Presses an action for one physics tick (so is_action_just_pressed fires),
## then releases it.
func _tap_action(action: String) -> void:
	Input.action_press(action)
	await _step(1)
	Input.action_release(action)


## Steps until `predicate` returns true. Returns ticks waited, or -1 on timeout.
func _wait_until(predicate: Callable, max_ticks: int) -> int:
	for tick in range(max_ticks):
		await _step(1)
		if predicate.call():
			return tick + 1
	return -1


func _reset_logs() -> void:
	_enemy_state_log.clear()
	_enemy_damage_log.clear()
	_enemy_died_count = 0
	_enemy_death_tick = 0
	_player_damage_log.clear()
	_player_died_count = 0
	_player_dodge_count = 0


func _spawn_room() -> void:
	await _free_room()
	_release_all()
	_reset_logs()
	_room = ROOM_SCENE.instantiate() as TestRoom
	root.add_child(_room)
	_player = _room.get_node("Player") as PlayerController
	_enemy = _room.get_node("TestEnemy") as TestEnemy
	_enemy.state_changed.connect(_on_enemy_state_changed)
	_enemy.damaged.connect(_on_enemy_damaged)
	_enemy.died.connect(_on_enemy_died)
	_player.damaged.connect(_on_player_damaged)
	_player.died.connect(_on_player_died)
	_player.dodged.connect(_on_player_dodged)
	await _step(2)


func _free_room() -> void:
	_release_all()
	if _room != null and is_instance_valid(_room):
		_room.queue_free()
		_room = null
		_player = null
		_enemy = null
		await process_frame
		await process_frame


func _on_enemy_state_changed(new_state: int) -> void:
	_enemy_state_log.append(new_state)


func _on_enemy_damaged(amount: int, health_left: int) -> void:
	_enemy_damage_log.append(amount)


func _on_enemy_died() -> void:
	_enemy_died_count += 1
	_enemy_death_tick = _current_ticks()


func _on_player_damaged(amount: int, health_left: int) -> void:
	_player_damage_log.append(amount)


func _on_player_died() -> void:
	_player_died_count += 1


func _on_player_dodged() -> void:
	_player_dodge_count += 1


func _enemy_alive() -> bool:
	return _enemy != null and is_instance_valid(_enemy) and _enemy.state != TestEnemy.State.DEATH


func _sparks_in_room() -> Array:
	var sparks: Array = []
	if _room == null or not is_instance_valid(_room):
		return sparks
	for child in _room.get_children():
		if child.get_script() == SPARK_SCRIPT:
			sparks.append(child)
	return sparks


func _player_visual() -> Node2D:
	return _player.get_node("Visual") as Node2D


## Points the real mouse cursor at `world_point` so the player (who faces the
## mouse) aims at it. Headless runs have no cursor: there the player's aim is
## stable relative to the camera, so nothing needs to be warped.
func _aim_at(world_point: Vector2) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var viewport: Viewport = _player.get_viewport()
	var target_viewport: Vector2 = viewport.get_canvas_transform() * world_point
	var viewport_size: Vector2 = _player.get_viewport_rect().size
	var window_size: Vector2 = Vector2(_player.get_window().size)
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		target_viewport *= window_size / viewport_size
	Input.warp_mouse(target_viewport)
	await _step(2)


# --- 1. Constants, input map, layers ---------------------------------------

func _test_constants_and_input() -> void:
	_section("1/10 Constants, input map and physics layers")

	_check(Combat.PLAYER_ATTACK_DAMAGE == 10, "player attack damage is 10")
	_check(Combat.ENEMY_MAX_HEALTH == 50, "enemy health is 50")
	_check(Combat.DODGE_DURATION == 0.2, "dodge duration is 0.2 s")
	_check(Combat.DODGE_COOLDOWN == 1.5, "dodge cooldown is 1.5 s")
	_check(Combat.DODGE_SPEED_MULTIPLIER == 2.5, "dodge speed multiplier is 2.5")
	_check(Combat.PLAYER_MAX_HEALTH == 100, "player health is 100")
	_check(Combat.ENEMY_SPEED == 120.0, "enemy chase speed is 120 px/s")
	_check(Combat.ENEMY_ATTACK_DAMAGE == 5, "enemy attack damage is 5")
	_check(Combat.ENEMY_ATTACK_INTERVAL == 1.5, "enemy attack interval is 1.5 s")
	_check(Combat.ENEMY_DETECTION_RADIUS == 300.0, "detection radius is 300 px")
	_check(Combat.ENEMY_ATTACK_RANGE == 40.0, "enemy attack range is 40 px")
	_check(Combat.PLAYER_ATTACK_DURATION == 0.15, "player hitbox lives 0.15 s")
	_check(Combat.DODGE_IFRAME_TAIL == 0.2, "i-frames last 0.2 s after the dodge")

	_check(Combat.LAYER_WORLD == 1 and Combat.LAYER_PLAYER == 2
			and Combat.LAYER_ENEMY == 4 and Combat.LAYER_PLAYER_ATTACK == 8,
			"layer bit constants are 1/2/4/8")
	_check(ProjectSettings.get_setting("layer_names/2d_physics/layer_3") == "Enemy",
			"physics layer 3 is named Enemy")
	_check(ProjectSettings.get_setting("layer_names/2d_physics/layer_4") == "PlayerAttack",
			"physics layer 4 is named PlayerAttack")

	_check(InputMap.has_action("attack"), "InputMap has action 'attack'")
	var attack_is_lmb: bool = false
	if InputMap.has_action("attack"):
		for event in InputMap.action_get_events("attack"):
			if event is InputEventMouseButton \
					and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				attack_is_lmb = true
	_check(attack_is_lmb, "'attack' is bound to the left mouse button")

	_check(InputMap.has_action("dodge"), "InputMap has action 'dodge'")
	var dodge_is_space: bool = false
	if InputMap.has_action("dodge"):
		for event in InputMap.action_get_events("dodge"):
			if event is InputEventKey:
				var key_event := event as InputEventKey
				if key_event.physical_keycode == KEY_SPACE or key_event.keycode == KEY_SPACE:
					dodge_is_space = true
	_check(dodge_is_space, "'dodge' is bound to Space")


# --- 2. Scene structure -----------------------------------------------------

func _test_scene_structure() -> void:
	_section("2/10 Scene structure")
	_check(_enemy is CharacterBody2D, "TestEnemy root is a CharacterBody2D")
	_check(_enemy.motion_mode == CharacterBody2D.MOTION_MODE_FLOATING,
			"enemy uses FLOATING motion mode (top-down)")
	_check(_enemy.collision_layer == 4, "enemy is on the Enemy layer (4)")
	_check(_enemy.collision_mask == 1,
			"enemy only scans World (mask 1), so it never pushes the player")
	_check(_enemy.max_health == 50 and _enemy.health == 50, "enemy starts with 50 HP")
	_check(_enemy.state == TestEnemy.State.IDLE, "enemy starts in IDLE")

	var enemy_instances: int = 0
	for child in _room.get_children():
		if child is TestEnemy:
			enemy_instances += 1
	_check(enemy_instances == 1, "test room contains exactly one TestEnemy", "found %d" % enemy_instances)
	_check(_room.has_node("TestEnemy"), "test room has a TestEnemy node")

	var enemy_shape := _enemy.get_node("CollisionShape2D") as CollisionShape2D
	_check(enemy_shape.shape is CircleShape2D, "enemy collider is a CircleShape2D")
	if enemy_shape.shape is CircleShape2D:
		_check(_approx((enemy_shape.shape as CircleShape2D).radius, 16.0, 0.01),
				"enemy collider radius is 16 px")

	var body_rect := _enemy.get_node_or_null("Visual/Body") as ColorRect
	_check(body_rect != null, "enemy has a ColorRect body visual")
	if body_rect != null:
		_check(body_rect.color.r > body_rect.color.g and body_rect.color.r > body_rect.color.b,
				"enemy body visual is red")

	var zone := _enemy.get_node("DetectionZone") as Area2D
	_check(zone != null, "enemy has a DetectionZone Area2D")
	if zone != null:
		_check(zone.collision_layer == 0 and zone.collision_mask == 2,
				"DetectionZone scans only the Player layer (mask 2, own layer 0)")
		_check(zone.monitoring, "DetectionZone monitoring is enabled")
		var zone_shape := zone.get_node("CollisionShape2D") as CollisionShape2D
		_check(zone_shape.shape is CircleShape2D, "DetectionZone shape is a circle")
		if zone_shape.shape is CircleShape2D:
			_check(_approx((zone_shape.shape as CircleShape2D).radius, 300.0, 0.01),
					"DetectionZone radius is 300 px")

	var anim := _enemy.get_node("AnimationPlayer") as AnimationPlayer
	_check(anim != null, "enemy has an AnimationPlayer")
	if anim != null:
		_check(anim.has_animation("hurt"), "AnimationPlayer has a 'hurt' animation")
		_check(anim.has_animation("death"), "AnimationPlayer has a 'death' animation")
		_check(anim.has_animation("attack"), "AnimationPlayer has an 'attack' animation")

	# --- Player combat nodes ---
	_check(_player.collision_layer == 2 and _player.collision_mask == 1,
			"player stays on layer 2 and collides only with World (Part 1 unchanged)")
	_check(_player.health == 100 and _player.max_health == 100, "player starts with 100 HP")
	_check(_player.reload_on_death, "reload_on_death is enabled by default")

	var hitbox := _player.get_node_or_null("Hitbox") as Area2D
	_check(hitbox != null, "player has a Hitbox Area2D")
	if hitbox != null:
		_check(hitbox.collision_layer == 8, "hitbox is on the PlayerAttack layer (8)")
		_check(hitbox.collision_mask == 4, "hitbox scans only the Enemy layer (mask 4)")
		_check(hitbox.monitoring == false, "hitbox is idle (monitoring off) before an attack")
		_check(hitbox.monitorable == false, "hitbox is not monitorable by other areas")
		_check(hitbox.position.is_equal_approx(Vector2(Combat.PLAYER_ATTACK_REACH, 0.0)),
				"hitbox sits in front of the player on the +X axis")
		var hit_shape := hitbox.get_node("CollisionShape2D") as CollisionShape2D
		_check(hit_shape.shape is CircleShape2D, "hitbox shape is a circle")
		if hit_shape.shape is CircleShape2D:
			_check(_approx((hit_shape.shape as CircleShape2D).radius, Combat.PLAYER_ATTACK_RADIUS, 0.01),
					"hitbox radius is 26 px")
		_check(hit_shape.disabled == false, "hitbox shape is always enabled; activity is driven by monitoring")
	_check(_player.get_node_or_null("Visual/Slash") != null, "player has a Slash visual")
	var slash := _player.get_node("Visual/Slash") as Node2D
	_check(slash != null and slash.visible == false, "Slash visual is hidden outside attacks")

	var health_label := _room.get_node_or_null("HUD/HealthLabel") as Label
	_check(health_label != null, "HUD has a HealthLabel")
	if health_label != null:
		_check(health_label.text == "HP 100 / 100", "HUD shows the starting health", health_label.text)

	var hint := _room.get_node_or_null("HUD/ControlsHint") as Label
	_check(hint != null and hint.text.contains("ЛКМ") and hint.text.contains("Space"),
			"HUD controls hint mentions attack and dodge")


# --- 3. Enemy FSM: IDLE -> CHASE -> IDLE -----------------------------------

func _test_enemy_idle_chase() -> void:
	_section("3/10 Enemy FSM: IDLE -> CHASE -> IDLE")
	await _spawn_room()
	_check(_enemy.state == TestEnemy.State.IDLE, "enemy is IDLE at spawn")
	await _step(30)
	_check(_enemy.state == TestEnemy.State.IDLE and _enemy.velocity == Vector2.ZERO,
			"enemy stays IDLE while the player is outside the 300 px DetectionZone")

	# Step inside the zone.
	_player.teleport_to(_enemy.global_position - Vector2(200, 0))
	await _step(3)
	_check(_enemy.state == TestEnemy.State.CHASE, "enemy switches IDLE -> CHASE when the player enters DetectionZone")
	_check(_enemy_state_log.has(TestEnemy.State.CHASE), "state_changed was emitted for CHASE")

	var from: Vector2 = _enemy.global_position
	await _step(6)
	var to: Vector2 = _enemy.global_position
	var delta: Vector2 = to - from
	_check(_approx(delta.length() / (6.0 / 60.0), 120.0, 0.5),
			"chase speed is 120 px/s", "measured=%.2f px/s" % (delta.length() * 10.0))
	_check(delta.x < -10.0 and absf(delta.y) < 0.05, "enemy chases straight toward the player", "delta=%s" % delta)

	# Step out of the zone: the enemy must give up.
	_player.teleport_to(_enemy.global_position - Vector2(800, 0))
	await _step(5)
	_check(_enemy.state == TestEnemy.State.IDLE, "enemy switches CHASE -> IDLE when the player leaves DetectionZone")
	_check(_enemy_state_log.back() == TestEnemy.State.IDLE, "state_changed was emitted for IDLE")

	# And notice the player again.
	_player.teleport_to(_enemy.global_position - Vector2(150, 0))
	await _step(4)
	_check(_enemy.state == TestEnemy.State.CHASE, "enemy re-acquires the player on re-entering DetectionZone")


# --- 4. Enemy ATTACK cadence ------------------------------------------------

func _test_enemy_attack_cadence() -> void:
	_section("4/10 Enemy ATTACK: range, damage and 1.5 s cadence")
	await _spawn_room()

	_player.teleport_to(_enemy.global_position - Vector2(35, 0))
	var hit_ticks: int = await _wait_until(func() -> bool: return _player.health < 100, 20)
	_check(hit_ticks > 0, "enemy attacks shortly after the player enters its 40 px range")
	_check(_player.health == 95, "enemy strike deals 5 damage", "hp=%d" % _player.health)
	_check(_enemy.state == TestEnemy.State.ATTACK, "enemy is in ATTACK while the player is in range")
	_check(_enemy.velocity == Vector2.ZERO, "enemy stands still while attacking")
	_check(_enemy.attack_count == 1, "exactly one strike was performed", "count=%d" % _enemy.attack_count)
	_check(_enemy_state_log.has(TestEnemy.State.ATTACK), "state_changed was emitted for ATTACK")
	_check(_player.velocity.x < -50.0, "the hit knocks the player away from the enemy",
			"velocity=%s" % _player.velocity)

	await _step(1)
	var blink_modulate: Color = _player_visual().modulate
	_check(blink_modulate != Color.WHITE, "player sprite blinks after taking damage", str(blink_modulate))

	# 70 ticks (1.17 s) after the first strike: still only one hit.
	await _step(69)
	_check(_player.health == 95, "enemy respects its 1.5 s interval (no early second strike)",
			"hp=%d after %.2f s" % [_player.health, 70.0 / 60.0])
	_check(_enemy.attack_count == 1, "still one strike 1.17 s after the first", "count=%d" % _enemy.attack_count)
	_check(_player_visual().modulate == Color.WHITE, "damage blink has ended by 1.17 s")

	# By +100 ticks the second strike has landed (at ~90 ticks).
	await _step(29)
	_check(_enemy.attack_count == 2, "second strike lands at ~1.5 s", "count=%d" % _enemy.attack_count)
	_check(_player.health == 90, "second strike deals another 5 damage", "hp=%d" % _player.health)
	_check(_enemy.state == TestEnemy.State.ATTACK or _enemy.state == TestEnemy.State.CHASE,
			"after the strike the enemy chases the knocked-back player / is already in ATTACK",
			"state=%d" % _enemy.state)

	# No third strike before ~3.0 s.
	await _step(30)
	_check(_player.health == 90 and _enemy.attack_count == 2,
			"no extra strike between the 1.5 s and 3.0 s marks", "hp=%d count=%d" % [_player.health, _enemy.attack_count])

	await _step(70)
	_check(_enemy.attack_count == 3 and _player.health == 85,
			"third strike lands at ~3.0 s", "hp=%d count=%d" % [_player.health, _enemy.attack_count])
	_check(_player_damage_log == [5, 5, 5], "player damaged signal fired once per strike with 5", str(_player_damage_log))

	# Leave the range: ATTACK -> CHASE, then IDLE outside the zone.
	_player.teleport_to(_enemy.global_position - Vector2(100, 0))
	await _step(3)
	_check(_enemy.state == TestEnemy.State.CHASE, "leaving attack range in DetectionZone returns to CHASE")
	_player.teleport_to(_enemy.global_position - Vector2(400, 0))
	await _step(4)
	_check(_enemy.state == TestEnemy.State.IDLE, "leaving DetectionZone returns to IDLE")


# --- 5. Enemy HURT (direct) -------------------------------------------------

func _test_enemy_hurt_direct() -> void:
	_section("5/10 Enemy HURT: damage, knockback, stagger and recovery")
	await _spawn_room()
	var start_pos: Vector2 = _enemy.global_position

	_check(_enemy.take_damage(10, start_pos - Vector2(50, 0)) == true, "take_damage(10) is accepted")
	_check(_enemy.health == 40, "enemy health drops by 10", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [10], "damaged signal fired once with 10", str(_enemy_damage_log))
	_check(_enemy.state == TestEnemy.State.HURT, "enemy switches to HURT")

	# Re-entering HURT while staggered restarts it without a duplicate state signal.
	_check(_enemy.take_damage(10, start_pos - Vector2(50, 0)) == true, "a second hit during HURT is accepted")
	_check(_enemy.health == 30, "second hit reduces health to 30", "hp=%d" % _enemy.health)
	var hurt_state_events: int = _enemy_state_log.count(TestEnemy.State.HURT)
	_check(hurt_state_events == 1, "HURT -> HURT does not emit a duplicate state_changed", "count=%d" % hurt_state_events)

	# The HURT tick applies the knockback velocity on the next physics step.
	_check(_enemy.global_position.x - start_pos.x < 0.01, "enemy has not moved before its HURT tick")
	await _step(1)
	_check(_enemy.velocity.x > 300.0 and absf(_enemy.velocity.y) < 0.01,
			"enemy is knocked back away from the damage source", "velocity=%s" % _enemy.velocity)

	await _step(5)
	_check(_enemy.state == TestEnemy.State.HURT, "enemy stays in HURT during the stagger")
	_check(_enemy.global_position.x - start_pos.x > 15.0,
			"enemy slides away while staggered", "moved=%.2f px" % (_enemy.global_position.x - start_pos.x))
	_check(_enemy.global_position.y == start_pos.y, "knockback is directed straight away from the source")

	# Player is far away, so the enemy recovers to IDLE after the stagger.
	await _step(12)
	_check(_enemy.state == TestEnemy.State.IDLE, "enemy returns to IDLE after HURT when the player is not detected")
	_check(_enemy_state_log.size() == 2
			and _enemy_state_log[0] == TestEnemy.State.HURT
			and _enemy_state_log[1] == TestEnemy.State.IDLE,
			"state log is HURT -> IDLE", str(_enemy_state_log))

	# Invalid amounts are ignored.
	_check(_enemy.take_damage(0) == false and _enemy.health == 30, "zero damage is ignored")


# --- 6. Player attack, hit spark, enemy DEATH ------------------------------

func _test_player_attack_and_enemy_death() -> void:
	_section("6/10 Player attack: hitbox, hit spark, 5 hits to kill, clean death")
	await _spawn_room()
	_release_all()

	# Open floor far from every obstacle; the enemy is placed along the mouse
	# aim direction, so the test does not depend on the actual cursor position.
	_player.teleport_to(Vector2(-200, -500))
	await _step(30)
	var aim: Vector2 = _player.get_global_mouse_position() - _player.global_position
	_check(aim.length() > 1.0, "mouse aim gives a usable direction", "aim=%s" % aim)
	if aim.length() <= 1.0:
		aim = Vector2.RIGHT
	var aim_dir: Vector2 = aim.normalized()
	_enemy.global_position = _player.global_position + aim_dir * 46.0
	await _step(2)
	_check(_enemy.state == TestEnemy.State.CHASE or _enemy.state == TestEnemy.State.ATTACK,
			"enemy notices the player placed 46 px away")
	var aim_now: Vector2 = (_player.get_global_mouse_position() - _player.global_position).normalized()
	_check(aim_now.dot(aim_dir) > 0.999, "aim direction is stable while standing still")
	await _aim_at(_enemy.global_position)

	await _tap_action("attack")
	_check(_player.is_attacking(), "LMB starts an attack")
	var hit_ticks: int = await _wait_until(func() -> bool: return _enemy.health < 50, 10)
	_check(hit_ticks > 0 and hit_ticks <= 9, "hitbox connects within its 0.15 s lifetime", "ticks=%d" % hit_ticks)
	_check(_enemy.health == 40, "one swing deals exactly 10 damage (one hit per swing)", "hp=%d" % _enemy.health)
	_check(_enemy_damage_log == [10], "enemy damaged signal fired once", str(_enemy_damage_log))
	_check(_enemy.state == TestEnemy.State.HURT, "enemy enters HURT after the hit")
	_check(_sparks_in_room().size() >= 1, "hit_spark.tscn was instanced in the room on hit")

	var pos_at_hit: Vector2 = _enemy.global_position
	await _step(8)
	_check(_enemy.state == TestEnemy.State.HURT, "enemy is still staggered 8 ticks after the hit")
	var knock: Vector2 = _enemy.global_position - pos_at_hit
	_check(knock.dot(aim_dir) > 15.0, "enemy is knocked away from the player along the aim line", "knock=%s" % knock)
	_check(_enemy.health == 40, "the same swing does not hit the enemy twice")

	# The spark is gone after its 0.3 s lifetime.
	await _step(20)
	_check(_sparks_in_room().is_empty(), "hit spark frees itself after 0.3 s", "left=%d" % _sparks_in_room().size())

	# Swing until the enemy dies (cooldown 0.35 s -> one swing every 0.45 s).
	# Before each swing, wait until the enemy has chased back into reach.
	var swings: int = 1
	var guard: int = 0
	while _enemy_alive() and swings < 12 and guard < 24:
		guard += 1
		await _wait_until(func() -> bool:
			return not _enemy_alive() or _player.global_position.distance_to(_enemy.global_position) <= 55.0, 60)
		if not _enemy_alive():
			break
		# Keep the player aiming at the enemy (matters when a real cursor exists).
		await _aim_at(_enemy.global_position)
		if not _enemy_alive():
			break
		var hp_before_swing: int = _enemy.health
		await _tap_action("attack")
		swings += 1
		await _step(8)
		if _enemy_alive() and _enemy.health < hp_before_swing:
			_check(_enemy.state == TestEnemy.State.HURT, "every landed swing staggers the enemy",
					"swing=%d state=%d" % [swings, _enemy.state])
		await _step(19)

	_check(_enemy_alive() == false, "enemy dies after 5 hits of 10 damage", "swings=%d" % swings)
	_check(swings == 5, "five swings are enough (10 damage each vs 50 HP)", "swings=%d" % swings)
	_check(_enemy_damage_log == [10, 10, 10, 10, 10], "damage log is five hits of 10", str(_enemy_damage_log))
	_check(_enemy_died_count == 1, "died signal fired exactly once", "count=%d" % _enemy_died_count)
	_check(_enemy_state_log.back() == TestEnemy.State.DEATH, "last state is DEATH")

	if is_instance_valid(_enemy):
		_check(_enemy.state == TestEnemy.State.DEATH, "enemy is in DEATH")
		_check(_enemy.health == 0, "enemy health is 0")
		_check(_enemy.take_damage(10, _player.global_position) == false, "a dying enemy ignores further damage")
		_check(_enemy.health == 0 and _enemy_damage_log.size() == 5, "ignored damage changes nothing")
		_check(_enemy.velocity == Vector2.ZERO, "dying enemy does not move")

	# Deferred collision/detection shutdown takes effect on the next physics step.
	await _step(2)
	if is_instance_valid(_enemy):
		_check(_enemy.collision_layer == 0 and _enemy.collision_mask == 0,
				"dead enemy leaves all collision layers")
		var dead_shape := _enemy.get_node("CollisionShape2D") as CollisionShape2D
		_check(dead_shape.disabled, "dead enemy's collider is disabled")
		var dead_zone := _enemy.get_node("DetectionZone") as Area2D
		_check(dead_zone.monitoring == false, "dead enemy's DetectionZone stops monitoring")

	# Corpse disappears 1 s after death; signals clean up with it.
	var freed_ticks: int = await _wait_until(func() -> bool: return not is_instance_valid(_enemy), 90)
	_check(freed_ticks > 0, "dead enemy is freed after its 1 s death duration", "ticks=%d" % freed_ticks)
	var lifetime_ticks: int = _current_ticks() - _enemy_death_tick
	_check(lifetime_ticks >= 58 and lifetime_ticks <= 63,
			"death lasts 1 s (60 ticks) from the lethal hit, not instant and not stuck", "ticks=%d" % lifetime_ticks)
	_check(_enemy_death_tick > 0, "death tick was recorded")

	# Attacking empty space after the enemy is gone must not raise errors.
	for _i in range(3):
		await _tap_action("attack")
		await _step(24)
	_check(_sparks_in_room().is_empty(), "no hit sparks are spawned without a target")
	_check(_enemy_died_count == 1, "no duplicate death notifications after cleanup")
	_check(_player.health > 0, "player survived the fight", "hp=%d" % _player.health)


# --- 7. Dodge mechanics and i-frames (no enemy interference) ----------------

func _test_dodge_mechanics_and_iframes() -> void:
	_section("7/10 Dodge: dash, alpha, cooldown, i-frames and facing fallback")
	await _spawn_room()
	_release_all()

	# --- Seven: dash along last movement direction, pinned to open floor ---
	_player.teleport_to(Vector2(-400, -600))
	await _step(3)
	_press(["move_left"])
	await _step(6)
	Input.action_release("move_left")
	await _step(1)

	var x_before: float = _player.global_position.x
	var y_before: float = _player.global_position.y
	await _tap_action("dodge")  # tick 0: the dodge starts
	_check(_player.is_dodging(), "Space starts a dodge")
	_check(_player.is_invulnerable(), "player is invulnerable at the start of the dodge")
	_check(_player_dodge_count == 1, "dodged signal fired once")
	_check(_approx(_player.velocity.x, -_player.max_speed * Combat.DODGE_SPEED_MULTIPLIER, 0.01)
			and absf(_player.velocity.y) < 0.01,
			"dash goes along the last movement direction at 2.5x max speed", "velocity=%s" % _player.velocity)

	# Visuals are updated in _process, i.e. one idle frame after the physics tick.
	await _step(1)  # tick 1
	_check(_approx(_player_visual().modulate.a, Combat.DODGE_ALPHA, 0.01),
			"player sprite is semi-transparent during the dodge", "alpha=%.3f" % _player_visual().modulate.a)

	# "attack" is ignored while dodging (no attack state / no hitbox).
	await _tap_action("attack")  # tick 2
	_check(not _player.is_attacking(), "attack input is ignored during a dodge")

	await _step(9)  # ticks 3..11 -> 12 dash ticks in total (0..11)
	_check(_player.is_dodging(), "dodge is still active before 0.2 s")
	_check(_approx(x_before - _player.global_position.x, 130.0, 0.5),
			"dash covers max_speed * 2.5 * 0.2 = 130 px", "travelled=%.2f px" % (x_before - _player.global_position.x))
	_check(_approx(_player.global_position.y, y_before, 0.01), "dash does not drift sideways")

	# Tick 12: the dash is over, but the i-frame tail continues.
	await _step(1)  # tick 12
	_check(not _player.is_dodging(), "dodge ends after 0.2 s")
	_check(_player.is_invulnerable(), "i-frames continue after the dash (0.2 s tail)")
	_check(_player.velocity.length() <= _player.max_speed + 0.01,
			"velocity is clamped to normal max speed when the dash ends", "v=%.2f" % _player.velocity.length())
	await _step(1)  # tick 13, now renders the post-dodge visuals
	_check(_approx(_player_visual().modulate.a, 1.0, 0.01), "sprite opacity is restored after the dash")

	# Tick 23: still invulnerable; tick 24: vulnerable again (12 dash + 12 tail ticks).
	await _step(9)  # ticks 14..22
	await _step(1)  # tick 23
	_check(_player.is_invulnerable(), "player is still invulnerable just before the tail ends")
	await _step(1)  # tick 24
	_check(not _player.is_invulnerable(), "invulnerability ends 0.2 s after the dash")

	# --- Cooldown: 1.5 s from the dodge start ---
	await _step(3)  # ticks 25..27
	_check(_player.get_dodge_cooldown_left() > 0.5, "dodge cooldown is still running", "left=%.2f" % _player.get_dodge_cooldown_left())
	await _tap_action("dodge")
	_check(not _player.is_dodging() and not _player.is_invulnerable(), "dodge is rejected while on cooldown")
	_check(_player_dodge_count == 1, "rejected dodge does not emit dodged")

	# Tick 90 since the first dodge start: cooldown (90 ticks) has expired.
	await _step(62)  # ticks 29..90 (rejected tap was tick 28)
	_check(_player.get_dodge_cooldown_left() == 0.0, "cooldown is over after 1.5 s")
	await _tap_action("dodge")
	_check(_player.is_dodging(), "dodge is available again after 1.5 s")
	_check(_player.is_invulnerable(), "second dodge grants i-frames again")

	# --- i-frames actually reject damage ---
	var hp_before: int = _player.health
	var blocked_mid: bool = _player.take_damage(7, _player.global_position + Vector2(50, 0))
	_check(blocked_mid == false, "take_damage is rejected during the dash")
	_check(_player.health == hp_before, "health is unchanged by blocked damage", "hp=%d" % _player.health)

	await _step(12)  # dash has ended, tail is still active
	_check(not _player.is_dodging() and _player.is_invulnerable(), "tail i-frames are active after the second dash")
	var blocked_tail: bool = _player.take_damage(7, _player.global_position + Vector2(50, 0))
	_check(blocked_tail == false, "take_damage is rejected during the i-frame tail")
	_check(_player.health == hp_before and _player_damage_log.is_empty(), "no damage events were emitted for blocked hits")

	await _step(11)  # tick 23 of the second dodge: still invulnerable
	_check(_player.is_invulnerable(), "second dodge tail lasts the full 0.2 s")
	await _step(1)  # tick 24: vulnerable
	_check(not _player.is_invulnerable(), "second dodge invulnerability expires")

	# --- Damage lands once vulnerable: HP, knockback, blink ---
	var accepted: bool = _player.take_damage(7, _player.global_position + Vector2(50, 0))
	_check(accepted == true, "take_damage is accepted when not invulnerable")
	_check(_player.health == hp_before - 7 and _player_damage_log == [7], "health drops by 7 and damaged fired",
			"hp=%d log=%s" % [_player.health, str(_player_damage_log)])
	_check(_player.velocity.x < -300.0, "damage applies knockback away from the source", "velocity=%s" % _player.velocity)
	await _step(1)
	_check(_player_visual().modulate != Color.WHITE, "sprite blinks after damage", str(_player_visual().modulate))
	await _step(24)
	_check(_player_visual().modulate == Color.WHITE, "blink ends after ~0.35 s", str(_player_visual().modulate))

	# --- No prior movement: dodge along the facing direction ---
	await _spawn_room()
	_release_all()
	await _step(2)
	var facing_before: Vector2 = Vector2.RIGHT.rotated(_player.rotation)
	var pos_before: Vector2 = _player.global_position
	await _tap_action("dodge")
	_check(_player.is_dodging(), "dodge works without prior movement input")
	await _step(8)
	var moved: Vector2 = _player.global_position - pos_before
	_check(moved.length() > 50.0 and moved.normalized().dot(facing_before) > 0.995,
			"without movement input the dodge follows the facing direction",
			"moved=%s facing=%s" % [moved, facing_before])


# --- 8. i-frames vs a real enemy strike (pinned at the wall) ----------------

func _test_iframes_against_real_enemy_strike() -> void:
	_section("8/10 Dodge i-frames against a real enemy strike")
	await _spawn_room()
	_release_all()

	# Pin the player against the left wall and park the enemy 35 px to the right.
	# Dodging left then cannot create distance, so only i-frames prevent damage.
	_player.teleport_to(Vector2(-1240, -500))
	_enemy.global_position = Vector2(-1205, -500)
	_press(["move_left"])

	var first_hit_ticks: int = await _wait_until(func() -> bool: return _player.health < 100, 30)
	_check(first_hit_ticks > 0, "enemy lands its first strike on the adjacent player")
	_check(_player.health == 95, "first strike deals 5 damage", "hp=%d" % _player.health)
	_check(_enemy.state == TestEnemy.State.ATTACK and _enemy.attack_count == 1, "enemy is in ATTACK after the first strike")
	await _step(1)
	var pinned_x: float = _player.global_position.x
	_check(_approx(pinned_x, -1240.0, 0.2), "player stays pinned against the left wall", "x=%.2f" % pinned_x)

	# 70 ticks (1.17 s) after the first strike: dodge into the wall. Invulnerability
	# covers ticks 71..94 while the enemy's second strike lands at ~tick 90.
	await _step(69)
	Input.action_release("move_left")
	_check(_player.health == 95 and _enemy.attack_count == 1, "nothing happens before the 1.5 s mark")
	await _tap_action("dodge")
	_check(_player.is_dodging() and _player.is_invulnerable(), "dodge starts right before the enemy's second strike")
	_check(_approx(_player.global_position.x, -1240.0, 0.5),
			"the dash into the wall is blocked by collision, so the player stays in range",
			"x=%.2f" % _player.global_position.x)

	# Stepping 29 more ticks reaches t=100: the second strike (t~90) was blocked.
	await _step(29)
	_check(_enemy.attack_count == 2, "the enemy really attempted its second strike at ~1.5 s", "count=%d" % _enemy.attack_count)
	_check(_player.health == 95, "the strike during i-frames dealt no damage", "hp=%d" % _player.health)
	_check(_enemy.state == TestEnemy.State.ATTACK, "enemy is still in ATTACK next to the pinned player")
	_check(_player.global_position.distance_to(_enemy.global_position) <= 40.0, "player is still inside the enemy's attack range")
	_check(not _player.is_invulnerable(), "i-frames are over at t=100")

	# The third strike at ~3.0 s is no longer blocked.
	await _step(100)
	_check(_enemy.attack_count == 3, "third strike lands at ~3.0 s", "count=%d" % _enemy.attack_count)
	_check(_player.health == 90, "without i-frames the strike deals 5 damage", "hp=%d" % _player.health)
	_check(_player_damage_log == [5, 5], "damaged signal fired for strikes 1 and 3 only", str(_player_damage_log))


# --- 9. Player death --------------------------------------------------------

func _test_player_death() -> void:
	_section("9/10 Player death at 0 HP")
	await _spawn_room()
	_release_all()
	_check(_player.reload_on_death, "reload_on_death defaults to true in the room")
	_player.reload_on_death = false  # keep the SceneTree test alive

	_check(_player.take_damage(60, _player.global_position + Vector2(30, 0)) == true, "first hit of 60 is accepted")
	_check(_player.health == 40, "health 100 -> 40", "hp=%d" % _player.health)
	_check(_player_died_count == 0, "player is not dead at 40 HP")
	_check(_player.take_damage(60, _player.global_position + Vector2(30, 0)) == true, "lethal hit is accepted")
	_check(_player.health == 0, "health is clamped to 0", "hp=%d" % _player.health)
	_check(_player.is_dead(), "player is dead at 0 HP")
	_check(_player_died_count == 1, "died signal fired exactly once")
	_check(_player_damage_log == [60, 60], "damaged signal fired for both hits", str(_player_damage_log))
	_check(_player.take_damage(5) == false and _player.health == 0, "damage is ignored after death")
	_player.heal(10)
	_check(_player.health == 0, "heal does not revive a dead player (health stays 0)")

	await _step(2)
	_check(_approach(_player_visual().modulate.a, 0.3, 0.01), "dead player fades out", "alpha=%.3f" % _player_visual().modulate.a)

	var dead_pos: Vector2 = _player.global_position
	_press(["move_right"])
	Input.action_press("attack")
	Input.action_press("dodge")
	await _step(1)
	Input.action_release("attack")
	Input.action_release("dodge")
	await _step(19)
	_release_all()
	_check(not _player.is_dodging() and not _player.is_invulnerable(), "dead player cannot dodge")
	_check(not _player.is_attacking(), "dead player cannot attack")
	_check(_player.global_position.distance_to(dead_pos) < 0.001, "dead player cannot move",
			"moved=%.3f px" % _player.global_position.distance_to(dead_pos))


func _approach(actual: float, expected: float, tolerance: float) -> bool:
	return absf(actual - expected) <= tolerance


# --- 10. Hit spark standalone ----------------------------------------------

func _test_hit_spark_standalone() -> void:
	_section("10/10 hit_spark.tscn lifetime")
	var spark := SPARK_SCENE.instantiate() as Node2D
	_check(spark != null, "hit_spark.tscn instantiates as Node2D")
	if spark == null:
		return
	root.add_child(spark)
	spark.global_position = Vector2(100, 100)
	await _step(2)
	_check(is_instance_valid(spark), "hit spark is alive at the start")
	await _step(15)  # 17 ticks = 0.28 s
	_check(is_instance_valid(spark), "hit spark is still alive just before 0.3 s")
	await _step(4)  # 21 ticks = 0.35 s
	_check(not is_instance_valid(spark), "hit spark frees itself after 0.3 s")
