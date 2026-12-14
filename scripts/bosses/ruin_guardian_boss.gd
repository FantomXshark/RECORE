class_name RuinGuardianBoss
extends BaseEnemy
## RE:CORE / Part 6: boss "Хранитель Руин" (Ruin Guardian), 500 HP.
##
## The boss extends BaseEnemy (FSM: IDLE / CHASE / ATTACK / HURT / DEATH) and
## is not staggerable: hits only flash it, they never interrupt an action.
##
## Phase 1 (100% .. 50% HP), move speed PHASE_ONE_SPEED = 88 px/s:
##   SLAM   - slow area strike: a red DangerZone (radius 135 px) appears at
##            the player's position for SLAM_WINDUP = 0.8 s, then explodes for
##            SLAM_DAMAGE = 16 when the player is still inside.
##   SUMMON - summons SUMMON_COUNT = 2 Scouts (scout_enemy.tscn) next to the
##            boss. While two summoned Scouts are alive the boss only slams;
##            when both are dead and the 12 s summon cooldown is over it
##            summons two new ones.
##
## Phase 2 (50% .. 0% HP) - entered automatically when health crosses 50%:
##   the boss roars, speeds up to PHASE_TWO_SPEED = 165 px/s and alternates
##   FAN  - a fan of 5 energy projectiles (56° total spread, 260 px/s, 8
##          damage each) after a 0.5 s charge-up telegraph;
##   DASH - a telegraphed lunge: 0.6 s of red danger zones along the lane,
##          then a 620 px/s dash for up to 340 px that deals 18 damage on
##          contact.
## A phase switch cancels the action in progress (the boss is never left with
## a stale telegraph). The boss stays inside [member arena_rect] (the boss
## room floor, assigned by the DungeonManager) and spawns effects, projectiles
## and summoned Scouts under its own parent so they outlive it.
##
## On death all remaining summoned Scouts die too; the boss drops its unique
## loot: the epic module "Гнев Хранителя" (module_ruin_guardian) plus resources.

## Emitted once when the boss enters phase 2.
signal phase_changed(phase: int)

enum BossAction { NONE, SLAM, SUMMON, FAN, DASH }

const DANGER_ZONE_SCENE: PackedScene = preload("res://scenes/effects/danger_zone.tscn")
const EXPLOSION_SCENE: PackedScene = preload("res://scenes/effects/explosion.tscn")
const PROJECTILE_SCENE: PackedScene = preload("res://scenes/effects/projectile.tscn")
const SCOUT_SCENE: PackedScene = preload("res://scenes/enemies/scout_enemy.tscn")

const PHASE_ONE: int = 1
const PHASE_TWO: int = 2
## Fraction of max HP at which phase 2 begins.
const PHASE_TWO_THRESHOLD: float = 0.5
## Chase speed in phase 1 (px/s) and phase 2 (px/s).
const PHASE_ONE_SPEED: float = 88.0
const PHASE_TWO_SPEED: float = 165.0
## The boss stops closing in at this distance from the player (px).
const CHASE_STOP_DISTANCE: float = 110.0
## Distance the boss keeps from the arena border while moving (px).
const ARENA_MARGIN: float = 60.0

# --- SLAM ---
const SLAM_RADIUS: float = 135.0
const SLAM_WINDUP: float = 0.8
const SLAM_RECOVERY: float = 0.5
const SLAM_DAMAGE: int = 16
const SLAM_COOLDOWN: float = 1.5
const SLAM_HIT_LEASH: float = 8.0
const SLAM_EXPLOSION_COLOR: Color = Color("a45cff")
const SLAM_EXPLOSION_ACCENT: Color = Color("ffe0f0")

