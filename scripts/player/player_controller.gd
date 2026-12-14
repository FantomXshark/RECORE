class_name PlayerController
extends CharacterBody2D
## Top-down player controller for RE:CORE
## (FOUNDATION / Part 1 movement + Part 2 combat + Part 3 RE:CORE system).
##
## Movement (Part 1):
## 1. Reading WASD input and building a normalized 8-way direction vector.
## 2. Smooth acceleration / deceleration before calling [method move_and_slide].
## 3. Facing the mouse cursor.
## 4. Tracking Idle / Walk state and animating the temporary ColorRect visuals.
## 5. Letting the active room clamp the child Camera2D to the room bounds.
##
## Combat (Part 2):
## 6. Normal attack (LMB): activates the child Hitbox (Area2D on the
##    PlayerAttack layer) for PLAYER_ATTACK_DURATION and damages every enemy
##    body it overlaps once per swing, spawning hit_spark.tscn at the contact.
## 7. Dodge (Space): a short dash in the direction of the last movement input
##    (facing direction if the player has not moved yet). The player is
##    invulnerable during the dash and DODGE_IFRAME_TAIL seconds after it.
## 8. Health: [method take_damage] respects i-frames, knocks the player back
##    and starts a blink; at 0 HP the scene restarts (unless disabled).
##
## RE:CORE system (Part 3):
## 9. Abilities on Q / E / R (slots 0 / 1 / 2 of the Core autoload, found at
##    /root/Core). The Core resolves the slot through the Combinator (a combo overrides Q),
##    checks and spends energy, then this node executes the returned ability:
##      impulse         - damage wave around the player;
##      distortion      - slows enemies in a radius;
##      overload        - charges the next normal attack (+50% damage);
##      time_rift       - Pul's+Distortion combo on Q: wave + slow;
##      explosive_pulse - Pulse+Overload combo on Q: bigger damage wave.
##    Effects are applied to every enemy in the "enemies" group; if energy is
##    insufficient the Core returns {} and nothing happens.
## 10. Ability VFX are spawned as ability_burst.tscn in the room container.
##
## Inventory / weapons (Part 4):
## 11. [member current_weapon] is the active WeaponData (starting weapon:
##     "energy_blade"). It defines LMB damage, attack speed (cooldown =
##     1 / attack_speed), hitbox reach / radius and the slash colour. The
##     inventory UI switches it through [method equip_weapon]; the default
##     blade reproduces the tuned Part 2 attack (10 damage, 0.35 s cooldown).
## 12. The "interact" action (E / F) has priority over the slot-1 ability while
##     an interactable (chest) is within its radius: holding E next to a chest
##     opens it instead of casting the E ability. Pressing "ability_e" alone
##     (abilities, tests) still casts.
##
## Procedural dungeons (Part 5):
## 13. Scene transition hooks for the DungeonManager (found through the
##     "dungeon_manager" group). While alive, every physics tick checks whether
##     the player stands on the dungeon exit portal; if so the manager is asked
##     to generate a new dungeon (which teleports the player to its start room).
##     After the death delay the manager's on_player_died() returns the player
##     to the base hub (Part 7; earlier stages regenerated the dungeon). In
##     standalone rooms (no manager) the old behaviour - reload_current_scene()
##     - is kept unchanged. [method revive] brings a dead player back with
##     full health.
##
## Progression (Part 7):
## 14. The Progression autoload (/root/Progression) supplies passive bonuses:
##     - "damage"       multiplies the normal attack damage;
##     - crit chance / crit multiplier are rolled when a swing starts
##       ("Слабое место", "Казнь"); 0% chance without skills, so unmodified
##       combat stays deterministic;
##     - "dodge_cooldown" shortens the dodge cooldown;
##     - "ability_damage" multiplies every ability / combo damage;
##     - "slow_power" / "slow_radius" / "slow_duration" scale the slow effects
##       of "Искажение", "Временной разлом" and other slowing abilities.
## 15. Experience: the player listens to the "died" signal of every enemy in the
##     "enemies" group (including the boss and its summoned scouts) and grants
##     the enemy's xp_reward through Progression.add_xp() - the XP for kills and
##     bosses is handled here, no matter what dealt the killing blow.
##
## The node must use the FLOATING motion mode (set in player.tscn): the game is
## top-down, so there is no floor, gravity or slope logic involved.

signal state_changed(new_state: State)
signal health_changed(current: int, maximum: int)
## Emitted for every accepted hit (after health was reduced).
signal damaged(amount: int, health_left: int)
signal dodged
signal attack_started
## Emitted once when health reaches zero.
signal died
## Emitted after a core ability was paid for and its effect was executed.
signal ability_used(ability: Dictionary)
## Emitted when the active weapon changes (inventory UI or [method equip_weapon]).
signal weapon_changed(weapon: WeaponData)
## Part 7: emitted when a normal attack rolled a critical hit.
signal critical_hit(damage: int)
## Part 7: emitted after experience was granted for a defeated enemy.
signal xp_gained(amount: int, enemy_name: String)

enum State { IDLE, WALK }

const Combat := preload("res://resources/combat/combat_constants.gd")
const HIT_SPARK_SCENE: PackedScene = preload("res://scenes/effects/hit_spark.tscn")
const ABILITY_BURST_SCENE: PackedScene = preload("res://scenes/effects/ability_burst.tscn")

## Weapon used while the inventory has not selected another one.
const DEFAULT_WEAPON_PATH: String = "res://resources/items/weapons/energy_blade.tres"
## Group the loot drops search for the player.
const GROUP_PLAYER: StringName = &"player"
## Group of interactables (chests) that can claim the E key.
const GROUP_INTERACTABLES: StringName = &"interactables"
## Group of the active dungeon manager (absent in standalone test rooms).
const GROUP_DUNGEON: StringName = &"dungeon_manager"
## Core slot whose key (E) doubles as the "interact" key near a chest.
const INTERACT_ABILITY_SLOT: int = 1

## Input action for each core slot (0 = Q, 1 = E, 2 = R).
const ABILITY_ACTIONS: Array[StringName] = [&"ability_q", &"ability_e", &"ability_r"]
## Physics layer bit of enemies, used when no enemy group is populated.
const ENEMY_GROUP: StringName = &"enemies"
## Fallback attack multiplier when an overload ability omits "multiplier".
const DEFAULT_OVERLOAD_MULTIPLIER: float = 1.5

