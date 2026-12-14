extends CanvasLayer
## RE:CORE System / Part 3: core management UI (scenes/ui/core_ui.tscn).
##
## Opens and closes with C (action "toggle_core_ui"), Esc closes it too.
## (Since Part 4 the I / Tab keys belong to the inventory menu, which opens on
## the separate "toggle_inventory" action.)
## While open the SceneTree is paused (get_tree().paused = true); this layer
## and its children run in PROCESS_MODE_ALWAYS, so buttons and the toggle key
## keep working under pause. Closing (or leaving the tree while open) restores
## the pause state the menu itself set. The menu is in the "pause_menus" group:
## opening it closes the inventory UI first, so two modals never stack.
##
## Contents:
##   - energy bar + numeric label (reads the Core autoload);
##   - three module slots: Q / E / R (slot 0 / 1 / 2) with a remove button;
##   - inventory: one button per owned module, disabled when already equipped;
##   - combinations: every known recipe, highlighted when currently available.
##
## The UI never changes energy or executes abilities; it only calls the public
## API of the Core autoload and re-renders on its signals.

const Comb := preload("res://scripts/core/combinator.gd")

## Key label of each slot (0 = Q, 1 = E, 2 = R).
const KEY_LABELS: Array[String] = ["Q", "E", "R"]
const TEXT_DIM := Color(0.62, 0.72, 0.85, 0.95)
const TEXT_NAME := Color(0.93, 0.97, 1.0, 1.0)
const TEXT_ACTIVE := Color("ffe2a8")

@onready var _root: Control = $Root
@onready var _energy_bar: ProgressBar = $Root/Panel/Margin/Layout/EnergyBar
@onready var _energy_label: Label = $Root/Panel/Margin/Layout/Header/EnergyLabel
@onready var _slots_row: HBoxContainer = $Root/Panel/Margin/Layout/Slots
@onready var _inventory_row: HBoxContainer = $Root/Panel/Margin/Layout/Inventory
@onready var _combos_box: VBoxContainer = $Root/Panel/Margin/Layout/Combos

var _is_open: bool = false
## True only when this menu paused the tree, so close() never unpauses a
## pause that belongs to someone else.
var _owns_pause: bool = false
## The Core autoload, resolved by node path (works in test scripts too).
var _core: CoreSystem = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	_core = get_node_or_null("/root/Core") as CoreSystem
	_connect_core()
	for slot_index in range(_slots_row.get_child_count()):
		var key_label := _slot_node(slot_index, "Top/KeyLabel") as Label
		if key_label != null:
			key_label.text = _key_label(slot_index)
		var remove_button := _slot_node(slot_index, "RemoveButton") as Button
		if remove_button != null:
			remove_button.focus_mode = Control.FOCUS_NONE
			remove_button.pressed.connect(_on_remove_pressed.bind(slot_index))
	_refresh_all()


func _exit_tree() -> void:
	# Reloading the room while the menu is open must not leave the new scene
	# paused.
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _connect_core() -> void:
	if _core == null:
		return
	if not _core.energy_changed.is_connected(_on_energy_changed):
		_core.energy_changed.connect(_on_energy_changed)
	if not _core.loadout_changed.is_connected(_on_loadout_changed):
		_core.loadout_changed.connect(_on_loadout_changed)


# --- Open / close -----------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_core_ui"):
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
	_refresh_all()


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


## Closes other open pause menus (e.g. the inventory) before showing this one.
func _close_other_pause_menus() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group("pause_menus"):
		if node == self or not node.has_method("close") or not node.has_method("is_open"):
			continue
		if node.call("is_open"):
			node.call("close")


# --- Core signal handlers ---------------------------------------------------

func _on_energy_changed(_current: float, _maximum: float) -> void:
	_refresh_energy()


func _on_loadout_changed(_slots: Array) -> void:
	_refresh_all()


# --- Refresh ----------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_energy()
	_refresh_slots()
	_refresh_inventory()
	_refresh_combos()


func _refresh_energy() -> void:
	if _core == null:
		return
	if _energy_bar != null:
		_energy_bar.max_value = _core.max_energy
		_energy_bar.value = _core.energy
	if _energy_label != null:
		_energy_label.text = "ЭНЕРГИЯ %d / %d" % [int(floorf(_core.energy)), int(roundf(_core.max_energy))]


