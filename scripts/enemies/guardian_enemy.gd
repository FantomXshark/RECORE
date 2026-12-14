class_name GuardianEnemy
extends BaseEnemy
## RE:CORE / Part 6: "Страж" (Guardian).
##
## Slow, heavy bruiser: 80 HP, 80 px/s, 30% armor (every incoming hit is
## multiplied by 0.7 via EnemyData.armor), 18 damage per slam, heavy knockback
## resistance.
## Attack: when the player is within attack_range the Guardian roots itself
## and telegraphs a ground slam for EnemyData.telegraph_time = 0.8 s: a red
## danger zone (scenes/effects/danger_zone.tscn) with radius
## attack_range + SLAM_RADIUS_BONUS is shown at its feet. When the wind-up
## ends everything inside the zone takes damage; the Guardian then recovers
## for RECOVERY_TIME seconds. Being staggered (HURT) cancels the pending slam.

const DANGER_ZONE_SCENE: PackedScene = preload("res://scenes/effects/danger_zone.tscn")
const EXPLOSION_SCENE: PackedScene = preload("res://scenes/effects/explosion.tscn")

## The danger zone extends this far beyond the trigger range (px).
const SLAM_RADIUS_BONUS: float = 24.0
## Extra forgiveness when checking whether the player is inside the zone (px).
const SLAM_HIT_LEASH: float = 6.0
## Time the Guardian is rooted after the slam lands (s).
const RECOVERY_TIME: float = 0.4
## Telegraph colours (red danger zone with pale red accent).
const ZONE_COLOR: Color = Color("ff3b4e")
const ZONE_ACCENT: Color = Color("ffd0d6")
## Explosion colours (hot red-orange slam burst).
const EXPLOSION_COLOR: Color = Color("ff5a3c")
const EXPLOSION_ACCENT: Color = Color("ffe2b8")

enum SlamStage { WINDUP, RECOVER }

## Radius of the slam danger zone (px). Set in _ready from attack_range.
var slam_radius: float = 102.0
## Current stage while in ATTACK.
var slam_stage: SlamStage = SlamStage.WINDUP

var _stage_timer: float = 0.0
var _telegraph: Node2D = null
var _slam_center: Vector2 = Vector2.ZERO


func _ready() -> void:
	super._ready()
	slam_radius = attack_range + SLAM_RADIUS_BONUS


## True while a telegraphed slam is winding up.
func is_telegraphing() -> bool:
	return state == State.ATTACK and slam_stage == SlamStage.WINDUP \
			and _telegraph != null and is_instance_valid(_telegraph)


func _on_state_entered(new_state: State) -> void:
	if new_state == State.ATTACK:
		_begin_windup()
	else:
		_cancel_telegraph()


func _on_state_exited(previous_state: State) -> void:
	if previous_state == State.ATTACK:
		_cancel_telegraph()


func _on_death_started() -> void:
	_cancel_telegraph()


## Guardian's ATTACK timeline:
##   WINDUP  - rooted, red danger zone counts down; the player may walk out.
##   RECOVER - short pause after the slam; then another wind-up if the player
##             is still in reach and the cooldown has expired, else CHASE.
func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	velocity = Vector2.ZERO
	var to_player: Vector2 = _player.global_position - global_position

	if slam_stage == SlamStage.WINDUP:
		if to_player.length_squared() > 0.001:
			_face(to_player.normalized())
		_stage_timer = _tick_timer(_stage_timer, delta)
		if _stage_timer <= 0.0:
			_detonate_slam()
		return

	# RECOVER
	_stage_timer = _tick_timer(_stage_timer, delta)
	if _stage_timer <= 0.0:
		if to_player.length() <= attack_range + ATTACK_LEASH and _attack_timer <= 0.0:
			_begin_windup()
		else:
			_set_state(State.CHASE)


func _begin_windup() -> void:
	slam_stage = SlamStage.WINDUP
	_stage_timer = maxf(telegraph_time, 0.05)
	_slam_center = global_position
	attack_count += 1
	_pulse_attack()
	_cancel_telegraph()
	print("[ENEMY] Страж: замах %0.2f с — красная зона опасности (радиус %d px)." % [_stage_timer, int(round(slam_radius))])
	var host: Node = get_parent()
	if host == null:
		return
	var zone := DANGER_ZONE_SCENE.instantiate() as Node2D
	if zone == null:
		return
	# Configure before entering the tree so the first drawn frame is correct.
	zone.call("setup", slam_radius, _stage_timer, ZONE_COLOR, ZONE_ACCENT)
	host.add_child(zone)
	zone.global_position = _slam_center
	_telegraph = zone


func _detonate_slam() -> void:
	_telegraph = null
	_pulse_attack()
	var player_hit: bool = false
	if _has_live_target() and _player.global_position.distance_to(_slam_center) <= slam_radius + SLAM_HIT_LEASH:
		player_hit = _player.take_damage(attack_damage, _slam_center)
	_spawn_slam_explosion()
	_attack_timer = attack_interval
	slam_stage = SlamStage.RECOVER
	_stage_timer = RECOVERY_TIME
	if player_hit:
		print("[ENEMY] Страж: удар по площади попал (урон %d)." % attack_damage)


func _spawn_slam_explosion() -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var boom := EXPLOSION_SCENE.instantiate() as Node2D
	if boom == null:
		return
	host.add_child(boom)
	boom.global_position = _slam_center
	boom.call("setup", slam_radius, 0.45, EXPLOSION_COLOR, EXPLOSION_ACCENT)


func _cancel_telegraph() -> void:
	if _telegraph != null and is_instance_valid(_telegraph):
		_telegraph.queue_free()
	_telegraph = null
