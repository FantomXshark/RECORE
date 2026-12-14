extends Control
## RE:CORE / Part 8: main menu (scenes/ui/main_menu.tscn, the project's main scene).
##
## First screen on launch. Layout (1280x720 design space):
##   - animated procedural background (menu_background.gd): night sky, the
##     glowing Раскол with rune rings, the ruins and rising embers;
##   - left column: the RE:CORE logo, tagline, four buttons and a status line.
##
## Buttons:
##   "Новая игра" - if a save exists asks for confirmation, then calls
##                  SaveManager.start_new_game() (resets the profile, deletes
##                  the old save and writes a fresh one) and goes to the base;
##                  with no save it starts immediately;
##   "Продолжить" - enabled only while savegame.json exists; loads it through
##                  SaveManager.load_game() and goes to the base;
##   "Настройки"  - opens the volume panel (Master / Music / SFX sliders).
##                  Changes are applied immediately by AudioManager through
##                  SaveManager.set_setting(); they are written to the save when
##                  a profile exists, otherwise kept in memory and stored with
##                  the first autosave of the new game (changing sliders never
##                  creates a savegame.json on its own);
##   "Выход"      - closes the game.
##
## Music: AudioManager.play_bgm("menu") on _ready(); the base hub switches to
## "base" when the scene changes. Esc closes the confirmation / settings
## overlay. Public helpers for tests: start_new_game(), continue_game(),
## is_continue_available(), is_settings_open(), is_confirm_open(),
## get_status_text().

const BASE_HUB_SCENE_PATH: String = "res://scenes/base/base_hub.tscn"
const MENU_BGM: String = "menu"
const VOLUME_KEYS: Array[String] = ["master_volume", "music_volume", "sfx_volume"]
const VOLUME_LABELS: Dictionary = {
	"master_volume": "Общая громкость",
	"music_volume": "Музыка",
	"sfx_volume": "Звуки",
}

@onready var _new_game_button: Button = $MenuColumn/NewGameButton
@onready var _continue_button: Button = $MenuColumn/ContinueButton
@onready var _settings_button: Button = $MenuColumn/SettingsButton
@onready var _quit_button: Button = $MenuColumn/QuitButton
@onready var _status_label: Label = $MenuColumn/StatusLabel
@onready var _settings_overlay: Control = $SettingsOverlay
@onready var _back_button: Button = $SettingsOverlay/Panel/Margin/Layout/BackButton
@onready var _confirm_overlay: Control = $ConfirmOverlay
@onready var _confirm_button: Button = $ConfirmOverlay/Panel/Margin/Layout/Buttons/ConfirmButton
@onready var _cancel_button: Button = $ConfirmOverlay/Panel/Margin/Layout/Buttons/CancelButton

var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}
var _audio: Node = null
var _save_manager: Node = null
var _busy: bool = false


func _ready() -> void:
	# One shared theme: monospace font, teal / violet accents, dark panels.
	theme = RecoreUITheme.make_theme()
	_audio = get_node_or_null("/root/AudioManager")
	_save_manager = get_node_or_null("/root/SaveManager")
	_sliders = {
		"master_volume": get_node("SettingsOverlay/Panel/Margin/Layout/MasterRow/MasterSlider"),
		"music_volume": get_node("SettingsOverlay/Panel/Margin/Layout/MusicRow/MusicSlider"),
		"sfx_volume": get_node("SettingsOverlay/Panel/Margin/Layout/SfxRow/SfxSlider"),
	}
	_value_labels = {
		"master_volume": get_node("SettingsOverlay/Panel/Margin/Layout/MasterRow/MasterValue"),
		"music_volume": get_node("SettingsOverlay/Panel/Margin/Layout/MusicRow/MusicValue"),
		"sfx_volume": get_node("SettingsOverlay/Panel/Margin/Layout/SfxRow/SfxValue"),
	}
	_connect_buttons()
	_settings_overlay.visible = false
	_confirm_overlay.visible = false
	for key in VOLUME_KEYS:
		(_sliders[key] as HSlider).value_changed.connect(_on_volume_changed.bind(key))
	_refresh()
	_play_menu_music()
	_grab_initial_focus.call_deferred()
	print("[MENU] Главное меню открыто: %s." % ("сохранение найдено" if _has_save() else "сохранений нет"))


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _confirm_overlay.visible:
		_close_confirm()
		get_viewport().set_input_as_handled()
	elif _settings_overlay.visible:
		_close_settings()
		get_viewport().set_input_as_handled()


