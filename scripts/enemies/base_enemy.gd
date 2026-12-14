class_name BaseEnemy
extends CharacterBody2D
## RE:CORE / Part 6: base class of every dungeon enemy (Scout, Guardian, Hunter
## and the Ruin Guardian boss).
##
## Shared behaviour lives here:
##   - stats loaded from an [EnemyData] resource in _ready();
##   - the finite state machine IDLE -> CHASE -> ATTACK -> HURT -> DEATH;
##   - receiving damage with optional armor ([method reduce_incoming_damage]);
##   - stagger (HURT) and knockback, disabled by EnemyData.staggerable for
##     bosses;
##   - time distortion from the RE:CORE "Искажение" module ([method apply_slow]);
##   - loot rolling from EnemyData.loot_table ([method get_loot_table]) and
##     spawning loot_drop.tscn on death.
##
## Subclasses override only what makes them unique:
##   _tick_chase()          movement (approach, kite, strafe, clamp to arena)
##   _tick_attack_action()  the attack timeline while in ATTACK
##   _on_state_entered() / _on_state_exited()  start / cancel telegraphs
##   _on_damaged()          react to being hit (boss phase switch)
##   _on_death_started()    clean up summons / telegraphs
##
## Physics layers: the body is on "Enemy" (layer 3) and collides with "World"
## only, so enemies never push the player or each other; damage is dealt by
## the FSM, projectiles and area effects.

signal state_changed(new_state: State)
signal health_changed(current: int, maximum: int)
## Emitted for every accepted hit (after armor and health were applied).
signal damaged(amount: int, health_left: int)
## Emitted once when the enemy enters DEATH, before the corpse frees itself.
signal died

enum State { IDLE, CHASE, ATTACK, HURT, DEATH }

const Combat := preload("res://resources/combat/combat_constants.gd")
## One loot_drop.tscn is spawned per rolled loot entry.
const LOOT_DROP_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")

## Group used by area abilities to find enemies without scene-tree scanning.
const GROUP_ENEMIES: StringName = &"enemies"
## Tint multiplied over the whole visual while slowed (violet-blue "cold time").
const SLOW_TINT: Color = Color(0.58, 0.66, 1.0, 1.0)
## Slow factor bounds: never freeze an enemy completely, never speed it up.
const SLOW_FACTOR_MIN: float = 0.05
const SLOW_FACTOR_MAX: float = 1.0
## Countdowns at or below this value snap to zero (fixed 60 Hz float residue).
const TIMER_EPSILON: float = 0.0001
## Radius of the spawn ring around the dying enemy (px).
const LOOT_SPAWN_RADIUS: float = 10.0
## Extra reach (px) granted to melee checks so grazing hits still connect.
const ATTACK_LEASH: float = 6.0
## Encounter entry in a loot table that rolls a random base module.
const RANDOM_MODULE_ID: String = "random_module"

## Tuning resource. Assigned by every enemy scene; may also be swapped before
## the node enters the tree (tests, elite variants).
@export var data: EnemyData = null

# --- Stats (copied from EnemyData in _ready, or defaults when data is null) --
var max_health: int = 50
var health: int = 0
var move_speed: float = 120.0
var attack_damage: int = 5
var armor: float = 0.0
var detection_radius: float = 300.0
var attack_range: float = 40.0
var attack_interval: float = 1.5
var telegraph_time: float = 0.0
var hurt_duration: float = 0.2
var death_duration: float = 0.8
var knockback_scale: float = 1.0
var staggerable: bool = true
## Part 7: experience the player receives for killing this enemy.
var xp_reward: int = 0

## Current FSM state. Read [signal state_changed] instead of polling.
var state: State = State.IDLE
## Number of attacks / actions performed (useful for debugging and tests).
var attack_count: int = 0

@onready var _visual: Node2D = get_node_or_null("Visual") as Node2D
@onready var _collision_shape: CollisionShape2D = get_node_or_null("CollisionShape2D") as CollisionShape2D
@onready var _detection_zone: Area2D = get_node_or_null("DetectionZone") as Area2D

