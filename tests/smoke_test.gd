extends SceneTree
## Headless/windowed smoke test for RE:CORE FOUNDATION / Part 1.
##
## Run from the project folder:
##   godot --headless --path . --script res://tests/smoke_test.gd
##   godot --path . --fixed-fps 60 --script res://tests/smoke_test.gd
##
## The windowed run additionally checks that the player faces the real mouse
## cursor; in --headless mode that single block is skipped (no real cursor).

const PLAYER_RADIUS := 16.0
const DEFAULT_PHYSICS_DT := 1.0 / 60.0
const INPUT_ACTIONS: Array[String] = ["move_left", "move_right", "move_up", "move_down"]
const EXPECTED_KEYS := {
	"move_up": KEY_W,
	"move_down": KEY_S,
	"move_left": KEY_A,
	"move_right": KEY_D,
}
const REQUIRED_NODES: Array[String] = [
	"Visual", "Visual/Body", "Visual/Core", "Visual/FacingMarker", "CollisionShape2D", "Camera2D",
]

var _room: TestRoom
var _player: PlayerController
var _camera: Camera2D
var _failures: Array[String] = []
var _passed: int = 0
var _state_log: Array[int] = []
var _solids: Array[Rect2] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== RE:CORE FOUNDATION / Part 1 - smoke test ===")
	print("Engine: %s | display: %s" % [Engine.get_version_info()["string"], DisplayServer.get_name()])

	_room = (load("res://scenes/rooms/test_room.tscn") as PackedScene).instantiate() as TestRoom
	root.add_child(_room)
	_player = _room.get_node("Player") as PlayerController
	_camera = _player.get_camera()
	_player.state_changed.connect(_on_state_changed)
	await _step(2)
	_solids = _collect_solid_rects()

	_test_project_settings()
	_test_scene_structure()
	_test_input_map()
	await _test_acceleration_and_states()
	await _test_eight_direction_speed()
	await _test_facing_mouse()
	await _test_camera_follow_and_limits()
	await _test_wall_corners()
	await _test_obstacle_face_and_corner()
	await _test_random_collision_tour()

	_finish()


func _finish() -> void:
	_release_all()
	print("")
	if _failures.is_empty():
		print("RESULT: PASS (%d checks)" % _passed)
		quit(0)
		return
	print("RESULT: FAIL (%d passed, %d failed)" % [_passed, _failures.size()])
	for failure in _failures:
		print("  [FAIL] " + failure)
	quit(1)


func _on_state_changed(new_state: int) -> void:
	_state_log.append(new_state)


# --- Assertions and helpers -------------------------------------------------

func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		return
	var message: String = label
	if not detail.is_empty():
		message += " (" + detail + ")"
	_failures.append(message)
	print("  [FAIL] " + message)


func _section(title: String) -> void:
	print("\n[" + title + "]")


func _approx(actual: float, expected: float, tolerance: float) -> bool:
	return absf(actual - expected) <= tolerance


func _press(actions: Array) -> void:
	for action in actions:
		Input.action_press(action)


func _release_all() -> void:
	for action in INPUT_ACTIONS:
		Input.action_release(action)


## Advances whole physics ticks, then waits for the following idle frame so the
## simulated tick has definitely finished when the caller resumes.
func _step(count: int) -> void:
	for _i in range(count):
		await physics_frame
		await process_frame


func _collect_solid_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for node in _room.find_children("*", "StaticBody2D", true, false):
		var body := node as StaticBody2D
		for child in body.get_children():
			if child is CollisionShape2D:
				var shape_node := child as CollisionShape2D
				if shape_node.shape is RectangleShape2D:
					var rect_size: Vector2 = (shape_node.shape as RectangleShape2D).size
					rects.append(Rect2(shape_node.global_position - rect_size * 0.5, rect_size))
	return rects


