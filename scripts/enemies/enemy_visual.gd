class_name EnemyVisual
extends Node2D
## RE:CORE / Part 6: procedural, texture-free visuals for every enemy type.
## Attached to the "Visual" child of each enemy scene; the parent rotates this
## node toward its facing direction, so every sprite is drawn with +X = forward.
##
## Kinds: "scout" (blue diamond dart), "guardian" (red square with a shield),
## "hunter" (violet hexagon with an energy barrel), "boss" (large glowing
## stone golem, colours change with the parent's `phase`).
##
## The visual also owns the tiny health bar above the enemy (except the boss,
## which uses the BossHealthBar UI) and reacts to BaseEnemy feedback calls:
## flash() on hits, attack_pulse() on strikes and play_death() for the fade.

@export var kind: String = "scout"

const HIT_FLASH_COLOR: Color = Color(1.0, 0.62, 0.55, 1.0)
const BAR_BG_COLOR: Color = Color(0.03, 0.05, 0.1, 0.9)
const BAR_BORDER_COLOR: Color = Color(0.02, 0.03, 0.06, 0.95)
const BAR_LOW_COLOR: Color = Color("ff5c6c")
const BAR_HIGH_COLOR: Color = Color("5fe3c0")

var _time: float = 0.0
var _flash_left: float = 0.0
var _flash_duration: float = 0.18
var _attack_left: float = 0.0
var _death_left: float = -1.0
var _death_total: float = 0.9


func _ready() -> void:
	if kind == "boss":
		# Bosses glow on their own: keep the sprite bright regardless of the
		# dungeon's ambient CanvasModulate.
		var shader_material := CanvasItemMaterial.new()
		shader_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		material = shader_material


# --- Feedback API (called by BaseEnemy) -------------------------------------

func flash(duration: float = 0.18) -> void:
	_flash_duration = maxf(duration, 0.01)
	_flash_left = _flash_duration


func attack_pulse() -> void:
	_attack_left = 0.16


func play_death(duration: float = 0.9) -> void:
	_death_total = maxf(duration, 0.1)
	_death_left = _death_total


func _process(delta: float) -> void:
	_time += delta
	if _flash_left > 0.0:
		_flash_left = maxf(_flash_left - delta, 0.0)
	if _attack_left > 0.0:
		_attack_left = maxf(_attack_left - delta, 0.0)
	if _death_left >= 0.0:
		_death_left = maxf(_death_left - delta, 0.0)

	# modulate: hit flash and death fade (self_modulate carries the slow tint).
	var tint: Color = Color.WHITE
	if _flash_left > 0.0:
		tint = Color.WHITE.lerp(HIT_FLASH_COLOR, _flash_left / _flash_duration)
	modulate = tint

	if _death_left >= 0.0:
		var t: float = 1.0 - _death_left / _death_total
		scale = Vector2.ONE * lerpf(1.0, 0.35, t)
		rotation += delta * 3.2
		modulate.a = clampf(1.0 - t * 0.9, 0.0, 1.0)
	elif _attack_left > 0.0:
		var k: float = _attack_left / 0.16
		scale = Vector2.ONE * (1.0 + 0.12 * k)
	else:
		scale = Vector2.ONE
	queue_redraw()


# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if _death_left >= 0.0 and _death_left <= 0.0:
		return
	match kind:
		"guardian":
			_draw_guardian()
		"hunter":
			_draw_hunter()
		"boss":
			_draw_boss()
		_:
			_draw_scout()
	_draw_health_bar()


# --- Scout: blue diamond dart ------------------------------------------------

