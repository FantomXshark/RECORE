class_name HubStation
extends Node2D
## RE:CORE / Part 7: interactive station of the base hub.
##
## A station is a plain Node2D with procedural pixel-art visuals (_draw), a
## rectangular solid collider (so the player cannot walk through the furniture)
## and the metadata shown in the HUD prompt. It joins the "interactables" group
## and implements [method is_player_in_range], which the PlayerController uses
## to reserve the E key for interaction instead of casting the slot-1 ability.
##
## Station ids (set in base_hub.tscn):
##   core      - Ядро: управление модулями (opens CoreUI);
##   workshop  - Мастерская: крафт/улучшения (stub popup for now);
##   storage   - Хранилище: инвентарь (opens InventoryUI);
##   terminal  - Терминал: выбор подземелья и старт экспедиции;
##   archive   - Архив: сюжетные записи (opens ArchiveUI, Part 8).

## Stable station id handled by base_hub.gd.
@export var station_id: String = ""
## Name shown in the prompt ("Ядро").
@export var title: String = ""
## One-line description shown after the name.
@export var subtitle: String = ""
## Distance (px) within which E interacts with the station.
@export_range(24.0, 400.0, 4.0) var interact_radius: float = 118.0
## Accent colour of the station glow / prompt.
@export var accent_color: Color = Color("5fe0c0")
## Size of the solid collider (the furniture footprint).
@export var solid_size: Vector2 = Vector2(72.0, 44.0)
## Collider centre relative to the station origin.
@export var solid_offset: Vector2 = Vector2(0.0, 14.0)
## Height of the HUD prompt anchor above the station (used by base_hub).
@export var prompt_height: float = 96.0

const STONE_DARK := Color("2b2638")
const STONE := Color("40384f")
const STONE_LIGHT := Color("655878")
const WOOD_DARK := Color("4a3228")
const WOOD := Color("6b4a36")
const WOOD_LIGHT := Color("96704f")
const GOLD := Color("ffd27d")
const SHADOW := Color(0.04, 0.03, 0.08, 0.45)

var _time: float = 0.0


func _ready() -> void:
	add_to_group("interactables")
	_build_collider()
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## True when the player stands within [member interact_radius].
func is_player_in_range() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	var player := tree.get_first_node_in_group("player") as Node2D
	if player == null:
		return false
	return player.global_position.distance_to(global_position) <= interact_radius


## Text shown in the HUD while the player is in range: "[E] Ядро — ...".
func get_prompt_text() -> String:
	return "[E] %s — %s" % [title, subtitle]


## World position of the floating in-world label (above the station).
func get_prompt_world_position() -> Vector2:
	return global_position + Vector2(0.0, -prompt_height)


func _build_collider() -> void:
	var body := StaticBody2D.new()
	body.name = "Solid"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := RectangleShape2D.new()
	shape.size = solid_size
	var collision := CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	collision.shape = shape
	collision.position = solid_offset
	body.add_child(collision)
	add_child(body)


# --- Visuals (procedural, pixel-friendly flat shapes) ------------------------

func _draw() -> void:
	match station_id:
		"core":
			_draw_core()
		"terminal":
			_draw_terminal()
		"workshop":
			_draw_workshop()
		"storage":
			_draw_storage()
		"archive":
			_draw_archive()
		_:
			_draw_fallback()


func _pulse() -> float:
	return 0.5 + 0.5 * sin(_time * 2.4)


