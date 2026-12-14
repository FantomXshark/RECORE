class_name BaseHub
extends Node2D
## RE:CORE / Part 7: the player's base "Убежище руин" (scenes/base/base_hub.tscn).
##
## The base is the safe hub between expeditions:
##   - no enemies, full HP on arrival, the player always starts the game here;
##   - five interactive stations (HubStation nodes in "Stations"):
##       core     - Ядро: управление модулями (CoreUI);
##       workshop - Мастерская: крафт/улучшения (stub popup for now);
##       storage  - Хранилище: инвентарь (InventoryUI);
##       terminal - Терминал: выбор подземелья и старт экспедиции;
##       archive  - Архив: сюжетные записи (ArchiveUI, scenes/ui/archive_ui.tscn);
##   - audio (Part 8): entering the hub cross-fades the BGM to "base".
##   - E interacts with the nearest station in range (the stations are in the
##     "interactables" group, so the PlayerController does not cast the slot-1
##     ability near them); the HUD shows "[E] Станция — описание";
##   - the room is drawn procedurally in _draw() in the style of the Forgotten
##     Ruins, but lighter and warmer (sandstone walls, rugs, windows, lanterns,
##     a glowing core crystal).
##
## Expedition flow: the terminal emits [signal expedition_requested]; this node
## saves the progress, stores the seed / room count in DungeonManager's pending
## launch fields and changes the scene to the dungeon. Death and the exit
## portal in the dungeon lead back here (DungeonManager).
##
## The hub autosaves (SaveManager.autosave("base_enter")) right after it is
## entered, so returning from a dungeon - alive or dead - never loses the
## global progress or the items picked up in the dungeon.

signal station_activated(station_id: String)
signal expedition_started(seed_value: int, room_count: int)

const GROUP_HUB: StringName = &"base_hub"
const DUNGEON_SCENE_PATH: String = "res://scenes/dungeons/dungeon_scene.tscn"

# --- Room geometry -----------------------------------------------------------
const ROOM_SIZE := Vector2(1536.0, 1024.0)
const WALL: float = 56.0
const PLAYER_START := Vector2(768.0, 840.0)
## Corner pillars: [world centre]. One collider is added for each.
const PILLARS: Array[Vector2] = [
	Vector2(140.0, 146.0), Vector2(1396.0, 146.0),
	Vector2(140.0, 890.0), Vector2(1396.0, 890.0),
]
const PILLAR_SIZE: float = 44.0
## Lantern posts: [world base position].
const LANTERNS: Array[Vector2] = [
	Vector2(548.0, 168.0), Vector2(988.0, 168.0),
	Vector2(470.0, 540.0), Vector2(1066.0, 540.0),
]
## Windows on the top wall: [x, width, height].
const WINDOW_HEIGHT: float = 42.0
const WINDOWS: Array[float] = [436.0, 600.0, 936.0, 1100.0]

# --- Palette (warmer and lighter than the dungeon) ---------------------------
const FLOOR_A := Color("6a6076")
const FLOOR_B := Color("766b82")
const FLOOR_GROUT := Color("5c5369")
const FLOOR_MOSS := Color("6f8a63")
const WALL_COLOR := Color("4b405a")
const WALL_HIGHLIGHT := Color("93859f")
const WALL_DARK := Color("332b43")
const WALL_SHADOW := Color("1f1a2e")
const PILLAR_COLOR := Color("6c5f7c")
const PILLAR_LIGHT := Color("9a8caa")
const PILLAR_DARK := Color("3d3450")
const WOOD_DARK := Color("4a3228")
const WOOD := Color("7a563e")
const WOOD_LIGHT := Color("a47a56")
const BRONZE := Color("b98a4a")
const BRONZE_LIGHT := Color("ffd27d")
const RUG_BORDER := Color("2f5f66")
const RUG_DARK := Color("244a52")
const RUG_MAIN := Color("3a7c80")
const RUG_ACCENT := Color("7fd4c4")
const RUNNER_BORDER := Color("6e3a4c")
const RUNNER_MAIN := Color("8c4a5c")
const RUNNER_ACCENT := Color("d98a6a")
const WINDOW_GLOW := Color(1.0, 0.9, 0.66, 0.95)
const WINDOW_FRAME := Color("332b43")
const SHAFT_COLOR := Color(1.0, 0.86, 0.6, 0.055)
const SEAL_CYAN := Color(0.37, 0.88, 0.83, 1.0)
const LIGHT_TEXTURE_PATH: String = "res://assets/sprites/light_radial.png"