func _draw_scout() -> void:
	var fin: float = sin(_time * 18.0) * 2.5
	# Soft engine glow behind the body.
	draw_circle(Vector2(-15.0, 0.0), 10.0, Color(0.3, 0.78, 1.0, 0.18))
	# Engine exhaust fins (animated flutter).
	_poly([Vector2(-8.0, -8.0), Vector2(-21.0, -12.0 - fin), Vector2(-13.0, -2.5)], Color("3c7be0"))
	_poly([Vector2(-8.0, 8.0), Vector2(-21.0, 12.0 + fin), Vector2(-13.0, 2.5)], Color("3c7be0"))
	# Dark outline kite, then the body kite.
	_poly(_kite_points(22.0, 15.0, 15.0), Color("0c1730"))
	_poly(_kite_points(18.0, 12.0, 12.0), Color("2f62c9"))
	# Two-tone faceting: lit top-left half, shaded bottom-right half.
	_poly([Vector2(18.0, 0.0), Vector2(0.0, -12.0), Vector2(-12.0, 0.0), Vector2(0.0, 0.0)], Color("7db4ff"))
	_poly([Vector2(18.0, 0.0), Vector2(0.0, 12.0), Vector2(-12.0, 0.0), Vector2(0.0, 0.0)], Color("1f3f8f"))
	# Glowing teal core and a tiny eye glint.
	_poly([Vector2(7.0, -4.5), Vector2(11.5, 0.0), Vector2(7.0, 4.5), Vector2(2.5, 0.0)], Color("8ff7ff"))
	_poly([Vector2(7.4, -2.0), Vector2(9.2, 0.0), Vector2(7.4, 2.0), Vector2(5.6, 0.0)], Color("ffffff"))
	draw_rect(Rect2(3.0, -8.0, 3.0, 2.0), Color(1.0, 1.0, 1.0, 0.7))


# --- Guardian: red square with a tower shield --------------------------------

func _draw_guardian() -> void:
	# Grounding shadow under the heavy body.
	draw_circle(Vector2(-2.0, 3.0), 31.0, Color(0.0, 0.0, 0.0, 0.22))
	# Outline octagon and body octagon.
	_poly(_bevel_square_points(30.0, 9.0), Color("2a0b12"))
	_poly(_bevel_square_points(25.0, 7.0), Color("b23a3a"))
	# Lit top/left bands and shaded bottom/right bands.
	draw_rect(Rect2(-19.0, -25.0, 38.0, 5.0), Color("e06a55"))
	draw_rect(Rect2(-25.0, -19.0, 5.0, 38.0), Color("cf5347"))
	draw_rect(Rect2(-19.0, 20.0, 38.0, 5.0), Color("7c222c"))
	draw_rect(Rect2(20.0, -19.0, 5.0, 38.0), Color("6a1b26"))
	# Plate seams.
	draw_line(Vector2(-11.0, -11.0), Vector2(-11.0, 11.0), Color("8c2830"), 2.0)
	draw_line(Vector2(3.0, -11.0), Vector2(3.0, 11.0), Color("8c2830"), 2.0)
	# Amber core eye.
	draw_circle(Vector2(-4.0, 0.0), 6.5, Color("2a0b12"))
	draw_circle(Vector2(-4.0, 0.0), 4.2, Color("ffb545"))
	draw_circle(Vector2(-5.0, -1.0), 1.7, Color("fff1c9"))
	# Tower shield held in front (+X).
	draw_rect(Rect2(16.0, -25.0, 15.0, 50.0), Color("2a0b12"))
	draw_rect(Rect2(18.0, -23.0, 11.0, 46.0), Color("c9a24a"))
	draw_rect(Rect2(20.0, -20.0, 8.0, 40.0), Color("8f9ab0"))
	draw_rect(Rect2(20.0, -20.0, 3.0, 40.0), Color("c7d0e2"))
	draw_line(Vector2(24.0, -6.0), Vector2(24.0, 6.0), Color("2a0b12"), 2.0)
	draw_line(Vector2(20.0, 0.0), Vector2(28.0, 0.0), Color("2a0b12"), 2.0)
	for rivet_y in [-17.0, 17.0]:
		draw_rect(Rect2(22.0, rivet_y - 1.0, 2.0, 2.0), Color("ffe6a8"))
	# Subtle telegraph glint on the shield rim.
	var glow: float = 0.35 + 0.25 * sin(_time * 3.0)
	draw_rect(Rect2(18.0, -23.0, 2.0, 46.0), Color(1.0, 0.85, 0.55, glow))


