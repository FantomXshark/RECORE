class_name SkillData
extends Resource
## RE:CORE / Part 7: passive skill of one progression branch.
##
## Skills are data-only resources (.tres in res://resources/progression/skills/).
## [member id] is the stable identifier used by saves (the .tres path itself is
## never written to the save file), [member stat] is the key queried through
## [method ProgressionSystem.get_stat_multiplier] / [code]get_stat_bonus[/code].
##
## Two modifier modes:
##   MULTIPLIER - every rank multiplies the stat by (1 + value_per_rank * rank);
##                negative values reduce the stat (cooldowns, ability cost).
##   ADDITIVE   - every rank adds value_per_rank * rank to a flat value
##                (critical hit chance / critical hit multiplier).
##
## [member requires_skill] / [member requires_rank] form a simple prerequisite
## chain inside one branch: the skill can be learned only when that other
## skill already has at least [member requires_rank] ranks.

enum Mode { MULTIPLIER, ADDITIVE }

## Stable identifier (e.g. "destr_sharp_edges"). Saved in savegame.json.
@export var id: String = ""
## Russian name shown in the progression UI.
@export var title: String = ""
## What one rank does, shown under the title.
@export_multiline var description: String = ""
## Progression branch: "destruction", "control" or "energy".
@export var branch: StringName = &"destruction"
## Stat key modified by this skill (damage, crit_chance, crit_damage,
## slow_power, slow_duration, slow_radius, dodge_cooldown, max_energy,
## energy_regen, ability_cost, ability_damage).
@export var stat: StringName = &""
## MULTIPLIER or ADDITIVE.
@export var mode: Mode = Mode.MULTIPLIER
## Effect of one rank (0.08 = +8% for MULTIPLIER, +0.05 = +5% for ADDITIVE).
@export var value_per_rank: float = 0.0
## Maximum number of ranks.
@export_range(1, 10, 1) var max_rank: int = 3
## Character level required before the first rank can be learned.
@export_range(1, 99, 1) var required_level: int = 1
## Prerequisite skill id ("" = none).
@export var requires_skill: String = ""
## Ranks of the prerequisite skill needed (>= 1 when requires_skill is set).
@export_range(1, 10, 1) var requires_rank: int = 1
## Accent swatch used by the progression UI card.
@export var icon_color: Color = Color("ff8a5c")


## Display name with an id fallback.
func get_title() -> String:
	if not title.is_empty():
		return title
	return id


## True for skills that reduce a stat (cooldown / cost).
func is_negative() -> bool:
	return value_per_rank < 0.0