## Overlap depth of a circle with an axis-aligned rectangle, in pixels.
func _penetration(center: Vector2, radius: float, rect: Rect2) -> float:
	var nearest := Vector2(
		clampf(center.x, rect.position.x, rect.end.x),
		clampf(center.y, rect.position.y, rect.end.y)
	)
	var distance: float = center.distance_to(nearest)
	return maxf(radius - distance, 0.0)


func _overlap_details(center: Vector2, threshold: float) -> String:
	for rect in _solids:
		var depth: float = _penetration(center, PLAYER_RADIUS, rect)
		if depth > threshold:
			return "pos=%s depth=%.3f px rect=%s" % [center, depth, rect]
	return ""


# --- 1. Project settings ----------------------------------------------------

func _test_project_settings() -> void:
	_section("1/9 Project settings")
	# Part 8: the project starts at the main menu; "Новая игра" / "Продолжить"
	# lead to the base hub, and expeditions into the generated dungeon are
	# launched from its terminal. This test still loads test_room.tscn
	# explicitly for the standalone room checks.
	_check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/ui/main_menu.tscn",
			"main scene is main_menu.tscn (the game starts at the main menu)")
	_check(ProjectSettings.get_setting("display/window/size/viewport_width") == 1280,
			"viewport width is 1280")
	_check(ProjectSettings.get_setting("display/window/size/viewport_height") == 720,
			"viewport height is 720")
	_check(ProjectSettings.get_setting("display/window/size/mode") == 0,
			"window mode is windowed (0)")
	_check(ProjectSettings.get_setting("display/window/stretch/mode") == "canvas_items",
			"stretch mode is canvas_items")
	_check(ProjectSettings.get_setting("display/window/stretch/aspect") == "keep",
			"stretch aspect is keep")


# --- 2. Scene structure -----------------------------------------------------

func _test_scene_structure() -> void:
	_section("2/9 Scene structure")
	_check(_room is TestRoom, "main scene root is TestRoom (Node2D)")
	_check(_player is CharacterBody2D, "player root is CharacterBody2D")
	_check(_player.motion_mode == CharacterBody2D.MOTION_MODE_FLOATING,
			"player uses FLOATING motion mode (top-down)")
	_check(_player.collision_layer == 2 and _player.collision_mask == 1,
			"player is on layer 2 and collides only with layer 1 (World)")
	for node_path in REQUIRED_NODES:
		_check(_player.has_node(node_path), "player has child node '%s'" % node_path)

	var shape_node := _player.get_node("CollisionShape2D") as CollisionShape2D
	_check(shape_node.shape is CircleShape2D, "player collider is a CircleShape2D")
	if shape_node.shape is CircleShape2D:
		_check(_approx((shape_node.shape as CircleShape2D).radius, PLAYER_RADIUS, 0.01),
				"player collision radius is 16 px for smooth corner sliding")
	_check(shape_node.disabled == false, "player collider is enabled")

	_check(_camera.position_smoothing_enabled, "camera position smoothing is enabled")
	_check(_camera.position_smoothing_speed > 0.0, "camera smoothing speed is positive")
	_check(_camera.ignore_rotation, "camera ignores player rotation")
	_check(_camera.is_current(), "player camera is the active camera")

	var static_bodies: Array[Node] = _room.find_children("*", "StaticBody2D", true, false)
	# Part 4 added the loot chest (StaticBody2D with a round collider), so the
	# room now has 4 walls + 6 rectangular obstacles + 1 chest.
	_check(static_bodies.size() == 11, "room has 4 walls + 6 obstacles + 1 chest", "found %d" % static_bodies.size())
	for node in static_bodies:
		var body := node as StaticBody2D
		_check(body.collision_layer == 1 and body.collision_mask == 0,
				"static body '%s' is on World layer and does not scan for collisions" % body.name)
		var has_shape: bool = false
		for child in body.get_children():
			if child is CollisionShape2D and (child as CollisionShape2D).shape != null:
				has_shape = true
		_check(has_shape, "static body '%s' has a collision shape" % body.name)

	var lights: Array[Node] = _room.find_children("*", "PointLight2D", true, false)
	_check(lights.size() >= 4, "room has several PointLight2D sources", "found %d" % lights.size())
	var lights_have_textures: bool = true
	for node in lights:
		lights_have_textures = lights_have_textures and (node as PointLight2D).texture != null
	_check(lights_have_textures, "every PointLight2D has a light texture")
	_check(_room.has_node("CanvasModulate"), "room has a CanvasModulate for ambient light")
	_check(_room.has_node("HUD/ControlsHint"), "room has a controls hint")