# --- Hunter: violet hexagon with an energy barrel -----------------------------

func _draw_hunter() -> void:
	var bob: float = sin(_time * 4.5) * 1.2
	var muzzle: float = 0.55 + 0.45 * sin(_time * 8.0)
	# Energy glow.
	draw_circle(Vector2(-2.0, bob), 24.0, Color(0.49, 0.36, 0.95, 0.14))
	# Back fins.
	_poly([Vector2(-11.0, -6.0 + bob), Vector2(-25.0, -13.0 + bob), Vector2(-17.0, 0.0 + bob)], Color("3d2a8a"))
	_poly([Vector2(-11.0, 6.0 + bob), Vector2(-25.0, 13.0 + bob), Vector2(-17.0, 0.0 + bob)], Color("3d2a8a"))
	# Barrel (+X).
	draw_rect(Rect2(8.0, -5.0, 27.0, 10.0), Color("141024"))
	draw_rect(Rect2(10.0, -3.5, 21.0, 7.0), Color("3a3654"))
	draw_rect(Rect2(10.0, -3.5, 21.0, 2.0), Color("6b6890"))
	draw_rect(Rect2(31.0, -4.5, 5.0, 9.0), Color("141024"))
	# Body: dark outline hexagon, violet body, lit arc.
	_poly(_ngon_points(Vector2(0.0, bob), 22.0, 6, 0.0), Color("140f2e"))
	_poly(_ngon_points(Vector2(0.0, bob), 18.0, 6, 0.0), Color("5a3fb8"))
	_poly([Vector2(-13.0, -8.0 + bob), Vector2(0.0, -18.0 + bob), Vector2(12.0, -10.0 + bob), Vector2(4.0, -4.0 + bob), Vector2(-7.0, -2.0 + bob)], Color("7c5fe0"))
	draw_arc(Vector2(0.0, bob), 13.0, PI * 1.05, PI * 1.62, 10, Color("b2a0ff"), 2.5, true)
	# Pink energy core and muzzle glow.
	draw_circle(Vector2(0.0, bob), 7.0, Color("2a1650"))
	draw_circle(Vector2(0.0, bob), 5.0, Color("ff6bb5"))
	draw_circle(Vector2(-1.5, bob - 1.5), 2.0, Color("ffe3f2"))
	draw_circle(Vector2(36.0, 0.0), 4.0, Color(1.0, 0.42, 0.72, 0.55 + 0.35 * muzzle))
	draw_circle(Vector2(36.0, 0.0), 1.8, Color(1.0, 0.9, 0.96, 0.95))


# --- Boss: Ruin Guardian -----------------------------------------------------