# --- SUMMON ---
const SUMMON_COUNT: int = 2
const SUMMON_WINDUP: float = 0.55
const SUMMON_RECOVERY: float = 0.4
## Seconds until the boss may summon again after a summon.
const SUMMON_COOLDOWN_TIME: float = 12.0
## Attack cooldown after a summon (time before the next slam).
const SUMMON_COOLDOWN_AFTER: float = 1.1
## Harmless violet ring shown around the boss while it summons.
const SUMMON_RING_RADIUS: float = 120.0
## Scouts appear this far to the left / right of the boss (px).
const SUMMON_OFFSET: float = 96.0

# --- FAN ---
const FAN_PROJECTILE_COUNT: int = 5
const FAN_SPREAD_DEGREES: float = 56.0
const FAN_WINDUP: float = 0.5
const FAN_RECOVERY: float = 0.45
const FAN_COOLDOWN_TIME: float = 1.2
const FAN_PROJECTILE_SPEED: float = 260.0
const FAN_PROJECTILE_DAMAGE: int = 8
const FAN_PROJECTILE_RADIUS: float = 9.0
const FAN_PROJECTILE_COLOR: Color = Color("ff5c9a")
const FAN_PROJECTILE_ACCENT: Color = Color("ffe0ee")
## Radius of the charge-up ring around the boss before the fan is fired (px).
const FAN_CHARGE_RADIUS: float = 66.0

# --- DASH ---
const DASH_WINDUP: float = 0.6
const DASH_SPEED: float = 620.0
const DASH_DISTANCE: float = 340.0
const DASH_RECOVERY: float = 0.55
const DASH_COOLDOWN_TIME: float = 1.0
const DASH_DAMAGE: int = 18
## Radius in which the dashing boss hits the player, and of each lane zone (px).
const DASH_HIT_RADIUS: float = 54.0
## Distance between consecutive danger zones along the dash lane (px).
const DASH_ZONE_STEP: float = 70.0
const DASH_EXPLOSION_COLOR: Color = Color("c06bff")
const DASH_EXPLOSION_ACCENT: Color = Color("ffd6e6")

# --- Telegraph / light colours ---
const ZONE_SLAM_COLOR: Color = Color("ff3b4e")
const ZONE_SLAM_ACCENT: Color = Color("ffd0d6")
const ZONE_SUMMON_COLOR: Color = Color("7c5cff")
const ZONE_SUMMON_ACCENT: Color = Color("d9ccff")
const ZONE_FAN_COLOR: Color = Color("ff5c9a")
const ZONE_FAN_ACCENT: Color = Color("ffe0ee")
const ZONE_DASH_COLOR: Color = Color("ff3b4e")
const ZONE_DASH_ACCENT: Color = Color("ffd0d6")
## GlowLight colour / energy in phase 2.
const PHASE_TWO_LIGHT_COLOR: Color = Color(1.0, 0.36, 0.55, 1.0)
const PHASE_TWO_LIGHT_ENERGY: float = 1.4

## Current phase: PHASE_ONE (1) or PHASE_TWO (2).
var phase: int = PHASE_ONE
## Action currently executed while in ATTACK (BossAction.NONE otherwise).
var current_action: BossAction = BossAction.NONE
## Boss room floor rectangle in world coordinates. Empty = no restriction.
var arena_rect: Rect2 = Rect2()
## Scouts summoned during the fight (weaker references are checked lazily).
var summoned_scouts: Array = []
## Total projectiles fired by the fan attack.
var projectiles_fired: int = 0

var _windup_left: float = 0.0
var _recovery_left: float = 0.0
var _summon_cooldown: float = 0.0
var _next_phase_two_action: StringName = &"fan"
var _telegraphs: Array[Node2D] = []
var _slam_center: Vector2 = Vector2.ZERO
var _dashing: bool = false
var _dash_direction: Vector2 = Vector2.RIGHT
var _dash_end: Vector2 = Vector2.ZERO
var _dash_hit_player: bool = false
var _boss_light: PointLight2D = null


