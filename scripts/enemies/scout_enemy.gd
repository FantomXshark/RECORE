class_name ScoutEnemy
extends BaseEnemy
## RE:CORE / Part 6: "Разведчик" (Scout).
##
## Fast, fragile melee skirmisher: 30 HP, 180 px/s, 4 damage per hit.
## Attack: a series of COMBO_HITS = 3 quick strikes (one every
## COMBO_STEP_INTERVAL seconds) followed by a short cooldown
## (EnemyData.attack_interval = 1.25 s) during which it keeps its distance at
## the edge of its attack range instead of attacking. Stepping away from a
## series (further than attack_range + COMBO_LEASH) cancels the remaining hits
## and starts the cooldown. Every hit is a separate take_damage call, so each
## one can be dodged with i-frames.

## Number of hits in one series.
const COMBO_HITS: int = 3
## Pause between two hits of the same series (s).
const COMBO_STEP_INTERVAL: float = 0.24
## Extra distance (px) the player may open before the series is cancelled.
const COMBO_LEASH: float = 46.0
## Cooldown applied when the player escapes in the middle of a series (s).
const ESCAPE_COOLDOWN: float = 0.35

## Total strikes performed (including those that missed because the player
## dodged). Reset on death.
var combo_hits_landed: int = 0
## True while a series is being executed.
var combo_in_progress: bool = false

var _combo_hit_index: int = 0
var _combo_timer: float = 0.0


func _on_state_entered(new_state: State) -> void:
	if new_state == State.ATTACK:
		_start_combo()
	else:
		combo_in_progress = false


func _on_state_exited(previous_state: State) -> void:
	if previous_state == State.ATTACK:
		combo_in_progress = false


func _start_combo() -> void:
	combo_in_progress = true
	_combo_hit_index = 0
	_combo_timer = maxf(telegraph_time, 0.01)
	print("[ENEMY] Разведчик: серия из %d быстрых ударов." % COMBO_HITS)


## Series timeline. The Scout is rooted for the whole series and keeps facing
## the player; each strike is an independent hit check.
func _tick_attack(delta: float) -> void:
	if not _player_in_detection or not _has_live_target():
		_set_state(State.IDLE)
		return

	var to_player: Vector2 = _player.global_position - global_position
	var distance: float = to_player.length()

	if not combo_in_progress:
		_set_state(State.CHASE)
		return
	if distance > attack_range + COMBO_LEASH:
		# Escaped the series: drop the remaining strikes and cool down a bit.
		_attack_timer = maxf(_attack_timer, ESCAPE_COOLDOWN)
		combo_in_progress = false
		_set_state(State.CHASE)
		return

	velocity = Vector2.ZERO
	if distance > 0.001:
		_face(to_player / distance)

	_combo_timer = _tick_timer(_combo_timer, delta)
	if _combo_timer <= 0.0:
		_strike()


## One quick strike of the series.
func _strike() -> void:
	attack_count += 1
	combo_hits_landed += 1
	_pulse_attack()
	if _has_live_target() and global_position.distance_to(_player.global_position) <= attack_range + ATTACK_LEASH:
		# The player validates i-frames itself and returns false while dodging.
		_player.take_damage(attack_damage, global_position)

	_combo_hit_index += 1
	if _combo_hit_index >= COMBO_HITS:
		# Series finished: the cooldown blocks the next series.
		combo_in_progress = false
		_attack_timer = attack_interval
		_set_state(State.CHASE)
	else:
		_combo_timer = COMBO_STEP_INTERVAL


func _on_death_started() -> void:
	combo_in_progress = false