const WORKSHOP_TEXT: String = "Мастерская пока закрыта на ремонт.\n\nЗдесь появится крафт и улучшение снаряжения за металлолом и энергоячейки. Рецепты будут открываться по мере прохождения — следите за Архивом."
## Part 8: BGM track of the base hub (AudioManager.TRACKS key).
const BASE_BGM: String = "base"

@onready var _player: PlayerController = $Player as PlayerController
@onready var _stations_root: Node2D = $Stations
@onready var _lights_root: Node2D = $Lights
@onready var _prompt_label: Label = $HUD/PromptLabel
@onready var _progress_label: Label = $HUD/ProgressLabel
@onready var _save_label: Label = $HUD/SaveLabel
@onready var _core_ui: CanvasLayer = $CoreUI as CanvasLayer
@onready var _inventory_ui: CanvasLayer = $InventoryUI as CanvasLayer
@onready var _progression_ui: CanvasLayer = $ProgressionUI as CanvasLayer
@onready var _terminal_ui: CanvasLayer = $TerminalUI as CanvasLayer
@onready var _popup_ui: CanvasLayer = $PopupUI as CanvasLayer
## Part 8: Archive UI (sci-fi reader for the unlocked lore entries).
@onready var _archive_ui: CanvasLayer = get_node_or_null("ArchiveUI") as CanvasLayer

var _progression: ProgressionSystem = null
var _save_manager: Node = null
var _stations: Array[HubStation] = []
var _nearest_station: HubStation = null
var _save_label_time_left: float = 0.0
var _walls_body: StaticBody2D = null
## Physics frame until which station interaction is ignored. Set when a stub
## popup is closed with E, so the same key press cannot reopen the station.
var _interact_locked_until_frame: int = -1


func _ready() -> void:
	add_to_group(GROUP_HUB)
	_progression = get_node_or_null("/root/Progression") as ProgressionSystem
	_save_manager = get_node_or_null("/root/SaveManager")
	_collect_stations()
	_build_walls()
	_build_lights()
	_place_player()
	_connect_ui()
	_connect_progression()
	_play_base_music()
	_update_progress_hud()
	_update_prompt()
	if _save_manager != null:
		if not _save_manager.game_saved.is_connected(_on_game_saved):
			_save_manager.game_saved.connect(_on_game_saved)
		# Deferred: current_scene is assigned only after this _ready() returns,
		# and SaveManager autosaves only while a real game scene is running.
		_autosave_on_enter.call_deferred()
	queue_redraw()


func _exit_tree() -> void:
	if _save_manager != null and _save_manager.game_saved.is_connected(_on_game_saved):
		_save_manager.game_saved.disconnect(_on_game_saved)


func _process(delta: float) -> void:
	if _save_label_time_left > 0.0:
		_save_label_time_left -= delta
		if _save_label_time_left <= 0.0:
			_save_label_time_left = 0.0
			if _save_label != null:
				_save_label.text = ""


func _physics_process(_delta: float) -> void:
	var nearest: HubStation = _find_nearest_station()
	if nearest != _nearest_station:
		_nearest_station = nearest
		_update_prompt()
	if _nearest_station != null and Input.is_action_just_pressed("interact") \
			and Engine.get_physics_frames() >= _interact_locked_until_frame:
		activate_station(_nearest_station.station_id)


# --- Public API ----------------------------------------------------------------

## All station nodes of the hub in scene order.
func get_stations() -> Array[HubStation]:
	return _stations.duplicate()


## Station node by id, or null.
func get_station(station_id: String) -> HubStation:
	for station in _stations:
		if station.station_id == station_id:
			return station
	return null


## The station the player is currently in range of (the closest one), or null.
func get_nearest_station() -> HubStation:
	return _find_nearest_station()


## Runs the action of a station (what pressing E does in range). Returns false
## for an unknown id.
func activate_station(station_id: String) -> bool:
	var handled: bool = true
	match station_id:
		"core":
			if _core_ui != null and _core_ui.has_method("open"):
				_core_ui.call("open")
			print("[BASE] Станция «Ядро»: управление модулями.")
		"storage":
			if _inventory_ui != null and _inventory_ui.has_method("open"):
				_inventory_ui.call("open")
			print("[BASE] Станция «Хранилище»: инвентарь.")
		"terminal":
			if _terminal_ui != null and _terminal_ui.has_method("open"):
				_terminal_ui.call("open")
			print("[BASE] Станция «Терминал»: выбор экспедиции.")
		"workshop":
			_open_popup("Мастерская", WORKSHOP_TEXT, station_id)
		"archive":
			if _archive_ui != null and _archive_ui.has_method("open"):
				_archive_ui.call("open")
			print("[BASE] Станция «Архив»: открытие записей.")
		_:
			handled = false
	if handled:
		station_activated.emit(station_id)
	return handled


