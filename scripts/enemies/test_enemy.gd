class_name TestEnemy
extends CharacterBody2D
## Test enemy for RE:CORE FOUNDATION / Part 2.
##
## A minimal finite state machine:
##   IDLE   - waiting, does nothing until the player enters DetectionZone.
##   CHASE  - walks straight at the player at `move_speed` px/s and stops at
##            `attack_range` to strike.
##   ATTACK - rooted in place and hits the player for `attack_damage` every
##            `attack_interval` seconds while the player stays in range.
##   HURT   - staggered for `hurt_duration`: knocked back away from the attacker
##            and unable to move or attack. Re-entering HURT restarts the stagger.
##   DEATH  - plays the death animation, disables all collision/detection and
##            frees itself after `death_duration` (1 s).
##
## The enemy body lives on the "Enemy" layer and only collides with "World", so
## it never pushes the player: damage is dealt by the FSM, not by physics.
## The player's melee hitbox calls [method take_damage].
##
## Part 3 (RE:CORE system): the enemy joins the "enemies" group and supports
## time distortion via [method apply_slow]. While slowed, CHASE movement is
## multiplied by the slow factor (attack cadence and knockback are unchanged).
## The visual tint uses self_modulate so it does not fight the hurt/death
## animations, which animate `modulate`.
##
## Part 4 (inventory, loot, chests): on entering DEATH the enemy rolls loot with
## [LootTable.roll_enemy_loot] (1-2 resource stacks; 50% chance of one module)
## and spawns one loot_drop.tscn per entry around itself, scattering them
## outwards. Drops live in the enemy's parent (the room), not under the enemy,
## so they survive the corpse freeing itself.

signal state_changed(new_state: State)
signal health_changed(current: int, maximum: int)
## Emitted for every accepted hit (after health was reduced).
signal damaged(amount: int, health_left: int)
## Emitted once when health reaches zero, before the death animation finishes.
signal died

enum State { IDLE, CHASE, ATTACK, HURT, DEATH }

const Combat := preload("res://resources/combat/combat_constants.gd")
## Part 4: drop spawned for every rolled loot entry.
const LOOT_DROP_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")
## Part 4: radius of the spawn ring around the dying enemy (px).
const LOOT_SPAWN_RADIUS: float = 10.0

const ANIMATION_ATTACK: StringName = &"attack"
const ANIMATION_HURT: StringName = &"hurt"
const ANIMATION_DEATH: StringName = &"death"

## Group used by area abilities to find enemies without scene-tree scanning.
const GROUP_ENEMIES: StringName = &"enemies"
## Tint multiplied over the whole visual while slowed (violet-blue "cold time").
const SLOW_TINT: Color = Color(0.58, 0.66, 1.0, 1.0)
## Slow factor bounds: never freeze an enemy completely, never speed it up.
const SLOW_FACTOR_MIN: float = 0.05
const SLOW_FACTOR_MAX: float = 1.0

## Countdowns below this value are snapped to zero so fixed 60 Hz steps
## (e.g. 0.2 - 12 * 1/60) do not stretch a state by a tick due to float residue.
const TIMER_EPSILON: float = 0.0001

@export_group("Combat")
@export_range(1, 10000, 1) var max_health: int = Combat.ENEMY_MAX_HEALTH
@export_range(0.0, 2000.0, 1.0, "suffix:px/s") var move_speed: float = Combat.ENEMY_SPEED
@export_range(1, 1000, 1) var attack_damage: int = Combat.ENEMY_ATTACK_DAMAGE
@export_range(1.0, 1000.0, 1.0, "suffix:px") var attack_range: float = Combat.ENEMY_ATTACK_RANGE
@export_range(0.1, 60.0, 0.01, "suffix:s") var attack_interval: float = Combat.ENEMY_ATTACK_INTERVAL
@export_range(0.0, 5.0, 0.01, "suffix:s") var hurt_duration: float = Combat.ENEMY_HURT_DURATION
@export_range(0.0, 10.0, 0.01, "suffix:s") var death_duration: float = Combat.ENEMY_DEATH_DURATION

@onready var _visual: Node2D = $Visual
@onready var _collision_shape: CollisionShape2D = $CollisionShape2D
@onready var _detection_zone: Area2D = $DetectionZone
@onready var _animation_player: AnimationPlayer = $AnimationPlayer

## Current FSM state. Read [signal state_changed] instead of polling.
var state: State = State.IDLE
var health: int = 0
## Total number of strikes attempted (useful for debugging and tests).
var attack_count: int = 0

var _player: PlayerController = null
var _player_in_detection: bool = false
var _last_facing: Vector2 = Vector2.LEFT
var _attack_timer: float = 0.0
var _hurt_time_left: float = 0.0
var _death_time_left: float = 0.0
var _knockback_velocity: Vector2 = Vector2.ZERO