func _draw_boss() -> void:
	var owner_node: Node = get_parent()
	var phase: int = 1
	if owner_node != null and owner_node.get("phase") != null:
		phase = int(owner_node.get("phase"))
	var enraged: bool = phase >= 2

	var pulse: float = 0.5 + 0.5 * sin(_time * (6.0 if enraged else 2.8))
	var body_dark := Color("0e0a22")
	var body_main := Color("5a2d8a") if enraged else Color("3b2a6b")
	var body_lit := Color("a05fd8") if enraged else Color("7a5fd0")
	var body_lit2 := Color("c48cf0") if enraged else Color("9c86e6")
	var rune_color := Color("ff6f9c") if enraged else Color("52e0d2")
	var core_color := Color("ff5a8a") if enraged else Color("ffb545")
	var core_light := Color("ffe0ea") if enraged else Color("fff0c8")

	# 1. Glow layers.
	draw_circle(Vector2.ZERO, 66.0 + pulse * 5.0, Color(rune_color.r, rune_color.g, rune_color.b, 0.09 + 0.05 * pulse))
	draw_circle(Vector2.ZERO, 50.0, Color(rune_color.r, rune_color.g, rune_color.b, 0.08))

	# 2. Rotating rune ring.
	for index in range(4):
		var start: float = _time * (1.8 if enraged else 0.9) + TAU * float(index) / 4.0
		draw_arc(Vector2.ZERO, 59.0, start, start + 0.85, 12, Color(rune_color.r, rune_color.g, rune_color.b, 0.8), 3.0, true)
		var tick_angle: float = start + 0.42
		var tick_dir := Vector2(cos(tick_angle), sin(tick_angle))
		draw_line(tick_dir * 56.0, tick_dir * 64.0, Color(rune_color.r, rune_color.g, rune_color.b, 0.9), 4.0, true)

	# 3. Shoulder / arm blocks on both sides (outline + fill + highlight).
	for side in [-1.0, 1.0]:
		var arm_x: float = side * 40.0
		_poly([Vector2(arm_x - 12.0, -20.0), Vector2(arm_x + 12.0, -20.0), Vector2(arm_x + 12.0, 20.0), Vector2(arm_x - 12.0, 20.0)], body_dark)
		draw_rect(Rect2(arm_x - 9.0, -17.0, 18.0, 34.0), body_main)
		draw_rect(Rect2(arm_x - 9.0, -17.0, 18.0, 5.0), body_lit)
		draw_rect(Rect2(arm_x - 9.0, 12.0, 18.0, 5.0), body_dark.lightened(0.08))
		draw_rect(Rect2(arm_x - 5.0, -6.0, 10.0, 8.0), Color(rune_color.r, rune_color.g, rune_color.b, 0.75))

	# 4. Body: dark octagon outline + main octagon.
	_poly(_bevel_square_points(51.0, 16.0), body_dark)
	_poly(_bevel_square_points(45.0, 14.0), body_main)
	# Lit top facet, left facet and shaded lower facets.
	_poly([Vector2(-31.0, -31.0), Vector2(0.0, -45.0), Vector2(31.0, -31.0), Vector2(19.0, -22.0), Vector2(-19.0, -22.0)], body_lit)
	_poly([Vector2(-45.0, 0.0), Vector2(-31.0, -31.0), Vector2(-22.0, -19.0), Vector2(-31.0, 0.0)], body_lit2 if not enraged else body_lit)
	_poly([Vector2(31.0, 31.0), Vector2(0.0, 45.0), Vector2(-31.0, 31.0), Vector2(-19.0, 24.0), Vector2(19.0, 24.0)], body_dark.lightened(0.1))
	_poly([Vector2(45.0, 0.0), Vector2(31.0, -31.0), Vector2(22.0, -19.0), Vector2(31.0, 0.0)], body_lit2)

	# 5. Stone shards on the four diagonals (crown of ruins).
	for index in range(4):
		var angle: float = PI * 0.25 + float(index) * PI * 0.5
		var dir := Vector2(cos(angle), sin(angle))
		var side := Vector2(-dir.y, dir.x)
		_poly([dir * 36.0 - side * 9.0, dir * (60.0 + (6.0 if enraged else 0.0)), dir * 36.0 + side * 9.0], body_dark)
		_poly([dir * 38.0 - side * 5.0, dir * 56.0, dir * 38.0 + side * 5.0], body_lit)

	# 6. Inner ring and chest core.
	draw_arc(Vector2.ZERO, 30.0, 0.0, TAU, 32, Color(0.05, 0.04, 0.14, 0.9), 4.0, true)
	draw_circle(Vector2.ZERO, 17.0 + pulse * 2.0, Color(core_color.r, core_color.g, core_color.b, 0.24))
	_poly([Vector2(0.0, -14.0), Vector2(14.0, 0.0), Vector2(0.0, 14.0), Vector2(-14.0, 0.0)], core_color)
	_poly([Vector2(0.0, -7.0), Vector2(7.0, 0.0), Vector2(0.0, 7.0), Vector2(-7.0, 0.0)], core_light)

	# 7. Glowing cracks radiating from the core.
	for index in range(6):
		var crack_angle: float = float(index) * TAU / 6.0 + 0.3
		var crack_dir := Vector2(cos(crack_angle), sin(crack_angle))
		var crack_side := Vector2(-crack_dir.y, crack_dir.x)
		var crack_len: float = 30.0 + float(index % 2) * 7.0
		draw_line(crack_dir * 14.0, crack_dir * crack_len, Color(rune_color.r, rune_color.g, rune_color.b, 0.55 + 0.35 * pulse), 2.0, true)
		draw_line(crack_dir * (crack_len - 6.0), crack_dir * crack_len + crack_side * 5.0, Color(rune_color.r, rune_color.g, rune_color.b, 0.7), 2.0, true)

	# 8. Two glowing eyes facing +X.
	draw_rect(Rect2(26.0, -12.0, 9.0, 4.0), core_color)
	draw_rect(Rect2(26.0, 8.0, 9.0, 4.0), core_color)
	draw_rect(Rect2(31.0, -11.0, 3.0, 2.0), core_light)
	draw_rect(Rect2(31.0, 9.0, 3.0, 2.0), core_light)

	if enraged:
		# Phase 2: pulsing angry aura arcs.
		for index in range(3):
			var aura_start: float = -_time * 3.0 + TAU * float(index) / 3.0
			draw_arc(Vector2.ZERO, 70.0, aura_start, aura_start + 0.6, 10, Color(1.0, 0.35, 0.55, 0.45 + 0.25 * pulse), 4.0, true)