func _refresh_slots() -> void:
	if _core == null:
		return
	for slot_index in range(_core.MAX_SLOTS):
		var module: ModuleData = _core.get_slot(slot_index)
		var ability: Dictionary = _core.get_ability_for_slot(slot_index)

		var icon := _slot_node(slot_index, "Top/Icon") as ColorRect
		var name_label := _slot_node(slot_index, "ModuleName") as Label
		var info_label := _slot_node(slot_index, "ModuleInfo") as Label
		var cost_label := _slot_node(slot_index, "Top/CostLabel") as Label
		var remove_button := _slot_node(slot_index, "RemoveButton") as Button

		if name_label != null:
			name_label.text = module.get_title() if module != null else "— пусто —"
			name_label.add_theme_color_override("font_color", TEXT_NAME if module != null else TEXT_DIM)
			name_label.tooltip_text = module.description if module != null else ""
		if icon != null:
			if module != null:
				icon.color = module.icon_color
				icon.modulate = Color.WHITE
			else:
				icon.color = Color(0.2, 0.28, 0.42, 1.0)
				icon.modulate = Color.WHITE
		if cost_label != null:
			# Part 7: show the effective (progression-discounted) price.
			cost_label.text = ("%d эн." % _core.get_effective_cost_for_slot(slot_index)) if not ability.is_empty() else "—"
		if info_label != null:
			info_label.text = _slot_info_text(slot_index, module, ability)
			info_label.add_theme_color_override("font_color", TEXT_ACTIVE if ability.get("combo", false) else TEXT_DIM)
			info_label.tooltip_text = module.description if module != null else ""
		if remove_button != null:
			remove_button.visible = module != null
			remove_button.disabled = module == null


func _slot_info_text(slot_index: int, module: ModuleData, ability: Dictionary) -> String:
	var parts: Array[String] = []
	if module != null:
		parts.append("%s · %s" % [module.get_category_title(), module.get_rarity_title()])
	if not ability.is_empty():
		var combo_suffix: String = " (комбо)" if ability.get("combo", false) else ""
		parts.append("%s: «%s»%s" % [_key_label(slot_index), ability.get("title", "?"), combo_suffix])
	if parts.is_empty():
		return "Слот свободен"
	return "\n".join(parts)


func _refresh_inventory() -> void:
	if _inventory_row == null or _core == null:
		return
	for child in _inventory_row.get_children():
		_inventory_row.remove_child(child)
		child.queue_free()
	for module in _core.available_modules:
		var equipped: bool = _core.has_module(module)
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0.0, 66.0)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.text = "%s%s\n%d энергии · %s" % [
			module.get_title(), "  ✓" if equipped else "", module.energy_cost, module.get_rarity_title()
		]
		button.disabled = equipped
		button.tooltip_text = module.description
		button.add_theme_font_size_override("font_size", 16)
		button.pressed.connect(_on_inventory_pressed.bind(module))
		_inventory_row.add_child(button)


func _refresh_combos() -> void:
	if _combos_box == null or _core == null:
		return
	for child in _combos_box.get_children():
		_combos_box.remove_child(child)
		child.queue_free()
	var active: Array[StringName] = _core.get_active_combos()
	for combo in Comb.get_combo_list():
		var combo_id: StringName = combo["id"]
		var is_active: bool = active.has(combo_id)
		var key_text: String = _key_label(int(combo["slot"]))
		var label := Label.new()
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 15)
		label.tooltip_text = combo.get("description", "")
		if is_active:
			label.text = "● %s — %s · %s · %d эн.  [ДОСТУПНО]" % [
				combo["title"], combo["recipe_title"], key_text, int(combo["cost"])
			]
			label.add_theme_color_override("font_color", TEXT_ACTIVE)
		else:
			label.text = "○ %s — %s · %s · %d эн." % [
				combo["title"], combo["recipe_title"], key_text, int(combo["cost"])
			]
			label.add_theme_color_override("font_color", TEXT_DIM)
		_combos_box.add_child(label)


# --- Button handlers --------------------------------------------------------

func _on_inventory_pressed(module: ModuleData) -> void:
	if _core == null:
		return
	var slot_index: int = _core.add_module(module)
	if slot_index >= 0:
		print("[CORE UI] «%s» установлен в слот %s." % [module.get_title(), _key_label(slot_index)])
	else:
		print("[CORE UI] Не удалось установить «%s»: нет свободного слота или модуль уже установлен." % module.get_title())
	_refresh_all()


func _on_remove_pressed(slot_index: int) -> void:
	if _core == null:
		return
	var module: ModuleData = _core.remove_module(slot_index)
	if module != null:
		print("[CORE UI] «%s» снят со слота %s." % [module.get_title(), _key_label(slot_index)])
	_refresh_all()


# --- Helpers ----------------------------------------------------------------

func _slot_node(slot_index: int, node_path: String) -> Node:
	if _slots_row == null:
		return null
	return _slots_row.get_node_or_null("Slot%d/Margin/Layout/%s" % [slot_index, node_path])


func _key_label(slot_index: int) -> String:
	if slot_index >= 0 and slot_index < KEY_LABELS.size():
		return KEY_LABELS[slot_index]
	return "?"
