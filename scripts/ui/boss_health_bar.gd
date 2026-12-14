class_name BossHealthBar
extends CanvasLayer
## RE:CORE / Part 6: boss health bar at the bottom of the screen.
##
## Hidden until [method show_boss] is called (the DungeonManager does that when
## the player enters the boss room). It binds to the boss signals:
##   health_changed(current, maximum) - the fill follows the current HP; a pale
##                                      "damage lag" chunk drains shortly after;
##   phase_changed(phase)             - the phase label and colours switch to
##                                      the enraged phase-2 look;
##   died                             - the bar holds for HIDE_DELAY seconds,
##                                      then hides itself.
## The 50% phase threshold is marked with a vertical line on the bar.
## The layer uses PROCESS_MODE_ALWAYS so the bar does not freeze when a pause
## menu is open. All visuals are drawn procedurally by the "Bar" Control.

## Time the empty bar lingers after the boss died before hiding (s).
const HIDE_DELAY: float = 0.9
## How fast the fill catches up with the real HP ratio (1/s).
const FILL_SPEED: float = 5.0
## How fast the pale damage-lag chunk drains (1/s).
const LAG_SPEED: float = 0.9
## Pause before the damage-lag chunk starts draining after a hit (s).
const LAG_HOLD_TIME: float = 0.35

const PHASE_ONE_FILL: Color = Color(0.561, 0.373, 0.91, 1.0)
const PHASE_TWO_FILL: Color = Color(1.0, 0.31, 0.54, 1.0)
const PHASE_ONE_BORDER: Color = Color(0.66, 0.5, 0.95, 0.95)
const PHASE_TWO_BORDER: Color = Color(1.0, 0.45, 0.62, 0.95)
const TITLE_COLOR: Color = Color(0.93, 0.9, 1.0, 0.98)
const PHASE_TEXT_COLOR: Color = Color(0.72, 0.9, 1.0, 0.95)
const PHASE_TWO_TEXT_COLOR: Color = Color(1.0, 0.62, 0.72, 0.98)
const TRACK_COLOR: Color = Color(0.09, 0.065, 0.16, 1.0)
const FRAME_COLOR: Color = Color(0.02, 0.02, 0.06, 0.95)
const LAG_COLOR: Color = Color(1.0, 0.86, 0.88, 0.85)
const THRESHOLD_COLOR: Color = Color(1.0, 1.0, 1.0, 0.55)
const TITLE_BASELINE: float = 16.0
const BAR_TOP: float = 26.0
const BAR_HEIGHT: float = 22.0

@onready var _bar: Control = $Bar as Control

var _boss: Node = null
var _boss_name: String = "ХРАНИТЕЛЬ РУИН"
var _phase: int = 1
var _fill_ratio: float = 1.0
var _lag_ratio: float = 1.0
var _lag_hold: float = 0.0
var _hide_countdown: float = -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	if _bar != null:
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.visible = true
		_bar.draw.connect(_draw_bar)


func _process(delta: float) -> void:
	if not visible or _bar == null:
		return
	var target_ratio: float = 0.0
	var maximum: int = 0
	var current: int = 0
	if _boss != null and is_instance_valid(_boss):
		maximum = int(_boss.get("max_health"))
		current = int(_boss.get("health"))
		if maximum > 0:
			target_ratio = clampf(float(current) / float(maximum), 0.0, 1.0)
	if _hide_countdown >= 0.0:
		target_ratio = 0.0
	_fill_ratio = move_toward(_fill_ratio, target_ratio, delta * FILL_SPEED)
	if _lag_hold > 0.0:
		_lag_hold = maxf(_lag_hold - delta, 0.0)
	elif _lag_ratio > _fill_ratio:
		_lag_ratio = maxf(_fill_ratio, _lag_ratio - delta * LAG_SPEED)
	if _lag_ratio < _fill_ratio:
		_lag_ratio = _fill_ratio
	if _hide_countdown >= 0.0:
		_hide_countdown -= delta
		if _hide_countdown <= 0.0:
			hide_bar()
			return
	_bar.queue_redraw()


# --- Public API -------------------------------------------------------------

## Shows the bar for `boss_node` (BaseEnemy with health_changed / died and,
## optionally, phase_changed + get_display_name). Returns false for an invalid
## node or when the boss is already dead.
func show_boss(boss_node: Node) -> bool:
	if boss_node == null or not is_instance_valid(boss_node):
		return false
	if not boss_node.has_signal("health_changed") or not boss_node.has_signal("died"):
		return false
	if boss_node.has_method("is_dead") and boss_node.call("is_dead"):
		return false
	if _boss != boss_node:
		_disconnect_boss()
		_boss = boss_node
		boss_node.connect("health_changed", _on_boss_health_changed)
		boss_node.connect("died", _on_boss_died)
		if boss_node.has_signal("phase_changed"):
			boss_node.connect("phase_changed", _on_boss_phase_changed)
	if boss_node.has_method("get_display_name"):
		var title: String = String(boss_node.call("get_display_name"))
		if not title.is_empty():
			_boss_name = title.to_upper()
	if boss_node.get("phase") != null:
		_phase = int(boss_node.get("phase"))
	var maximum: int = int(boss_node.get("max_health"))
	var current: int = int(boss_node.get("health"))
	var ratio: float = clampf(float(current) / float(maxi(maximum, 1)), 0.0, 1.0)
	_fill_ratio = ratio
	_lag_ratio = ratio
	_lag_hold = 0.0
	_hide_countdown = -1.0
	visible = true
	if _bar != null:
		_bar.queue_redraw()
	return true