## True while any modal UI of the hub is open (the tree is paused then).
func is_modal_open() -> bool:
	for menu in [_core_ui, _inventory_ui, _progression_ui, _terminal_ui, _popup_ui, _archive_ui]:
		if menu != null and menu.has_method("is_open") and bool(menu.call("is_open")):
			return true
	return false


# --- Setup -------------------------------------------------------------------

func _collect_stations() -> void:
	_stations.clear()
	if _stations_root == null:
		return
	for child in _stations_root.get_children():
		if child is HubStation:
			_stations.append(child as HubStation)


func _place_player() -> void:
	if _player == null:
		return
	# The base is a safe zone: always arrive with full health.
	if _player.is_dead():
		_player.revive()
	else:
		_player.heal(_player.max_health)
	_player.configure_camera_limits(Rect2(Vector2.ZERO, ROOM_SIZE))
	_player.teleport_to(PLAYER_START)


func _connect_ui() -> void:
	if _terminal_ui != null and _terminal_ui.has_signal("expedition_requested"):
		if not _terminal_ui.is_connected("expedition_requested", _on_expedition_requested):
			_terminal_ui.connect("expedition_requested", _on_expedition_requested)
	if _popup_ui != null and _popup_ui.has_signal("closed"):
		if not _popup_ui.is_connected("closed", _on_popup_closed):
			_popup_ui.connect("closed", _on_popup_closed)
	# Part 8: closing the Archive with E must not reopen the station at once.
	if _archive_ui != null and _archive_ui.has_signal("closed"):
		if not _archive_ui.is_connected("closed", _on_popup_closed):
			_archive_ui.connect("closed", _on_popup_closed)


## The E press that closes a stub popup must not reopen the station on the very
## next physics tick: block station interaction for a few physics frames.
func _on_popup_closed() -> void:
	_interact_locked_until_frame = Engine.get_physics_frames() + 3


func _connect_progression() -> void:
	if _progression == null:
		return
	if not _progression.xp_changed.is_connected(_on_progression_changed):
		_progression.xp_changed.connect(_on_progression_changed)
	if not _progression.skill_points_changed.is_connected(_on_progression_points_changed):
		_progression.skill_points_changed.connect(_on_progression_points_changed)
	if not _progression.skills_changed.is_connected(_on_progression_skills_changed):
		_progression.skills_changed.connect(_on_progression_skills_changed)


## Part 8: cross-fades the BGM to the calm base track (no-op when the base
## track already plays, e.g. when returning from the dungeon menu screens).
## Part 9: the hub is entered through a fade-to-black, so the track fades in
## softly instead of starting at full volume.
func _play_base_music() -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio == null:
		return
	if audio.has_method("fade_in_bgm"):
		audio.call("fade_in_bgm", BASE_BGM)
	elif audio.has_method("play_bgm"):
		audio.call("play_bgm", BASE_BGM)


func _open_popup(title: String, body: String, station_id: String) -> void:
	var text: String = body
	if station_id == "workshop" and _save_manager != null:
		text += "\n\nОткрыто рецептов: %d." % (_save_manager.get("opened_recipes") as Array).size()
	if _popup_ui != null and _popup_ui.has_method("open"):
		_popup_ui.call("open", title, text)
	print("[BASE] Станция «%s»: %s." % [title, "заглушка"])


# --- Walls and lights ----------------------------------------------------------

## Perimeter walls and corner pillars as one StaticBody2D on the World layer.
func _build_walls() -> void:
	if _walls_body != null:
		return
	_walls_body = StaticBody2D.new()
	_walls_body.name = "Walls"
	_walls_body.collision_layer = 1
	_walls_body.collision_mask = 0
	add_child(_walls_body)
	move_child(_walls_body, 0)
	var rects: Array[Rect2] = [
		Rect2(0.0, 0.0, ROOM_SIZE.x, WALL),
		Rect2(0.0, ROOM_SIZE.y - WALL, ROOM_SIZE.x, WALL),
		Rect2(0.0, 0.0, WALL, ROOM_SIZE.y),
		Rect2(ROOM_SIZE.x - WALL, 0.0, WALL, ROOM_SIZE.y),
	]
	for pillar in PILLARS:
		rects.append(Rect2(pillar - Vector2(PILLAR_SIZE, PILLAR_SIZE) * 0.5,
				Vector2(PILLAR_SIZE, PILLAR_SIZE)))
	for index in range(rects.size()):
		var rect: Rect2 = rects[index]
		var shape := RectangleShape2D.new()
		shape.size = rect.size
		var collision := CollisionShape2D.new()
		collision.name = "Collision_%02d" % index
		collision.shape = shape
		collision.position = rect.get_center()
		_walls_body.add_child(collision)


