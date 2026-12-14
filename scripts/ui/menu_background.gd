extends Control
## RE:CORE / Part 8: animated main-menu background (scenes/ui/main_menu.tscn).
##
## Purely procedural and drawn every frame in _draw(): a night sky with
## twinkling stars, the glowing Раскол (rift) with slowly rotating rune rings
## and branches, layered hills, the silhouette of the Forgotten Ruins (a broken
## arch with a glowing core orb, columns, a broken tower and scattered rubble),
## drifting fog bands and rising ember / dust motes. Everything is authored in
## a 1280x720 design space and scaled to the Control size, so the screen keeps
## its composition at any window size.
##
## Palette: deep navy sky, violet rift, teal rune glow and warm gold embers -
## the same colours as the base hub and the RE:CORE core crystal. The drawing
## uses deterministic pseudo-random lists built once in _ready(), so the scene
## looks the same on every launch.

const DESIGN_SIZE := Vector2(1280.0, 720.0)
const SKY_TOP := Color("04060e")
const SKY_MID := Color("0e1129")
const SKY_LOW := Color("281a3d")
const HILL_FAR := Color("131029")
const HILL_NEAR := Color("0b0a1c")
const GROUND := Color("070a17")
const GROUND_EDGE := Color("18213c")
const RUIN_STONE := Color("0c1124")
const RUIN_STONE_WARM := Color("11152c")
const RUIN_DARK := Color("080b19")
const RUIN_LIGHT := Color("19223d")
const RUIN_EDGE := Color("2a3862")
const RIFT_VIOLET := Color(0.49, 0.36, 1.0)
const RIFT_TEAL := Color(0.37, 0.88, 0.83)
const RIFT_CORE := Color(0.93, 0.96, 1.0)
const EMBER_TEAL := Color(0.37, 0.88, 0.83)
const EMBER_VIOLET := Color(0.65, 0.55, 1.0)
const EMBER_GOLD := Color(1.0, 0.82, 0.49)
const GROUND_Y: float = 560.0
const RIFT_CENTER := Vector2(984.0, 206.0)

var _time: float = 0.0
var _stars: Array[Dictionary] = []
var _motes: Array[Dictionary] = []
var _hills_far: PackedVector2Array = PackedVector2Array()
var _hills_near: PackedVector2Array = PackedVector2Array()
var _rift_line: PackedVector2Array = PackedVector2Array()
var _rift_branches: Array[PackedVector2Array] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rng.seed = 20260814
	_build_stars()
	_build_motes()
	_build_ridge_lines()
	_build_rift()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


# --- Deterministic content ------------------------------------------------------

func _build_stars() -> void:
	_stars.clear()
	for _i in range(120):
		var pick: float = _rng.randf()
		var color: Color = Color(0.75, 0.86, 1.0)
		if pick > 0.82:
			color = Color(0.62, 0.95, 0.92)
		elif pick > 0.66:
			color = Color(0.78, 0.70, 1.0)
		_stars.append({
			"pos": Vector2(_rng.randf_range(0.0, 1280.0), _rng.randf_range(0.0, 520.0)),
			"radius": _rng.randf_range(0.7, 1.9),
			"phase": _rng.randf_range(0.0, TAU),
			"speed": _rng.randf_range(0.4, 1.8),
			"color": color,
			"alpha": _rng.randf_range(0.30, 0.9),
		})


func _build_motes() -> void:
	_motes.clear()
	for _i in range(58):
		var pick: float = _rng.randf()
		var color: Color = EMBER_TEAL
		if pick > 0.72:
			color = EMBER_VIOLET
		elif pick > 0.52:
			color = EMBER_GOLD
		_motes.append({
			"x": _rng.randf_range(0.0, 1280.0),
			"y": _rng.randf_range(0.0, 720.0),
			"speed": _rng.randf_range(7.0, 27.0),
			"amp": _rng.randf_range(10.0, 42.0),
			"phase": _rng.randf_range(0.0, TAU),
			"size": _rng.randf_range(1.0, 2.7),
			"color": color,
			"alpha": _rng.randf_range(0.22, 0.72),
		})