func _ready() -> void:
	super._ready()
	phase = PHASE_ONE
	move_speed = PHASE_ONE_SPEED
	_boss_light = get_node_or_null("GlowLight") as PointLight2D


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if state != State.DEATH:
		_summon_cooldown = maxf(_summon_cooldown - delta, 0.0)


# --- Public helpers (tests, UI, tools) --------------------------------------

func get_phase() -> int:
	return phase


## Readable name of [member current_action].
func get_action_name() -> String:
	match current_action:
		BossAction.SLAM:
			return "slam"
		BossAction.SUMMON:
			return "summon"
		BossAction.FAN:
			return "fan"
		BossAction.DASH:
			return "dash"
	return "none"


## Number of summoned Scouts that are still alive.
func count_alive_scouts() -> int:
	var alive: int = 0
	for scout in summoned_scouts:
		if is_instance_valid(scout) and not scout.is_dead():
			alive += 1
	return alive


## Number of live telegraph effects spawned by the current action.
func count_telegraphs() -> int:
	var alive: int = 0
	for node in _telegraphs:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			alive += 1
	return alive


func is_dashing() -> bool:
	return _dashing


func get_slam_center() -> Vector2:
	return _slam_center


# --- BaseEnemy hooks --------------------------------------------------------

func _on_state_exited(previous_state: State) -> void:
	if previous_state == State.ATTACK:
		_cancel_action()


func _on_state_entered(new_state: State) -> void:
	if new_state == State.ATTACK:
		_choose_action()


## Phase 2 starts the moment health drops to 50% or below (after the hit).
func _on_damaged(_amount: int, _source_position: Vector2) -> void:
	if phase == PHASE_ONE and max_health > 0 and float(health) <= float(max_health) * PHASE_TWO_THRESHOLD:
		_enter_phase_two()


func _on_death_started() -> void:
	_cancel_action()
	# The summoned Scouts die with their master (they still drop their loot).
	for scout in summoned_scouts:
		if is_instance_valid(scout) and not scout.is_dead():
			scout.die()
	summoned_scouts.clear()
	print("[BOSS] Хранитель Руин повержен! Уникальный лут выпадает на пол.")


# --- Phase 2 ----------------------------------------------------------------

func _enter_phase_two() -> void:
	if phase != PHASE_ONE or state == State.DEATH:
		return
	phase = PHASE_TWO
	move_speed = PHASE_TWO_SPEED
	_next_phase_two_action = &"fan"
	_attack_timer = maxf(_attack_timer, 0.5)
	if state == State.ATTACK:
		# Roar: interrupt whatever was happening (cancels telegraphs / dashes).
		_set_state(State.CHASE)
	if _boss_light != null:
		_boss_light.color = PHASE_TWO_LIGHT_COLOR
		_boss_light.energy = PHASE_TWO_LIGHT_ENERGY
	# Part 9: the roar that starts phase two rumbles the camera.
	_shake_player(4.0, 0.4)
	phase_changed.emit(phase)
	print("[BOSS] Хранитель Руин переходит во вторую фазу (HP %d / %d): ускорение, веер снарядов, рывки!" % [health, max_health])


# --- CHASE ------------------------------------------------------------------

## Walks toward the player (stops at CHASE_STOP_DISTANCE), clamped to the
## arena, and starts the next action as soon as the cooldown is ready.
func _tick_chase() -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	if distance > 0.001:
		_face(to_player / distance)

	if distance > CHASE_STOP_DISTANCE:
		velocity = (to_player / maxf(distance, 0.001)) * get_effective_move_speed()
		move_and_slide()
		_clamp_to_arena()
	else:
		velocity = Vector2.ZERO

	if _attack_timer <= 0.0:
		_set_state(State.ATTACK)


# --- ATTACK -----------------------------------------------------------------