## Ability VFX palettes (cyan impulse, violet distortion, orange overload).
const VFX_WAVE_COLOR := Color("4cd7ea")
const VFX_WAVE_ACCENT := Color("d9f6ff")
const VFX_DISTORTION_COLOR := Color("a78bfa")
const VFX_DISTORTION_ACCENT := Color("d8ccff")
const VFX_OVERLOAD_COLOR := Color("ff9a4d")
const VFX_OVERLOAD_ACCENT := Color("ffe2b8")
const VFX_EXPLOSIVE_COLOR := Color("ff8a3d")
const VFX_EXPLOSIVE_ACCENT := Color("fff0c2")
## Part 6: boss-module blast (violet ruins energy with a warm core).
const VFX_RUIN_COLOR := Color("c08cff")
const VFX_RUIN_ACCENT := Color("fff0d4")

## Placeholder colours. Replace with animated frames once real sprites arrive.
const IDLE_BODY_COLOR := Color("2f7f99")
const WALK_BODY_COLOR := Color("43b7d1")
const IDLE_CORE_COLOR := Color("ffd27d")
const WALK_CORE_COLOR := Color("fff3d6")
const OVERLOAD_CORE_COLOR := Color("ff8a3d")

## Below this speed the player is considered stopped (avoids Walk flicker).
const WALK_SPEED_THRESHOLD := 8.0

## How fast the placeholder blends between Idle and Walk looks (per second).
const VISUAL_BLEND_SPEED := 8.0

## Timers below this value are snapped to zero. Fixed 60 Hz steps make
## 0.2 - 12 * (1/60) a tiny positive float instead of 0, which would otherwise
## stretch a dodge / cooldown / hitbox window by one tick.
const TIMER_EPSILON := 0.0001

@export_group("Movement")
## Target speed in pixels per second, identical in all eight directions.
@export_range(1.0, 1000.0, 1.0, "suffix:px/s") var max_speed: float = 260.0
## How quickly velocity reaches the target while a key is held (px/s²).
@export_range(1.0, 20000.0, 10.0) var acceleration: float = 1800.0
## How quickly velocity returns to zero after keys are released (px/s²).
@export_range(1.0, 20000.0, 10.0) var deceleration: float = 2400.0

@export_group("Combat")
@export_range(1, 10000, 1) var max_health: int = Combat.PLAYER_MAX_HEALTH
## When true (gameplay default), reaching 0 HP reloads the current scene after
## PLAYER_DEATH_RELOAD_DELAY seconds. Tests and tools can disable the reload.
@export var reload_on_death: bool = true

@export_group("Placeholder visuals")
@export_range(0.0, 24.0, 0.5) var idle_pulse_speed: float = 2.4
@export_range(0.0, 24.0, 0.5) var walk_pulse_speed: float = 13.0
@export_range(0.0, 0.2, 0.005) var idle_pulse_amount: float = 0.018
@export_range(0.0, 0.2, 0.005) var walk_pulse_amount: float = 0.05

@export_group("Screen Shake")
## Camera shake amplitude (px) when the player takes damage. Kept small
## (2-4 px) and decays fast, so it reads as impact without causing nausea.
@export_range(0.0, 4.0, 0.1) var hurt_shake_strength: float = 3.5
## Camera shake duration (seconds) when the player takes damage.
@export_range(0.05, 0.6, 0.01) var hurt_shake_duration: float = 0.2
## Upper limit (px) for any shake request, including boss attacks.
@export_range(0.0, 4.0, 0.1) var max_shake_strength: float = 4.0

## Interval (seconds) of the invulnerability shield blink.
const IFRAME_BLINK_INTERVAL: float = 0.07
## Hurt blink "off" phase opacity: low enough for a clearly readable blink.
const HURT_BLINK_OFF_ALPHA: float = 0.15

@onready var _visual: Node2D = $Visual
@onready var _body: ColorRect = $Visual/Body
@onready var _core: ColorRect = $Visual/Core
@onready var _slash: Node2D = $Visual/Slash
@onready var _slash_trail: ColorRect = $Visual/Slash/Trail
@onready var _slash_edge: ColorRect = $Visual/Slash/Edge
@onready var _camera: Camera2D = $Camera2D
@onready var _hitbox: Area2D = $Hitbox
@onready var _hitbox_shape: CollisionShape2D = $Hitbox/CollisionShape2D

## Part 9: glowing ring drawn around the player while i-frames are active
## (dodge dash + post-dash tail). It blinks and does not touch _visual.modulate,
## so the dash transparency stays exactly as tuned.
class IFrameShield extends Node2D:
	var radius: float = 27.0
	var ring_color: Color = Color("7ff3ea")
	var accent_color: Color = Color("d7fffb")

	func _draw() -> void:
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 44, ring_color, 2.5, true)
		draw_arc(Vector2.ZERO, radius + 4.0, -0.75, -0.15, 8, accent_color, 2.0, true)
		draw_arc(Vector2.ZERO, radius + 4.0, PI - 0.75, PI - 0.15, 8, accent_color, 2.0, true)
		draw_arc(Vector2.ZERO, radius + 4.0, PI * 0.5 - 0.3, PI * 0.5 + 0.3, 8, accent_color, 2.0, true)
		draw_arc(Vector2.ZERO, radius + 4.0, -PI * 0.5 - 0.3, -PI * 0.5 + 0.3, 8, accent_color, 2.0, true)

## Current gameplay state. Read-only for other systems; subscribe to
## [signal state_changed] instead of polling.
var state: State = State.IDLE
## Current health. Changed only through [method take_damage] / [method heal].
var health: int = 0
## Active weapon. Read it directly, or listen to [signal weapon_changed].
## null only until _ready resolves the default weapon.
var current_weapon: WeaponData = null

var _walk_blend: float = 0.0
var _animation_time: float = 0.0

# --- Combat state -----------------------------------------------------------
## Last non-zero movement input; the dodge dashes along this direction.
var _last_move_direction: Vector2 = Vector2.ZERO
var _dodge_time_left: float = 0.0
var _dodge_cooldown_left: float = 0.0
var _invulnerable_time_left: float = 0.0
var _dodge_direction: Vector2 = Vector2.RIGHT
var _attack_time_left: float = 0.0
var _attack_cooldown_left: float = 0.0
## Bodies already damaged by the current swing (one hit per enemy per swing).
var _hit_targets: Array[Node] = []
var _hurt_blink_left: float = 0.0
var _is_dead: bool = false
var _reload_countdown: float = -1.0
## Part 9: camera shake state (offset applied to the child Camera2D).
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_strength: float = 0.0
var _shake_clock: float = 0.0
var _iframe_shield: IFrameShield = null