func _draw_core() -> void:
	var glow: float = _pulse()
	var glow_color := Color(accent_color.r, accent_color.g, accent_color.b, 0.10 + 0.08 * glow)
	draw_circle(Vector2(0.0, 16.0), 58.0, glow_color)
	_fill(-40.0, 26.0, 80.0, 12.0, SHADOW)
	# Two-step pedestal.
	_fill(-42.0, 10.0, 84.0, 18.0, STONE)
	_fill(-42.0, 10.0, 84.0, 4.0, STONE_LIGHT)
	_fill(-42.0, 24.0, 84.0, 4.0, STONE_DARK)
	_fill(-28.0, -4.0, 56.0, 14.0, STONE)
	_fill(-28.0, -4.0, 56.0, 4.0, STONE_LIGHT)
	# Rune ring on the top step.
	_fill(-14.0, 2.0, 28.0, 3.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.55 + 0.3 * glow))
	# Floating crystal: dark silhouette, lit left facet, shaded right facet.
	var outline := PackedVector2Array([Vector2(0, -92), Vector2(28, -36), Vector2(18, -4),
		Vector2(-18, -4), Vector2(-28, -36)])
	_poly(outline, accent_color.darkened(0.55))
	var left := PackedVector2Array([Vector2(0, -86), Vector2(-24, -36), Vector2(-14, -8), Vector2(0, -8)])
	_poly(left, accent_color.lightened(0.22))
	var right := PackedVector2Array([Vector2(0, -86), Vector2(24, -36), Vector2(14, -8), Vector2(0, -8)])
	_poly(right, accent_color.darkened(0.18))
	# Bright core inside the crystal.
	var core_color := Color(1.0, 0.95, 0.8, 0.7 + 0.3 * glow)
	var inner := PackedVector2Array([Vector2(0, -62), Vector2(9, -38), Vector2(0, -16), Vector2(-9, -38)])
	_poly(inner, core_color)
	_fill(-3.0, -44.0, 6.0, 12.0, Color(1.0, 1.0, 1.0, 0.85))
	# Rising motes (deliberately single-pixel sparkles around the crystal).
	for index in range(4):
		var phase: float = fmod(_time * 0.35 + float(index) * 0.27, 1.0)
		var mote_x: float = [-34.0, 30.0, -22.0, 22.0][index]
		var mote_y: float = -22.0 - phase * 78.0
		var mote_alpha: float = sin(phase * PI) * 0.85
		_fill(mote_x, mote_y, 3.0, 3.0, Color(accent_color.r, accent_color.g, accent_color.b, mote_alpha))


func _draw_terminal() -> void:
	var glow: float = _pulse()
	# Soft screen light pooling on the floor.
	draw_circle(Vector2(0.0, 16.0), 50.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.08 + 0.05 * glow))
	_fill(-44.0, 28.0, 88.0, 10.0, SHADOW)
	# Base cabinet.
	_fill(-38.0, 4.0, 76.0, 28.0, STONE_DARK)
	_fill(-38.0, 4.0, 76.0, 5.0, STONE)
	_fill(-34.0, 12.0, 68.0, 2.0, STONE_LIGHT)
	# Tilted screen housing.
	_fill(-38.0, -42.0, 76.0, 48.0, Color("1b2436"))
	_fill(-38.0, -42.0, 76.0, 5.0, STONE_LIGHT)
	_fill(-31.0, -35.0, 62.0, 34.0, Color("0b1a24"))
	# Screen content: title bar, two text lines and a blinking cursor.
	_fill(-26.0, -30.0, 30.0, 4.0, accent_color)
	_fill(-26.0, -22.0, 46.0, 2.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.65))
	_fill(-26.0, -17.0, 34.0, 2.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.45))
	_fill(-26.0, -11.0, 22.0, 2.0, Color(accent_color.r, accent_color.g, accent_color.b, 0.35))
	var cursor_on: bool = int(_time * 2.0) % 2 == 0
	if cursor_on:
		_fill(12.0, -14.0, 7.0, 7.0, accent_color.lightened(0.45))
	# Indicator lights on the housing.
	_fill(-34.0, -36.0, 4.0, 4.0, Color(0.45, 0.95, 0.6, 0.9))
	_fill(30.0, -36.0, 4.0, 4.0, Color(1.0, 0.55, 0.4, 0.9))
	# Keyboard deck.
	_fill(-34.0, 8.0, 68.0, 12.0, Color("222d44"))
	for key_index in range(7):
		var key_on: bool = (key_index == int(_time * 3.0) % 7)
		_fill(-29.0 + float(key_index) * 9.0, 11.0, 6.0, 6.0,
				Color(accent_color.r, accent_color.g, accent_color.b, 0.9 if key_on else 0.35))
	# Antenna with a blinking tip.
	_fill(30.0, -62.0, 3.0, 22.0, STONE_LIGHT)
	_fill(27.0, -68.0, 9.0, 8.0, accent_color if glow > 0.45 else accent_color.darkened(0.35))


