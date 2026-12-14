class_name DangerZone
extends Node2D
## RE:CORE / Part 6: telegraphed area-of-danger marker (red zone).
##
## Purely visual: the enemy that owns the attack keeps the damage logic and
## the timing, this node only tells the player "something lands here in
## `duration` seconds". It draws a translucent disc with a bright ring and a
## filling inner ring that reaches the edge exactly at detonation. After
## `duration` it emits [signal detonated] once and keeps a short flash before
## freeing itself. Unshaded, drawn above the floor and below enemies.
##
## Usage: instantiate -> setup(radius, duration, color, accent) -> add_child ->
## set global_position. The node frees itself after `duration + 0.12` s.

## Emitted once when the wind-up time elapses (visual cue only).
signal detonated

## Extra time the detonation flash lingers before queue_free() (s).
const FLASH_TIME: float = 0.12

## Radius of the danger circle (px).
var radius: float = 80.0
## Wind-up time until detonation (s).
var duration: float = 0.8
## Main colour (red by default).
var color: Color = Color("ff3b4e")
## Accent colour for the inner ring, ticks and flash.
var accent: Color = Color("ffd0d6")

var _elapsed: float = 0.0
var _detonated: bool = false


## Configures the zone. Call before adding the node to the tree.
func setup(p_radius: float, p_duration: float, p_color: Color = Color("ff3b4e"), p_accent: Color = Color("ffd0d6")) -> void:
	radius = maxf(p_radius, 8.0)
	duration = maxf(p_duration, 0.05)
	color = p_color
	accent = p_accent


func _ready() -> void:
	z_index = 2
	# Energy / danger markers must stay readable in unlit parts of the dungeon.
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if not _detonated and _elapsed >= duration:
		_detonated = true
		detonated.emit()
	if _elapsed >= duration + FLASH_TIME:
		queue_free()
		return
	queue_redraw()


## True once the wind-up has finished.
func is_detonated() -> bool:
	return _detonated


## Current wind-up progress (0..1).
func get_progress() -> float:
	return clampf(_elapsed / maxf(duration, 0.001), 0.0, 1.0)


func _draw() -> void:
	if _elapsed > duration:
		_draw_flash()
		return

	var t: float = clampf(_elapsed / maxf(duration, 0.001), 0.0, 1.0)
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 14.0)

	# 1. Base danger field and the growing "time left" disc.
	draw_circle(Vector2.ZERO, radius, _alpha(color, 0.10 + 0.04 * pulse), true, -1.0, true)
	draw_circle(Vector2.ZERO, radius * t, _alpha(color, 0.28), true, -1.0, true)

	# 2. Outer border and the filling ring (meets the border at t = 1).
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 72, _alpha(color, 0.95), 3.0, true)
	draw_arc(Vector2.ZERO, radius * t, 0.0, TAU, 56, _alpha(accent, 0.9), 2.5, true)

	# 3. Rotating hazard ticks just inside the border.
	for index in range(8):
		var start: float = TAU * float(index) / 8.0 + _elapsed * 1.5
		draw_arc(Vector2.ZERO, radius * 0.82, start, start + 0.22, 4, _alpha(accent, 0.72), 3.0, true)

	# 4. Centre cross.
	draw_line(Vector2(-9.0, 0.0), Vector2(9.0, 0.0), _alpha(accent, 0.7), 2.0, true)
	draw_line(Vector2(0.0, -9.0), Vector2(0.0, 9.0), _alpha(accent, 0.7), 2.0, true)


func _draw_flash() -> void:
	var fade: float = 1.0 - clampf((_elapsed - duration) / FLASH_TIME, 0.0, 1.0)
	draw_circle(Vector2.ZERO, radius, _alpha(color, 0.38 * fade), true, -1.0, true)
	draw_arc(Vector2.ZERO, radius * (1.0 + 0.08 * (1.0 - fade)), 0.0, TAU, 72, _alpha(accent, 0.95 * fade), 4.0, true)


func _alpha(c: Color, alpha_multiplier: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * alpha_multiplier, 0.0, 1.0))