## Hides the bar and forgets the boss.
func hide_bar() -> void:
	_disconnect_boss()
	_boss = null
	_hide_countdown = -1.0
	visible = false


func is_active() -> bool:
	return visible and _boss != null and is_instance_valid(_boss)


## Boss currently shown (null when hidden).
func get_boss() -> Node:
	return _boss


## Phase currently displayed (1 or 2).
func get_displayed_phase() -> int:
	return _phase


## Smoothed fill ratio currently drawn (0..1).
func get_fill_ratio() -> float:
	return _fill_ratio


# --- Signal handlers --------------------------------------------------------

func _on_boss_health_changed(_current: int, _maximum: int) -> void:
	_lag_hold = LAG_HOLD_TIME


func _on_boss_died() -> void:
	_hide_countdown = HIDE_DELAY


func _on_boss_phase_changed(new_phase: int) -> void:
	_phase = new_phase


func _disconnect_boss() -> void:
	if _boss == null or not is_instance_valid(_boss):
		_boss = null
		return
	var handlers: Dictionary = {
		"health_changed": Callable(self, "_on_boss_health_changed"),
		"died": Callable(self, "_on_boss_died"),
		"phase_changed": Callable(self, "_on_boss_phase_changed"),
	}
	for signal_name in handlers.keys():
		if _boss.is_connected(signal_name, handlers[signal_name]):
			_boss.disconnect(signal_name, handlers[signal_name])


# --- Drawing (connected to Bar.draw) ----------------------------------------

func _draw_bar() -> void:
	if _bar == null:
		return
	var width: float = _bar.size.x
	var height: float = _bar.size.y
	var font: Font = _bar.get_theme_default_font()
	var enraged: bool = _phase >= 2
	var fill_color: Color = PHASE_TWO_FILL if enraged else PHASE_ONE_FILL
	var border_color: Color = PHASE_TWO_BORDER if enraged else PHASE_ONE_BORDER

	# 1. Title and phase label.
	_bar.draw_string(font, Vector2(2.0, TITLE_BASELINE), _boss_name, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, TITLE_COLOR)
	var phase_text: String = "ФАЗА 2 / 2  ·  ЯРОСТЬ" if enraged else "ФАЗА 1 / 2"
	_bar.draw_string(font, Vector2(0.0, TITLE_BASELINE), phase_text, HORIZONTAL_ALIGNMENT_RIGHT, width - 2.0, 13,
			PHASE_TWO_TEXT_COLOR if enraged else PHASE_TEXT_COLOR)

	# 2. Frame, track and damage-lag chunk.
	var bar_rect := Rect2(0.0, BAR_TOP, width, BAR_HEIGHT)
	_bar.draw_rect(bar_rect.grow(4.0), FRAME_COLOR, true)
	_bar.draw_rect(bar_rect, TRACK_COLOR, true)
	if _lag_ratio > _fill_ratio:
		_bar.draw_rect(Rect2(bar_rect.position, Vector2(width * _lag_ratio, BAR_HEIGHT)), LAG_COLOR, true)

	# 3. Fill with a lit top edge and a shaded bottom edge.
	var fill_width: float = width * clampf(_fill_ratio, 0.0, 1.0)
	if fill_width > 0.0:
		_bar.draw_rect(Rect2(bar_rect.position, Vector2(fill_width, BAR_HEIGHT)), fill_color, true)
		_bar.draw_rect(Rect2(bar_rect.position, Vector2(fill_width, BAR_HEIGHT * 0.32)), Color(1.0, 1.0, 1.0, 0.2), true)
		_bar.draw_rect(Rect2(bar_rect.position.x, bar_rect.position.y + BAR_HEIGHT * 0.72, fill_width, BAR_HEIGHT * 0.28),
				Color(0.0, 0.0, 0.0, 0.22), true)

	# 4. Segment marks every 10% and the 50% phase threshold.
	for index in range(1, 10):
		var x: float = width * float(index) / 10.0
		var is_threshold: bool = index == 5
		_bar.draw_line(Vector2(x, bar_rect.position.y), Vector2(x, bar_rect.end.y),
				THRESHOLD_COLOR if is_threshold else Color(1.0, 1.0, 1.0, 0.14), 2.0 if is_threshold else 1.0)
	# Small diamond marker above the 50% threshold.
	var marker_center := Vector2(width * 0.5, BAR_TOP - 6.0)
	_bar.draw_colored_polygon(PackedVector2Array([
		marker_center + Vector2(0.0, -5.0), marker_center + Vector2(5.0, 0.0),
		marker_center + Vector2(0.0, 5.0), marker_center + Vector2(-5.0, 0.0),
	]), border_color)

	# 5. Border and HP numbers.
	_bar.draw_rect(bar_rect, border_color, false, 2.0)
	var maximum: int = 0
	var current: int = 0
	if _boss != null and is_instance_valid(_boss):
		maximum = int(_boss.get("max_health"))
		current = int(_boss.get("health"))
	_bar.draw_string(font, Vector2(0.0, BAR_TOP + 16.0), "%d / %d" % [current, maximum],
			HORIZONTAL_ALIGNMENT_RIGHT, width - 8.0, 13, Color(1.0, 1.0, 1.0, 0.96))
