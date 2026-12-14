class_name ProgressionSystem
extends Node
## RE:CORE / Part 7: character progression singleton (autoload "Progression").
##
## Owns:
##   - level, experience and unspent skill points;
##   - the three skill branches (Разрушение / Контроль / Энергия) loaded from
##     res://resources/progression/skills/*.tres;
##   - the learned ranks of every skill ({ skill_id: rank }).
##
## Experience: [method add_xp] adds XP, [method level_up] raises the level by one
## and grants [constant SKILL_POINTS_PER_LEVEL] skill point. The XP needed to go
## from `level` to `level + 1` is [method xp_to_next].
##
## Skills are passive: [method get_stat_multiplier] returns the combined
## multiplier of all learned MULTIPLIER skills for a stat, and
## [method get_stat_bonus] returns the additive sum of ADDITIVE skills. The
## player controller and the Core autoload read those values; the system itself
## keeps [code]/root/Core[/code] in sync through [method apply_to_core]
## (max energy, regeneration and ability cost).
##
## The state lives outside the current scene; [method to_dict] /
## [method from_dict] convert it to plain JSON-compatible data for SaveManager.
## On every level-up and skill unlock SaveManager (when present) autosaves.

signal xp_changed(xp: int, xp_needed: int, level: int)
## Emitted after the level was raised (level and skill points already updated).
signal level_gained(new_level: int, skill_points: int)
signal skill_points_changed(points: int)
## Emitted after a rank was bought (skill_id, new rank).
signal skill_unlocked(skill_id: String, new_rank: int)
## Emitted whenever ranks change (load, reset, unlock).
signal skills_changed
## Emitted when derived stats may have changed.
signal stats_changed

## Directory with the SkillData resources.
const SKILLS_DIR: String = "res://resources/progression/skills"
## Explicit load / display order (also the order of cards in the UI).
const SKILL_ORDER: Array[String] = [
	"destr_sharp_edges", "destr_weak_point", "destr_execution", "destr_ruin_slayer",
	"ctrl_time_weaver", "ctrl_time_chains", "ctrl_stasis", "ctrl_rapid_shift",
	"energy_deep_reservoir", "energy_rapid_flow", "energy_efficiency", "energy_surge",
]
## Branch ids in display order.
const BRANCH_ORDER: Array[String] = ["destruction", "control", "energy"]
## Russian title / subtitle / accent colour of every branch.
const BRANCH_INFO: Dictionary = {
	"destruction": {
		"title": "Разрушение",
		"subtitle": "Урон и критические удары",
		"color": Color("ff8a5c"),
	},
	"control": {
		"title": "Контроль",
		"subtitle": "Замедление и перезарядка уклонения",
		"color": Color("a78bfa"),
	},
	"energy": {
		"title": "Энергия",
		"subtitle": "Пул, регенерация и стоимость способностей",
		"color": Color("ffd166"),
	},
}

const STARTING_LEVEL: int = 1
const MAX_LEVEL: int = 50
## XP for level 1 -> 2; every next level needs XP_GROWTH_PER_LEVEL more.
const BASE_XP_TO_NEXT: int = 50
const XP_GROWTH_PER_LEVEL: int = 30
## Skill points granted for every new level.
const SKILL_POINTS_PER_LEVEL: int = 1
const POINTS_PER_RANK: int = 1
## Base critical hit values (chance is 0 until the Destruction branch is used,
## so unmodified combat stays fully deterministic).
const BASE_CRIT_CHANCE: float = 0.0
const BASE_CRIT_MULTIPLIER: float = 1.5
const MAX_CRIT_CHANCE: float = 0.75
## Stat multipliers never drop below this value.
const MIN_STAT_MULTIPLIER: float = 0.1

## Current character level (1..MAX_LEVEL).
var level: int = STARTING_LEVEL
## Experience accumulated toward the next level (0 .. xp_to_next(level) - 1).
var xp: int = 0
## Unspent skill points.
var skill_points: int = 0
## skill_id -> learned rank (only ranks > 0 are stored).
var skill_ranks: Dictionary = {}
## skill_id -> SkillData (insertion order = SKILL_ORDER).
var skills: Dictionary = {}
## branch -> Array[SkillData] in display order.
var skills_by_branch: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_skills()
	apply_to_core()


# --- Catalog ----------------------------------------------------------------