# --- RE:CORE system state (Part 3) ------------------------------------------
## The Core autoload (resolved by node path, so the player also compiles and
## runs in tool/test scripts where the autoload identifier is not in scope).
## Named _core_system because _core is already the visual Core ColorRect.
var _core_system: CoreSystem = null
## Damage dealt by the swing that is currently in flight (10 normally, 15
## when it was charged by "Перегрузка").
var _attack_damage: int = Combat.PLAYER_ATTACK_DAMAGE
## True while "Перегрузка" charges the next normal attack.
var _overload_charged: bool = false
## Multiplier applied to that charged attack (1.5 = +50%).
var _overload_multiplier: float = DEFAULT_OVERLOAD_MULTIPLIER

# --- Inventory / weapon state (Part 4) --------------------------------------
## The Inventory autoload (/root/Inventory), resolved by node path.
var _inventory: Node = null
## Per-instance copy of the hitbox circle: its radius follows the active weapon
## without modifying the shared shape resource of player.tscn.
var _hitbox_circle: CircleShape2D = null

# --- Progression state (Part 7) ----------------------------------------------
## The Progression autoload (/root/Progression), resolved by node path.
var _progression: Node = null
## Instance ids of enemies whose "died" signal is already connected.
var _watched_enemies: Dictionary = {}
## True when the swing in flight rolled a critical hit.
var _attack_is_crit: bool = false
## Minimum dodge cooldown after the Control branch bonuses (seconds).
const MIN_DODGE_COOLDOWN: float = 0.2


func _ready() -> void:
	health = max_health
	add_to_group(GROUP_PLAYER)
	_core_system = get_node_or_null("/root/Core") as CoreSystem
	_inventory = get_node_or_null("/root/Inventory")
	_progression = get_node_or_null("/root/Progression")
	_watch_enemy_deaths()
	# The hitbox only exists while a swing is active.
	_hitbox.monitoring = false
	_slash.visible = false
	_prepare_hitbox_shape()
	_build_iframe_shield()
	# Restore the weapon selected in the inventory (default: energy blade).
	_equip_initial_weapon()


## Part 9: creates the blinking i-frame ring child (drawn above the visual).
func _build_iframe_shield() -> void:
	if _iframe_shield != null:
		return
	_iframe_shield = IFrameShield.new()
	_iframe_shield.name = "IFrameShield"
	_iframe_shield.visible = false
	add_child(_iframe_shield)


func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	if tree != null and tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.disconnect(_on_tree_node_added)


# --- Frame loop -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_advance_combat_timers(delta)

	if _is_dead:
		velocity = Vector2.ZERO
		_set_state(State.IDLE)
		_advance_death_reload(delta)
		return

	# 1. Input -> normalized direction (diagonals never exceed length 1).
	var direction: Vector2 = _read_direction()
	if direction != Vector2.ZERO:
		_last_move_direction = direction

	# 2. Combat actions. Dodge wins over normal movement for its duration; an
	#    attack is a short hitbox activation and does not stop the player.
	if Input.is_action_just_pressed("dodge"):
		_try_start_dodge()
	if Input.is_action_just_pressed("attack"):
		_try_start_attack()
	# Core abilities: Q / E / R drive slots 0 / 1 / 2. The Core autoload checks
	# compatibility and energy first; only a paid ability reaches _execute_ability.
	for slot_index in range(ABILITY_ACTIONS.size()):
		if Input.is_action_just_pressed(ABILITY_ACTIONS[slot_index]):
			_try_use_ability(slot_index)

	# 3. Velocity: fixed dash speed while dodging, smooth movement otherwise.
	if _dodge_time_left > 0.0:
		velocity = _dodge_direction * max_speed * Combat.DODGE_SPEED_MULTIPLIER
	else:
		var target_velocity: Vector2 = direction * max_speed
		# Frame-rate independent acceleration and braking.
		var speed_change: float = acceleration if direction != Vector2.ZERO else deceleration
		velocity = velocity.move_toward(target_velocity, speed_change * delta)

	# 4. Collide and slide. With a circular shape and FLOATING motion mode,
	#    corners deflect the player smoothly instead of catching on them.
	var position_before_move: Vector2 = global_position
	move_and_slide()

	# 5. Rotation is purely visual here: the collider (and the child hitbox) is
	#    circular, so the hitbox simply points wherever the player looks.
	_face_mouse()

	# 6. Walk only while the body is actually travelling. `velocity` keeps the
	#    attempted velocity when blocked, so derive real speed from the distance
	#    covered this tick: pushing into a wall/corner stays Idle, sliding counts
	#    as Walk, and braking blends to Idle when the stop completes.
	var real_speed: float = global_position.distance_to(position_before_move) / delta
	var is_walking: bool = real_speed > WALK_SPEED_THRESHOLD
	_set_state(State.WALK if is_walking else State.IDLE)

	# 7. Resolve melee overlaps after the player has moved this tick.
	_apply_hitbox_damage()

	# 8. Part 5: reaching the exit portal asks the DungeonManager for a new dungeon.
	_check_dungeon_exit()


func _process(delta: float) -> void:
	# Part 9: camera shake decays quickly and always returns to the exact centre.
	_update_screen_shake(delta)
	# Blend the placeholder colour and pulse between Idle and Walk.
	var target_blend: float = 1.0 if state == State.WALK else 0.0
	_walk_blend = move_toward(_walk_blend, target_blend, VISUAL_BLEND_SPEED * delta)
	_animation_time += delta

	var pulse_speed: float = lerpf(idle_pulse_speed, walk_pulse_speed, _walk_blend)
	var pulse_amount: float = lerpf(idle_pulse_amount, walk_pulse_amount, _walk_blend)
	var pulse: float = sin(_animation_time * pulse_speed) * pulse_amount
	_visual.scale = Vector2.ONE * (1.0 + pulse)

	_body.color = IDLE_BODY_COLOR.lerp(WALK_BODY_COLOR, _walk_blend)
	var core_color: Color = IDLE_CORE_COLOR.lerp(WALK_CORE_COLOR, _walk_blend)
	if _overload_charged:
		# Charged core glows hot orange until the next attack consumes it.
		var charge_pulse: float = 0.65 + 0.25 * sin(_animation_time * 9.0)
		core_color = core_color.lerp(OVERLOAD_CORE_COLOR, charge_pulse)
	_core.color = core_color

	# Damage blink (highest priority), death fade and dodge transparency.
	if _hurt_blink_left > 0.0:
		_hurt_blink_left = maxf(_hurt_blink_left - delta, 0.0)
	_update_visual_tint()
	_update_iframe_shield()

	# Fade the slash rectangle out over the lifetime of the swing.
	if _slash.visible:
		var progress: float = 1.0 - clampf(_attack_time_left / Combat.PLAYER_ATTACK_DURATION, 0.0, 1.0)
		_slash.modulate = Color(1.0, 1.0, 1.0, 1.0 - progress * 0.85)