# --- 3. Input map -----------------------------------------------------------

func _test_input_map() -> void:
	_section("3/9 Input map (WASD)")
	for action in EXPECTED_KEYS.keys():
		var expected_key: int = EXPECTED_KEYS[action]
		_check(InputMap.has_action(action), "InputMap has action '%s'" % action)
		var bound: bool = false
		if InputMap.has_action(action):
			for event in InputMap.action_get_events(action):
				if event is InputEventKey and (event as InputEventKey).physical_keycode == expected_key:
					bound = true
		_check(bound, "action '%s' is bound to %s" % [action, OS.get_keycode_string(expected_key)])


# --- 4. Smooth acceleration, braking and states -----------------------------

func _test_acceleration_and_states() -> void:
	_section("4/9 Smooth acceleration, braking and Idle/Walk")
	_release_all()
	_player.teleport_to(Vector2.ZERO)
	_state_log.clear()
	await _step(2)

	_check(_player.state == PlayerController.State.IDLE, "player starts in Idle")
	_check(_player.velocity.length() == 0.0, "player starts with zero velocity")

	Input.action_press("move_right")
	await _step(1)
	var speed_1: float = _player.velocity.length()
	_check(speed_1 > 0.0 and speed_1 < _player.max_speed,
			"velocity ramps up from zero instead of snapping", "v1=%.2f" % speed_1)
	_check(_player.state == PlayerController.State.WALK, "Idle -> Walk when movement starts")
	_check(not _state_log.is_empty() and _state_log.back() == PlayerController.State.WALK,
			"state_changed signal emitted for Walk")

	await _step(2)
	var speed_3: float = _player.velocity.length()
	_check(speed_3 > speed_1 and speed_3 < _player.max_speed,
			"velocity keeps rising during acceleration", "v1=%.2f v3=%.2f" % [speed_1, speed_3])

	await _step(10)
	_check(_approx(_player.velocity.length(), _player.max_speed, 0.01),
			"player reaches max_speed after accelerating", "v=%.2f" % _player.velocity.length())

	Input.action_release("move_right")
	await _step(2)
	var speed_braking: float = _player.velocity.length()
	_check(speed_braking > 0.0 and speed_braking < _player.max_speed,
			"velocity decays smoothly after key release", "v=%.2f" % speed_braking)
	_check(_player.state == PlayerController.State.WALK, "player is still Walk while braking above threshold")

	await _step(12)
	_check(_player.velocity.length() == 0.0, "player reaches a full stop", "v=%.4f" % _player.velocity.length())
	_check(_player.state == PlayerController.State.IDLE, "Walk -> Idle after stopping")
	_check(not _state_log.is_empty() and _state_log.back() == PlayerController.State.IDLE,
			"state_changed signal emitted for Idle")


# --- 5. Eight-direction speed ----------------------------------------------

