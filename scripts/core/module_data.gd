class_name ModuleData
extends Resource
## RE:CORE System / Part 3: description of one core module.
##
## A module is a data-only resource (.tres in res://resources/core/modules/).
## [member name] is the stable identifier used by the recipe table in
## res://scripts/core/combinator.gd (e.g. "Pulse", "Distortion", "Overload");
## [member display_name] is the Russian label shown in the UI.
##
## A module does not execute anything by itself: [CoreSystem] reads
## [member energy_cost] and passes the module to the combinator, which maps it
## to a base ability (Q / E / R) and to combination recipes.

## Broad role of the module. Used for UI grouping and future synergy rules.
enum Category { IMPULSE, DISTORTION, OVERLOAD, ABSORPTION }
## Drop rarity. Only affects presentation for now.
enum Rarity { COMMON, RARE, EPIC, LEGENDARY }

## Stable identifier used by recipes (ASCII, e.g. "Pulse").
@export var name: String = ""
## Russian name shown in the core UI.
@export var display_name: String = ""
## Flavour / mechanics text shown as a tooltip.
@export_multiline var description: String = ""
## Energy drained when the module (or a combo that includes it) is activated.
@export_range(0, 1000, 1, "or_greater") var energy_cost: int = 0
@export var category: Category = Category.IMPULSE
@export var rarity: Rarity = Rarity.COMMON
## Optional icon. While no art exists the UI draws [member icon_color] instead.
@export var icon: Texture2D = null
## Placeholder swatch colour used when [member icon] is null.
@export var icon_color: Color = Color("4cd7ea")


## Name to show to the player: display_name, or the identifier as a fallback.
func get_title() -> String:
	if not display_name.is_empty():
		return display_name
	return name


## Russian label of [member category].
func get_category_title() -> String:
	match category:
		Category.IMPULSE:
			return "Импульс"
		Category.DISTORTION:
			return "Искажение"
		Category.OVERLOAD:
			return "Перегрузка"
		Category.ABSORPTION:
			return "Поглощение"
	return "Неизвестно"


## Russian label of [member rarity].
func get_rarity_title() -> String:
	match rarity:
		Rarity.COMMON:
			return "Обычный"
		Rarity.RARE:
			return "Редкий"
		Rarity.EPIC:
			return "Эпический"
		Rarity.LEGENDARY:
			return "Легендарный"
	return "Неизвестно"