func _build_ridge_lines() -> void:
	_hills_far = PackedVector2Array([Vector2(0.0, 720.0)])
	var x: float = 0.0
	while x <= 1280.0:
		var height: float = 36.0 * sin(x * 0.006 + 0.7) + 20.0 * sin(x * 0.017 + 2.1) \
				+ 10.0 * sin(x * 0.041) + _rng.randf_range(-4.0, 4.0)
		_hills_far.append(Vector2(x, 505.0 - height))
		x += 32.0
	_hills_far.append(Vector2(1280.0, 720.0))

	_hills_near = PackedVector2Array([Vector2(0.0, 720.0)])
	x = 0.0
	while x <= 1280.0:
		var height: float = 22.0 * sin(x * 0.008 + 3.0) + 12.0 * sin(x * 0.023 + 0.4) \
				+ _rng.randf_range(-3.0, 3.0)
		_hills_near.append(Vector2(x, 552.0 - height))
		x += 40.0
	_hills_near.append(Vector2(1280.0, 720.0))


func _build_rift() -> void:
	_rift_line = PackedVector2Array([
		Vector2(842.0, 40.0), Vector2(892.0, 90.0), Vector2(882.0, 124.0),
		Vector2(940.0, 150.0), Vector2(924.0, 186.0), Vector2(984.0, 208.0),
		Vector2(972.0, 246.0), Vector2(1032.0, 262.0), Vector2(1020.0, 300.0),
		Vector2(1080.0, 318.0), Vector2(1128.0, 376.0),
	])
	_rift_branches = [
		PackedVector2Array([Vector2(940.0, 150.0), Vector2(968.0, 134.0),
			Vector2(1014.0, 130.0), Vector2(1046.0, 104.0)]),
		PackedVector2Array([Vector2(924.0, 186.0), Vector2(886.0, 202.0),
			Vector2(852.0, 194.0), Vector2(824.0, 214.0)]),
		PackedVector2Array([Vector2(1020.0, 300.0), Vector2(1050.0, 288.0),
			Vector2(1076.0, 298.0), Vector2(1100.0, 292.0)]),
		PackedVector2Array([Vector2(892.0, 90.0), Vector2(862.0, 76.0),
			Vector2(838.0, 92.0), Vector2(816.0, 82.0)]),
		PackedVector2Array([Vector2(972.0, 246.0), Vector2(942.0, 262.0),
			Vector2(916.0, 254.0)]),
	]


# --- Drawing -------------------------------------------------------------------

func _draw() -> void:
	var sx: float = maxf(size.x, 1.0) / DESIGN_SIZE.x
	var sy: float = maxf(size.y, 1.0) / DESIGN_SIZE.y
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(sx, sy))
	_draw_sky()
	_draw_stars()
	_draw_rift()
	_draw_hills()
	_draw_ground()
	_draw_ruins()
	_draw_fog()
	_draw_motes()
	_draw_readability_gradients()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _sky_color(t: float) -> Color:
	if t < 0.58:
		return SKY_TOP.lerp(SKY_MID, t / 0.58)
	return SKY_MID.lerp(SKY_LOW, (t - 0.58) / 0.42)


func _draw_sky() -> void:
	var bands: int = 48
	var band_height: float = 720.0 / float(bands)
	for index in range(bands):
		var t: float = (float(index) + 0.5) / float(bands)
		draw_rect(Rect2(0.0, float(index) * band_height, 1280.0, band_height + 1.0), _sky_color(t), true)


func _draw_stars() -> void:
	for star in _stars:
		var phase: float = float(star["phase"])
		var twinkle: float = 0.55 + 0.45 * sin(_time * float(star["speed"]) + phase)
		var color: Color = star["color"]
		var alpha: float = float(star["alpha"]) * twinkle
		var radius: float = float(star["radius"])
		draw_circle(star["pos"], radius, Color(color.r, color.g, color.b, alpha), true, -1.0, true)
		if radius > 1.55 and twinkle > 0.75:
			# Faint cross flare on the brightest stars.
			var pos: Vector2 = star["pos"]
			var flare: Color = Color(color.r, color.g, color.b, alpha * 0.35)
			draw_line(pos + Vector2(-4.0, 0.0), pos + Vector2(4.0, 0.0), flare, 1.0, true)
			draw_line(pos + Vector2(0.0, -4.0), pos + Vector2(0.0, 4.0), flare, 1.0, true)