func _test_eight_direction_speed() -> void:
	_section("5/9 Eight-direction movement speed")
	var cases: Array = [
		["E", ["move_right"], Vector2(1, 0)],
		["SE", ["move_right", "move_down"], Vector2(1, 1).normalized()],
		["S", ["move_down"], Vector2(0, 1)],
		["SW", ["move_left", "move_down"], Vector2(-1, 1).normalized()],
		["W", ["move_left"], Vector2(-1, 0)],
		["NW", ["move_left", "move_up"], Vector2(-1, -1).normalized()],
		["N", ["move_up"], Vector2(0, -1)],
		["NE", ["move_right", "move_up"], Vector2(1, -1).normalized()],
	]
	var physics_dt: float = 1.0 / float(Engine.physics_ticks_per_second)
	var measured: Array[float] = []

	for entry in cases:
		var direction_name: String = entry[0]
		var actions: Array = entry[1]
		var expected_direction: Vector2 = entry[2]

		_release_all()
		_player.teleport_to(Vector2.ZERO)
		await _step(2)
		_press(actions)
		await _step(14) # long enough to pass the ~0.15 s acceleration phase
		var from: Vector2 = _player.global_position
		await _step(6)
		var to: Vector2 = _player.global_position
		var velocity_vector: Vector2 = _player.velocity
		var displacement: Vector2 = to - from
		var measured_speed: float = displacement.length() / (6.0 * physics_dt)

		_check(displacement.normalized().dot(expected_direction) > 0.999,
				"%s: movement goes in the expected direction" % direction_name,
				"moved=%s expected=%s" % [displacement, expected_direction])
		_check(_approx(velocity_vector.length(), _player.max_speed, 0.01),
				"%s: velocity magnitude equals max_speed" % direction_name,
				"v=%.3f max=%.3f" % [velocity_vector.length(), _player.max_speed])
		_check((velocity_vector.normalized() - expected_direction).length() < 0.001,
				"%s: diagonal/axis vector is normalized" % direction_name,
				"dir=%s" % velocity_vector.normalized())
		_check(_approx(measured_speed, _player.max_speed, 0.1),
				"%s: displacement speed equals max_speed" % direction_name,
				"measured=%.3f max=%.3f" % [measured_speed, _player.max_speed])
		measured.append(measured_speed)

	_release_all()
	await _step(2)
	var spread: float = measured.max() - measured.min()
	_check(spread < 0.05, "all 8 directions have the same speed", "spread=%.4f px/s" % spread)
	var speed_report: PackedStringArray = PackedStringArray()
	for value in measured:
		speed_report.append("%.2f" % value)
	print("  speeds: " + ", ".join(speed_report))


# --- 6. Facing the mouse cursor --------------------------------------------

func _test_facing_mouse() -> void:
	_section("6/9 Facing the mouse cursor")
	if DisplayServer.get_name() == "headless":
		print("  SKIP: real cursor warping needs a windowed display; run without --headless to include this block.")
		return

	_release_all()
	_player.teleport_to(Vector2.ZERO)
	await _step(3)
	var screen_center: Vector2 = _player.get_viewport_rect().size * 0.5
	var offsets: Array[Vector2] = [
		Vector2(300, 0), Vector2(220, 220), Vector2(0, 260),
		Vector2(-260, 0), Vector2(-180, -180), Vector2(0, -260),
	]
	for offset in offsets:
		Input.warp_mouse(screen_center + offset)
		await _step(3)
		var mouse_world: Vector2 = _player.get_global_mouse_position()
		var aim: Vector2 = mouse_world - _player.global_position
		var expected_angle: float = aim.angle()
		var angle_error: float = absf(angle_difference(_player.rotation, expected_angle))
		_check(aim.length() > 100.0, "cursor at offset %s maps to a distant world point" % str(offset),
				"aim=%s" % aim)
		_check(angle_error < 0.01, "player +X axis points at cursor at screen offset %s" % str(offset),
				"rotation=%.4f expected=%.4f" % [_player.rotation, expected_angle])


# --- 7. Camera follow and limits -------------------------------------------