# --- Part 3: time distortion ------------------------------------------------
## Remaining slow time; 0 means not slowed.
var _slow_time_left: float = 0.0
## Movement multiplier while slowed (1.0 = normal speed).
var _slow_factor: float = 1.0


func _ready() -> void:
	health = max_health
	add_to_group(GROUP_ENEMIES)
	_detection_zone.body_entered.connect(_on_detection_body_entered)
	_detection_zone.body_exited.connect(_on_detection_body_exited)


func _physics_process(delta: float) -> void:
	# The attack interval is a cooldown, not a per-state timer: it keeps
	# running through CHASE / HURT so that stepping out of reach and back in
	# (e.g. after knockback) can never shorten the 1.5 s cadence between hits.
	if state != State.DEATH:
		_attack_timer = _tick_timer(_attack_timer, delta)
		_tick_slow(delta)

	match state:
		State.IDLE:
			_tick_idle()
		State.CHASE:
			_tick_chase()
		State.ATTACK:
			_tick_attack(delta)
		State.HURT:
			_tick_hurt(delta)
		State.DEATH:
			_tick_death(delta)


# --- Public API -------------------------------------------------------------

## Applies damage and reacts with HURT (knockback away from `source_position`)
## or DEATH. Hits are ignored while already dying or when `amount <= 0`.
## Returns true when the hit was accepted.
func take_damage(amount: int, source_position: Vector2 = Vector2.INF) -> bool:
	if state == State.DEATH or amount <= 0:
		return false

	health = maxi(health - amount, 0)
	health_changed.emit(health, max_health)
	damaged.emit(amount, health)

	if health <= 0:
		_set_state(State.DEATH)
		return true

	# Knock back away from the attacker; fall back to "backwards" if the
	# attacker gave no usable position.
	var push_direction: Vector2 = Vector2.ZERO
	if source_position != Vector2.INF:
		push_direction = global_position - source_position
	if push_direction.length_squared() < 0.0001:
		push_direction = -_last_facing
	_knockback_velocity = push_direction.normalized() * Combat.ENEMY_HURT_KNOCKBACK_SPEED

	if state == State.HURT:
		# Already staggered: restart the stagger without re-emitting state_changed.
		_enter_hurt()
	else:
		_set_state(State.HURT)
	return true


func is_dead() -> bool:
	return state == State.DEATH


func get_state() -> State:
	return state


func get_health() -> int:
	return health


## Applies time distortion: movement speed is multiplied by `factor`
## (0.4 = 60% slower) for `duration` seconds. Re-applying keeps the stronger
## factor and the longer remaining duration. Ignored while dying.
func apply_slow(factor: float, duration: float) -> void:
	if state == State.DEATH or duration <= 0.0:
		return
	var clamped_factor: float = clampf(factor, SLOW_FACTOR_MIN, SLOW_FACTOR_MAX)
	if _slow_time_left > 0.0:
		_slow_factor = minf(_slow_factor, clamped_factor)
		_slow_time_left = maxf(_slow_time_left, duration)
	else:
		_slow_factor = clamped_factor
		_slow_time_left = duration
	_refresh_slow_tint()


func is_slowed() -> bool:
	return _slow_time_left > 0.0 and _slow_factor < 1.0


## Current movement multiplier (1.0 when not slowed).
func get_slow_factor() -> float:
	return _slow_factor if _slow_time_left > 0.0 else 1.0


## Seconds until the current slow wears off (0 when not slowed).
func get_slow_time_left() -> float:
	return _slow_time_left


## Chase speed after the slow multiplier is applied (px/s).
func get_effective_move_speed() -> float:
	return move_speed * get_slow_factor()


## True while the enemy can act: alive and has a valid player target.
func _has_live_target() -> bool:
	return _player != null and is_instance_valid(_player) and not _player.is_dead()


# --- State ticks ------------------------------------------------------------

func _tick_idle() -> void:
	velocity = Vector2.ZERO
	if _player_in_detection and _has_live_target():
		_set_state(State.CHASE)


func _tick_chase() -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	if distance <= attack_range:
		_set_state(State.ATTACK)
		return

	var direction: Vector2 = _last_facing
	if distance > 0.001:
		direction = to_player / distance
	_face(direction)
	velocity = direction * get_effective_move_speed()
	move_and_slide()


func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	if distance > attack_range:
		# The player stepped out of reach: resume the chase.
		_set_state(State.CHASE)
		return

	velocity = Vector2.ZERO
	if distance > 0.001:
		_face(to_player / distance)

	if _attack_timer <= 0.0:
		# First strike lands as soon as ATTACK is entered (the cooldown starts
		# at zero), then at most once every `attack_interval` seconds.
		_attack_timer = attack_interval
		_perform_attack()