# --- Combat: public API -----------------------------------------------------

## Applies damage unless the player is invulnerable (dodge i-frames), already
## dead or `amount <= 0`. A small knockback away from `source_position` is
## applied to the current velocity. Returns true when the hit was accepted.
func take_damage(amount: int, source_position: Vector2 = Vector2.INF) -> bool:
	if _is_dead or _invulnerable_time_left > 0.0 or amount <= 0:
		return false

	health = maxi(health - amount, 0)
	_hurt_blink_left = Combat.PLAYER_HURT_BLINK_DURATION
	# Part 9: short, small camera shake on every accepted hit.
	add_screen_shake(hurt_shake_strength, hurt_shake_duration)
	health_changed.emit(health, max_health)
	damaged.emit(amount, health)
	_play_sfx("player_hurt")

	if source_position != Vector2.INF:
		var push: Vector2 = global_position - source_position
		if push.length_squared() > 0.0001 and _dodge_time_left <= 0.0:
			velocity = push.normalized() * Combat.PLAYER_KNOCKBACK_SPEED

	if health <= 0:
		_die()
	return true


## Restores health (clamped to max_health). Not used by the combat loop yet;
## available for pickups and tests.
func heal(amount: int) -> void:
	if _is_dead or amount <= 0:
		return
	var next_health: int = mini(health + amount, max_health)
	if next_health == health:
		return
	health = next_health
	health_changed.emit(health, max_health)


func is_invulnerable() -> bool:
	return _invulnerable_time_left > 0.0


func is_dodging() -> bool:
	return _dodge_time_left > 0.0


func is_attacking() -> bool:
	return _attack_time_left > 0.0


func is_dead() -> bool:
	return _is_dead


## True while "Перегрузка" charges the next normal attack.
func is_overload_charged() -> bool:
	return _overload_charged


## Damage of one uncharged swing with the active weapon (10 for the base blade,
## Combat.PLAYER_ATTACK_DAMAGE when no weapon is set).
func get_weapon_damage() -> int:
	if current_weapon != null:
		return current_weapon.damage
	return Combat.PLAYER_ATTACK_DAMAGE


## Seconds between two swings with the active weapon.
func get_weapon_cooldown() -> float:
	if current_weapon != null:
		return current_weapon.get_attack_cooldown()
	return Combat.PLAYER_ATTACK_COOLDOWN


## Distance from the player's centre to the hitbox of the active weapon.
func get_weapon_reach() -> float:
	if current_weapon != null:
		return current_weapon.reach
	return Combat.PLAYER_ATTACK_REACH


## Radius of the active weapon's hitbox.
func get_weapon_hitbox_radius() -> float:
	if current_weapon != null:
		return current_weapon.hitbox_radius
	return Combat.PLAYER_ATTACK_RADIUS


## Damage the current (or next) swing will deal: the weapon's damage, multiplied
## by the "Разрушение" damage skills and, when charged, by the Overload bonus
## (e.g. 15 instead of 10 for the blade). Critical hits are rolled on swing
## start and are not included here.
func get_next_attack_damage() -> int:
	var damage: float = float(get_weapon_damage()) * _stat_multiplier(&"damage")
	if _overload_charged:
		damage *= _overload_multiplier
	return int(round(damage))


# --- Progression helpers (Part 7) -------------------------------------------

## Multiplier of `stat` from the Progression autoload (1.0 without it).
func _stat_multiplier(stat: StringName) -> float:
	if _progression == null:
		_progression = get_node_or_null("/root/Progression")
	if _progression != null and _progression.has_method("get_stat_multiplier"):
		return float(_progression.get_stat_multiplier(stat))
	return 1.0


## Multiplier applied to normal weapon attacks ("damage" skills).
func get_damage_multiplier() -> float:
	return _stat_multiplier(&"damage")


## Multiplier applied to core ability damage ("ability_damage" skills).
func get_ability_damage_multiplier() -> float:
	return _stat_multiplier(&"ability_damage")


## Current critical hit chance in 0..1 (0 without the "Слабое место" skill).
func get_crit_chance() -> float:
	if _progression == null:
		_progression = get_node_or_null("/root/Progression")
	if _progression != null and _progression.has_method("get_crit_chance"):
		return float(_progression.get_crit_chance())
	return 0.0


## Damage multiplier of a critical hit (1.5 + "Казнь" ranks).
func get_crit_multiplier() -> float:
	if _progression == null:
		_progression = get_node_or_null("/root/Progression")
	if _progression != null and _progression.has_method("get_crit_multiplier"):
		return float(_progression.get_crit_multiplier())
	return 1.5


## Rolls a critical hit for the next swing using the current crit chance.
func _roll_crit() -> bool:
	var chance: float = get_crit_chance()
	return chance > 0.0 and randf() < chance


## Ability damage after the "ability_damage" multiplier (0 stays 0).
func _scaled_ability_damage(base_damage: int) -> int:
	if base_damage <= 0:
		return 0
	return maxi(1, int(round(float(base_damage) * _stat_multiplier(&"ability_damage"))))


## Applies the Control branch bonuses to a slow effect:
##   slow_power    - stronger slow: factor becomes 1 - (1 - factor) * power;
##   slow_radius   - larger area;
##   slow_duration - longer duration.
## Without skills every value is returned unchanged.
func _scaled_slow(radius_value: float, factor_value: float, duration_value: float) -> Dictionary:
	var radius: float = radius_value * _stat_multiplier(&"slow_radius")
	var factor: float = factor_value
	var power: float = _stat_multiplier(&"slow_power")
	if not is_equal_approx(power, 1.0):
		factor = clampf(1.0 - (1.0 - factor) * power, 0.05, 0.95)
	var duration: float = duration_value * _stat_multiplier(&"slow_duration")
	return {"radius": radius, "factor": factor, "duration": duration}


## Makes `weapon` the active weapon: LMB damage, attack speed, hitbox reach /
## radius and the slash visual change immediately. Also remembers the choice in
## the Inventory autoload. Returns false for a null weapon.
func equip_weapon(weapon: WeaponData) -> bool:
	if weapon == null:
		return false
	current_weapon = weapon
	if _inventory != null:
		_inventory.set_active_weapon(weapon.get_id())
	_apply_weapon_profile()
	weapon_changed.emit(weapon)
	return true