var _player: PlayerController = null
var _player_in_detection: bool = false
var _last_facing: Vector2 = Vector2.LEFT
var _attack_timer: float = 0.0
var _hurt_time_left: float = 0.0
var _death_time_left: float = 0.0
var _knockback_velocity: Vector2 = Vector2.ZERO

# --- Time distortion ---------------------------------------------------------
var _slow_time_left: float = 0.0
var _slow_factor: float = 1.0


func _ready() -> void:
	_apply_data()
	health = max_health
	add_to_group(GROUP_ENEMIES)
	if _detection_zone != null:
		_detection_zone.body_entered.connect(_on_detection_body_entered)
		_detection_zone.body_exited.connect(_on_detection_body_exited)
		_configure_detection_shape()


## Copies every stat from [member data] (no-op for fields without a data
## resource: the defaults survive).
func _apply_data() -> void:
	if data == null:
		return
	max_health = data.max_health
	move_speed = data.move_speed
	attack_damage = data.damage
	armor = data.armor
	detection_radius = data.detection_radius
	attack_range = data.attack_range
	attack_interval = data.attack_interval
	telegraph_time = data.telegraph_time
	hurt_duration = data.hurt_duration
	death_duration = data.death_duration
	knockback_scale = data.knockback_scale
	staggerable = data.staggerable
	xp_reward = data.xp_reward


## Gives the detection zone a per-instance circle matching detection_radius.
func _configure_detection_shape() -> void:
	var shape_node := _detection_zone.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null:
		return
	var circle := shape_node.shape as CircleShape2D
	if circle == null:
		return
	var own_circle := circle.duplicate() as CircleShape2D
	own_circle.radius = detection_radius
	shape_node.shape = own_circle


func _physics_process(delta: float) -> void:
	# The attack cooldown keeps running through CHASE / HURT / ATTACK, so
	# stepping out of reach and back in can never shorten the cadence.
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

## Applies damage to the enemy. Armor reduces the amount
## ([method reduce_incoming_damage]). Hits are ignored while dying or when
## `amount <= 0`. Returns true when the hit was accepted.
func take_damage(amount: int, source_position: Vector2 = Vector2.INF) -> bool:
	if state == State.DEATH or amount <= 0:
		return false

	var final_amount: int = reduce_incoming_damage(amount)
	health = maxi(health - final_amount, 0)
	health_changed.emit(health, max_health)
	damaged.emit(final_amount, health)
	_on_damaged(final_amount, source_position)
	if state == State.DEATH:
		return true
	if health <= 0:
		_begin_death()
		return true

	_play_hit_feedback()
	if not staggerable:
		return true

	# Knock back away from the attacker; fall back to "backwards" if the
	# attacker gave no usable position.
	var push_direction: Vector2 = Vector2.ZERO
	if source_position != Vector2.INF:
		push_direction = global_position - source_position
	if push_direction.length_squared() < 0.0001:
		push_direction = -_last_facing
	_knockback_velocity = push_direction.normalized() * Combat.ENEMY_HURT_KNOCKBACK_SPEED * knockback_scale

	if state == State.HURT:
		# Already staggered: restart the stagger without re-emitting state_changed.
		_enter_hurt()
	else:
		_set_state(State.HURT)
	return true


## Final damage after armor: `amount * (1 - armor)`, rounded, at least 1.
## Examples: 10 damage vs 30% armor -> 7; 24 damage vs 30% armor -> 17.
func reduce_incoming_damage(amount: int) -> int:
	if amount <= 0:
		return 0
	if armor <= 0.0:
		return amount
	var multiplier: float = 1.0 - clampf(armor, 0.0, 0.95)
	return maxi(1, int(round(float(amount) * multiplier)))


## Kills the enemy immediately (debug, scripted deaths, cleanup).
func die() -> void:
	if state == State.DEATH:
		return
	health = 0
	health_changed.emit(health, max_health)
	_begin_death()


