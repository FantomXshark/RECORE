extends Node2D
## Short-lived white hit spark for RE:CORE FOUNDATION / Part 2.
##
## Purely procedural (no textures, no GPU particles) so it renders identically
## in GL Compatibility and headless tests. A white ring expands and fades while
## six short rays fly outwards; the node deletes itself after HIT_SPARK_DURATION.

const Combat := preload("res://resources/combat/combat_constants.gd")

const RAY_COUNT: int = 6
const RING_START_RADIUS: float = 5.0
const RING_END_RADIUS: float = 26.0
const CORE_COLOR: Color = Color(1.0, 0.94, 0.78, 1.0)
const RAY_COLOR: Color = Color(1.0, 0.86, 0.6, 1.0)

var _age: float = 0.0
var _duration: float = Combat.HIT_SPARK_DURATION


func _ready() -> void:
	queue_redraw()


func _process(delta: float) -> void:
	_age += delta
	if _age >= _duration:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var progress: float = clampf(_age / _duration, 0.0, 1.0)
	# Fast start, slow finish: the spark bursts out and settles while fading.
	var burst: float = 1.0 - (1.0 - progress) * (1.0 - progress)
	var fade: float = 1.0 - progress

	# 1. Expanding white ring.
	var ring_radius: float = lerpf(RING_START_RADIUS, RING_END_RADIUS, burst)
	draw_arc(
		Vector2.ZERO, ring_radius, 0.0, TAU, 28,
		Color(1.0, 1.0, 1.0, fade * 0.95), lerpf(4.0, 1.0, progress), true
	)

	# 2. Hot centre that shrinks and disappears.
	draw_circle(
		Vector2.ZERO, lerpf(7.0, 1.0, burst),
		Color(CORE_COLOR.r, CORE_COLOR.g, CORE_COLOR.b, fade * 0.9), true, -1.0, true
	)

	# 3. Radial flashes.
	var ray_inner: float = lerpf(3.0, 12.0, burst)
	var ray_outer: float = lerpf(10.0, 34.0, burst)
	var ray_color: Color = Color(RAY_COLOR.r, RAY_COLOR.g, RAY_COLOR.b, fade)
	for index in range(RAY_COUNT):
		var angle: float = TAU * float(index) / float(RAY_COUNT) + 0.35
		var direction: Vector2 = Vector2(cos(angle), sin(angle))
		draw_line(
			direction * ray_inner, direction * ray_outer,
			ray_color, lerpf(3.0, 1.0, progress), true
		)