func _draw_rift() -> void:
	var pulse: float = 0.5 + 0.5 * sin(_time * 1.5)
	var center: Vector2 = RIFT_CENTER
	# Layered glow around the crack.
	draw_circle(center + Vector2(-4.0, 2.0), 132.0 + pulse * 10.0, Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.055), true, -1.0, true)
	draw_circle(center + Vector2(-4.0, 2.0), 86.0 + pulse * 7.0, Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.07), true, -1.0, true)
	draw_circle(center + Vector2(-6.0, 4.0), 48.0 + pulse * 5.0, Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.07), true, -1.0, true)

	# Rune rings (one slow clockwise, one counter-clockwise, dashed).
	var ring_angle: float = _time * 0.06
	for segment in range(12):
		var start: float = ring_angle + float(segment) * TAU / 12.0
		draw_arc(center, 150.0, start, start + TAU / 12.0 * 0.62, 9,
				Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.20 + 0.14 * pulse), 2.0, true)
	for segment in range(24):
		var angle: float = -_time * 0.04 + float(segment) * TAU / 24.0
		var direction := Vector2(cos(angle), sin(angle))
		draw_line(center + direction * 174.0, center + direction * 184.0,
				Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.26 + 0.1 * pulse), 2.0, true)
	for segment in range(6):
		var start: float = -ring_angle * 0.6 + float(segment) * TAU / 6.0
		draw_arc(center, 118.0, start, start + TAU / 6.0 * 0.55, 10,
				Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.20), 1.5, true)
	# Tiny diamonds sitting on the inner ring: the "rune nodes".
	for index in range(8):
		var angle: float = ring_angle * 1.4 + float(index) * TAU / 8.0
		var point: Vector2 = center + Vector2(cos(angle), sin(angle)) * 150.0
		var size: float = 3.4
		draw_colored_polygon(PackedVector2Array([
			point + Vector2(0.0, -size), point + Vector2(size, 0.0),
			point + Vector2(0.0, size), point + Vector2(-size, 0.0),
		]), Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.55 + 0.35 * pulse))

	# Branches and the main crack: wide low-alpha halo -> thin bright core.
	var branch_widths: Array[float] = [5.0, 2.0, 1.2]
	var branch_alphas: Array[float] = [0.08, 0.26, 0.5]
	for branch in _rift_branches:
		for layer in range(branch_widths.size()):
			draw_polyline(branch, Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b,
					branch_alphas[layer] * (0.75 + 0.25 * pulse)), branch_widths[layer], true)

	var widths: Array[float] = [26.0, 14.0, 7.5, 3.4]
	var colors: Array[Color] = [
		Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.05 + 0.03 * pulse),
		Color(RIFT_VIOLET.r, RIFT_VIOLET.g, RIFT_VIOLET.b, 0.11),
		Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.18 + 0.06 * pulse),
		Color(0.78, 0.72, 1.0, 0.62 + 0.14 * pulse),
	]
	for layer in range(widths.size()):
		draw_polyline(_rift_line, colors[layer], widths[layer], true)
	draw_polyline(_rift_line, Color(RIFT_CORE.r, RIFT_CORE.g, RIFT_CORE.b, 0.82 + 0.16 * pulse), 1.5, true)

	# Bright shard at the heart of the crack.
	draw_circle(center + Vector2(-2.0, 2.0), 9.0 + pulse * 3.0, Color(RIFT_CORE.r, RIFT_CORE.g, RIFT_CORE.b, 0.16 + 0.10 * pulse), true, -1.0, true)
	draw_circle(center + Vector2(-2.0, 2.0), 3.2 + pulse * 0.8, Color(1.0, 1.0, 1.0, 0.94), true, -1.0, true)