## Boss action timeline: WIND-UP (telegraph) -> execute -> RECOVERY -> CHASE.
## DASH runs its own movement while _dashing is true.
func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return
	velocity = Vector2.ZERO

	if _windup_left > 0.0:
		_windup_left = _tick_timer(_windup_left, delta)
		if _windup_left <= 0.0:
			_execute_action()
		return

	if _dashing:
		_tick_dash(delta)
		return

	if _recovery_left > 0.0:
		_recovery_left = _tick_timer(_recovery_left, delta)
		if _recovery_left <= 0.0:
			_finish_action()
		return

	_finish_action()


func _choose_action() -> void:
	if phase == PHASE_ONE:
		if _summon_cooldown <= 0.0 and count_alive_scouts() < SUMMON_COUNT:
			_start_summon()
		else:
			_start_slam()
		return
	# Phase 2: strictly alternate FAN and DASH.
	if _next_phase_two_action == &"dash":
		_next_phase_two_action = &"fan"
		_start_dash()
	else:
		_next_phase_two_action = &"dash"
		_start_fan()


func _execute_action() -> void:
	match current_action:
		BossAction.SLAM:
			_execute_slam()
		BossAction.SUMMON:
			_execute_summon()
		BossAction.FAN:
			_execute_fan()
		BossAction.DASH:
			_execute_dash_start()
		_:
			_finish_action()


func _finish_action() -> void:
	current_action = BossAction.NONE
	velocity = Vector2.ZERO
	if _has_live_target() and _player_in_detection:
		_set_state(State.CHASE)
	else:
		_set_state(State.IDLE)


## Resets the running action without changing the FSM state. Called when
## ATTACK is left (HURT is impossible for the boss, but IDLE / DEATH and the
## phase-switch roar are not) and when the corpse is cleaned up.
func _cancel_action() -> void:
	_windup_left = 0.0
	_recovery_left = 0.0
	_dashing = false
	current_action = BossAction.NONE
	_clear_telegraphs()


# --- SLAM -------------------------------------------------------------------

func _start_slam() -> void:
	current_action = BossAction.SLAM
	_windup_left = SLAM_WINDUP
	# The zone is locked onto the player's position at the start of the wind-up
	# (clamped so the whole circle stays inside the arena).
	_slam_center = _clamp_point(_player.global_position, SLAM_RADIUS)
	_face(_direction_to_player())
	_spawn_telegraph(_slam_center, SLAM_RADIUS, SLAM_WINDUP, ZONE_SLAM_COLOR, ZONE_SLAM_ACCENT)


func _execute_slam() -> void:
	attack_count += 1
	_pulse_attack()
	var hit: bool = false
	if _has_live_target() and _player.global_position.distance_to(_slam_center) <= SLAM_RADIUS + SLAM_HIT_LEASH:
		hit = _player.take_damage(SLAM_DAMAGE, _slam_center)
	_spawn_explosion(_slam_center, SLAM_RADIUS, 0.55, SLAM_EXPLOSION_COLOR, SLAM_EXPLOSION_ACCENT, 14)
	# Part 9: the area slam is the heaviest hit of the boss - 4 px max shake.
	_shake_player(4.0, 0.32)
	_attack_timer = SLAM_COOLDOWN
	_recovery_left = SLAM_RECOVERY
	print("[BOSS] Хранитель Руин: удар по площади (радиус %d px)%s." % [int(SLAM_RADIUS), " — попал!" if hit else " — игрок вне зоны."])


# --- SUMMON -----------------------------------------------------------------

func _start_summon() -> void:
	current_action = BossAction.SUMMON
	_windup_left = SUMMON_WINDUP
	_spawn_telegraph(global_position, SUMMON_RING_RADIUS, SUMMON_WINDUP, ZONE_SUMMON_COLOR, ZONE_SUMMON_ACCENT)


