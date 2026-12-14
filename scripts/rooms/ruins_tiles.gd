class_name RuinsTiles
extends RefCounted
## RE:CORE / Part 6: access to the "Forgotten Ruins" tile atlas.
##
## The atlas (assets/tilesets/forgotten_ruins_tileset.tres -> .png) is a grid
## of 64x64 pixel-art tiles: floors (row 0), decor objects (row 1) and floor
## overlays (row 2). LibraryRoom draws the dungeon rooms with these tiles
## (each 64 px tile is drawn at 2x = 128 px, matching RoomData.TILE_SIZE).
## Keeping the cell numbers in one place lets rooms, decor and tools agree.

const TILESET_PATH: String = "res://assets/tilesets/forgotten_ruins_tileset.tres"
const ATLAS_TEXTURE_PATH: String = "res://assets/tilesets/forgotten_ruins_tileset.png"
const SOURCE_ID: int = 0
const CELL_SIZE: int = 64
## Drawn scale of one atlas cell (64 px -> 128 px, i.e. 2x pixels).
const DRAW_SCALE: float = 2.0

## Floor tile cells (atlas cell coordinates).
const FLOOR_CELLS: Dictionary = {
	"floor_a": Vector2i(0, 0),
	"floor_b": Vector2i(1, 0),
	"cracked": Vector2i(2, 0),
	"moss": Vector2i(3, 0),
	"broken": Vector2i(4, 0),
	"rune": Vector2i(5, 0),
	"mosaic": Vector2i(6, 0),
	"dark": Vector2i(7, 0),
}

## Decor object cells (transparent background, drawn 2x on the tile centre).
const DECOR_CELLS: Dictionary = {
	"column": Vector2i(0, 1),
	"broken_column": Vector2i(1, 1),
	"statue": Vector2i(2, 1),
	"rubble": Vector2i(3, 1),
	"urn": Vector2i(4, 1),
	"brazier": Vector2i(5, 1),
	"rune_stone": Vector2i(6, 1),
}

## Flat floor overlays (row 2).
const OVERLAY_CELLS: Dictionary = {
	"cracks": Vector2i(0, 2),
	"rubble": Vector2i(1, 2),
	"rune": Vector2i(2, 2),
}

## Decor kinds that get a round World-layer collider (they are real obstacles).
const SOLID_DECOR: Array[String] = ["column", "statue", "rune_stone", "brazier"]
## Radius of a solid decor collider (px).
const DECOR_COLLIDER_RADIUS: float = 22.0

static var _texture: Texture2D = null
static var _loaded: bool = false


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_texture = null
	# Prefer the TileSet resource so the atlas stays the single source of truth.
	if ResourceLoader.exists(TILESET_PATH):
		var tileset := load(TILESET_PATH) as TileSet
		if tileset != null and tileset.has_source(SOURCE_ID):
			var source := tileset.get_source(SOURCE_ID) as TileSetAtlasSource
			if source != null:
				_texture = source.texture
	# Fallback: the raw atlas texture (e.g. if the TileSet failed to load).
	if _texture == null and ResourceLoader.exists(ATLAS_TEXTURE_PATH):
		_texture = load(ATLAS_TEXTURE_PATH) as Texture2D


## Atlas texture, or null when the assets are missing (rooms then fall back to
## the flat procedural palette).
static func get_texture() -> Texture2D:
	_ensure_loaded()
	return _texture


static func has_atlas() -> bool:
	return get_texture() != null


## Source rectangle of one atlas cell (pixels).
static func region_for_cell(cell: Vector2i) -> Rect2:
	return Rect2(float(cell.x * CELL_SIZE), float(cell.y * CELL_SIZE), float(CELL_SIZE), float(CELL_SIZE))


## Atlas cell for a floor kind ("floor_a", "cracked", "rune", ...).
static func floor_cell(kind: String) -> Vector2i:
	return FLOOR_CELLS.get(kind, FLOOR_CELLS["floor_a"])


## Atlas cell for a decor kind ("column", "statue", ...).
static func decor_cell(kind: String) -> Vector2i:
	return DECOR_CELLS.get(kind, DECOR_CELLS["rubble"])


## True when the decor kind is an obstacle with a collider.
static func is_solid_decor(kind: String) -> bool:
	return SOLID_DECOR.has(kind)


## True when decor of this kind is recognised by the atlas.
static func has_decor(kind: String) -> bool:
	return DECOR_CELLS.has(kind)