func is_dead() -> bool:
	return state == State.DEATH


func get_state() -> State:
	return state


func get_health() -> int:
	return health


func get_max_health() -> int:
	return max_health


## Part 7: experience granted on death (read by the PlayerController).
func get_xp_reward() -> int:
	return xp_reward


## Name used in combat logs (falls back to the node name).
func get_display_name() -> String:
	if data != null and not data.display_name.is_empty():
		return data.display_name
	return name


## Current target (null before the player entered the detection zone or after
## death). Exposed for tests and tooling.
func get_target() -> PlayerController:
	return _player


## True while the player is inside the detection zone and alive.
func is_player_detected() -> bool:
	return _player_in_detection and _has_live_target()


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


## Movement speed after the slow multiplier is applied (px/s).
func get_effective_move_speed() -> float:
	return move_speed * get_slow_factor()


## Rolls [member data].loot_table: every entry is rolled independently and
## returned as { "id": String, "amount": int }. The special id
## "random_module" resolves to a random base module. Without a loot table the
## legacy [method LootTable.roll_enemy_loot] table is used.
func get_loot_table() -> Array[Dictionary]:
	var rolled: Array[Dictionary] = []
	if data == null or data.loot_table.is_empty():
		return LootTable.roll_enemy_loot()
	for entry in data.loot_table:
		var chance: float = float(entry.get("chance", 1.0))
		if chance < 1.0 and randf() > chance:
			continue
		var item_id: String = String(entry.get("id", ""))
		if item_id == RANDOM_MODULE_ID:
			item_id = LootTable.MODULE_IDS[randi_range(0, LootTable.MODULE_IDS.size() - 1)]
		var low: int = maxi(int(entry.get("min_amount", 1)), 1)
		var high: int = maxi(int(entry.get("max_amount", low)), low)
		var amount: int = randi_range(low, high)
		if item_id.is_empty() or amount <= 0:
			continue
		rolled.append({"id": item_id, "amount": amount})
	return rolled


## True while the enemy can act: alive and has a valid player target.
func _has_live_target() -> bool:
	return _player != null and is_instance_valid(_player) and not _player.is_dead()


# --- State ticks ------------------------------------------------------------

func _tick_idle() -> void:
	velocity = Vector2.ZERO
	if _player_in_detection and _has_live_target():
		_set_state(State.CHASE)


## Default chase: walk straight at the player, stop at attack_range while the
## cooldown runs, enter ATTACK as soon as the cooldown is ready.
func _tick_chase() -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	var direction: Vector2 = _last_facing
	if distance > 0.001:
		direction = to_player / distance
	_face(direction)

	if distance <= attack_range:
		velocity = Vector2.ZERO
		if _attack_timer <= 0.0:
			_set_state(State.ATTACK)
		return

	velocity = direction * get_effective_move_speed()
	move_and_slide()


## ATTACK wrapper: validates the target and delegates the attack timeline to
## [method _tick_attack_action] (overridden by every subclass).
func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return
	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	if distance > attack_range + ATTACK_LEASH:
		# The player stepped out of reach: resume the chase.
		_set_state(State.CHASE)
		return

	velocity = Vector2.ZERO
	if distance > 0.001:
		_face(to_player / distance)
	_tick_attack_action(delta)


## Default attack timeline (simple melee): strike as soon as the cooldown is
## ready, then wait `attack_interval` seconds for the next strike.
func _tick_attack_action(_delta: float) -> void:
	if _attack_timer > 0.0:
		return
	_attack_timer = attack_interval
	_perform_attack()


## Default melee strike: damages the player when still within reach.
func _perform_attack() -> void:
	if not _has_live_target():
		return
	attack_count += 1
	_pulse_attack()
	if global_position.distance_to(_player.global_position) <= attack_range + ATTACK_LEASH:
		_player.take_damage(attack_damage, global_position)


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
	if _visual != null:
		_visual.self_modulate = SLOW_TINT if is_slowed() else Color.WHITE