func _test_camera_follow_and_limits() -> void:
	_section("7/9 Camera follow, smoothing and room limits")
	_release_all()
	_player.teleport_to(Vector2.ZERO)
	await _step(3)

	var half_view: Vector2 = _player.get_viewport_rect().size * 0.5
	var bounds: Rect2 = _room.get_room_bounds()
	_check(_camera.limit_left == int(floorf(bounds.position.x))
			and _camera.limit_top == int(floorf(bounds.position.y))
			and _camera.limit_right == int(ceilf(bounds.end.x))
			and _camera.limit_bottom == int(ceilf(bounds.end.y)),
			"camera limits equal the room's outer wall bounds",
			"limits=(%d,%d,%d,%d) bounds=%s" % [_camera.limit_left, _camera.limit_top,
					_camera.limit_right, _camera.limit_bottom, bounds])

	var start_center: Vector2 = _camera.get_screen_center_position()
	_check(_approx(start_center.x, 0.0, 1.0) and _approx(start_center.y, 0.0, 1.0),
			"camera starts centred on the player", "center=%s" % start_center)

	Input.action_press("move_right")
	await _step(24)
	var cam_moving: Vector2 = _camera.get_screen_center_position()
	var player_moving: Vector2 = _player.global_position
	_check(cam_moving.x > 0.5, "camera starts following a moving player", "cam.x=%.2f" % cam_moving.x)
	_check(cam_moving.x < player_moving.x - 0.5,
			"camera lags behind while moving (smoothing active)",
			"cam.x=%.2f player.x=%.2f" % [cam_moving.x, player_moving.x])

	var previous: Vector2 = cam_moving
	var max_step: float = 0.0
	for _i in range(12):
		await _step(1)
		var current: Vector2 = _camera.get_screen_center_position()
		max_step = maxf(max_step, current.distance_to(previous))
		previous = current
	_check(max_step > 0.0 and max_step < _player.max_speed * DEFAULT_PHYSICS_DT + 0.5,
			"camera follows continuously at a bounded speed (no snapping)",
			"max_step=%.3f px/tick" % max_step)

	Input.action_release("move_right")
	await _step(75)
	var cam_settled: Vector2 = _camera.get_screen_center_position()
	_check(cam_settled.distance_to(_player.global_position) < 1.0,
			"camera settles onto a stopped player",
			"cam=%s player=%s" % [cam_settled, _player.global_position])

	# Drive into the right wall and wait until the camera has settled at its limit.
	_player.teleport_to(Vector2.ZERO)
	await _step(2)
	Input.action_press("move_right")
	await _step(360)
	await _step(75)
	var wall_center: Vector2 = _camera.get_screen_center_position()
	var wall_view := Rect2(wall_center - half_view, half_view * 2.0)
	_check(_approx(_player.global_position.x, 1240.0, 0.2),
			"player stops 16 px from the right wall face", "x=%.3f" % _player.global_position.x)
	_check(_approx(wall_center.x, bounds.end.x - half_view.x, 1.0),
			"camera is clamped at the right room limit",
			"center.x=%.2f expected=%.2f" % [wall_center.x, bounds.end.x - half_view.x])
	_check(bounds.grow(0.01).encloses(wall_view), "camera view stays inside room bounds at the right wall",
			"view=%s bounds=%s" % [wall_view, bounds])
	Input.action_release("move_right")
	await _step(2)

	# Top-left corner clamps the camera on both axes at once.
	_player.teleport_to(Vector2(-1240.0, -680.0))
	await _step(5)
	var corner_center: Vector2 = _camera.get_screen_center_position()
	var corner_view := Rect2(corner_center - half_view, half_view * 2.0)
	_check(_approx(corner_center.x, bounds.position.x + half_view.x, 1.0),
			"camera is clamped at the left room limit",
			"center.x=%.2f expected=%.2f" % [corner_center.x, bounds.position.x + half_view.x])
	_check(_approx(corner_center.y, bounds.position.y + half_view.y, 1.0),
			"camera is clamped at the top room limit",
			"center.y=%.2f expected=%.2f" % [corner_center.y, bounds.position.y + half_view.y])
	_check(bounds.grow(0.01).encloses(corner_view), "camera view stays inside room bounds at a corner",
			"view=%s bounds=%s" % [corner_view, bounds])