## Warm and teal point lights with the shared radial light texture.
func _build_lights() -> void:
	if _lights_root == null or not ResourceLoader.exists(LIGHT_TEXTURE_PATH):
		return
	var light_texture := load(LIGHT_TEXTURE_PATH) as Texture2D
	if light_texture == null:
		return
	var definitions: Array[Dictionary] = [
		# [position, colour, energy, texture scale]
		{"pos": Vector2(768.0, 236.0), "color": Color(0.45, 0.93, 0.87), "energy": 1.0, "scale": 5.2},
		{"pos": Vector2(1236.0, 196.0), "color": Color(0.5, 0.85, 1.0), "energy": 0.75, "scale": 3.4},
		{"pos": Vector2(300.0, 186.0), "color": Color(1.0, 0.74, 0.45), "energy": 0.8, "scale": 3.4},
		{"pos": Vector2(215.0, 672.0), "color": Color(1.0, 0.78, 0.5), "energy": 0.7, "scale": 3.2},
		{"pos": Vector2(1322.0, 672.0), "color": Color(1.0, 0.78, 0.5), "energy": 0.7, "scale": 3.2},
		{"pos": Vector2(768.0, 900.0), "color": Color(1.0, 0.8, 0.55), "energy": 0.6, "scale": 3.4},
	]
	for lantern in LANTERNS:
		definitions.append({"pos": lantern + Vector2(0.0, -64.0), "color": Color(1.0, 0.8, 0.52), "energy": 0.75, "scale": 2.8})
	for definition in definitions:
		var light := PointLight2D.new()
		light.texture = light_texture
		light.color = definition["color"]
		light.energy = float(definition["energy"])
		light.texture_scale = float(definition["scale"])
		light.position = definition["pos"]
		_lights_root.add_child(light)


# --- HUD -----------------------------------------------------------------------

func _update_prompt() -> void:
	if _prompt_label == null:
		return
	if _nearest_station != null:
		_prompt_label.text = _nearest_station.get_prompt_text()
		_prompt_label.add_theme_color_override("font_color", _nearest_station.accent_color.lightened(0.25))
	else:
		_prompt_label.text = ""


func _update_progress_hud() -> void:
	if _progress_label == null or _progression == null:
		return
	var needed: int = _progression.xp_to_next()
	var xp_text: String = ("Опыт %d / %d" % [_progression.xp, needed]) if needed > 0 else "Максимальный уровень"
	var points_text: String = ("Очки навыков: %d" % _progression.skill_points) if _progression.skill_points > 0 else "Очки навыков: 0"
	_progress_label.text = "Ур. %d  ·  %s  ·  %s" % [_progression.level, xp_text, points_text]
	_progress_label.add_theme_color_override("font_color",
			Color("ffe08a") if _progression.skill_points > 0 else Color(1.0, 0.85, 0.55, 0.95))


func _on_progression_changed(_xp: int, _xp_needed: int, _level: int) -> void:
	_update_progress_hud()


func _on_progression_points_changed(_points: int) -> void:
	_update_progress_hud()


func _on_progression_skills_changed() -> void:
	_update_progress_hud()


func _on_game_saved(reason: String) -> void:
	if _save_label == null:
		return
	var reason_text: String = ""
	match reason:
		"base_enter":
			reason_text = "вход на базу"
		"expedition_start":
			reason_text = "старт экспедиции"
		"level_up":
			reason_text = "новый уровень"
		"skill_unlocked":
			reason_text = "изучен навык"
		"recipe_unlocked":
			reason_text = "открыт рецепт"
		"manual":
			reason_text = "ручное сохранение"
		"quit":
			reason_text = "выход из игры"
		_:
			reason_text = reason
	_save_label.text = "✓ Сохранено (%s)" % reason_text
	_save_label_time_left = 2.6


func _autosave_on_enter() -> void:
	if _save_manager != null:
		_save_manager.autosave("base_enter")


# --- Expedition ----------------------------------------------------------------