## Copies the hitbox shape so its radius can follow the weapon per instance.
func _prepare_hitbox_shape() -> void:
	if _hitbox_shape == null:
		return
	var circle := _hitbox_shape.shape as CircleShape2D
	if circle == null:
		return
	_hitbox_circle = circle.duplicate() as CircleShape2D
	_hitbox_shape.shape = _hitbox_circle


## Resolves the weapon selected in the inventory, falling back to the blade.
func _equip_initial_weapon() -> void:
	var weapon: WeaponData = null
	if _inventory != null:
		weapon = _inventory.get_active_weapon() as WeaponData
	if weapon == null and ResourceLoader.exists(DEFAULT_WEAPON_PATH):
		weapon = load(DEFAULT_WEAPON_PATH) as WeaponData
	if weapon == null:
		_apply_weapon_profile()
		return
	current_weapon = weapon
	_apply_weapon_profile()


## Applies reach, hitbox radius, slash geometry and slash colours of
## [member current_weapon] to the scene nodes. Without a weapon the Part 2
## combat constants are used.
func _apply_weapon_profile() -> void:
	var reach: float = get_weapon_reach()
	var radius: float = get_weapon_hitbox_radius()
	var color: Color = current_weapon.effect_color if current_weapon != null else VFX_WAVE_COLOR

	if _hitbox != null:
		_hitbox.position = Vector2(reach, 0.0)
	if _hitbox_circle != null:
		_hitbox_circle.radius = radius
	if _slash_trail != null:
		_slash_trail.offset_left = maxf(reach - 10.0, 14.0)
		_slash_trail.offset_right = reach + radius * 0.8
		_slash_trail.offset_top = -radius * 0.75
		_slash_trail.offset_bottom = radius * 0.75
		_slash_trail.color = Color(color.r, color.g, color.b, 0.28)
	if _slash_edge != null:
		_slash_edge.offset_left = reach + radius * 0.8
		_slash_edge.offset_right = reach + radius
		_slash_edge.offset_top = -radius * 0.55
		_slash_edge.offset_bottom = radius * 0.55
		var bright: Color = color.lightened(0.55)
		_slash_edge.color = Color(bright.r, bright.g, bright.b, 0.9)


## Seconds until the next dodge is allowed (0 when ready).
func get_dodge_cooldown_left() -> float:
	return _dodge_cooldown_left


## Clamp the child camera to a world-space rectangle (normally the room's outer
## wall bounds). Called by the room during its _ready().
func configure_camera_limits(bounds: Rect2) -> void:
	_camera.limit_left = int(floorf(bounds.position.x))
	_camera.limit_top = int(floorf(bounds.position.y))
	_camera.limit_right = int(ceilf(bounds.end.x))
	_camera.limit_bottom = int(ceilf(bounds.end.y))
	_camera.reset_smoothing()


## Returns the child camera so rooms or tools can inspect it without relying on
## hard-coded node paths.
func get_camera() -> Camera2D:
	return _camera


## Snaps the player to a world position and clears residual motion. Useful for
## spawn points and checkpoints.
func teleport_to(world_position: Vector2) -> void:
	global_position = world_position
	velocity = Vector2.ZERO
	_camera.reset_smoothing()


## Part 5: brings a dead player back to life with full health and every combat
## timer cleared. Called by the DungeonManager when a new dungeon is generated
## after death (standalone rooms still reload the scene instead). Does nothing
## when the player is alive.
func revive() -> void:
	if not _is_dead:
		return
	_is_dead = false
	_reload_countdown = -1.0
	health = max_health
	velocity = Vector2.ZERO
	_dodge_time_left = 0.0
	_dodge_cooldown_left = 0.0
	_invulnerable_time_left = 0.0
	_attack_time_left = 0.0
	_attack_cooldown_left = 0.0
	_overload_charged = false
	_overload_multiplier = DEFAULT_OVERLOAD_MULTIPLIER
	_hurt_blink_left = 0.0
	_hit_targets.clear()
	_end_attack()
	_stop_screen_shake()
	_update_visual_tint()
	_update_iframe_shield()
	health_changed.emit(health, max_health)


# --- Combat: timers and actions --------------------------------------------

func _advance_combat_timers(delta: float) -> void:
	_dodge_cooldown_left = _tick_timer(_dodge_cooldown_left, delta)
	_invulnerable_time_left = _tick_timer(_invulnerable_time_left, delta)
	_attack_cooldown_left = _tick_timer(_attack_cooldown_left, delta)

	if _dodge_time_left > 0.0:
		_dodge_time_left = _tick_timer(_dodge_time_left, delta)
		if _dodge_time_left <= 0.0:
			# The dash is over: keep at most the normal top speed so the player
			# does not slide far past the end of the dodge.
			velocity = velocity.limit_length(max_speed)

	if _attack_time_left > 0.0:
		_attack_time_left = _tick_timer(_attack_time_left, delta)
		if _attack_time_left <= 0.0:
			# The swing window closed before the hitbox was refreshed this tick.
			_end_attack()


## Subtracts `delta` from a countdown and snaps tiny float residue to zero.
func _tick_timer(value: float, delta: float) -> float:
	var next_value: float = value - delta
	return 0.0 if next_value <= TIMER_EPSILON else next_value


func _try_start_dodge() -> void:
	if _is_dead or _dodge_time_left > 0.0 or _dodge_cooldown_left > 0.0:
		return

	# Dash along the last movement input; if the player has not moved yet,
	# dash forwards along the current facing.
	if _last_move_direction != Vector2.ZERO:
		_dodge_direction = _last_move_direction.normalized()
	else:
		_dodge_direction = Vector2.RIGHT.rotated(rotation)

	_dodge_time_left = Combat.DODGE_DURATION
	# Part 7: "Быстрый сдвиг" shortens the cooldown (×1.0 without skills).
	_dodge_cooldown_left = maxf(Combat.DODGE_COOLDOWN * _stat_multiplier(&"dodge_cooldown"), MIN_DODGE_COOLDOWN)
	# Invulnerable for the whole dash plus the configured tail after it.
	_invulnerable_time_left = Combat.DODGE_DURATION + Combat.DODGE_IFRAME_TAIL
	velocity = _dodge_direction * max_speed * Combat.DODGE_SPEED_MULTIPLIER
	dodged.emit()
	_play_sfx("dodge")