# --- 8. Wall corners and sliding -------------------------------------------

func _test_wall_corners() -> void:
	_section("8/9 Walls: collision, no creep, corner escape")
	var corners: Array = [
		{"name": "top-left", "start": Vector2(-1050, -520), "into": ["move_left", "move_up"],
			"expected": Vector2(-1240, -680), "out": ["move_right", "move_down"], "escape_dir": Vector2(1, 1)},
		{"name": "top-right", "start": Vector2(1050, -520), "into": ["move_right", "move_up"],
			"expected": Vector2(1240, -680), "out": ["move_left", "move_down"], "escape_dir": Vector2(-1, 1)},
		{"name": "bottom-left", "start": Vector2(-1050, 520), "into": ["move_left", "move_down"],
			"expected": Vector2(-1240, 680), "out": ["move_right", "move_up"], "escape_dir": Vector2(1, -1)},
		{"name": "bottom-right", "start": Vector2(1050, 520), "into": ["move_right", "move_down"],
			"expected": Vector2(1240, 680), "out": ["move_left", "move_up"], "escape_dir": Vector2(-1, -1)},
	]

	for entry in corners:
		var corner_name: String = entry["name"]
		var expected: Vector2 = entry["expected"]
		_release_all()
		_player.teleport_to(entry["start"])
		await _step(2)
		_press(entry["into"])
		await _step(180)
		_check(_player.global_position.distance_to(expected) < 0.3,
				"%s: player stops at wall clearance (corner + radius)" % corner_name,
				"pos=%s expected=%s" % [_player.global_position, expected])
		var overlap: String = _overlap_details(_player.global_position, 0.12)
		_check(overlap.is_empty(), "%s: player does not penetrate walls at rest" % corner_name, overlap)

		await _step(60)
		_check(_player.global_position.distance_to(expected) < 0.3,
				"%s: no creep while continuing to push into the corner" % corner_name,
				"pos=%s" % _player.global_position)
		_check(_player.state == PlayerController.State.IDLE,
				"%s: player is Idle while fully blocked" % corner_name)

		Input.action_release(entry["into"][0])
		Input.action_release(entry["into"][1])
		await _step(2)
		_press(entry["out"])
		await _step(30)
		_release_all()
		var delta: Vector2 = _player.global_position - expected
		var escape_dir: Vector2 = (entry["escape_dir"] as Vector2).normalized()
		_check(delta.dot(escape_dir) > 80.0,
				"%s: player leaves the corner freely after changing direction" % corner_name,
				"moved=%s" % delta)
		overlap = _overlap_details(_player.global_position, 0.12)
		_check(overlap.is_empty(), "%s: no overlap while escaping" % corner_name, overlap)

	# Slide along the top wall: push up+right from near the top-left area.
	_release_all()
	_player.teleport_to(Vector2(-1150.0, -560.0))
	await _step(2)
	_press(["move_up", "move_right"])
	await _step(200)
	_release_all()
	_check(_approx(_player.global_position.y, -680.0, 0.3),
			"wall slide: player stays pressed against the top wall", "y=%.3f" % _player.global_position.y)
	_check(_player.global_position.x > -800.0,
			"wall slide: player keeps sliding sideways along the wall instead of sticking",
			"x=%.2f" % _player.global_position.x)
	var slide_overlap: String = _overlap_details(_player.global_position, 0.12)
	_check(slide_overlap.is_empty(), "wall slide: no penetration", slide_overlap)


# --- 9. Obstacles: face, corner, sliding and random tour --------------------

