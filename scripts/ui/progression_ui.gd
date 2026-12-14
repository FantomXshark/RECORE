extends CanvasLayer
## RE:CORE / Part 7: progression UI (scenes/ui/progression_ui.tscn).
##
## Opens with K (action "toggle_progression") or through [method open] from the
## "Ядро прокачки" station of the base hub. Esc closes it. While open the
## SceneTree is paused (this layer runs in PROCESS_MODE_ALWAYS) and every other
## modal menu in the "pause_menus" group is closed first, so two modals never
## stack. Closing restores only the pause this menu itself set.
##
## Layout:
##   - header: level, unspent skill points, close hint;
##   - XP bar of the current level;
##   - summary line with the resulting stats multipliers;
##   - three columns (Разрушение / Контроль / Энергия), one card per skill in
##     the branch: name, rank X / max, description, requirements and a button
##     that spends one skill point ("Изучить") or explains why it is locked;
##   - status line with the result of the last action.
##
## The UI never changes state directly: it calls ProgressionSystem.can_unlock_skill
## / unlock_skill and re-renders on the Progression signals.

const BRANCH_COLUMN_NODES: Dictionary = {
	"destruction": "DestructionColumn",
	"control": "ControlColumn",
	"energy": "EnergyColumn",
}

const TEXT_DIM := Color(0.62, 0.72, 0.85, 0.95)
const TEXT_NAME := Color(0.93, 0.97, 1.0, 1.0)
const TEXT_ACTIVE := Color("ffe2a8")
const TEXT_GOOD := Color("7cf0c8")
const TEXT_WARN := Color("ff8a7a")
const TEXT_REQ := Color(0.56, 0.66, 0.82, 0.9)
const COLOR_CARD_BG := Color(0.07451, 0.117647, 0.196078, 1.0)
const COLOR_BUTTON_READY := Color(0.2, 0.34, 0.5, 1.0)

@onready var _root: Control = $Root
@onready var _level_label: Label = $Root/Panel/Margin/Layout/Header/LevelLabel
@onready var _points_label: Label = $Root/Panel/Margin/Layout/Header/PointsLabel
@onready var _xp_bar: ProgressBar = $Root/Panel/Margin/Layout/XpRow/XpBar
@onready var _xp_label: Label = $Root/Panel/Margin/Layout/XpRow/XpLabel
@onready var _summary_label: Label = $Root/Panel/Margin/Layout/SummaryLabel
@onready var _status_label: Label = $Root/Panel/Margin/Layout/StatusLabel

var _is_open: bool = false
## True only when this menu paused the tree.
var _owns_pause: bool = false
var _progression: ProgressionSystem = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	_progression = get_node_or_null("/root/Progression") as ProgressionSystem
	_connect_progression()
	_refresh()


func _exit_tree() -> void:
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _connect_progression() -> void:
	if _progression == null:
		return
	if not _progression.xp_changed.is_connected(_on_progression_changed):
		_progression.xp_changed.connect(_on_progression_changed)
	if not _progression.level_gained.is_connected(_on_level_up):
		_progression.level_gained.connect(_on_level_up)
	if not _progression.skill_points_changed.is_connected(_on_points_changed):
		_progression.skill_points_changed.connect(_on_points_changed)
	if not _progression.skills_changed.is_connected(_on_skills_changed):
		_progression.skills_changed.connect(_on_skills_changed)
	if not _progression.stats_changed.is_connected(_on_stats_changed):
		_progression.stats_changed.connect(_on_stats_changed)


# --- Open / close ------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_progression"):
		toggle()
		get_viewport().set_input_as_handled()
	elif _is_open and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func is_open() -> bool:
	return _is_open


func toggle() -> void:
	if _is_open:
		close()
	else:
		open()


## Shows the menu and pauses the game.
func open() -> void:
	if _is_open:
		return
	_close_other_pause_menus()
	_is_open = true
	_root.visible = true
	var tree: SceneTree = get_tree()
	if tree != null and not tree.paused:
		tree.paused = true
		_owns_pause = true
	_refresh()


## Hides the menu and resumes the game when this menu paused it.
func close() -> void:
	if not _is_open:
		return
	_is_open = false
	_root.visible = false
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			node.call("close")


# --- Signal handlers ---------------------------------------------------------