func _try_start_attack() -> void:
	if _is_dead or _attack_time_left > 0.0 or _attack_cooldown_left > 0.0:
		return
	if _dodge_time_left > 0.0:
		return

	# A charged "Перегрузка" is consumed by the swing that starts now: every
	# hit of this swing deals +50% damage, then the buff is gone. Part 7:
	# the swing also includes the "Разрушение" damage bonus and may crit.
	_attack_damage = get_next_attack_damage()
	if _overload_charged:
		_overload_charged = false
		_overload_multiplier = DEFAULT_OVERLOAD_MULTIPLIER
	_attack_is_crit = _roll_crit()
	if _attack_is_crit:
		_attack_damage = maxi(1, int(round(float(_attack_damage) * get_crit_multiplier())))
		print("[PROGRESSION] Критический удар! Урон: %d (шанс %d%%)." % [
			_attack_damage, int(round(get_crit_chance() * 100.0))
		])
		critical_hit.emit(_attack_damage)

	_attack_time_left = Combat.PLAYER_ATTACK_DURATION
	_attack_cooldown_left = get_weapon_cooldown()
	_hit_targets.clear()
	_hitbox.monitoring = true
	_slash.visible = true
	_slash.modulate = Color.WHITE
	attack_started.emit()
	_play_sfx("attack_swing")


func _end_attack() -> void:
	_attack_time_left = 0.0
	_hitbox.monitoring = false
	_slash.visible = false


## Deals damage to every enemy body currently overlapping the active hitbox,
## at most once per body per swing, and spawns the hit spark VFX.
func _apply_hitbox_damage() -> void:
	if _attack_time_left <= 0.0:
		return

	# get_overlapping_bodies() returns a copy, so damaging (and possibly
	# killing) a body inside the loop is safe.
	for body in _hitbox.get_overlapping_bodies():
		if body == null or body in _hit_targets:
			continue
		if not body.has_method("take_damage"):
			continue
		_hit_targets.append(body)

		# Spark at the near edge of the enemy, facing the player.
		var hit_point: Vector2 = body.global_position
		var to_enemy: Vector2 = body.global_position - global_position
		if to_enemy.length_squared() > 0.0001:
			hit_point -= to_enemy.normalized() * 10.0

		if body.take_damage(_attack_damage, global_position):
			_play_sfx("enemy_hit")
		_spawn_hit_spark(hit_point)


## Part 8: forwards a sound effect to the AudioManager autoload (silently
## ignored when the manager is absent, e.g. in isolated tool scenes).
func _play_sfx(sfx_name: String) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", sfx_name)


func _spawn_hit_spark(world_position: Vector2) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var spark := HIT_SPARK_SCENE.instantiate() as Node2D
	if spark == null:
		return
	# Add to the same container as the player (the room), not as a child of the
	# player, so the spark stays put while the player keeps moving.
	host.add_child(spark)
	spark.global_position = world_position


# --- RE:CORE system: abilities (Part 3) -------------------------------------

## Asks the Core autoload to activate the ability bound to `slot_index`
## (0 = Q, 1 = E, 2 = R). Returns true when energy was spent and the effect
## ran; false when the slot is empty, the Core rejected the activation (not
## enough energy) or the player is dead.
func _try_use_ability(slot_index: int) -> bool:
	if _is_dead or _core_system == null:
		return false
	# E doubles as the "interact" key: next to a chest (an interactable in
	# range) the physical E / F press opens the chest instead of casting the
	# slot-1 ability. Pressing "ability_e" alone still casts normally.
	if slot_index == INTERACT_ABILITY_SLOT and Input.is_action_just_pressed("interact") \
			and _has_interactable_in_range():
		return false
	# The Core resolves combinations first and pays the cost; {} means "not now".
	var ability: Dictionary = _core_system.try_activate(slot_index)
	if ability.is_empty():
		return false
	_execute_ability(ability)
	_play_sfx("ability_activate")
	return true


## Runs the gameplay effect of an ability dictionary returned by the Core.
func _execute_ability(ability: Dictionary) -> void:
	var kind: StringName = ability.get("kind", &"")
	var hits: int = 0
	var slowed: int = 0
	match kind:
		&"impulse":
			var wave_radius: float = float(ability.get("radius", 150.0))
			hits = _damage_enemies_in_radius(wave_radius, _scaled_ability_damage(int(ability.get("damage", 0))))
			_spawn_ability_vfx(&"wave", wave_radius, VFX_WAVE_COLOR, VFX_WAVE_ACCENT, 0.45)
		&"distortion":
			var distortion_slow: Dictionary = _scaled_slow(
					float(ability.get("slow_radius", 220.0)),
					float(ability.get("slow_factor", 0.4)),
					float(ability.get("slow_duration", 2.0)))
			slowed = _slow_enemies_in_radius(
					float(distortion_slow["radius"]), float(distortion_slow["factor"]), float(distortion_slow["duration"]))
			_spawn_ability_vfx(&"distortion", float(distortion_slow["radius"]),
					VFX_DISTORTION_COLOR, VFX_DISTORTION_ACCENT, 0.8)
		&"overload":
			_overload_charged = true
			_overload_multiplier = float(ability.get("multiplier", DEFAULT_OVERLOAD_MULTIPLIER))
			_spawn_ability_vfx(&"overload", 48.0, VFX_OVERLOAD_COLOR, VFX_OVERLOAD_ACCENT, 0.4)
			print("[CORE] «%s»: следующая атака усилена на %d%% (урон %d)." % [
				ability.get("title", "?"), int(round((_overload_multiplier - 1.0) * 100.0)),
				get_next_attack_damage()
			])
		&"time_rift":
			var rift_radius: float = float(ability.get("radius", 170.0))
			hits = _damage_enemies_in_radius(rift_radius, _scaled_ability_damage(int(ability.get("damage", 0))))
			var rift_slow: Dictionary = _scaled_slow(
					float(ability.get("slow_radius", 220.0)),
					float(ability.get("slow_factor", 0.4)),
					float(ability.get("slow_duration", 2.5)))
			slowed = _slow_enemies_in_radius(
					float(rift_slow["radius"]), float(rift_slow["factor"]), float(rift_slow["duration"]))
			_spawn_ability_vfx(&"time_rift", float(rift_slow["radius"]),
					VFX_WAVE_COLOR, VFX_DISTORTION_COLOR, 0.8)
			print("[CORE] «%s»: волна задела врагов — %d, замедлено — %d." % [ability.get("title", "?"), hits, slowed])
		&"explosive_pulse":
			var explosive_radius: float = float(ability.get("radius", 190.0))
			hits = _damage_enemies_in_radius(explosive_radius, _scaled_ability_damage(int(ability.get("damage", 0))))
			_spawn_ability_vfx(&"explosive", explosive_radius,
					VFX_EXPLOSIVE_COLOR, VFX_EXPLOSIVE_ACCENT, 0.5)
			print("[CORE] «%s»: взрыв задел врагов — %d." % [ability.get("title", "?"), hits])
		&"ruin_guardian":
			# Part 6: boss-exclusive module "Гнев Хранителя" (40 damage, 200 px).
			var ruin_radius: float = float(ability.get("radius", 200.0))
			hits = _damage_enemies_in_radius(ruin_radius, _scaled_ability_damage(int(ability.get("damage", 40))))
			_spawn_ability_vfx(&"wave", ruin_radius, VFX_RUIN_COLOR, VFX_RUIN_ACCENT, 0.55)
			print("[CORE] «%s»: выброс энергии руин задел врагов — %d." % [ability.get("title", "?"), hits])
		_:
			push_warning("PlayerController: unknown ability kind '%s'" % String(kind))
			return
	if kind in [&"impulse", &"distortion"]:
		print("[CORE] «%s»: задето врагов — %d, замедлено — %d." % [ability.get("title", "?"), hits, slowed])
	ability_used.emit(ability)