func _connect_buttons() -> void:
	_new_game_button.pressed.connect(_on_new_game_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_settings_button.pressed.connect(_on_settings_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_back_button.pressed.connect(_close_settings)
	_confirm_button.pressed.connect(_on_confirm_new_game)
	_cancel_button.pressed.connect(_close_confirm)


func _grab_initial_focus() -> void:
	if _new_game_button != null and is_inside_tree():
		_new_game_button.grab_focus()


# --- Public state (also used by tests) -------------------------------------------

## True when a savegame.json exists and "Продолжить" is available.
func is_continue_available() -> bool:
	return _has_save() and not _continue_button.disabled


func is_settings_open() -> bool:
	return _settings_overlay != null and _settings_overlay.visible


func is_confirm_open() -> bool:
	return _confirm_overlay != null and _confirm_overlay.visible


func get_status_text() -> String:
	return _status_label.text if _status_label != null else ""


## Starts a fresh profile and moves to the base hub. Returns false on failure.
func start_new_game() -> bool:
	if _busy:
		return false
	_click()
	if _save_manager != null:
		if not _save_manager.start_new_game():
			_set_status("Не удалось создать новое сохранение: %s" % String(_save_manager.get_last_error()), RecoreUITheme.COLOR_DANGER)
			return false
		print("[MENU] Новая игра: профиль сброшен, загружается база.")
	_go_to_base()
	return true


## Loads the existing save and moves to the base hub. Returns false on failure.
func continue_game() -> bool:
	if _busy:
		return false
	_click()
	if _save_manager == null:
		_set_status("Система сохранений недоступна.", RecoreUITheme.COLOR_DANGER)
		return false
	if not _save_manager.has_save():
		_refresh()
		_set_status("Сохранение не найдено — начните новую игру.", RecoreUITheme.COLOR_DANGER)
		return false
	if not _save_manager.load_game():
		_refresh()
		_set_status("Не удалось загрузить сохранение: %s" % String(_save_manager.get_last_error()), RecoreUITheme.COLOR_DANGER)
		return false
	print("[MENU] Продолжение игры: прогресс загружен, загружается база.")
	_go_to_base()
	return true


# --- Internal helpers -------------------------------------------------------------

func _has_save() -> bool:
	return _save_manager != null and _save_manager.has_save()


func _play_menu_music() -> void:
	if _audio != null and _audio.has_method("play_bgm"):
		_audio.play_bgm(MENU_BGM)


func _click() -> void:
	if _audio != null and _audio.has_method("play_sfx"):
		_audio.play_sfx("ui_click")


func _refresh() -> void:
	var has_save: bool = _has_save()
	_continue_button.disabled = not has_save
	_continue_button.tooltip_text = "Загрузить сохранённый прогресс" if has_save \
			else "Сохранение не найдено — начните новую игру"
	if has_save:
		_set_status(_profile_summary(), RecoreUITheme.COLOR_TEXT_DIM)
	else:
		_set_status("Сохранений пока нет. Начните новую игру.", RecoreUITheme.COLOR_TEXT_DIM)


func _profile_summary() -> String:
	var level: int = 1
	var progression: Node = get_node_or_null("/root/Progression")
	if progression != null and progression.get("level") != null:
		level = int(progression.level)
	var unlocked: int = 0
	if _save_manager != null and _save_manager.get("unlocked_lore") != null:
		unlocked = (_save_manager.unlocked_lore as Array).size()
	return "Сохранённый профиль: уровень %d · записей Архива: %d / %d" % [level, unlocked, ArchiveEntries.count()]


func _set_status(text: String, color: Color) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)


func _go_to_base() -> void:
	if _busy:
		return
	_busy = true
	var tree: SceneTree = get_tree()
	if tree == null:
		_busy = false
		return
	# Part 9: fade to black (the menu music fades out with it) before the scene
	# change, so starting / continuing a game never cuts abruptly.
	var transition: Node = get_node_or_null("/root/SceneTransition")
	var error: int = OK
	if transition != null and transition.has_method("change_scene"):
		error = int(transition.call("change_scene", BASE_HUB_SCENE_PATH))
	else:
		# change_scene_to_file() is deferred to the end of the frame by Godot.
		error = tree.change_scene_to_file(BASE_HUB_SCENE_PATH)
	if error != OK:
		_busy = false
		_set_status("Не удалось загрузить базу (код %d)." % error, RecoreUITheme.COLOR_DANGER)
		push_error("[MENU] Не удалось загрузить сцену базы '%s' (код %d)." % [BASE_HUB_SCENE_PATH, error])


# --- Button handlers ---------------------------------------------------------------

func _on_new_game_pressed() -> void:
	_click()
	if _has_save():
		_open_confirm()
	else:
		start_new_game()


func _on_continue_pressed() -> void:
	continue_game()


func _on_settings_pressed() -> void:
	_click()
	_open_settings()


func _on_quit_pressed() -> void:
	_click()
	print("[MENU] Выход из игры.")
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.quit()


# --- Confirmation overlay -----------------------------------------------------------

func _open_confirm() -> void:
	_confirm_overlay.visible = true
	_cancel_button.grab_focus()


func _close_confirm() -> void:
	if _confirm_overlay.visible:
		_confirm_overlay.visible = false
		_new_game_button.grab_focus()


func _on_confirm_new_game() -> void:
	_confirm_overlay.visible = false
	start_new_game()


# --- Settings overlay ---------------------------------------------------------------

func _open_settings() -> void:
	_sync_sliders_from_settings()
	_settings_overlay.visible = true
	_back_button.grab_focus()


func _close_settings() -> void:
	if not _settings_overlay.visible:
		return
	_settings_overlay.visible = false
	_new_game_button.grab_focus()


func _sync_sliders_from_settings() -> void:
	var settings: Dictionary = SaveManager.DEFAULT_SETTINGS
	if _save_manager != null and typeof(_save_manager.get("settings")) == TYPE_DICTIONARY:
		settings = _save_manager.settings
	for key in VOLUME_KEYS:
		var slider := _sliders[key] as HSlider
		var linear: float = clampf(float(settings.get(key, 1.0)), 0.0, 1.0)
		slider.set_value_no_signal(roundf(linear * 100.0))
		_update_value_label(key, slider.value)


func _on_volume_changed(value: float, key: String) -> void:
	var linear: float = clampf(value / 100.0, 0.0, 1.0)
	_update_value_label(key, value)
	if _save_manager != null:
		# Persist immediately only when a profile exists; without a save the
		# value lives in SaveManager.settings and is written by the first
		# autosave of the new game (a slider must not create a savegame.json).
		_save_manager.set_setting(key, linear, _has_save())
	elif _audio != null and _audio.has_method("set_bus_volume"):
		var bus_name: String = "Master" if key == "master_volume" else ("Music" if key == "music_volume" else "SFX")
		_audio.set_bus_volume(bus_name, linear)


func _update_value_label(key: String, value: float) -> void:
	var label: Label = _value_labels.get(key) as Label
	if label == null:
		return
	label.text = "%d%%" % int(roundf(value))
	label.add_theme_color_override("font_color",
			RecoreUITheme.COLOR_ACCENT_TEAL_BRIGHT if value > 0.0 else RecoreUITheme.COLOR_TEXT_DISABLED)
