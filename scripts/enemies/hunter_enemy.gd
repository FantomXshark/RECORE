class_name HunterEnemy
extends BaseEnemy
## RE:CORE / Part 6: "Охотник" (Hunter).
##
## Ranged skirmisher: 50 HP, 120 px/s. Keeps a distance band of 200-300 px:
##   - closer than MIN_RANGE  -> backs away from the player;
##   - farther than MAX_RANGE -> walks toward the player;
##   - inside the band        -> strafes around the player (direction flips
##                               periodically or when it bumps into a wall).
## When the cooldown is ready and the player is inside FIRE_RANGE (but not
## hugging the Hunter closer than MIN_FIRE_DISTANCE = 150 px) it enters ATTACK,
## aims for telegraph_time = 0.24 s and fires one energy projectile toward the
## player's current position. Projectiles (scenes/effects/projectile.tscn) fly straight
## at 250 px/s, deal 8 damage and vanish on walls or on the player.

const PROJECTILE_SCENE: PackedScene = preload("res://scenes/effects/projectile.tscn")

## Preferred distance band (px).
const MIN_RANGE: float = 200.0
const MAX_RANGE: float = 300.0
## The Hunter may open fire while the player is within this distance (px).
const FIRE_RANGE: float = 320.0
## It keeps retreating (without shooting) while the player is hugging it closer
## than this (px); 150 px is half of MIN_RANGE, so the Hunter first regains
## distance before it starts aiming.
const MIN_FIRE_DISTANCE: float = 150.0
## Projectile tuning.
const PROJECTILE_SPEED: float = 250.0
const PROJECTILE_RADIUS: float = 8.0
const PROJECTILE_COLOR: Color = Color("ff5c9a")
const PROJECTILE_ACCENT: Color = Color("ffe0ee")
## Spawn distance of the projectile in front of the Hunter (px).
const MUZZLE_OFFSET: float = 28.0
## How often the strafe direction flips while nothing blocks the Hunter (s).
const STRAFE_FLIP_INTERVAL: float = 1.6

## Total projectiles fired (useful for debugging and tests).
var projectiles_fired: int = 0
## True while aiming in ATTACK.
var is_aiming: bool = false

var _aim_timer: float = 0.0
var _strafe_sign: float = 1.0
var _strafe_timer: float = STRAFE_FLIP_INTERVAL


func _ready() -> void:
	super._ready()
	_strafe_sign = 1.0 if randi_range(0, 1) == 0 else -1.0


func _on_state_entered(new_state: State) -> void:
	if new_state == State.ATTACK:
		is_aiming = true
		_aim_timer = maxf(telegraph_time, 0.05)
		velocity = Vector2.ZERO
	else:
		is_aiming = false


## Kiting movement: retreat / approach / strafe, then start aiming when the
## cooldown is ready and the player is in the firing window.
func _tick_chase() -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()
	var toward: Vector2 = _last_facing
	if distance > 0.001:
		toward = to_player / distance
	_face(toward)
	var perpendicular := Vector2(-toward.y, toward.x) * _strafe_sign

	var move_direction: Vector2 = Vector2.ZERO
	if distance < MIN_RANGE:
		# Too close: back away, drifting sideways a little so corners are not a trap.
		move_direction = (-toward + perpendicular * 0.35).normalized()
	elif distance > MAX_RANGE:
		move_direction = toward
	else:
		# Inside the band: strafe around the player.
		move_direction = perpendicular
		_strafe_timer -= get_physics_process_delta_time()
		if _strafe_timer <= 0.0:
			_strafe_timer = STRAFE_FLIP_INTERVAL
			_strafe_sign = -_strafe_sign

	velocity = move_direction * get_effective_move_speed()
	move_and_slide()
	if is_on_wall():
		# Bumped into a wall / corner: turn around and strafe the other way.
		_strafe_sign = -_strafe_sign
		_strafe_timer = STRAFE_FLIP_INTERVAL

	if distance <= FIRE_RANGE and distance >= MIN_FIRE_DISTANCE and _attack_timer <= 0.0:
		_set_state(State.ATTACK)


## Aim, then fire a single projectile and return to the chase.
func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	velocity = Vector2.ZERO
	var to_player: Vector2 = _player.global_position - global_position
	if to_player.length_squared() > 0.001:
		_face(to_player.normalized())

	if not is_aiming:
		_set_state(State.CHASE)
		return

	_aim_timer = _tick_timer(_aim_timer, delta)
	if _aim_timer <= 0.0:
		_fire_projectile()
		is_aiming = false
		_set_state(State.CHASE)


func _fire_projectile() -> void:
	if not _has_live_target():
		return
	var direction: Vector2 = _player.global_position - global_position
	if direction.length_squared() < 0.0001:
		direction = _last_facing
	direction = direction.normalized()

	attack_count += 1
	projectiles_fired += 1
	# Cooldown until the next shot (ATTACK is left right after firing, so the
	# timer set here is what keeps the Hunter from firing every frame).
	_attack_timer = attack_interval
	_pulse_attack()

	var host: Node = get_parent()
	if host == null:
		return
	var projectile := PROJECTILE_SCENE.instantiate() as Node2D
	if projectile == null:
		return
	# setup() must run before add_child(): it positions the projectile and
	# configures its shape and colours for the first physics tick.
	projectile.call("setup", direction, PROJECTILE_SPEED, attack_damage, PROJECTILE_RADIUS,
			PROJECTILE_COLOR, PROJECTILE_ACCENT, global_position)
	host.add_child(projectile)
	projectile.global_position = global_position + direction * MUZZLE_OFFSET
	print("[ENEMY] Охотник: энергетический снаряд (урон %d, скорость %d px/s)." % [attack_damage, int(PROJECTILE_SPEED)])