## Deals `damage` to every living enemy whose centre lies within `radius` of
## the player (walls do not block area abilities). Returns the number of
## enemies that accepted the hit.
func _damage_enemies_in_radius(radius: float, damage: int) -> int:
	if damage <= 0 or radius <= 0.0:
		return 0
	var hits: int = 0
	for node in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not is_instance_valid(node) or not node.has_method("take_damage"):
			continue
		if not (node is Node2D):
			continue
		if (node as Node2D).global_position.distance_to(global_position) > radius:
			continue
		if node.take_damage(damage, global_position):
			hits += 1
	if hits > 0:
		_play_sfx("enemy_hit")
	return hits


## Applies time distortion to every living enemy within `radius` of the player.
## Returns the number of enemies that were slowed.
func _slow_enemies_in_radius(radius: float, factor: float, duration: float) -> int:
	if radius <= 0.0 or duration <= 0.0:
		return 0
	var slowed: int = 0
	for node in get_tree().get_nodes_in_group(ENEMY_GROUP):
		if not is_instance_valid(node) or not node.has_method("apply_slow"):
			continue
		if not (node is Node2D):
			continue
		if (node as Node2D).global_position.distance_to(global_position) > radius:
			continue
		node.apply_slow(factor, duration)
		slowed += 1
	return slowed


## True when the player stands inside the interaction radius of any node in
## the "interactables" group (closed or already opened chests alike: the key
## stays reserved for interaction while the prompt area is occupied).
func _has_interactable_in_range() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	for node in tree.get_nodes_in_group(GROUP_INTERACTABLES):
		if node != null and node.has_method("is_player_in_range") and node.is_player_in_range():
			return true
	return false


func _spawn_ability_vfx(kind: StringName, radius: float, color: Color, accent: Color, duration: float) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var burst := ABILITY_BURST_SCENE.instantiate() as Node2D
	if burst == null:
		return
	# Configure before entering the tree so the first drawn frame is correct.
	burst.set("kind", kind)
	burst.set("radius", radius)
	burst.set("color", color)
	burst.set("accent", accent)
	burst.set("duration", duration)
	host.add_child(burst)
	burst.global_position = global_position


func _die() -> void:
	_is_dead = true
	_end_attack()
	_dodge_time_left = 0.0
	_invulnerable_time_left = 0.0
	_overload_charged = false
	_overload_multiplier = DEFAULT_OVERLOAD_MULTIPLIER
	velocity = Vector2.ZERO
	# The blink would fight the death fade, so clear it.
	_hurt_blink_left = 0.0
	_update_visual_tint()
	_reload_countdown = Combat.PLAYER_DEATH_RELOAD_DELAY if reload_on_death else -1.0
	died.emit()
	print("RE:CORE: player died (HP reached 0).")


func _advance_death_reload(delta: float) -> void:
	if _reload_countdown < 0.0:
		return
	_reload_countdown -= delta
	if _reload_countdown > 0.0:
		return
	_reload_countdown = -1.0
	# Part 5: inside a dungeon the manager generates a new dungeon and revives
	# the player in its start room instead of reloading the scene.
	var dungeon: Node = _get_dungeon_manager()
	if dungeon != null and dungeon.has_method("on_player_died"):
		dungeon.on_player_died()
		return
	var tree: SceneTree = get_tree()
	if tree != null and tree.current_scene != null:
		tree.reload_current_scene()


# --- Dungeon transition hooks (Part 5) ---------------------------------------

## The active DungeonManager (group "dungeon_manager"), or null in a standalone
## room such as test_room.tscn.
func _get_dungeon_manager() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group(GROUP_DUNGEON)


## Part 5: the exit portal belongs to the dungeon. When the player stands on
## it, the manager generates a new dungeon and teleports the player into the
## new start room. The manager ignores repeated calls while it is regenerating.
func _check_dungeon_exit() -> void:
	if _is_dead:
		return
	var dungeon: Node = _get_dungeon_manager()
	if dungeon == null or not dungeon.has_method("is_player_at_exit"):
		return
	if dungeon.is_player_at_exit(global_position) and dungeon.has_method("on_exit_reached"):
		dungeon.on_exit_reached()


# --- Progression: experience for defeated enemies (Part 7) -------------------

## Starts listening for enemy deaths. Every enemy in the "enemies" group (the
## dungeon spawner, the boss and its summoned scouts alike) gets its "died"
## signal connected to [method _on_enemy_died]; whatever kills the enemy, the
## player receives its experience.
func _watch_enemy_deaths() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	# node_added fires before the enemy's _ready joins the "enemies" group, so
	# the group check is deferred inside _watch_enemy.
	if not tree.node_added.is_connected(_on_tree_node_added):
		tree.node_added.connect(_on_tree_node_added)
	for node in tree.get_nodes_in_group(ENEMY_GROUP):
		_watch_enemy(node)


func _on_tree_node_added(node: Node) -> void:
	_watch_enemy.call_deferred(node)