func _execute_summon() -> void:
	attack_count += 1
	_pulse_attack()
	# Forget dead / freed Scouts before adding the new pair.
	var alive: Array = []
	for scout in summoned_scouts:
		if is_instance_valid(scout) and not scout.is_dead():
			alive.append(scout)
	summoned_scouts = alive

	var host: Node = get_parent()
	if host != null:
		var perpendicular := Vector2(-_last_facing.y, _last_facing.x)
		for index in range(SUMMON_COUNT):
			var side: float = -1.0 if index % 2 == 0 else 1.0
			var spawn_position: Vector2 = _clamp_point(
					global_position + perpendicular * side * SUMMON_OFFSET - _last_facing * 24.0, ARENA_MARGIN)
			var scout := SCOUT_SCENE.instantiate() as Node2D
			if scout == null:
				continue
			host.add_child(scout)
			scout.global_position = spawn_position
			scout.name = "BossScout_%d" % (summoned_scouts.size() + index)
			summoned_scouts.append(scout)
	_summon_cooldown = SUMMON_COOLDOWN_TIME
	_attack_timer = SUMMON_COOLDOWN_AFTER
	_recovery_left = SUMMON_RECOVERY
	print("[BOSS] Хранитель Руин призывает %d Разведчиков!" % SUMMON_COUNT)


# --- FAN --------------------------------------------------------------------

func _start_fan() -> void:
	current_action = BossAction.FAN
	_windup_left = FAN_WINDUP
	_face(_direction_to_player())
	_spawn_telegraph(global_position, FAN_CHARGE_RADIUS, FAN_WINDUP, ZONE_FAN_COLOR, ZONE_FAN_ACCENT)


func _execute_fan() -> void:
	attack_count += 1
	_pulse_attack()
	var host: Node = get_parent()
	var aim: Vector2 = _direction_to_player()
	_face(aim)
	var spread: float = deg_to_rad(FAN_SPREAD_DEGREES)
	if host != null:
		for index in range(FAN_PROJECTILE_COUNT):
			var offset: float = 0.0
			if FAN_PROJECTILE_COUNT > 1:
				offset = (float(index) / float(FAN_PROJECTILE_COUNT - 1) - 0.5) * spread
			var shot_direction: Vector2 = aim.rotated(offset)
			var shot := PROJECTILE_SCENE.instantiate() as Node2D
			if shot == null:
				continue
			shot.call("setup", shot_direction, FAN_PROJECTILE_SPEED, FAN_PROJECTILE_DAMAGE,
					FAN_PROJECTILE_RADIUS, FAN_PROJECTILE_COLOR, FAN_PROJECTILE_ACCENT, global_position)
			host.add_child(shot)
			shot.global_position = global_position + shot_direction * 50.0
			projectiles_fired += 1
	_attack_timer = FAN_COOLDOWN_TIME
	_recovery_left = FAN_RECOVERY
	_shake_player(1.8, 0.14)
	print("[BOSS] Хранитель Руин: веер из %d снарядов." % FAN_PROJECTILE_COUNT)


# --- DASH -------------------------------------------------------------------

func _start_dash() -> void:
	current_action = BossAction.DASH
	_windup_left = DASH_WINDUP
	_dash_direction = _direction_to_player()
	_face(_dash_direction)
	# Lane telegraph: overlapping red zones from the boss to the dash end. The
	# lunge always covers DASH_DISTANCE (clamped by the arena), so it can pass
	# through the player instead of stopping on top of them.
	var end_position: Vector2 = _clamp_point(global_position + _dash_direction * DASH_DISTANCE, ARENA_MARGIN)
	_dash_end = end_position
	var length: float = global_position.distance_to(end_position)
	var zone_count: int = maxi(2, int(ceil(length / DASH_ZONE_STEP)))
	for index in range(zone_count):
		var t: float = (float(index) + 0.5) / float(zone_count)
		var zone_position: Vector2 = global_position.lerp(end_position, t)
		_spawn_telegraph(zone_position, DASH_HIT_RADIUS, DASH_WINDUP, ZONE_DASH_COLOR, ZONE_DASH_ACCENT)