func _test_obstacle_face_and_corner() -> void:
	_section("9a/9 Obstacles: face stop, corner stop, sliding")
	_release_all()

	# CorePillar occupies x:[410, 590], y:[-310, -130].
	_player.teleport_to(Vector2(160.0, -220.0))
	await _step(2)
	Input.action_press("move_right")
	await _step(150)
	_check(_approx(_player.global_position.x, 394.0, 0.25),
			"obstacle face stops the player at collider radius distance",
			"pos=%s expected.x=394.0" % _player.global_position)
	_check(_approx(_player.global_position.y, -220.0, 0.05),
			"obstacle face does not deflect a straight approach", "y=%.3f" % _player.global_position.y)
	_check(_player.state == PlayerController.State.IDLE, "player is Idle while blocked by the obstacle face")
	_check(_overlap_details(_player.global_position, 0.12).is_empty(), "no penetration at obstacle face")

	Input.action_press("move_down")
	await _step(60)
	_check(_player.global_position.y > -150.0,
			"player slides along the obstacle face when input gains a sideways component",
			"pos=%s" % _player.global_position)
	_check(_overlap_details(_player.global_position, 0.12).is_empty(), "no penetration while sliding along obstacle")
	_release_all()
	await _step(2)

	# Diagonal approach exactly into the pillar's top-left corner (410, -310).
	_player.teleport_to(Vector2(330.0, -390.0))
	await _step(2)
	Input.action_press("move_right")
	Input.action_press("move_down")
	await _step(120)
	var corner_contact: Vector2 = Vector2(410.0, -310.0) - Vector2(1.0, 1.0) * (PLAYER_RADIUS / sqrt(2.0))
	_check(_player.global_position.distance_to(corner_contact) < 0.35,
			"diagonal approach stops the circle exactly at an obstacle corner",
			"pos=%s expected=%s" % [_player.global_position, corner_contact])
	_check(_player.state == PlayerController.State.IDLE, "player is Idle while wedged against the obstacle corner")
	_check(_overlap_details(_player.global_position, 0.12).is_empty(), "no corner penetration at rest")

	# Release Down, keep Right: the slide projection must carry the player around the corner.
	Input.action_release("move_down")
	await _step(30)
	_check(_player.global_position.x > 420.0,
			"player escapes an obstacle corner when the input direction changes",
			"pos=%s" % _player.global_position)
	_check(_player.state == PlayerController.State.WALK, "player is back in Walk while escaping")
	_check(_overlap_details(_player.global_position, 0.12).is_empty(), "no penetration while rounding the corner")
	_release_all()
	await _step(2)


func _test_random_collision_tour() -> void:
	_section("9b/9 Deterministic collision tour (all walls and obstacles)")
	_check(_solids.size() == 10, "collision geometry is 10 axis-aligned rectangles", "found %d" % _solids.size())

	_release_all()
	_player.teleport_to(Vector2.ZERO)
	await _step(2)

	var directions: Array = [
		["move_right"], ["move_right", "move_down"], ["move_down"], ["move_left", "move_down"],
		["move_left"], ["move_left", "move_up"], ["move_up"], ["move_right", "move_up"],
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC0FFEE
	var total_ticks: int = 0
	var worst_overlap: float = 0.0
	var first_overlap: String = ""

	for _segment in range(32):
		_release_all()
		if rng.randf() > 0.12:
			var actions: Array = directions[rng.randi_range(0, directions.size() - 1)]
			_press(actions)
		var duration: int = rng.randi_range(15, 70)
		for _tick in range(duration):
			await _step(1)
			total_ticks += 1
			for rect in _solids:
				var depth: float = _penetration(_player.global_position, PLAYER_RADIUS, rect)
				worst_overlap = maxf(worst_overlap, depth)
				if depth > 0.12 and first_overlap.is_empty():
					first_overlap = "tick=%d pos=%s depth=%.3f px rect=%s" % [
						total_ticks, _player.global_position, depth, rect
					]
	_release_all()
	_check(first_overlap.is_empty(), "player never penetrates walls or obstacles during the tour", first_overlap)
	print("  tour: %d physics ticks, worst measured overlap %.4f px" % [total_ticks, worst_overlap])