## Connects one enemy's "died" signal (once) when it belongs to the enemy group.
func _watch_enemy(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var instance_id: int = node.get_instance_id()
	if _watched_enemies.has(instance_id):
		return
	if not node.is_in_group(ENEMY_GROUP) or not node.has_signal("died"):
		return
	var callback: Callable = Callable(self, "_on_enemy_died").bind(node)
	if not node.is_connected("died", callback):
		node.died.connect(callback)
	_watched_enemies[instance_id] = true


## Enemy death handler: grants its XP through the Progression autoload. Bosses
## carry a much larger reward (EnemyData.xp_reward), so they are handled by the
## same path.
func _on_enemy_died(enemy: Node) -> void:
	var valid_enemy: bool = enemy != null and is_instance_valid(enemy)
	if valid_enemy:
		_watched_enemies.erase(enemy.get_instance_id())
	var xp: int = 0
	var enemy_name: String = "враг"
	if valid_enemy and enemy.has_method("get_xp_reward"):
		xp = int(enemy.get_xp_reward())
		if xp <= 0:
			return
		if enemy.has_method("get_display_name"):
			enemy_name = String(enemy.get_display_name())
	if xp <= 0:
		return
	if _progression == null:
		_progression = get_node_or_null("/root/Progression")
	if _progression == null:
		return
	print("[XP] «%s» повержен: +%d опыта." % [enemy_name, xp])
	xp_gained.emit(xp, enemy_name)
	_progression.add_xp(xp)


func _update_visual_tint() -> void:
	var tint: Color = Color.WHITE
	if _is_dead:
		tint = Color(1.0, 1.0, 1.0, 0.3)
	elif _hurt_blink_left > 0.0:
		# Blink between the bright hurt tint and a strongly faded body, so the
		# damage feedback is unmistakable against any floor colour.
		var blink_on: bool = int(_hurt_blink_left / Combat.PLAYER_HURT_BLINK_INTERVAL) % 2 == 0
		tint = Combat.PLAYER_HURT_TINT if blink_on else Color(1.0, 1.0, 1.0, HURT_BLINK_OFF_ALPHA)
	elif _dodge_time_left > 0.0:
		tint = Color(1.0, 1.0, 1.0, Combat.DODGE_ALPHA)
	_visual.modulate = tint


## Part 9: blinks the i-frame ring while the player is invulnerable. The ring
## is visible for the whole dodge + tail window, so the player can read exactly
## how long the i-frames last (even after the dash transparency ends).
func _update_iframe_shield() -> void:
	if _iframe_shield == null:
		return
	var active: bool = _invulnerable_time_left > 0.0 and not _is_dead
	_iframe_shield.visible = active
	if not active:
		return
	var blink_on: bool = int(_invulnerable_time_left / IFRAME_BLINK_INTERVAL) % 2 == 0
	_iframe_shield.modulate.a = 0.95 if blink_on else 0.35
	_iframe_shield.scale = Vector2.ONE * (1.06 if blink_on else 0.98)


# --- Part 9: screen shake ------------------------------------------------------

## Requests a camera shake of `strength` px (clamped to [member max_shake_strength])
## lasting `duration` seconds. Ignored when the "screen_shake" setting is off.
## A stronger request replaces a weaker one; a weaker one never cuts a stronger
## shake short.
func add_screen_shake(strength: float, duration: float = 0.25) -> void:
	if strength <= 0.0 or duration <= 0.0 or not is_screen_shake_enabled():
		return
	var clamped: float = minf(strength, max_shake_strength)
	if clamped <= 0.0:
		return
	if _shake_time_left > 0.0 and clamped * duration < _shake_strength * _shake_time_left:
		return
	_shake_strength = clamped
	_shake_duration = duration
	_shake_time_left = duration


## True while the camera shake is running.
func is_shaking() -> bool:
	return _shake_time_left > 0.0


## Current shake amplitude in px (0 when idle or disabled).
func get_screen_shake_strength() -> float:
	if not is_screen_shake_enabled():
		return 0.0
	return _shake_strength if _shake_time_left > 0.0 else 0.0


## True when SaveManager.settings["screen_shake"] allows camera shake (default
## true; also true when SaveManager is absent in isolated test rooms).
func is_screen_shake_enabled() -> bool:
	var save_manager: Node = get_node_or_null("/root/SaveManager")
	if save_manager != null:
		var current = save_manager.get("settings")
		if typeof(current) == TYPE_DICTIONARY:
			return bool((current as Dictionary).get("screen_shake", true))
	return true


## Advances the shake and writes the decaying offset to the child camera. The
## offset is guaranteed to be exactly zero when the shake ends.
func _update_screen_shake(delta: float) -> void:
	if _camera == null:
		return
	if _shake_time_left <= 0.0:
		if _camera.offset != Vector2.ZERO:
			_camera.offset = Vector2.ZERO
		return
	if not is_screen_shake_enabled():
		_stop_screen_shake()
		return
	_shake_clock += delta
	_shake_time_left = maxf(_shake_time_left - delta, 0.0)
	var remaining: float = clampf(_shake_time_left / maxf(_shake_duration, 0.001), 0.0, 1.0)
	# Quadratic decay: strong first frames, quick settle, no lingering wobble.
	var envelope: float = remaining * remaining
	var t: float = _shake_clock
	# Two detuned sines per axis give an irregular shiver without any random
	# state, so the shake is deterministic and frame-rate independent.
	var x: float = (sin(t * 94.0) + 0.5 * sin(t * 41.0 + 1.3)) / 1.5
	var y: float = (cos(t * 73.0) + 0.5 * cos(t * 33.0 + 0.7)) / 1.5
	_camera.offset = Vector2(x, y) * _shake_strength * envelope
	if _shake_time_left <= 0.0:
		_stop_screen_shake()


## Cancels the shake immediately and recentres the camera.
func _stop_screen_shake() -> void:
	_shake_time_left = 0.0
	_shake_duration = 0.0
	_shake_strength = 0.0
	_shake_clock = 0.0
	if _camera != null:
		_camera.offset = Vector2.ZERO


# --- Movement helpers -------------------------------------------------------

func _read_direction() -> Vector2:
	var input_vector: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if input_vector == Vector2.ZERO:
		return Vector2.ZERO
	# Explicit normalization guarantees the same speed on all eight directions.
	return input_vector.normalized()


func _face_mouse() -> void:
	var mouse_position: Vector2 = get_global_mouse_position()
	# At zero distance the angle is undefined, so keep the previous facing.
	if not global_position.is_equal_approx(mouse_position):
		look_at(mouse_position)


func _set_state(next_state: State) -> void:
	if state == next_state:
		return
	state = next_state
	state_changed.emit(state)