func _on_progression_changed(_xp: int, _xp_needed: int, _level: int) -> void:
	if _is_open:
		_refresh()


func _on_level_up(new_level: int, _points: int) -> void:
	_set_status("Новый уровень: %d! Получено очков навыков: +%d." % [new_level, ProgressionSystem.SKILL_POINTS_PER_LEVEL], TEXT_GOOD)
	if _is_open:
		_refresh()


func _on_points_changed(_points: int) -> void:
	if _is_open:
		_refresh()


func _on_skills_changed() -> void:
	if _is_open:
		_refresh()


func _on_stats_changed() -> void:
	if _is_open:
		_refresh()


# --- Refresh -----------------------------------------------------------------

func _refresh() -> void:
	if _progression == null or _root == null:
		return
	var points: int = _progression.skill_points
	_level_label.text = "Уровень %d" % _progression.level
	_points_label.text = "Очки навыков: %d" % points
	_points_label.add_theme_color_override("font_color", TEXT_ACTIVE if points > 0 else TEXT_DIM)
	var needed: int = _progression.xp_to_next()
	if needed > 0:
		_xp_bar.max_value = float(needed)
		_xp_bar.value = float(_progression.xp)
		_xp_label.text = "Опыт %d / %d" % [_progression.xp, needed]
	else:
		_xp_bar.max_value = 1.0
		_xp_bar.value = 1.0
		_xp_label.text = "Максимальный уровень"
	_summary_label.text = _stats_summary()
	for branch in ProgressionSystem.BRANCH_ORDER:
		_refresh_branch(branch)


## Rebuilds the cards of one branch column.
func _refresh_branch(branch: String) -> void:
	var container: VBoxContainer = _branch_skills_node(branch)
	if container == null:
		return
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	for skill in _progression.get_branch_skills(branch):
		container.add_child(_make_skill_card(skill as SkillData))


func _branch_skills_node(branch: String) -> VBoxContainer:
	var column_name: String = String(BRANCH_COLUMN_NODES.get(branch, ""))
	if column_name.is_empty():
		return null
	return get_node_or_null("Root/Panel/Margin/Layout/Scroll/Columns/%s/Skills" % column_name) as VBoxContainer


## One skill card: name, rank, description, requirements and the learn button.
func _make_skill_card(skill: SkillData) -> Control:
	var rank: int = _progression.get_skill_rank(skill.id)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.set_meta("skill_id", skill.id)
	panel.add_theme_stylebox_override("panel", _card_style(skill, rank))

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.color = skill.icon_color if rank > 0 else Color(skill.icon_color.r, skill.icon_color.g, skill.icon_color.b, 0.4)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(dot)

	var name_label := Label.new()
	name_label.text = skill.get_title()
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", TEXT_NAME if rank > 0 else Color(0.82, 0.87, 0.95, 1.0))
	top.add_child(name_label)

	var rank_label := Label.new()
	rank_label.name = "RankLabel"
	rank_label.text = "%d / %d" % [rank, skill.max_rank]
	rank_label.add_theme_font_size_override("font_size", 14)
	rank_label.add_theme_color_override("font_color", TEXT_ACTIVE if rank > 0 else TEXT_DIM)
	top.add_child(rank_label)

	var description := Label.new()
	description.name = "Description"
	description.text = skill.description
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	description.add_theme_font_size_override("font_size", 12)
	description.add_theme_color_override("font_color", TEXT_DIM)
	box.add_child(description)

	var requirement_text: String = _requirements_text(skill)
	if not requirement_text.is_empty():
		var requirements := Label.new()
		requirements.name = "Requirements"
		requirements.text = requirement_text
		requirements.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		requirements.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		requirements.add_theme_font_size_override("font_size", 11)
		requirements.add_theme_color_override("font_color", TEXT_REQ)
		box.add_child(requirements)

	var button := Button.new()
	button.name = "LearnButton"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, 28)
	button.add_theme_font_size_override("font_size", 13)
	var reason: String = _progression.get_skill_block_reason(skill.id)
	if reason.is_empty():
		button.text = "Изучить · %d очк.  (%s → %s)" % [
			ProgressionSystem.POINTS_PER_RANK, _rank_bonus_text(skill, rank), _rank_bonus_text(skill, rank + 1)
		]
		button.tooltip_text = "Потратить очко навыков на следующий ранг."
		button.pressed.connect(_on_skill_pressed.bind(skill.id))
	else:
		button.text = reason
		button.disabled = true
		button.tooltip_text = reason
	box.add_child(button)
	return panel


