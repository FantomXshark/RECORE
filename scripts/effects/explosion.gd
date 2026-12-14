class_name ExplosionVfx
extends Node2D
## RE:CORE / Part 6: expanding explosion / impact burst.
##
## One short-lived procedural effect drawn at its own origin: used for the
## Guardian slam, the boss area attack, boss dash impacts and projectile
## impacts (small radius). Unshaded so it stays bright in dark rooms.
## Instantiate -> setup(radius, duration, color, accent) -> add_child ->
## set global_position. Frees itself after `duration` seconds.

signal finished

## Radius of the burst (px).
var radius: float = 100.0
## Lifetime (s).
var duration: float = 0.45
## Main burst colour.
var color: Color = Color("b06cff")
## Hot accent colour.
var accent: Color = Color("fff0c2")
## Number of radial shards.
var shard_count: int = 12

var _elapsed: float = 0.0
var _finished_emitted: bool = false


## Configures the burst. Call before (or right after) adding the node.
func setup(p_radius: float, p_duration: float, p_color: Color = Color("b06cff"), p_accent: Color = Color("fff0c2"), p_shard_count: int = 12) -> void:
	radius = maxf(p_radius, 6.0)
	duration = maxf(p_duration, 0.05)
	color = p_color
	accent = p_accent
	shard_count = clampi(p_shard_count, 0, 32)
	queue_redraw()


func _ready() -> void:
	z_index = 6
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= duration:
		if not _finished_emitted:
			_finished_emitted = true
			finished.emit()
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t: float = clampf(_elapsed / maxf(duration, 0.001), 0.0, 1.0)
	var fade: float = 1.0 - t
	# Fast start, slow finish: the ring bursts out and settles while fading.
	var burst: float = 1.0 - (1.0 - t) * (1.0 - t)
	var ring_radius: float = radius * lerpf(0.2, 1.0, burst)

	# 1. Translucent body and hot centre flash.
	draw_circle(Vector2.ZERO, ring_radius, _alpha(color, 0.22 * fade), true, -1.0, true)
	draw_circle(Vector2.ZERO, ring_radius * 0.55, _alpha(accent, 0.30 * fade * fade + 0.08 * fade), true, -1.0, true)
	if t < 0.35:
		var core: float = 1.0 - t / 0.35
		draw_circle(Vector2.ZERO, radius * 0.32 * core, Color(1.0, 1.0, 1.0, 0.55 * core), true, -1.0, true)

	# 2. Shock rings.
	draw_arc(Vector2.ZERO, ring_radius, 0.0, TAU, 64, _alpha(color, 0.95 * fade), lerpf(8.0, 1.5, t), true)
	draw_arc(Vector2.ZERO, ring_radius * 0.72, 0.0, TAU, 48, _alpha(accent, 0.55 * fade), 2.0, true)

	# 3. Radial shards flying outwards.
	for index in range(shard_count):
		var angle: float = TAU * float(index) / float(shard_count) + 0.2
		var direction := Vector2(cos(angle), sin(angle))
		var long_shard: bool = index % 2 == 0
		var inner: float = ring_radius * 0.52
		var outer: float = ring_radius * (1.10 if long_shard else 1.03) + radius * 0.12 * t
		draw_line(direction * inner, direction * outer, _alpha(accent, 0.85 * fade), lerpf(4.5, 1.5, t), true)


func _alpha(c: Color, alpha_multiplier: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * alpha_multiplier, 0.0, 1.0))