func _execute_dash_start() -> void:
	attack_count += 1
	_dashing = true
	_dash_hit_player = false
	velocity = Vector2.ZERO
	_shake_player(2.2, 0.16)


func _tick_dash(delta: float) -> void:
	var step: float = DASH_SPEED * delta
	var remaining: float = global_position.distance_to(_dash_end)
	if step >= remaining:
		global_position = _dash_end
		_check_dash_hit()
		_dashing = false
		_attack_timer = DASH_COOLDOWN_TIME
		_recovery_left = DASH_RECOVERY
		_spawn_explosion(_dash_end, 62.0, 0.35, DASH_EXPLOSION_COLOR, DASH_EXPLOSION_ACCENT, 10)
		_shake_player(3.0, 0.24)
		print("[BOSS] Хранитель Руин: рывок завершён%s." % (" — попал!" if _dash_hit_player else "."))
		return
	global_position += _dash_direction * step
	_check_dash_hit()


func _check_dash_hit() -> void:
	if _dash_hit_player or not _has_live_target():
		return
	if global_position.distance_to(_player.global_position) <= DASH_HIT_RADIUS + 10.0:
		# Dodge i-frames are validated by the player; the dash hits at most once.
		_player.take_damage(DASH_DAMAGE, global_position - _dash_direction * 40.0)
		_dash_hit_player = true


# --- Spawned effects / arena helpers ----------------------------------------

## Creates a DangerZone under the boss's parent (so it is cleaned up with the
## room even if the boss dies mid-telegraph).
func _spawn_telegraph(world_position: Vector2, radius: float, duration: float, color: Color, accent: Color) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var zone := DANGER_ZONE_SCENE.instantiate() as Node2D
	if zone == null:
		return
	zone.call("setup", radius, duration, color, accent)
	host.add_child(zone)
	zone.global_position = world_position
	_telegraphs.append(zone)


func _clear_telegraphs() -> void:
	for zone in _telegraphs:
		if is_instance_valid(zone):
			zone.queue_free()
	_telegraphs.clear()


func _spawn_explosion(world_position: Vector2, radius: float, duration: float, color: Color, accent: Color, shards: int) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var burst := EXPLOSION_SCENE.instantiate() as Node2D
	if burst == null:
		return
	host.add_child(burst)
	burst.global_position = world_position
	burst.call("setup", radius, duration, color, accent, shards)


## Part 9: asks the player's camera to shake for a heavy boss attack (ignored
## when the player is missing, the "screen_shake" setting is off, or the
## amplitude is clamped by PlayerController.max_shake_strength to <= 4 px).
func _shake_player(strength: float, duration: float) -> void:
	if _player != null and _player.has_method("add_screen_shake"):
		_player.add_screen_shake(strength, duration)


## Direction from the boss to the living player ([member _last_facing] as a
## fallback when there is no target or the positions coincide).
func _direction_to_player() -> Vector2:
	if _has_live_target():
		var difference: Vector2 = _player.global_position - global_position
		if difference.length_squared() > 0.0001:
			return difference.normalized()
	return _last_facing


## True when [member arena_rect] is a usable floor rectangle.
func _has_arena() -> bool:
	return arena_rect.size.x > 1.0 and arena_rect.size.y > 1.0


## Clamps `point` so it stays at least `margin` px inside [member arena_rect]
## (no-op without an arena).
func _clamp_point(point: Vector2, margin: float) -> Vector2:
	if not _has_arena():
		return point
	var safe_x: float = minf(margin, arena_rect.size.x * 0.5 - 1.0)
	var safe_y: float = minf(margin, arena_rect.size.y * 0.5 - 1.0)
	return Vector2(
		clampf(point.x, arena_rect.position.x + safe_x, arena_rect.end.x - safe_x),
		clampf(point.y, arena_rect.position.y + safe_y, arena_rect.end.y - safe_y))


func _clamp_to_arena() -> void:
	if _has_arena():
		global_position = _clamp_point(global_position, ARENA_MARGIN)