func _draw_hills() -> void:
	draw_colored_polygon(_hills_far, HILL_FAR)
	draw_colored_polygon(_hills_near, HILL_NEAR)
	# Distant tower and wall silhouettes on the far ridge.
	draw_rect(Rect2(372.0, 404.0, 24.0, 110.0), HILL_NEAR, true)
	draw_rect(Rect2(366.0, 396.0, 36.0, 10.0), HILL_NEAR, true)
	draw_rect(Rect2(380.0, 380.0, 8.0, 18.0), HILL_NEAR, true)
	draw_rect(Rect2(404.0, 452.0, 70.0, 84.0), HILL_NEAR, true)
	draw_rect(Rect2(412.0, 444.0, 12.0, 8.0), HILL_NEAR, true)
	draw_rect(Rect2(444.0, 440.0, 14.0, 12.0), HILL_NEAR, true)
	# One lit slit in the far tower.
	draw_rect(Rect2(382.0, 424.0, 4.0, 9.0), Color(1.0, 0.82, 0.49, 0.35 + 0.15 * sin(_time * 1.8)), true)


func _draw_ground() -> void:
	draw_rect(Rect2(0.0, GROUND_Y, 1280.0, 720.0 - GROUND_Y), GROUND, true)
	draw_rect(Rect2(0.0, GROUND_Y, 1280.0, 2.0), GROUND_EDGE, true)
	draw_rect(Rect2(0.0, GROUND_Y + 2.0, 1280.0, 18.0), Color(0.07, 0.09, 0.18, 0.55), true)
	# Faint reflections of the rift light on the ground (teal puddles).
	for index in range(5):
		var y: float = 588.0 + float(index) * 21.0
		var width: float = 96.0 - float(index) * 11.0
		var x: float = 884.0 + float(index) * 19.0 + sin(_time * 0.5 + float(index)) * 5.0
		var alpha: float = 0.10 - float(index) * 0.014
		draw_rect(Rect2(x, y, width, 3.0), Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, alpha), true)


func _draw_ruins() -> void:
	# Left wall / broken gate behind the menu column.
	_draw_broken_wall(0.0, 452.0, 62.0, GROUND_Y)
	_draw_column(72.0, 430.0, GROUND_Y, 20.0, true, false)
	_draw_column(120.0, 486.0, GROUND_Y, 16.0, true, false)
	# Central broken arch with the glowing core orb.
	_draw_arch()
	# Columns to the right of the arch, of different heights and damage.
	_draw_column(1048.0, 356.0, GROUND_Y, 26.0, true, true)
	_draw_column(1100.0, 438.0, GROUND_Y, 22.0, true, false)
	_draw_column(1150.0, 318.0, GROUND_Y, 26.0, false, true)
	_draw_column(1194.0, 470.0, GROUND_Y, 20.0, true, false)
	# Broken tower at the right edge.
	_draw_broken_tower(1236.0, 268.0, 42.0, GROUND_Y)
	# Fallen blocks and rubble at the base of the ruins.
	_draw_rubble()