func _card_style(skill: SkillData, rank: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_CARD_BG
	style.border_color = Color(skill.icon_color.r, skill.icon_color.g, skill.icon_color.b, 0.7 if rank > 0 else 0.25)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	return style


## "Требования: Уровень 3, Слабое место: ранг 1" or "" when the skill has none.
func _requirements_text(skill: SkillData) -> String:
	var parts: Array[String] = []
	if skill.required_level > ProgressionSystem.STARTING_LEVEL:
		parts.append("Уровень %d" % skill.required_level)
	if not skill.requires_skill.is_empty():
		var required: SkillData = _progression.get_skill(skill.requires_skill)
		var required_title: String = required.get_title() if required != null else skill.requires_skill
		parts.append("%s: ранг %d" % [required_title, skill.requires_rank])
	if parts.is_empty():
		return ""
	return "Требования: " + ", ".join(parts)


## "+8%" / "-8%" / "0%" for a given rank of a skill.
func _rank_bonus_text(skill: SkillData, at_rank: int) -> String:
	var percent: int = int(round(skill.value_per_rank * float(at_rank) * 100.0))
	if percent > 0:
		return "+%d%%" % percent
	return "%d%%" % percent


## One line with every derived stat multiplier / bonus of the build.
func _stats_summary() -> String:
	return "Урон ×%.2f · Крит %d%% (×%.2f) · Замедление: сила ×%.2f, длит. ×%.2f, радиус ×%.2f · Уклонение ×%.2f · Энергия ×%.2f · Реген ×%.2f · Цена ×%.2f · Сила ядра ×%.2f" % [
		_progression.get_stat_multiplier(&"damage"),
		int(round(_progression.get_crit_chance() * 100.0)),
		_progression.get_crit_multiplier(),
		_progression.get_stat_multiplier(&"slow_power"),
		_progression.get_stat_multiplier(&"slow_duration"),
		_progression.get_stat_multiplier(&"slow_radius"),
		_progression.get_stat_multiplier(&"dodge_cooldown"),
		_progression.get_stat_multiplier(&"max_energy"),
		_progression.get_stat_multiplier(&"energy_regen"),
		_progression.get_stat_multiplier(&"ability_cost"),
		_progression.get_stat_multiplier(&"ability_damage"),
	]


# --- Actions -----------------------------------------------------------------

func _on_skill_pressed(skill_id: String) -> void:
	if _progression == null:
		return
	var reason: String = _progression.get_skill_block_reason(skill_id)
	if not reason.is_empty():
		_set_status(reason, TEXT_WARN)
		_refresh()
		return
	if _progression.unlock_skill(skill_id):
		var skill: SkillData = _progression.get_skill(skill_id)
		_set_status("Навык «%s» улучшен до ранга %d / %d." % [
			skill.get_title(), _progression.get_skill_rank(skill_id), skill.max_rank
		], TEXT_GOOD)
	else:
		_set_status("Не удалось улучшить навык.", TEXT_WARN)
	_refresh()


func _set_status(text: String, color: Color = TEXT_DIM) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)


## Test/tool helper: the learn button of a skill card, or null when the skill
## is not shown.
func get_skill_button(skill_id: String) -> Button:
	if _progression == null:
		return null
	var skill: SkillData = _progression.get_skill(skill_id)
	if skill == null:
		return null
	var container: VBoxContainer = _branch_skills_node(String(skill.branch))
	if container == null:
		return null
	for card in container.get_children():
		if String(card.get_meta("skill_id", "")) == skill_id:
			return card.find_child("LearnButton", true, false) as Button
	return null


## Test/tool helper: the rank label ("1 / 3") of a skill card, or null.
func get_skill_rank_label(skill_id: String) -> Label:
	if _progression == null:
		return null
	var skill: SkillData = _progression.get_skill(skill_id)
	if skill == null:
		return null
	var container: VBoxContainer = _branch_skills_node(String(skill.branch))
	if container == null:
		return null
	for card in container.get_children():
		if String(card.get_meta("skill_id", "")) == skill_id:
			return card.find_child("RankLabel", true, false) as Label
	return null
