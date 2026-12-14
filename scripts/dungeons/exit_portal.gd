class_name ExitPortal
extends Node2D
## RE:CORE / Part 5: visual marker of the dungeon exit point (boss room).
##
## Purely decorative: the actual trigger is checked by the PlayerController
## through DungeonManager.is_player_at_exit(global_position) (distance to this
## node's position <= radius). The portal pulses gently so the player can tell
## it apart from the floor.

@export var radius: float = 56.0
@export var accent_color: Color = Color(1.0, 0.784314, 0.341176, 1.0)
@export var core_color: Color = Color(1.0, 0.36, 0.36, 1.0)

var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	# Soft outer glow.
	draw_circle(Vector2.ZERO, radius, Color(core_color.r, core_color.g, core_color.b, 0.10 + 0.08 * pulse), true, -1.0, true)
	# Dark well.
	draw_circle(Vector2.ZERO, radius * 0.78, Color(0.035, 0.05, 0.09, 0.85), true, -1.0, true)
	# Outer ring.
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(accent_color.r, accent_color.g, accent_color.b, 0.9), 4.0, true)
	# Two counter-rotating arcs inside the well.
	var spin: float = _time * 0.9
	draw_arc(Vector2.ZERO, radius * 0.56, spin, spin + TAU * 0.62, 28, Color(accent_color.r, accent_color.g, accent_color.b, 0.8), 3.0, true)
	draw_arc(Vector2.ZERO, radius * 0.56, spin + PI, spin + PI + TAU * 0.62, 28, Color(core_color.r, core_color.g, core_color.b, 0.8), 3.0, true)
	# Pulsing core diamond.
	var d: float = radius * (0.24 + 0.05 * pulse)
	var diamond := PackedVector2Array([
		Vector2(0.0, -d), Vector2(d, 0.0), Vector2(0.0, d), Vector2(-d, 0.0),
	])
	draw_colored_polygon(diamond, Color(1.0, 0.93, 0.78, 0.95))
	draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]),
			Color(accent_color.r, accent_color.g, accent_color.b, 0.9), 2.0, true)
	# Four cardinal ticks.
	for index in range(4):
		var direction: Vector2 = Vector2.RIGHT.rotated(float(index) * PI * 0.5)
		draw_line(direction * radius * 0.82, direction * radius * 0.97,
				Color(accent_color.r, accent_color.g, accent_color.b, 0.55), 3.0, true)