func _on_expedition_requested(seed_value: int, room_count: int) -> void:
	# Part 9: a transition already in flight (fade to black) ignores repeats,
	# so a double click on the terminal cannot reset the pending launch.
	var transition: Node = get_node_or_null("/root/SceneTransition")
	if transition != null and transition.has_method("is_busy") and bool(transition.call("is_busy")):
		return
	if _save_manager != null:
		_save_manager.autosave("expedition_start")
	DungeonManager.pending_launch = true
	DungeonManager.pending_seed = seed_value
	DungeonManager.pending_room_count = room_count
	expedition_started.emit(seed_value, room_count)
	print("[BASE] Экспедиция: seed=%s, комнат=%s. Переход в подземелье..." % [
		"случайный" if seed_value == 0 else str(seed_value),
		"случайно" if room_count == 0 else str(room_count),
	])
	var error: int = _change_scene_with_fade(DUNGEON_SCENE_PATH)
	if error != OK:
		DungeonManager.pending_launch = false
		DungeonManager.pending_seed = 0
		DungeonManager.pending_room_count = 0
		push_error("[BASE] Не удалось загрузить сцену подземелья: код %d." % error)


## Part 9: changes the scene through the SceneTransition autoload (fade to
## black + music fade-out). Falls back to an instant change when the autoload
## is not available (isolated tool scenes).
func _change_scene_with_fade(scene_path: String) -> int:
	var transition: Node = get_node_or_null("/root/SceneTransition")
	if transition != null and transition.has_method("change_scene"):
		return int(transition.call("change_scene", scene_path))
	var tree: SceneTree = get_tree()
	if tree == null:
		return ERR_UNAVAILABLE
	return tree.change_scene_to_file(scene_path)


# --- Station lookup ------------------------------------------------------------

