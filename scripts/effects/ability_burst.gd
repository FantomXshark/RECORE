extends Node2D
## Procedural area VFX for RE:CORE core abilities (Part 3).
##
## One node draws one short-lived effect around its own origin; the player
## spawns it in the room (not as a child) at the cast position. Purely
## procedural, so it renders identically in GL Compatibility and headless runs.
## The node frees itself after `duration` seconds.
##
## Kinds:
##   &"wave"        - expanding damage ring (Импульс)
##   &"distortion"  - pulsing slow field with rotating arcs (Искажение)
##   &"overload"    - small inward charge rings (Перегрузка)
##   &"time_rift"   - damage ring + violet slow field + rotating spokes (Временной разлом)
##   &"explosive"   - bright expanding ring with radial spikes (Взрывной импульс)

var kind: StringName = &"wave"
var radius: float = 150.0
var duration: float = 0.45
var color: Color = Color(0.3, 0.84, 0.91, 1.0)
var accent: Color = Color(0.85, 0.97, 1.0, 1.0)

var _elapsed: float = 0.0


func _ready() -> void:
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= duration:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t: float = clampf(_elapsed / maxf(duration, 0.001), 0.0, 1.0)
	# Fast start, slow finish: the ring bursts out and settles while fading.
	var out: float = 1.0 - (1.0 - t) * (1.0 - t)
	var fade: float = 1.0 - t
	var ring_radius: float = radius * lerpf(0.15, 1.0, out)
	match kind:
		&"distortion":
			_draw_distortion(fade)
		&"overload":
			_draw_overload(ring_radius, fade, out)
		&"time_rift":
			_draw_time_rift(ring_radius, fade, out)
		&"explosive":
			_draw_explosive(ring_radius, fade, t)
		_:
			_draw_wave(ring_radius, fade, t)


# --- Individual looks -------------------------------------------------------

func _draw_wave(ring_radius: float, fade: float, t: float) -> void:
	draw_circle(Vector2.ZERO, ring_radius, _a(color, 0.10 * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 64, _a(color, 0.95 * fade), lerpf(6.0, 1.5, t), true)
	draw_arc(Vector2.ZERO, ring_radius * 0.8, 0.0, TAU, 48, _a(accent, 0.45 * fade), 2.0, true)


func _draw_distortion(fade: float) -> void:
	# The slow field keeps its full radius from the first frame: the tint
	# itself is the gameplay tell (enemies inside it are slowed).
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 12.0)
	draw_circle(Vector2.ZERO, radius, _a(color, (0.08 + 0.05 * pulse) * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 72, _a(color, 0.8 * fade), 3.0, true)
	draw_arc(Vector2.ZERO, radius * 0.72, 0.0, TAU, 48, _a(color, 0.35 * fade), 2.0, true)
	# Four broken rotating arcs, like clockwork.
	for index in range(4):
		var start: float = TAU * float(index) / 4.0 + _elapsed * 2.2
		draw_arc(Vector2.ZERO, radius * 0.86, start, start + 0.85, 12, _a(accent, 0.7 * fade), 3.0, true)
	# Slow inner swirl.
	for index in range(3):
		var start: float = -TAU * float(index) / 3.0 - _elapsed * 3.4
		draw_arc(Vector2.ZERO, radius * 0.38, start, start + 1.25, 10, _a(color, 0.55 * fade), 2.0, true)


func _draw_overload(ring_radius: float, fade: float, out: float) -> void:
	# Charge gathers inward: a wide ring collapses onto the player's core.
	var closing: float = radius * lerpf(1.8, 0.55, out)
	draw_arc(Vector2.ZERO, closing, 0.0, TAU, 40, _a(color, 0.85 * fade), 3.0, true)
	draw_arc(Vector2.ZERO, ring_radius * 0.5, 0.0, TAU, 24, _a(accent, 0.7 * fade), 4.0, true)
	draw_circle(Vector2.ZERO, 10.0 * (1.0 - out) + 3.0, _a(accent, 0.65 * fade), true, -1.0, true)


func _draw_time_rift(ring_radius: float, fade: float, out: float) -> void:
	# 1. Violet time field (the slow zone), pulsing softly.
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 14.0)
	draw_circle(Vector2.ZERO, radius, _a(accent, (0.07 + 0.04 * pulse) * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 72, _a(accent, 0.8 * fade), 3.0, true)
	# 2. Cyan damage ring bursting outwards.
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 64, _a(color, 0.95 * fade), lerpf(6.0, 1.5, 1.0 - fade), true)
	draw_arc(Vector2.ZERO, ring_radius * 0.72, 0.0, TAU, 48, _a(color, 0.4 * fade), 2.0, true)
	# 3. Eight clock-hand spokes rotating slowly around the slow zone.
	for index in range(8):
		var angle: float = TAU * float(index) / 8.0 + _elapsed * 1.6
		var direction: Vector2 = Vector2(cos(angle), sin(angle))
		var long_tick: bool = index % 2 == 0
		var inner: float = radius * (0.78 if long_tick else 0.86)
		draw_line(direction * inner, direction * radius, _a(accent, 0.66 * fade), 2.5, true)
	draw_circle(Vector2.ZERO, 14.0 * (1.0 - out) + 2.0, _a(accent, 0.5 * fade), true, -1.0, true)


func _draw_explosive(ring_radius: float, fade: float, t: float) -> void:
	# Hot flash in the middle, then a thick shock ring with radial spikes.
	draw_circle(Vector2.ZERO, ring_radius * 0.82, _a(color, 0.16 * fade), true, -1.0, true)
	draw_circle(Vector2.ZERO, ring_radius, _a(accent, 0.18 * fade * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 64, _a(color, 1.0 * fade), lerpf(9.0, 2.0, t), true)
	draw_arc(Vector2.ZERO, ring_radius * 0.82, 0.0, TAU, 48, _a(accent, 0.6 * fade), 3.0, true)
	for index in range(12):
		var angle: float = TAU * float(index) / 12.0 + 0.26
		var direction: Vector2 = Vector2(cos(angle), sin(angle))
		var length_scale: float = 1.18 if index % 2 == 0 else 1.07
		draw_line(
			direction * ring_radius * 0.55, direction * ring_radius * length_scale,
			_a(accent, 0.85 * fade), lerpf(4.0, 1.5, t), true
		)


func _a(c: Color, alpha_multiplier: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * alpha_multiplier, 0.0, 1.0))