func _draw_arch() -> void:
	var center_x: float = 880.0
	var ring_center := Vector2(center_x, 412.0)
	var pillar_width: float = 26.0
	var left_x: float = center_x - 81.0 - pillar_width * 0.5
	var right_x: float = center_x + 81.0 - pillar_width * 0.5
	# Arch ring (upper half circle) behind the pillars.
	draw_arc(ring_center, 81.0, PI, TAU, 30, RUIN_STONE, pillar_width + 4.0, true)
	draw_arc(ring_center, 94.5, PI * 1.04, PI * 1.48, 20, RUIN_LIGHT, 2.0, true)
	draw_arc(ring_center, 94.5, PI * 1.52, PI * 1.80, 12, RUIN_LIGHT, 2.0, true)
	draw_arc(ring_center, 67.5, PI, TAU, 26, RUIN_DARK, 2.0, true)
	# Gentle teal rim light from the orb inside the arch.
	draw_arc(ring_center, 66.0, PI * 1.18, PI * 1.82, 22, Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.18), 2.0, true)
	# Keystone.
	draw_colored_polygon(PackedVector2Array([
		Vector2(center_x - 15.0, 312.0), Vector2(center_x + 15.0, 312.0),
		Vector2(center_x + 11.0, 340.0), Vector2(center_x - 11.0, 340.0),
	]), RUIN_STONE_WARM)
	draw_rect(Rect2(center_x - 15.0, 312.0, 30.0, 3.0), RUIN_EDGE, true)
	draw_rect(Rect2(center_x - 3.0, 322.0, 6.0, 12.0), Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.55), true)
	# Pillars.
	for pillar_x in [left_x, right_x]:
		_shaft(pillar_x, 404.0, GROUND_Y - 12.0, pillar_width)
		# Capital.
		draw_rect(Rect2(pillar_x - 6.0, 394.0, pillar_width + 12.0, 12.0), RUIN_LIGHT, true)
		draw_rect(Rect2(pillar_x - 6.0, 394.0, pillar_width + 12.0, 3.0), RUIN_EDGE, true)
		draw_rect(Rect2(pillar_x - 2.0, 406.0, pillar_width + 4.0, 4.0), RUIN_DARK, true)
		# Plinth.
		draw_rect(Rect2(pillar_x - 7.0, GROUND_Y - 14.0, pillar_width + 14.0, 14.0), RUIN_DARK, true)
		draw_rect(Rect2(pillar_x - 7.0, GROUND_Y - 14.0, pillar_width + 14.0, 3.0), RUIN_LIGHT, true)
	# The core orb floating inside the arch.
	var pulse: float = 0.5 + 0.5 * sin(_time * 1.9)
	var orb_center := Vector2(center_x, 470.0 + sin(_time * 0.8) * 4.0)
	draw_circle(orb_center, 46.0 + pulse * 5.0, Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.05 + 0.02 * pulse), true, -1.0, true)
	draw_circle(orb_center, 22.0 + pulse * 3.0, Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.10), true, -1.0, true)
	draw_colored_polygon(PackedVector2Array([
		orb_center + Vector2(0.0, -15.0), orb_center + Vector2(9.0, 0.0),
		orb_center + Vector2(0.0, 15.0), orb_center + Vector2(-9.0, 0.0),
	]), Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.85))
	draw_colored_polygon(PackedVector2Array([
		orb_center + Vector2(0.0, -9.0), orb_center + Vector2(5.0, 0.0),
		orb_center + Vector2(0.0, 9.0), orb_center + Vector2(-5.0, 0.0),
	]), Color(0.9, 1.0, 0.98, 0.95))
	draw_arc(orb_center, 30.0 + pulse * 3.0, _time * 0.5, _time * 0.5 + TAU * 0.7, 22,
			Color(RIFT_TEAL.r, RIFT_TEAL.g, RIFT_TEAL.b, 0.30), 1.5, true)
	# Small pieces of masonry lying under the arch where the wall broke.
	draw_rect(Rect2(840.0, 552.0, 30.0, 8.0), RUIN_DARK, true)
	draw_rect(Rect2(842.0, 550.0, 26.0, 3.0), RUIN_LIGHT, true)
	draw_rect(Rect2(876.0, 548.0, 22.0, 12.0), RUIN_STONE, true)
	draw_rect(Rect2(876.0, 548.0, 22.0, 3.0), RUIN_EDGE, true)


func _draw_broken_wall(x: float, top: float, width: float, bottom: float) -> void:
	draw_rect(Rect2(x, top + 20.0, width, bottom - top - 20.0), RUIN_STONE, true)
	# Jagged top edge.
	draw_colored_polygon(PackedVector2Array([
		Vector2(x, bottom), Vector2(x, top + 20.0), Vector2(x + width * 0.22, top + 6.0),
		Vector2(x + width * 0.40, top + 22.0), Vector2(x + width * 0.58, top),
		Vector2(x + width * 0.78, top + 26.0), Vector2(x + width, top + 14.0),
		Vector2(x + width, bottom),
	]), RUIN_STONE)
	draw_rect(Rect2(x, top + 20.0, 4.0, bottom - top - 20.0), RUIN_LIGHT, true)
	# Brick seams.
	for row in range(4):
		var y: float = top + 56.0 + float(row) * 26.0
		draw_rect(Rect2(x, y, width, 2.0), RUIN_DARK, true)
		draw_rect(Rect2(x + width * (0.3 if row % 2 == 0 else 0.62), y, 2.0, 26.0), RUIN_DARK, true)