## Subtracts `delta` from a countdown and snaps tiny float residue to zero.
func _tick_timer(value: float, delta: float) -> float:
	var next_value: float = value - delta
	return 0.0 if next_value <= TIMER_EPSILON else next_value


# --- State transitions ------------------------------------------------------

func _set_state(next_state: State) -> void:
	if state == next_state:
		return
	var previous_state: State = state
	_on_state_exited(previous_state)
	state = next_state
	match state:
		State.IDLE:
			velocity = Vector2.ZERO
		State.CHASE:
			pass
		State.ATTACK:
			# Do NOT reset _attack_timer here: re-entering ATTACK after a short
			# chase must still respect the interval set by the previous attack.
			velocity = Vector2.ZERO
		State.HURT:
			_enter_hurt()
		State.DEATH:
			_enter_death()
	_on_state_entered(state)
	state_changed.emit(state)


## Hook: called right before the FSM leaves `previous_state`.
func _on_state_exited(_previous_state: State) -> void:
	pass


## Hook: called right after the FSM entered `new_state`.
func _on_state_entered(_new_state: State) -> void:
	pass


## Hook: called for every accepted hit, after health was reduced.
func _on_damaged(_amount: int, _source_position: Vector2) -> void:
	pass


## Hook: called when DEATH begins, before loot is rolled and `died` is emitted.
func _on_death_started() -> void:
	pass


func _enter_hurt() -> void:
	_hurt_time_left = hurt_duration
	_play_hit_feedback()


func _begin_death() -> void:
	if state == State.DEATH:
		return
	_set_state(State.DEATH)


func _enter_death() -> void:
	velocity = Vector2.ZERO
	_knockback_velocity = Vector2.ZERO
	_death_time_left = death_duration
	_slow_time_left = 0.0
	_slow_factor = 1.0
	if _visual != null:
		_visual.self_modulate = Color.WHITE
	# Forget the player first: late body_exited signals become harmless.
	_player = null
	_player_in_detection = false
	# Leave every collision layer and stop looking for the player, so the
	# corpse can neither be hit again nor keep polling a dead target.
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	if _collision_shape != null:
		_collision_shape.set_deferred("disabled", true)
	if _detection_zone != null:
		_detection_zone.set_deferred("monitoring", false)
	_on_death_started()
	_play_death_feedback()
	# Loot is parented to the enemy's parent so it outlives the corpse.
	_spawn_loot()
	died.emit()


## Spawns the rolled loot around the dying enemy and scatters it outwards.
## `rolled_loot` overrides the roll (null = roll [method get_loot_table]).
func _spawn_loot(rolled_loot = null) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var loot: Array[Dictionary] = get_loot_table() if rolled_loot == null else rolled_loot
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
		print("[LOOT] Враг «%s» повержен, выпало: %s." % [get_display_name(), ", ".join(dropped)])


# --- Helpers ----------------------------------------------------------------

## Adds `scene` under the same parent as this enemy (the Spawns container) at
## `world_position`, so the effect outlives the enemy. Returns the new node.
func spawn_effect(scene: PackedScene, world_position: Vector2) -> Node2D:
	var host: Node = get_parent()
	if host == null or scene == null:
		return null
	var fx := scene.instantiate() as Node2D
	if fx == null:
		return null
	host.add_child(fx)
	fx.global_position = world_position
	return fx


func _face(direction: Vector2) -> void:
	if direction.length_squared() < 0.0001:
		return
	_last_facing = direction.normalized()
	# Rotate only the visual (the collider is a circle), keeping the root node
	# unrotated so the health bar and arena logic stay simple.
	if _visual != null:
		_visual.rotation = _last_facing.angle()


func _play_hit_feedback() -> void:
	if _visual != null and _visual.has_method("flash"):
		_visual.call("flash")


func _pulse_attack() -> void:
	if _visual != null and _visual.has_method("attack_pulse"):
		_visual.call("attack_pulse")


func _play_death_feedback() -> void:
	if _visual != null and _visual.has_method("play_death"):
		_visual.call("play_death")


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