func _find_nearest_station() -> HubStation:
	if _player == null or _stations.is_empty():
		return null
	var best: HubStation = null
	var best_distance: float = INF
	for station in _stations:
		if not station.is_player_in_range():
			continue
		var distance: float = station.global_position.distance_to(_player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = station
	return best


# --- Procedural room visuals -----------------------------------------------------

func _draw() -> void:
	_draw_floor()
	_draw_floor_details()
	_draw_rugs()
	_draw_light_shafts()
	_draw_walls()
	_draw_windows()
	_draw_gate()
	_draw_pillars()
	_draw_lanterns()


func _draw_floor() -> void:
	var tiles_x: int = int(ROOM_SIZE.x / 128.0)
	var tiles_y: int = int(ROOM_SIZE.y / 128.0)
	for ty in range(tiles_y):
		for tx in range(tiles_x):
			var color: Color = FLOOR_A if (tx + ty) % 2 == 0 else FLOOR_B
			draw_rect(Rect2(float(tx) * 128.0, float(ty) * 128.0, 128.0, 128.0), color, true)
	# Grout lines between the tiles.
	for tx in range(1, tiles_x):
		draw_rect(Rect2(float(tx) * 128.0 - 1.0, 0.0, 2.0, ROOM_SIZE.y), FLOOR_GROUT, true)
	for ty in range(1, tiles_y):
		draw_rect(Rect2(0.0, float(ty) * 128.0 - 1.0, ROOM_SIZE.x, 2.0), FLOOR_GROUT, true)
	# Soft contact shadow along the inside of every wall.
	draw_rect(Rect2(WALL, WALL, ROOM_SIZE.x - WALL * 2.0, 16.0), Color(0.05, 0.04, 0.1, 0.22), true)
	draw_rect(Rect2(WALL, WALL, 16.0, ROOM_SIZE.y - WALL * 2.0), Color(0.05, 0.04, 0.1, 0.2), true)


func _draw_floor_details() -> void:
	# Worn-out tiles (deterministic pattern) and little moss tufts in corners.
	for ty in range(1, 8):
		for tx in range(1, 12):
			var hash_value: int = (tx * 37 + ty * 61 + tx * ty * 13) % 11
			var base := Vector2(float(tx) * 128.0, float(ty) * 128.0)
			if hash_value == 0:
				draw_rect(Rect2(base + Vector2(22.0, 94.0), Vector2(62.0, 3.0)), Color(0.36, 0.32, 0.42, 0.55), true)
				draw_rect(Rect2(base + Vector2(44.0, 97.0), Vector2(3.0, 9.0)), Color(0.36, 0.32, 0.42, 0.45), true)
			elif hash_value == 3:
				draw_rect(Rect2(base + Vector2(84.0, 28.0), Vector2(20.0, 20.0)), Color(0.44, 0.39, 0.5, 0.35), true)
				draw_rect(Rect2(base + Vector2(88.0, 32.0), Vector2(12.0, 12.0)), Color(0.4, 0.35, 0.46, 0.4), true)
			elif hash_value == 7:
				draw_rect(Rect2(base + Vector2(30.0, 36.0), Vector2(26.0, 3.0)), Color(0.42, 0.37, 0.48, 0.5), true)
				draw_rect(Rect2(base + Vector2(52.0, 30.0), Vector2(3.0, 14.0)), Color(0.42, 0.37, 0.48, 0.45), true)
	# Moss creeping in from the corners.
	var moss_patches: Array[Rect2] = [
		Rect2(64.0, 64.0, 30.0, 12.0), Rect2(76.0, 78.0, 18.0, 8.0),
		Rect2(1442.0, 66.0, 26.0, 10.0), Rect2(1436.0, 80.0, 14.0, 8.0),
		Rect2(66.0, 946.0, 26.0, 10.0), Rect2(80.0, 932.0, 12.0, 8.0),
		Rect2(1444.0, 946.0, 24.0, 10.0),
	]
	for patch in moss_patches:
		draw_rect(patch, FLOOR_MOSS, true)
	# A few scattered leaves / pebbles near the workstation areas.
	var pebbles: Array[Vector3] = [
		Vector3(650.0, 560.0, 5.0), Vector3(884.0, 640.0, 4.0), Vector3(980.0, 470.0, 5.0),
		Vector3(560.0, 760.0, 4.0), Vector3(1120.0, 380.0, 5.0), Vector3(360.0, 400.0, 4.0),
	]
	for pebble in pebbles:
		draw_rect(Rect2(pebble.x, pebble.y, pebble.z, pebble.z), Color(0.4, 0.36, 0.47, 0.7), true)


func _draw_rugs() -> void:
	# Central teal rug in front of the core crystal.
	var rug := Rect2(614.0, 398.0, 308.0, 220.0)
	draw_rect(rug.grow(6.0), RUG_BORDER, true)
	draw_rect(rug, RUG_DARK, true)
	draw_rect(rug.grow(-12.0), RUG_MAIN, true)
	draw_rect(rug.grow(-22.0), RUG_ACCENT, false, 3.0)
	# Diamond motif in the middle.
	var centre: Vector2 = rug.get_center()
	draw_colored_polygon(PackedVector2Array([
		centre + Vector2(0.0, -52.0), centre + Vector2(62.0, 0.0),
		centre + Vector2(0.0, 52.0), centre + Vector2(-62.0, 0.0),
	]), RUG_DARK)
	draw_colored_polygon(PackedVector2Array([
		centre + Vector2(0.0, -34.0), centre + Vector2(40.0, 0.0),
		centre + Vector2(0.0, 34.0), centre + Vector2(-40.0, 0.0),
	]), RUG_MAIN)
	draw_rect(Rect2(centre.x - 8.0, centre.y - 8.0, 16.0, 16.0), RUG_ACCENT, true)
	# Corner tassels.
	for corner in [rug.position, Vector2(rug.end.x - 8.0, rug.position.y),
			Vector2(rug.position.x, rug.end.y - 8.0), rug.end - Vector2(8.0, 8.0)]:
		draw_rect(Rect2(corner.x, corner.y, 8.0, 8.0), RUG_ACCENT, true)
	# Runner from the entrance gate up to the core rug.
	var runner := Rect2(716.0, 628.0, 104.0, 236.0)
	draw_rect(runner.grow(5.0), RUNNER_BORDER, true)
	draw_rect(runner, RUNNER_MAIN, true)
	draw_rect(runner.grow(-10.0), RUNNER_BORDER, false, 3.0)
	for step in range(5):
		var y: float = runner.position.y + 22.0 + float(step) * 44.0
		draw_rect(Rect2(runner.position.x + 16.0, y, 72.0, 3.0), RUNNER_ACCENT, true)
		draw_rect(Rect2(runner.position.x + 34.0, y + 9.0, 36.0, 3.0), RUNNER_ACCENT.darkened(0.25), true)


func _draw_light_shafts() -> void:
	# Warm daylight falling through the two top-wall windows.
	for index in range(0, WINDOWS.size(), 2):
		var left: float = WINDOWS[index]
		var right: float = WINDOWS[index + 1]
		draw_colored_polygon(PackedVector2Array([
			Vector2(left, WALL), Vector2(right, WALL),
			Vector2(right + 86.0, 360.0), Vector2(left - 86.0, 360.0),
		]), SHAFT_COLOR)


func _draw_walls() -> void:
	var width: float = ROOM_SIZE.x
	var height: float = ROOM_SIZE.y
	# Base wall bands.
	draw_rect(Rect2(0.0, 0.0, width, WALL), WALL_COLOR, true)
	draw_rect(Rect2(0.0, height - WALL, width, WALL), WALL_COLOR, true)
	draw_rect(Rect2(0.0, 0.0, WALL, height), WALL_COLOR, true)
	draw_rect(Rect2(width - WALL, 0.0, WALL, height), WALL_COLOR, true)
	# Light from the top-left: bright outer edges.
	draw_rect(Rect2(0.0, 0.0, width, 6.0), WALL_HIGHLIGHT, true)
	draw_rect(Rect2(0.0, 0.0, 6.0, height), WALL_HIGHLIGHT, true)
	# Shaded outer edges opposite the light.
	draw_rect(Rect2(0.0, height - 8.0, width, 8.0), WALL_SHADOW, true)
	draw_rect(Rect2(width - 8.0, 0.0, 8.0, height), WALL_SHADOW, true)
	# Inner faces (visible from the room): darker band where wall meets floor.
	draw_rect(Rect2(0.0, WALL - 10.0, width, 10.0), WALL_DARK, true)
	draw_rect(Rect2(WALL - 10.0, 0.0, 10.0, height), WALL_DARK, true)
	draw_rect(Rect2(0.0, height - WALL, width, 4.0), WALL_HIGHLIGHT.darkened(0.35), true)
	draw_rect(Rect2(width - WALL, 0.0, 4.0, height), WALL_HIGHLIGHT.darkened(0.45), true)
	# Block seams.
	for tx in range(1, int(width / 128.0)):
		var x: float = float(tx) * 128.0
		draw_rect(Rect2(x - 1.0, 8.0, 2.0, WALL - 20.0), WALL_DARK, true)
		draw_rect(Rect2(x - 1.0, height - WALL + 6.0, 2.0, WALL - 16.0), WALL_DARK, true)
	for ty in range(1, int(height / 128.0)):
		var y: float = float(ty) * 128.0
		draw_rect(Rect2(8.0, y - 1.0, WALL - 20.0, 2.0), WALL_DARK, true)
		draw_rect(Rect2(width - WALL + 6.0, y - 1.0, WALL - 16.0, 2.0), WALL_DARK, true)


func _draw_windows() -> void:
	for index in range(0, WINDOWS.size(), 2):
		var left: float = WINDOWS[index]
		var right: float = WINDOWS[index + 1]
		# Frame.
		draw_rect(Rect2(left - 8.0, 6.0, right - left + 16.0, WINDOW_HEIGHT + 12.0), WINDOW_FRAME, true)
		# Glowing glass.
		draw_rect(Rect2(left, 12.0, right - left, WINDOW_HEIGHT), WINDOW_GLOW, true)
		draw_rect(Rect2(left, 12.0, right - left, 8.0), WINDOW_GLOW.lightened(0.199), true)
		draw_rect(Rect2(left, 12.0 + WINDOW_HEIGHT - 10.0, right - left, 10.0), Color(1.0, 0.78, 0.5, 0.95), true)
		# Mullions.
		var middle: float = (left + right) * 0.5
		draw_rect(Rect2(middle - 3.0, 10.0, 6.0, WINDOW_HEIGHT + 4.0), WINDOW_FRAME, true)
		draw_rect(Rect2(left, 30.0, right - left, 4.0), WINDOW_FRAME, true)
		# Sill catching the light.
		draw_rect(Rect2(left - 10.0, 56.0, right - left + 20.0, 6.0), WALL_HIGHLIGHT, true)


func _draw_gate() -> void:
	# Sealed entrance gate in the bottom wall.
	var gate := Rect2(692.0, 962.0, 152.0, 62.0)
	draw_rect(gate, WALL_SHADOW, true)
	draw_rect(gate.grow(-6.0), BRONZE.darkened(0.35), true)
	# Two wooden door leaves.
	draw_rect(Rect2(704.0, 972.0, 60.0, 48.0), WOOD, true)
	draw_rect(Rect2(772.0, 972.0, 60.0, 48.0), WOOD, true)
	for door_x in [704.0, 772.0]:
		draw_rect(Rect2(door_x, 972.0, 60.0, 5.0), WOOD_LIGHT, true)
		draw_rect(Rect2(door_x, 1012.0, 60.0, 8.0), WOOD_DARK, true)
		draw_rect(Rect2(door_x + 28.0, 977.0, 3.0, 35.0), WOOD_DARK, true)
	# Bronze bands across both leaves.
	draw_rect(Rect2(700.0, 984.0, 136.0, 6.0), BRONZE, true)
	draw_rect(Rect2(700.0, 1004.0, 136.0, 6.0), BRONZE.darkened(0.2), true)
	# Ring handles.
	draw_circle(Vector2(752.0, 996.0), 5.0, BRONZE_LIGHT)
	draw_circle(Vector2(752.0, 996.0), 2.0, WOOD_DARK)
	draw_circle(Vector2(784.0, 996.0), 5.0, BRONZE_LIGHT)
	draw_circle(Vector2(784.0, 996.0), 2.0, WOOD_DARK)
	# Teal seal that marks the gate as locked until an expedition starts.
	draw_colored_polygon(PackedVector2Array([
		Vector2(768.0, 968.0), Vector2(780.0, 982.0), Vector2(768.0, 996.0), Vector2(756.0, 982.0),
	]), SEAL_CYAN)
	draw_rect(Rect2(765.0, 976.0, 6.0, 12.0), Color(0.1, 0.3, 0.33, 1.0), true)
	# Light spilling up from the seal.
	draw_colored_polygon(PackedVector2Array([
		Vector2(748.0, 962.0), Vector2(788.0, 962.0), Vector2(832.0, 900.0), Vector2(704.0, 900.0),
	]), Color(0.37, 0.88, 0.83, 0.045))


func _draw_pillars() -> void:
	for pillar in PILLARS:
		var top_left: Vector2 = pillar - Vector2(PILLAR_SIZE, PILLAR_SIZE) * 0.5
		# Cast shadow to the bottom-right (light from top-left).
		draw_rect(Rect2(top_left + Vector2(10.0, 12.0), Vector2(PILLAR_SIZE, PILLAR_SIZE)), Color(0.04, 0.03, 0.08, 0.35), true)
		# Base plinth.
		draw_rect(Rect2(top_left - Vector2(4.0, 4.0), Vector2(PILLAR_SIZE + 8.0, PILLAR_SIZE + 8.0)), PILLAR_DARK, true)
		draw_rect(Rect2(top_left, Vector2(PILLAR_SIZE, PILLAR_SIZE)), PILLAR_COLOR, true)
		# Top-left lit facets and bottom-right shade.
		draw_rect(Rect2(top_left, Vector2(PILLAR_SIZE, 8.0)), PILLAR_LIGHT, true)
		draw_rect(Rect2(top_left, Vector2(8.0, PILLAR_SIZE)), PILLAR_LIGHT.darkened(0.12), true)
		draw_rect(Rect2(top_left + Vector2(0.0, PILLAR_SIZE - 9.0), Vector2(PILLAR_SIZE, 9.0)), PILLAR_DARK, true)
		draw_rect(Rect2(top_left + Vector2(PILLAR_SIZE - 9.0, 0.0), Vector2(9.0, PILLAR_SIZE)), PILLAR_DARK.lightened(0.08), true)
		# Carved teal inlay.
		var inner: Vector2 = pillar - Vector2(6.0, 6.0)
		draw_rect(Rect2(inner, Vector2(12.0, 12.0)), Color(0.37, 0.88, 0.83, 0.5), true)
		draw_rect(Rect2(inner + Vector2(4.0, 4.0), Vector2(4.0, 4.0)), Color(0.12, 0.3, 0.34, 0.9), true)


func _draw_lanterns() -> void:
	for lantern in LANTERNS:
		var x: float = lantern.x
		var base_y: float = lantern.y
		# Foot shadow and base.
		draw_rect(Rect2(x - 14.0, base_y - 6.0, 28.0, 10.0), Color(0.04, 0.03, 0.08, 0.35), true)
		draw_rect(Rect2(x - 10.0, base_y - 10.0, 20.0, 8.0), WALL_DARK, true)
		draw_rect(Rect2(x - 10.0, base_y - 10.0, 20.0, 3.0), WALL_HIGHLIGHT.darkened(0.25), true)
		# Post.
		draw_rect(Rect2(x - 3.0, base_y - 56.0, 6.0, 48.0), BRONZE.darkened(0.45), true)
		draw_rect(Rect2(x - 3.0, base_y - 56.0, 2.0, 48.0), BRONZE, true)
		# Lamp housing with a soft glow halo.
		draw_circle(Vector2(x, base_y - 68.0), 34.0, Color(1.0, 0.78, 0.45, 0.07))
		draw_circle(Vector2(x, base_y - 68.0), 22.0, Color(1.0, 0.8, 0.5, 0.09))
		draw_rect(Rect2(x - 12.0, base_y - 78.0, 24.0, 22.0), WALL_DARK, true)
		draw_rect(Rect2(x - 8.0, base_y - 75.0, 16.0, 16.0), Color(1.0, 0.88, 0.6, 0.96), true)
		draw_rect(Rect2(x - 4.0, base_y - 72.0, 8.0, 10.0), Color(1.0, 0.98, 0.86, 1.0), true)
		draw_rect(Rect2(x - 15.0, base_y - 82.0, 30.0, 5.0), BRONZE.darkened(0.2), true)
		draw_rect(Rect2(x - 15.0, base_y - 56.0, 30.0, 4.0), BRONZE.darkened(0.2), true)
		draw_rect(Rect2(x - 2.0, base_y - 88.0, 4.0, 6.0), BRONZE, true)