func _draw_column(x: float, top: float, bottom: float, width: float, broken: bool, glowing: bool) -> void:
	# Plinth.
	draw_rect(Rect2(x - 6.0, bottom - 14.0, width + 12.0, 14.0), RUIN_DARK, true)
	draw_rect(Rect2(x - 6.0, bottom - 14.0, width + 12.0, 3.0), RUIN_LIGHT, true)
	# Shaft with three-tone vertical shading and flutes.
	_shaft(x, top, bottom - 12.0, width)
	if not broken:
		draw_rect(Rect2(x - 5.0, top - 10.0, width + 10.0, 10.0), RUIN_LIGHT, true)
		draw_rect(Rect2(x - 5.0, top - 10.0, width + 10.0, 3.0), RUIN_EDGE, true)
		draw_rect(Rect2(x - 1.0, top, width + 2.0, 4.0), RUIN_DARK, true)
	else:
		# Broken top: a lighter jagged crown.
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, top + 8.0), Vector2(x + width * 0.24, top - 8.0),
			Vector2(x + width * 0.48, top + 3.0), Vector2(x + width * 0.72, top - 5.0),
			Vector2(x + width, top + 9.0), Vector2(x + width, top + 14.0),
			Vector2(x, top + 14.0),
		]), RUIN_STONE_WARM)
		draw_colored_polygon(PackedVector2Array([
			Vector2(x + width * 0.24, top - 8.0), Vector2(x + width * 0.48, top + 3.0),
			Vector2(x + width * 0.40, top + 3.0), Vector2(x + width * 0.30, top - 3.0),
		]), RUIN_LIGHT)
	if glowing:
		var flicker: float = 0.55 + 0.3 * sin(_time * 2.1 + x * 0.05)
		draw_rect(Rect2(x + width * 0.5 - 2.0, top + 46.0, 4.0, 14.0), Color(1.0, 0.82, 0.49, flicker), true)
		draw_rect(Rect2(x + width * 0.5 - 5.0, top + 42.0, 10.0, 3.0), RUIN_EDGE, true)


func _shaft(x: float, top: float, bottom: float, width: float) -> void:
	draw_rect(Rect2(x, top, width, bottom - top), RUIN_STONE, true)
	draw_rect(Rect2(x, top, 4.0, bottom - top), RUIN_LIGHT, true)
	draw_rect(Rect2(x + width - 5.0, top, 5.0, bottom - top), RUIN_DARK, true)
	# Fluting.
	var flute_x: float = x + 8.0
	while flute_x < x + width - 7.0:
		draw_rect(Rect2(flute_x, top + 5.0, 2.0, bottom - top - 8.0), Color(0.03, 0.045, 0.10, 0.75), true)
		flute_x += 7.0
	# Horizontal cracks.
	draw_rect(Rect2(x + 3.0, top + (bottom - top) * 0.46, width - 6.0, 2.0), RUIN_DARK, true)
	draw_rect(Rect2(x + 3.0, top + (bottom - top) * 0.72, width - 12.0, 2.0), RUIN_DARK, true)


func _draw_broken_tower(x: float, top: float, width: float, bottom: float) -> void:
	draw_rect(Rect2(x, top + 26.0, width, bottom - top - 26.0), RUIN_STONE, true)
	# Crenellated broken top.
	draw_colored_polygon(PackedVector2Array([
		Vector2(x, bottom), Vector2(x, top + 26.0), Vector2(x + width * 0.16, top + 26.0),
		Vector2(x + width * 0.16, top + 8.0), Vector2(x + width * 0.34, top + 8.0),
		Vector2(x + width * 0.34, top + 20.0), Vector2(x + width * 0.52, top + 20.0),
		Vector2(x + width * 0.52, top), Vector2(x + width * 0.70, top),
		Vector2(x + width * 0.70, top + 30.0), Vector2(x + width * 0.86, top + 30.0),
		Vector2(x + width * 0.86, top + 14.0), Vector2(x + width, top + 14.0),
		Vector2(x + width, bottom),
	]), RUIN_STONE_WARM)
	draw_rect(Rect2(x, top + 26.0, 4.0, bottom - top - 26.0), RUIN_LIGHT, true)
	draw_rect(Rect2(x + width - 5.0, top + 26.0, 5.0, bottom - top - 26.0), RUIN_DARK, true)
	for row in range(5):
		var y: float = top + 62.0 + float(row) * 44.0
		draw_rect(Rect2(x + 4.0, y, width - 8.0, 2.0), RUIN_DARK, true)
	# One glowing slit window.
	var flicker: float = 0.5 + 0.25 * sin(_time * 1.4 + 1.2)
	draw_rect(Rect2(x + width * 0.5 - 3.0, top + 96.0, 6.0, 18.0), Color(1.0, 0.82, 0.49, flicker), true)
	draw_rect(Rect2(x + width * 0.5 - 6.0, top + 92.0, 12.0, 3.0), RUIN_EDGE, true)