## (Re)loads every skill resource. Unknown ids in SKILL_ORDER are skipped with
## a warning; safe to call again after adding new .tres files.
func load_skills() -> void:
	skills.clear()
	skills_by_branch = {}
	for branch in BRANCH_ORDER:
		skills_by_branch[String(branch)] = []
	for skill_id in SKILL_ORDER:
		var path: String = "%s/%s.tres" % [SKILLS_DIR, skill_id]
		if not ResourceLoader.exists(path):
			push_warning("ProgressionSystem: ресурс навыка не найден: %s" % path)
			continue
		var skill := load(path) as SkillData
		if skill == null:
			push_warning("ProgressionSystem: %s не является SkillData" % path)
			continue
		if skill.id.is_empty():
			skill.id = skill_id
		skills[skill.id] = skill
		var branch: String = String(skill.branch)
		if not skills_by_branch.has(branch):
			skills_by_branch[branch] = []
		(skills_by_branch[branch] as Array).append(skill)


## Skill resource by id (null when unknown).
func get_skill(skill_id: String) -> SkillData:
	return skills.get(skill_id) as SkillData


## Skills of one branch in display order.
func get_branch_skills(branch: String) -> Array:
	return (skills_by_branch.get(branch, []) as Array).duplicate()


## Learned rank of a skill (0 when not learned or unknown).
func get_skill_rank(skill_id: String) -> int:
	return int(skill_ranks.get(skill_id, 0))


## True when the skill exists and already has its maximum rank.
func is_skill_maxed(skill_id: String) -> bool:
	var skill: SkillData = get_skill(skill_id)
	if skill == null:
		return false
	return get_skill_rank(skill_id) >= skill.max_rank


# --- Experience and levels ---------------------------------------------------

## XP needed to advance from `at_level` to `at_level + 1` (0 at MAX_LEVEL).
func xp_to_next(at_level: int = -1) -> int:
	var current: int = level if at_level < 0 else at_level
	if current >= MAX_LEVEL:
		return 0
	return BASE_XP_TO_NEXT + (current - STARTING_LEVEL) * XP_GROWTH_PER_LEVEL


## Adds experience. Every full threshold triggers [method level_up] (possibly
## several levels at once). Returns the number of levels gained. XP beyond
## MAX_LEVEL is discarded; non-positive amounts are ignored.
func add_xp(amount: int) -> int:
	if amount <= 0 or level >= MAX_LEVEL:
		return 0
	xp += amount
	var levels_gained: int = 0
	while level < MAX_LEVEL and xp >= xp_to_next():
		xp -= xp_to_next()
		if level_up():
			levels_gained += 1
	if level >= MAX_LEVEL:
		xp = 0
	xp_changed.emit(xp, xp_to_next(), level)
	print("[PROGRESSION] +%d XP: уровень %d, опыт %d / %d%s." % [
		amount, level, xp, xp_to_next(), (", новых уровней: %d" % levels_gained) if levels_gained > 0 else ""
	])
	return levels_gained


## Raises the level by one and grants [constant SKILL_POINTS_PER_LEVEL] skill
## point(s). Returns false at MAX_LEVEL. Does not touch XP (add_xp does).
func level_up() -> bool:
	if level >= MAX_LEVEL:
		return false
	level += 1
	skill_points += SKILL_POINTS_PER_LEVEL
	print("[PROGRESSION] Новый уровень: %d! Получено очков навыков: +%d (всего %d)." % [
		level, SKILL_POINTS_PER_LEVEL, skill_points
	])
	level_gained.emit(level, skill_points)
	skill_points_changed.emit(skill_points)
	stats_changed.emit()
	return true


# --- Skills ------------------------------------------------------------------

## Empty string when the skill can be learned right now; otherwise a short
## Russian reason (points / level / prerequisite / max rank).
func get_skill_block_reason(skill_id: String) -> String:
	var skill: SkillData = get_skill(skill_id)
	if skill == null:
		return "Навык не найден"
	if get_skill_rank(skill_id) >= skill.max_rank:
		return "Максимальный ранг"
	if skill_points < POINTS_PER_RANK:
		return "Недостаточно очков навыков"
	if level < skill.required_level:
		return "Нужен уровень %d" % skill.required_level
	if not skill.requires_skill.is_empty() and get_skill_rank(skill.requires_skill) < skill.requires_rank:
		var required: SkillData = get_skill(skill.requires_skill)
		var required_title: String = required.get_title() if required != null else skill.requires_skill
		return "Нужен навык «%s» (ранг %d)" % [required_title, skill.requires_rank]
	return ""


## True when [method unlock_skill] would succeed.
func can_unlock_skill(skill_id: String) -> bool:
	return get_skill_block_reason(skill_id).is_empty()