# --- Health bar --------------------------------------------------------------

func _draw_health_bar() -> void:
	if kind == "boss":
		return
	var owner_node: Node = get_parent()
	if owner_node == null:
		return
	var maximum: int = int(owner_node.get("max_health"))
	var current: int = int(owner_node.get("health"))
	if maximum <= 0 or current >= maximum or current <= 0:
		return
	if owner_node.has_method("is_dead") and owner_node.call("is_dead"):
		return

	var bar_width: float = 34.0
	var bar_height: float = 5.0
	var top_offset: float = 30.0
	match kind:
		"guardian":
			bar_width = 48.0
			bar_height = 6.0
			top_offset = 46.0
		"hunter":
			bar_width = 38.0
			top_offset = 34.0

	# The parent rotates this visual toward the facing; counter-rotate the
	# anchor so the bar always stays horizontal on screen, above the enemy.
	var anchor: Vector2 = Vector2(0.0, -top_offset).rotated(-rotation)
	var rect := Rect2(anchor - Vector2(bar_width * 0.5, bar_height * 0.5), Vector2(bar_width, bar_height))
	draw_rect(rect.grow(2.0), BAR_BORDER_COLOR, true)
	draw_rect(rect, BAR_BG_COLOR, true)
	var ratio: float = clampf(float(current) / float(maximum), 0.0, 1.0)
	var fill_color: Color = BAR_LOW_COLOR.lerp(BAR_HIGH_COLOR, ratio)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, rect.size.y)), fill_color, true)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * ratio, maxf(rect.size.y * 0.35, 1.0))), Color(1.0, 1.0, 1.0, 0.25), true)


# --- Geometry helpers --------------------------------------------------------

## Kite / arrowhead pointing along +X: tip at (radius, 0), back at (-back, 0).
func _kite_points(radius: float, half_height: float, back: float) -> Array:
	return [Vector2(radius, 0.0), Vector2(0.0, -half_height), Vector2(-back, 0.0), Vector2(0.0, half_height)]


## Octagon inscribed in a square with half-size `half` and corners cut by `cut`.
func _bevel_square_points(half: float, cut: float) -> Array:
	return [
		Vector2(half - cut, -half), Vector2(half, -half + cut),
		Vector2(half, half - cut), Vector2(half - cut, half),
		Vector2(-half + cut, half), Vector2(-half, half - cut),
		Vector2(-half, -half + cut), Vector2(-half + cut, -half),
	]


func _ngon_points(center: Vector2, radius: float, sides: int, phase: float = 0.0) -> Array:
	var points: Array = []
	for index in range(sides):
		var angle: float = phase + TAU * float(index) / float(sides)
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	return points


func _poly(points: Array, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array(points), color)