func _draw_workshop() -> void:
	var glow: float = _pulse()
	_fill(-58.0, 30.0, 116.0, 10.0, SHADOW)
	# Legs.
	_fill(-50.0, 8.0, 10.0, 24.0, WOOD_DARK)
	_fill(40.0, 8.0, 10.0, 24.0, WOOD_DARK)
	_fill(-42.0, 14.0, 84.0, 5.0, WOOD_DARK)
	# Table top.
	_fill(-56.0, -8.0, 112.0, 16.0, WOOD)
	_fill(-56.0, -8.0, 112.0, 4.0, WOOD_LIGHT)
	_fill(-56.0, 4.0, 112.0, 4.0, Color("3a261e"))
	# Anvil.
	_fill(-36.0, -26.0, 38.0, 7.0, STONE_LIGHT)
	_fill(-30.0, -19.0, 26.0, 8.0, STONE)
	_fill(-22.0, -11.0, 12.0, 3.0, STONE_DARK)
	# Hammer resting on the anvil.
	_fill(2.0, -34.0, 4.0, 22.0, WOOD_LIGHT)
	_fill(-4.0, -38.0, 16.0, 8.0, STONE_LIGHT)
	# Vice / tool tray on the right.
	_fill(22.0, -20.0, 26.0, 12.0, Color("2c3446"))
	_fill(26.0, -30.0, 4.0, 10.0, STONE_LIGHT)
	_fill(38.0, -30.0, 4.0, 10.0, STONE_LIGHT)
	# Sparks over the anvil.
	for index in range(3):
		var spark_phase: float = fmod(_time * 1.3 + float(index) * 0.33, 1.0)
		var spark_x: float = -20.0 + float(index) * 7.0 + sin(spark_phase * TAU) * 4.0
		var spark_y: float = -30.0 - spark_phase * 18.0
		_fill(spark_x, spark_y, 3.0, 3.0, Color(1.0, 0.82, 0.45, (1.0 - spark_phase) * (0.6 + 0.4 * glow)))
	# Warm lantern glow above the bench.
	draw_circle(Vector2(0.0, -44.0), 26.0, Color(1.0, 0.75, 0.4, 0.06 + 0.05 * glow))


func _draw_storage() -> void:
	var glow: float = _pulse()
	_fill(-46.0, 26.0, 92.0, 10.0, SHADOW)
	# Chest body.
	_fill(-40.0, -8.0, 80.0, 36.0, WOOD)
	_fill(-40.0, -8.0, 80.0, 4.0, WOOD_LIGHT)
	_fill(-40.0, 22.0, 80.0, 6.0, WOOD_DARK)
	# Lid (slightly lighter, rounded with a step).
	_fill(-42.0, -22.0, 84.0, 15.0, WOOD_LIGHT)
	_fill(-42.0, -22.0, 84.0, 4.0, Color("b58a63"))
	_fill(-38.0, -26.0, 76.0, 4.0, Color("b58a63"))
	# Gold bands.
	_fill(-26.0, -26.0, 6.0, 54.0, GOLD.darkened(0.18))
	_fill(20.0, -26.0, 6.0, 54.0, GOLD.darkened(0.18))
	# Lock plate with a keyhole.
	_fill(-9.0, -10.0, 18.0, 16.0, GOLD)
	_fill(-3.0, -5.0, 6.0, 6.0, Color("2b2233"))
	_fill(-2.0, 1.0, 4.0, 4.0, Color("2b2233"))
	# Glint that travels over the lock.
	var glint: float = 0.35 + 0.65 * glow
	_fill(4.0, -8.0, 3.0, 3.0, Color(1.0, 1.0, 0.9, glint))
	# Crate beside the chest.
	_fill(-62.0, 0.0, 18.0, 26.0, WOOD_DARK)
	_fill(-62.0, 0.0, 18.0, 4.0, WOOD)
	_fill(-54.0, 4.0, 2.0, 22.0, WOOD)
	# Barrel on the right.
	_fill(44.0, 2.0, 16.0, 24.0, WOOD_DARK)
	_fill(44.0, 2.0, 16.0, 4.0, WOOD_LIGHT)
	_fill(44.0, 10.0, 16.0, 3.0, GOLD.darkened(0.35))
	_fill(44.0, 20.0, 16.0, 3.0, GOLD.darkened(0.35))