func _tick_hurt(delta: float) -> void:
	_hurt_time_left = _tick_timer(_hurt_time_left, delta)
	velocity = _knockback_velocity
	_knockback_velocity = _knockback_velocity.move_toward(
		Vector2.ZERO, Combat.ENEMY_HURT_KNOCKBACK_DECEL * delta
	)
	move_and_slide()

	if _hurt_time_left <= 0.0:
		velocity = Vector2.ZERO
		if _player_in_detection and _has_live_target():
			_set_state(State.CHASE)
		else:
			_set_state(State.IDLE)


func _tick_death(delta: float) -> void:
	_death_time_left = _tick_timer(_death_time_left, delta)
	if _death_time_left <= 0.0:
		queue_free()


## Advances the slow countdown and clears the tint when it expires.
func _tick_slow(delta: float) -> void:
	if _slow_time_left <= 0.0:
		return
	_slow_time_left = _tick_timer(_slow_time_left, delta)
	if _slow_time_left <= 0.0:
		_slow_factor = 1.0
		_refresh_slow_tint()


func _refresh_slow_tint() -> void:
	_visual.self_modulate = SLOW_TINT if is_slowed() else Color.WHITE


## Subtracts `delta` from a countdown and snaps tiny float residue to zero.
func _tick_timer(value: float, delta: float) -> float:
	var next_value: float = value - delta
	return 0.0 if next_value <= TIMER_EPSILON else next_value


# --- State transitions ------------------------------------------------------

func _set_state(next_state: State) -> void:
	if state == next_state:
		return
	state = next_state
	match state:
		State.IDLE:
			velocity = Vector2.ZERO
		State.CHASE:
			pass
		State.ATTACK:
			# Do NOT reset _attack_timer here: re-entering ATTACK after a short
			# chase must still respect the interval set by the previous strike.
			velocity = Vector2.ZERO
		State.HURT:
			_enter_hurt()
		State.DEATH:
			_enter_death()
	state_changed.emit(state)


func _enter_hurt() -> void:
	_hurt_time_left = hurt_duration
	_play_animation(ANIMATION_HURT)


func _enter_death() -> void:
	velocity = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	_death_time_left = death_duration
	_slow_time_left = 0.0
	_slow_factor = 1.0
	_visual.self_modulate = Color.WHITE
	# Forget the player first: late body_exited signals become harmless.
	_player = null
	_player_in_detection = false
	# Leave every collision layer and stop looking for the player, so the
	# corpse can neither be hit again nor keep polling a dead target.
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	_collision_shape.set_deferred("disabled", true)
	_detection_zone.set_deferred("monitoring", false)
	_play_animation(ANIMATION_DEATH)
	# Part 4: the enemy always drops 1-2 resource stacks and, with 50% chance,
	# one module. Loot is parented to the room so it outlives the corpse.
	_spawn_loot()
	died.emit()


## Spawns the rolled loot around the dying enemy and scatters it outwards.
func _spawn_loot() -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var loot: Array[Dictionary] = LootTable.roll_enemy_loot()
	var dropped: PackedStringArray = PackedStringArray()
	for entry in loot:
		var item_id: String = String(entry.get("id", ""))
		var amount: int = int(entry.get("amount", 1))
		if item_id.is_empty() or amount <= 0:
			continue
		var drop := LOOT_DROP_SCENE.instantiate() as LootDrop
		if drop == null:
			continue
		drop.setup(item_id, amount)
		host.add_child(drop)
		var angle: float = randf() * TAU
		drop.global_position = global_position + Vector2.RIGHT.rotated(angle) * randf_range(0.0, LOOT_SPAWN_RADIUS)
		drop.scatter_from(global_position)
		var item: ItemData = ItemDatabase.get_item(item_id)
		dropped.append("%s ×%d" % [item.get_title() if item != null else item_id, amount])
	if not dropped.is_empty():
		print("[LOOT] Враг повержен, выпало: %s." % ", ".join(dropped))


# --- Helpers ----------------------------------------------------------------

func _perform_attack() -> void:
	if not _has_live_target():
		return
	attack_count += 1
	_play_animation(ANIMATION_ATTACK)
	# The player validates i-frames itself and returns false while dodging.
	_player.take_damage(attack_damage, global_position)


func _face(direction: Vector2) -> void:
	if direction.length_squared() < 0.0001:
		return
	_last_facing = direction.normalized()
	# Rotate only the visual (the collider is a circle), keeping the root node
	# unrotated so animation paths and the detection zone stay simple.
	_visual.rotation = _last_facing.angle()


func _play_animation(animation_name: StringName) -> void:
	if _animation_player == null or not _animation_player.has_animation(animation_name):
		return
	# stop() rewinds the animation so re-entering HURT replays the flash.
	_animation_player.stop()
	_animation_player.play(animation_name)


func _on_detection_body_entered(body: Node2D) -> void:
	if state == State.DEATH:
		return
	if body is PlayerController:
		_player = body as PlayerController
		_player_in_detection = true
		if state == State.IDLE and _has_live_target():
			_set_state(State.CHASE)


func _on_detection_body_exited(body: Node2D) -> void:
	if body == _player:
		_player_in_detection = false