func _draw_rubble() -> void:
	var blocks: Array[Array] = [
		[780.0, 552.0, 24.0, 9.0, 0], [754.0, 556.0, 16.0, 6.0, 0],
		[986.0, 548.0, 30.0, 12.0, 1], [1020.0, 554.0, 18.0, 7.0, 0],
		[1128.0, 552.0, 22.0, 9.0, 1], [1210.0, 550.0, 26.0, 10.0, 0],
		[116.0, 554.0, 20.0, 7.0, 0], [30.0, 556.0, 16.0, 5.0, 0],
	]
	for block in blocks:
		var rect := Rect2(float(block[0]), float(block[1]), float(block[2]), float(block[3]))
		draw_rect(rect, RUIN_STONE_WARM if int(block[4]) == 1 else RUIN_STONE, true)
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 2.0)), RUIN_LIGHT, true)


func _draw_fog() -> void:
	for index in range(6):
		var y: float = 566.0 + float(index) * 24.0
		var offset: float = sin(_time * 0.22 + float(index) * 0.9) * 70.0
		var alpha: float = 0.040 + float(index) * 0.006
		draw_rect(Rect2(-130.0 + offset, y, 1540.0, 22.0), Color(0.42, 0.35, 0.68, alpha), true)
		draw_rect(Rect2(130.0 - offset * 0.7, y + 11.0, 1400.0, 16.0), Color(0.30, 0.55, 0.62, alpha * 0.7), true)


func _draw_motes() -> void:
	for mote in _motes:
		var speed: float = float(mote["speed"])
		var phase: float = float(mote["phase"])
		var y: float = fposmod(float(mote["y"]) - _time * speed, 740.0) - 10.0
		var x: float = float(mote["x"]) + sin(_time * 0.5 + phase) * float(mote["amp"])
		var pulse: float = 0.62 + 0.38 * sin(_time * 1.3 + phase)
		var color: Color = mote["color"]
		var alpha: float = float(mote["alpha"]) * pulse
		var radius: float = float(mote["size"])
		if radius > 2.0:
			draw_circle(Vector2(x, y), radius * 2.6, Color(color.r, color.g, color.b, alpha * 0.14), true, -1.0, true)
		draw_circle(Vector2(x, y), radius, Color(color.r, color.g, color.b, alpha), true, -1.0, true)


func _draw_readability_gradients() -> void:
	# Darken the left side (menu column) and the top / bottom edges so the
	# text always stays readable over the ruins.
	var bands: int = 14
	for index in range(bands):
		var t: float = float(index) / float(bands)
		var x: float = t * 560.0
		var width: float = 560.0 / float(bands) + 1.0
		var alpha: float = 0.44 * pow(1.0 - t, 1.7)
		draw_rect(Rect2(x, 0.0, width, 720.0), Color(0.016, 0.024, 0.055, alpha), true)
	for index in range(6):
		var t: float = float(index) / 6.0
		var height: float = 18.0
		draw_rect(Rect2(0.0, t * 108.0, 1280.0, height + 1.0), Color(0.016, 0.024, 0.055, 0.30 * (1.0 - t)), true)
		draw_rect(Rect2(0.0, 720.0 - t * 108.0 - height, 1280.0, height + 1.0), Color(0.016, 0.024, 0.055, 0.34 * (1.0 - t)), true)
