class_name ItemData
extends Resource
## RE:CORE / Part 4: base resource for every item the player can hold.
##
## Three kinds of items share this class (see [enum Category]):
##   MODULE   - a core module; [member module] points to the ModuleData that is
##              installed into the RE:CORE slots (Pulse / Distortion / Overload);
##   WEAPON   - a weapon; stored as WeaponData (resources/items/weapon_data.gd),
##              which adds damage, attack speed, reach and hitbox radius;
##   RESOURCE - a stackable crafting material (scrap_metal, energy_cell).
##
## [member id] is the stable key used by the inventory dictionary
## ({ item_id: quantity }) and by the loot tables; [member display_name] is the
## Russian label shown in the UI. Non-stackable items (modules and weapons)
## have a stack limit of 1, resources stack up to 99.

## Broad item kind. Used for grouping in the inventory UI and click handling.
enum Category { MODULE, WEAPON, RESOURCE }
## Item rarity. Drives the frame colour of an inventory slot.
enum Rarity { COMMON, UNCOMMON, RARE, EPIC, LEGENDARY }

## Frame colour for every rarity: grey, green, blue, purple, gold.
const RARITY_COLORS: Dictionary = {
	Rarity.COMMON: Color("9aa4b2"),
	Rarity.UNCOMMON: Color("4ecb71"),
	Rarity.RARE: Color("4a9eff"),
	Rarity.EPIC: Color("b06cff"),
	Rarity.LEGENDARY: Color("ffb545"),
}

## Russian rarity label.
const RARITY_TITLES: Dictionary = {
	Rarity.COMMON: "Обычный",
	Rarity.UNCOMMON: "Необычный",
	Rarity.RARE: "Редкий",
	Rarity.EPIC: "Эпический",
	Rarity.LEGENDARY: "Легендарный",
}

## Russian category label.
const CATEGORY_TITLES: Dictionary = {
	Category.MODULE: "Модуль",
	Category.WEAPON: "Оружие",
	Category.RESOURCE: "Ресурс",
}

## Stable identifier (ASCII, e.g. "scrap_metal", "module_pulse").
@export var id: String = ""
## Russian name shown in the inventory UI. Empty for module items, where the
## title is taken from [member module].
@export var display_name: String = ""
## Text shown as a tooltip / in the details line.
@export_multiline var description: String = ""
## Rarity of the item. Module items derive their rarity from [member module].
@export var rarity: Rarity = Rarity.COMMON
## Optional icon. While no art exists the UI draws [member icon_color] instead.
@export var icon: Texture2D = null
## Placeholder swatch colour used when [member icon] is null.
@export var icon_color: Color = Color("9aa4b2")
## True for crafting materials: several copies fit in one inventory slot.
@export var stackable: bool = false
## Maximum amount in one slot (ignored, treated as 1, when not stackable).
@export_range(1, 999, 1) var max_stack: int = 1
## Item kind.
@export var category: Category = Category.RESOURCE
## For MODULE items: the core module installed into a RE:CORE slot.
@export var module: ModuleData = null


## Stable key (falls back to the resource path name when [member id] is empty).
func get_id() -> String:
	if not id.is_empty():
		return id
	return resource_path.get_file().get_basename()


## Name to show to the player. Modules reuse the ModuleData title.
func get_title() -> String:
	if category == Category.MODULE and module != null and not module.display_name.is_empty():
		return module.display_name
	if not display_name.is_empty():
		return display_name
	if module != null and not module.name.is_empty():
		return module.name
	return id


## Description to show to the player. Modules reuse the ModuleData text.
func get_description() -> String:
	if category == Category.MODULE and module != null and not module.description.is_empty():
		return module.description
	return description


## Effective rarity: modules derive it from their ModuleData so the inventory
## border colour always matches the module itself.
func get_rarity() -> int:
	if category == Category.MODULE and module != null:
		match module.rarity:
			ModuleData.Rarity.COMMON:
				return Rarity.COMMON
			ModuleData.Rarity.RARE:
				return Rarity.RARE
			ModuleData.Rarity.EPIC:
				return Rarity.EPIC
			ModuleData.Rarity.LEGENDARY:
				return Rarity.LEGENDARY
	return int(rarity)


## Colour of the inventory frame for this item's rarity.
func get_rarity_color() -> Color:
	return RARITY_COLORS.get(get_rarity(), RARITY_COLORS[Rarity.COMMON])


## Russian rarity label.
func get_rarity_title() -> String:
	return RARITY_TITLES.get(get_rarity(), "Неизвестно")


## Russian category label.
func get_category_title() -> String:
	return CATEGORY_TITLES.get(int(category), "Неизвестно")


## Maximum quantity kept in one inventory slot (1 for unique items).
func get_stack_limit() -> int:
	if not stackable:
		return 1
	return clampi(max_stack, 1, 999)


## Returns this item as WeaponData, or null when it is not a weapon.
func as_weapon() -> WeaponData:
	if category == Category.WEAPON and self is WeaponData:
		return self as WeaponData
	return null
