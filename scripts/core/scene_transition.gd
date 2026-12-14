extends CanvasLayer
## RE:CORE / Part 9 (final polish): smooth scene transition singleton
## (autoload "SceneTransition").
##
## Wraps SceneTree.change_scene_to_file() in a fade-to-black + small
## "ЗАГРУЗКА..." caption + fade-in, so Base <-> Dungeon and Menu -> Base
## switches never cut abruptly. The fade-out also asks AudioManager to fade the
## current music out (fade_out_bgm) so the audio and the picture cut cleanly.
##
## Public API:
##   change_scene(scene_path, fade_out = 0.35, fade_in = 0.35) -> int
##       Returns OK when the transition started, ERR_BUSY while another
##       transition is in flight and ERR_FILE_NOT_FOUND for a missing scene
##       (the current scene keeps running in that case).
##   is_transitioning() -> bool
## Signals: transition_started(scene_path), transition_finished(scene_path),
##          transition_failed(scene_path, error).
##
## The node runs with PROCESS_MODE_ALWAYS, so the transition completes even
## while the SceneTree is paused.

signal transition_started(scene_path: String)
signal transition_finished(scene_path: String)
signal transition_failed(scene_path: String, error: int)

## Fade-to-black duration (seconds).
const DEFAULT_FADE_OUT: float = 0.35
## Fade-from-black duration (seconds).
const DEFAULT_FADE_IN: float = 0.35
## Short hold on the fully black frame while the new scene settles (seconds).
const HOLD_TIME: float = 0.06
## Caption shown on the black screen.
const LOADING_TEXT: String = "ЗАГРУЗКА..."
## Backdrop colour (matches the project clear colour, slightly darker).
const BACKDROP_COLOR: Color = Color(0.02, 0.03, 0.06, 1.0)
const CAPTION_COLOR: Color = Color(0.56, 0.94, 0.9, 1.0)

var _overlay: ColorRect = null
var _caption: Label = null
var _tween: Tween = null
var _is_transitioning: bool = false
## True after the new scene was requested (fade-in phase): another transition
## may interrupt the fade-in, but never the fade-out before the scene swap.
var _scene_swapped: bool = false
var _pending_path: String = ""
var _last_error: int = OK


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()


func _build_overlay() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "FadeOverlay"
	_overlay.color = BACKDROP_COLOR
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.visible = false
	_overlay.modulate.a = 0.0
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_caption = Label.new()
	_caption.name = "LoadingCaption"
	_caption.text = LOADING_TEXT
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.modulate.a = 0.0
	_caption.add_theme_font_size_override("font_size", 22)
	_caption.add_theme_color_override("font_color", CAPTION_COLOR)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Consolas", "Courier New", "DejaVu Sans Mono", "monospace"])
	_caption.add_theme_font_override("font", font)
	add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Starts a fade-to-black scene change. Returns OK when the transition began.
func change_scene(scene_path: String, fade_out: float = DEFAULT_FADE_OUT, fade_in: float = DEFAULT_FADE_IN) -> int:
	# A fade-in of the scene that was just entered may be interrupted by the
	# next transition (e.g. a quick "new game" right after returning to the
	# menu); a fade-out before the scene swap may not.
	if _is_transitioning and not _scene_swapped:
		return ERR_BUSY
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		_last_error = ERR_FILE_NOT_FOUND
		push_error("[TRANSITION] Сцена не найдена: %s" % scene_path)
		return ERR_FILE_NOT_FOUND
	_is_transitioning = true
	_scene_swapped = false
	_last_error = OK
	_pending_path = scene_path
	_kill_tween()

	_overlay.visible = true
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	# When a fade-in is interrupted the overlay keeps its current alpha and
	# darkens again from there; a fresh transition starts from alpha 0.
	# Music fades out together with the picture (no abrupt audio cut).
	_fade_out_music(maxf(fade_out, 0.0))
	transition_started.emit(scene_path)

	var out_time: float = maxf(fade_out, 0.0)
	var in_time: float = maxf(fade_in, 0.0)
	_tween = create_tween()
	if out_time > 0.0:
		_tween.tween_property(_overlay, "modulate:a", 1.0, out_time) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.parallel().tween_property(_caption, "modulate:a", 1.0, out_time) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		_overlay.modulate.a = 1.0
		_caption.modulate.a = 1.0
	_tween.tween_callback(_swap_scene)
	_tween.tween_interval(HOLD_TIME)
	if in_time > 0.0:
		_tween.tween_property(_overlay, "modulate:a", 0.0, in_time) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.parallel().tween_property(_caption, "modulate:a", 0.0, in_time) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(_finish)
	return OK


## True while a fade / scene swap is in flight.
func is_transitioning() -> bool:
	return _is_transitioning


## True while a new change_scene() call would be rejected: the fade-out before
## the scene swap is still running. During the fade-in of the new scene a new
## transition is accepted (it interrupts the fade-in), so callers that only
## want to ignore repeated clicks check this, not is_transitioning().
func is_busy() -> bool:
	return _is_transitioning and not _scene_swapped


## Error code of the last transition attempt (OK when it started / finished).
func get_last_error() -> int:
	return _last_error


func _fade_out_music(fade_time: float) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio == null:
		return
	if audio.has_method("fade_out_bgm"):
		audio.call("fade_out_bgm", fade_time)
	elif audio.has_method("stop_bgm"):
		audio.call("stop_bgm", fade_time)


func _swap_scene() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	_scene_swapped = true
	var error: int = tree.change_scene_to_file(_pending_path)
	if error != OK:
		_last_error = error
		push_error("[TRANSITION] Не удалось загрузить сцену '%s' (код %d)." % [_pending_path, error])
		transition_failed.emit(_pending_path, error)


func _finish() -> void:
	_kill_tween()
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.modulate.a = 0.0
	_caption.modulate.a = 0.0
	_is_transitioning = false
	_scene_swapped = false
	var finished_path: String = _pending_path
	_pending_path = ""
	transition_finished.emit(finished_path)


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