## Spends one skill point on the next rank of `skill_id`. Returns false when
## the skill is unknown, maxed, has no free point, the level is too low or the
## prerequisite is not met. Emits [signal skill_unlocked], [signal skills_changed]
## and [signal skill_points_changed].
func unlock_skill(skill_id: String) -> bool:
	if not can_unlock_skill(skill_id):
		return false
	var skill: SkillData = get_skill(skill_id)
	var new_rank: int = get_skill_rank(skill_id) + 1
	skill_ranks[skill_id] = new_rank
	skill_points -= POINTS_PER_RANK
	apply_to_core()
	print("[PROGRESSION] Навык «%s» улучшен: ранг %d / %d. Осталось очков: %d." % [
		skill.get_title(), new_rank, skill.max_rank, skill_points
	])
	skill_unlocked.emit(skill_id, new_rank)
	skill_points_changed.emit(skill_points)
	skills_changed.emit()
	stats_changed.emit()
	return true


## Combined multiplier of all learned MULTIPLIER skills for `stat`. Always
## >= [constant MIN_STAT_MULTIPLIER]; 1.0 when nothing affects the stat.
func get_stat_multiplier(stat: StringName) -> float:
	var result: float = 1.0
	for skill_id in skill_ranks:
		var skill: SkillData = get_skill(String(skill_id))
		if skill == null or skill.mode != SkillData.Mode.MULTIPLIER or skill.stat != stat:
			continue
		result *= 1.0 + skill.value_per_rank * float(get_skill_rank(String(skill_id)))
	return maxf(result, MIN_STAT_MULTIPLIER)


## Sum of all learned ADDITIVE skills for `stat` (0.0 when nothing affects it).
func get_stat_bonus(stat: StringName) -> float:
	var result: float = 0.0
	for skill_id in skill_ranks:
		var skill: SkillData = get_skill(String(skill_id))
		if skill == null or skill.mode != SkillData.Mode.ADDITIVE or skill.stat != stat:
			continue
		result += skill.value_per_rank * float(get_skill_rank(String(skill_id)))
	return result


## Critical hit chance in 0..1 (base + additive bonus, capped).
func get_crit_chance() -> float:
	return clampf(BASE_CRIT_CHANCE + get_stat_bonus(&"crit_chance"), 0.0, MAX_CRIT_CHANCE)


## Damage multiplier of a critical hit (base 1.5 + additive bonus).
func get_crit_multiplier() -> float:
	return maxf(BASE_CRIT_MULTIPLIER + get_stat_bonus(&"crit_damage"), 1.0)


## Pushes the energy-related multipliers into the Core autoload (max energy,
## regeneration, ability cost). Safe to call at any time.
func apply_to_core() -> void:
	var core: Node = get_node_or_null("/root/Core")
	if core == null or not core.has_method("apply_progression"):
		return
	core.apply_progression(
		get_stat_multiplier(&"max_energy"),
		get_stat_multiplier(&"energy_regen"),
		get_stat_multiplier(&"ability_cost")
	)


# --- State / persistence -----------------------------------------------------

## Clears every learned rank and returns to level 1 with 0 XP and 0 points.
func reset() -> void:
	level = STARTING_LEVEL
	xp = 0
	skill_points = 0
	skill_ranks.clear()
	apply_to_core()
	xp_changed.emit(xp, xp_to_next(), level)
	skill_points_changed.emit(skill_points)
	skills_changed.emit()
	stats_changed.emit()


## JSON-compatible snapshot: skills are stored by id -> rank.
func to_dict() -> Dictionary:
	return {
		"level": level,
		"xp": xp,
		"skill_points": skill_points,
		"skills": skill_ranks.duplicate(true),
	}


## Restores state from [method to_dict] output. Unknown skills, out-of-range
## ranks and invalid numbers are ignored/clamped, so a damaged save can never
## break progression. Applies energy bonuses to the Core autoload.
func from_dict(data: Dictionary) -> void:
	level = clampi(int(data.get("level", STARTING_LEVEL)), STARTING_LEVEL, MAX_LEVEL)
	skill_points = maxi(int(data.get("skill_points", 0)), 0)
	var restored_ranks: Dictionary = {}
	var raw_skills = data.get("skills", {})
	if typeof(raw_skills) == TYPE_DICTIONARY:
		for key in raw_skills:
			var skill: SkillData = get_skill(String(key))
			if skill == null:
				continue
			var rank: int = clampi(int(raw_skills[key]), 0, skill.max_rank)
			if rank > 0:
				restored_ranks[skill.id] = rank
	skill_ranks = restored_ranks
	var max_xp: int = xp_to_next()
	xp = clampi(int(data.get("xp", 0)), 0, maxi(max_xp - 1, 0)) if max_xp > 0 else 0
	apply_to_core()
	xp_changed.emit(xp, xp_to_next(), level)
	skill_points_changed.emit(skill_points)
	skills_changed.emit()
	stats_changed.emit()


## Total number of learned ranks (useful for UI and logs).
func get_total_ranks() -> int:
	var total: int = 0
	for skill_id in skill_ranks:
		total += int(skill_ranks[skill_id])
	return total