func _draw_archive() -> void:
	var glow: float = _pulse()
	_fill(-48.0, 26.0, 96.0, 10.0, SHADOW)
	# Bookcase frame.
	_fill(-46.0, -58.0, 92.0, 84.0, WOOD_DARK)
	_fill(-46.0, -58.0, 92.0, 5.0, WOOD_LIGHT)
	_fill(-46.0, -18.0, 92.0, 5.0, WOOD_LIGHT)
	_fill(-46.0, 21.0, 92.0, 5.0, WOOD_LIGHT)
	# Dark interior of both shelves.
	_fill(-41.0, -53.0, 82.0, 35.0, Color("241d30"))
	_fill(-41.0, -13.0, 82.0, 34.0, Color("241d30"))
	# Top row of books: [x, top, width, colour].
	_books([
		[-38.0, -50.0, 8.0, "c95f5f"], [-29.0, -47.0, 6.0, "5f8fd4"], [-22.0, -51.0, 8.0, "e0b25a"],
		[-13.0, -46.0, 7.0, "6fcf9a"], [-5.0, -50.0, 8.0, "b58ad4"], [4.0, -47.0, 6.0, "d49a5f"],
		[11.0, -51.0, 8.0, "5fd4c9"], [20.0, -48.0, 7.0, "d46a8a"], [28.0, -50.0, 8.0, "8a9ad4"],
	])
	# Bottom row, with one book leaning out.
	_books([
		[-38.0, -9.0, 7.0, "e0b25a"], [-30.0, -6.0, 8.0, "6fcf9a"], [-21.0, -10.0, 6.0, "c95f5f"],
		[-14.0, -7.0, 8.0, "5f8fd4"], [-5.0, -10.0, 7.0, "d46a8a"], [3.0, -7.0, 8.0, "5fd4c9"],
		[13.0, -9.0, 6.0, "b58ad4"], [21.0, -8.0, 8.0, "d49a5f"], [30.0, -6.0, 7.0, "8a9ad4"],
	])
	# Warm reading candle on the top shelf (flicker).
	var flicker: float = 0.7 + 0.3 * sin(_time * 7.0)
	_fill(-3.0, -70.0, 6.0, 13.0, Color("e8dcc0"))
	_fill(-2.0, -78.0, 4.0, 8.0, Color(1.0, 0.78, 0.4, flicker))
	draw_circle(Vector2(0.0, -74.0), 20.0, Color(1.0, 0.72, 0.4, 0.07 + 0.05 * glow))


func _draw_fallback() -> void:
	_fill(-30.0, 24.0, 60.0, 10.0, SHADOW)
	_fill(-28.0, -20.0, 56.0, 46.0, STONE)
	_fill(-28.0, -20.0, 56.0, 5.0, STONE_LIGHT)
	_fill(-8.0, -4.0, 16.0, 16.0, accent_color)


func _books(entries: Array) -> void:
	for entry in entries:
		var x: float = float(entry[0])
		var top: float = float(entry[1])
		var width: float = float(entry[2])
		var color := Color(String(entry[3]))
		var bottom: float = (-18.0 if top < -20.0 else 21.0) - 1.0
		_fill(x, top, width, bottom - top, color)
		_fill(x, top, width, 2.0, color.lightened(0.3))
		_fill(x + width - 2.0, top, 2.0, bottom - top, color.darkened(0.3))


func _fill(x: float, y: float, width: float, height: float, color: Color) -> void:
	draw_rect(Rect2(x, y, width, height), color, true)


func _poly(points: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(points, color)
