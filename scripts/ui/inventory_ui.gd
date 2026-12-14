extends CanvasLayer
## RE:CORE / Part 4: inventory UI (scenes/ui/inventory_ui.tscn).
##
## Opens and closes with I or Tab (action "toggle_inventory"); Esc closes it
## too. While open the SceneTree is paused (get_tree().paused = true); this
## layer runs in PROCESS_MODE_ALWAYS, so clicks and the toggle key keep working
## under pause. Closing (or leaving the tree while open) restores the pause
## state the menu itself set. Other menus in the "pause_menus" group (the core
## UI) are closed before this one opens, so two modals never stack.
##
## Contents:
##   - header with the slot counter ("СЛОТЫ занято / 20");
##   - a 5 x 4 GridContainer of 20 slots (one per inventory entry, then empty
##     slots). Every filled slot shows the item icon placeholder, name,
##     category + rarity, quantity, an equipment state line and a frame in the
##     rarity colour: Common grey, Uncommon green, Rare blue, Epic purple,
##     Legendary gold. The active weapon gets a bright gold frame;
##   - status line with the result of the last action ("Нет свободных слотов"
##     etc.);
##   - footer with the controls.
##
## Click actions:
##   MODULE   - installs the module into the first free RE:CORE slot via
##              Core.add_module(). No free slot -> "Нет свободных слотов".
##   WEAPON   - makes the weapon active: Inventory.set_active_weapon() and
##              PlayerController.equip_weapon(), which changes LMB damage,
##              attack speed, reach and the attack visual.
##   RESOURCE - only shows its description in the status line.
##
## The UI changes nothing itself: it calls the public API of the Inventory
## autoload, the Core autoload and the player, and re-renders on their signals.

const GRID_COLUMNS: int = 5
const SLOT_HEIGHT: float = 104.0

const TEXT_DIM := Color(0.62, 0.72, 0.85, 0.95)
const TEXT_NAME := Color(0.93, 0.97, 1.0, 1.0)
const TEXT_ACTIVE := Color("ffe2a8")
const TEXT_GOOD := Color("7cf0c8")
const TEXT_WARN := Color("ff8a7a")
const COLOR_EMPTY_BORDER := Color(0.141176, 0.227451, 0.356863, 1.0)
const COLOR_EMPTY_BG := Color(0.054902, 0.086275, 0.145098, 0.92)
const COLOR_SLOT_BG := Color(0.07451, 0.121569, 0.2, 1.0)
const COLOR_SLOT_BG_ACTIVE := Color(0.129412, 0.156863, 0.211765, 1.0)
const COLOR_HOVER_BORDER := Color(0.93, 0.97, 1.0, 0.95)

@onready var _root: Control = $Root
@onready var _grid: GridContainer = $Root/Panel/Margin/Layout/Grid
@onready var _capacity_label: Label = $Root/Panel/Margin/Layout/Header/CapacityLabel
@onready var _status_label: Label = $Root/Panel/Margin/Layout/StatusLabel

var _is_open: bool = false
## True only when this menu paused the tree.
var _owns_pause: bool = false
## The Inventory autoload (/root/Inventory), resolved by node path.
var _inventory: Node = null
## The Core autoload (/root/Core).
var _core: CoreSystem = null
## The player in the current room (found through the "player" group).
var _player: PlayerController = null
## Entries currently shown in the grid, indexed by slot; {} = empty slot.
var _slot_entries: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menus")
	_is_open = false
	_root.visible = false
	_inventory = get_node_or_null("/root/Inventory")
	_core = get_node_or_null("/root/Core") as CoreSystem
	if _grid != null:
		_grid.columns = GRID_COLUMNS
	_connect_signals()
	_connect_player()
	_refresh()


func _exit_tree() -> void:
	# Reloading the room while the menu is open must not leave the new scene
	# paused.
	if _owns_pause:
		_owns_pause = false
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.paused = false


func _connect_signals() -> void:
	if _inventory != null and not _inventory.is_connected("inventory_changed", _on_inventory_changed):
		_inventory.connect("inventory_changed", _on_inventory_changed)
	if _core != null and not _core.loadout_changed.is_connected(_on_loadout_changed):
		_core.loadout_changed.connect(_on_loadout_changed)


## Resolves the player of the current room and listens to weapon switches.
func _connect_player() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var player := tree.get_first_node_in_group("player") as PlayerController
	if player == _player:
		return
	if _player != null and is_instance_valid(_player) and _player.weapon_changed.is_connected(_on_weapon_changed):
		_player.weapon_changed.disconnect(_on_weapon_changed)
	_player = player
	if _player != null and not _player.weapon_changed.is_connected(_on_weapon_changed):
		_player.weapon_changed.connect(_on_weapon_changed)


# --- Open / close -----------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_inventory"):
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


## Shows the inventory and pauses the game.
func open() -> void:
	if _is_open:
		return
	_close_other_pause_menus()
	_connect_signals()
	_connect_player()
	_is_open = true
	_root.visible = true
	var tree: SceneTree = get_tree()
	if tree != null and not tree.paused:
		tree.paused = true
		_owns_pause = true
	_refresh()


## Hides the inventory and resumes the game when this menu paused it.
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


# --- Signal handlers --------------------------------------------------------

func _on_inventory_changed() -> void:
	_refresh()


func _on_loadout_changed(_slots: Array) -> void:
	_refresh()


func _on_weapon_changed(_weapon: WeaponData) -> void:
	_refresh()


# --- Refresh ----------------------------------------------------------------

func _refresh() -> void:
	if _inventory == null:
		_inventory = get_node_or_null("/root/Inventory")
	if _inventory == null or _grid == null:
		return
	_refresh_capacity()
	_rebuild_grid()


func _refresh_capacity() -> void:
	if _capacity_label == null or _inventory == null:
		return
	var used: int = int(_inventory.get_used_slots())
	var maximum: int = int(_inventory.MAX_SLOTS)
	_capacity_label.text = "СЛОТЫ %d / %d" % [used, maximum]
	if used >= maximum:
		_capacity_label.add_theme_color_override("font_color", TEXT_WARN)
	else:
		_capacity_label.add_theme_color_override("font_color", TEXT_ACTIVE)


func _rebuild_grid() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_slot_entries.clear()

	var entries: Array[Dictionary] = _inventory.get_all_items()
	var maximum: int = int(_inventory.MAX_SLOTS)
	for slot_index in range(maximum):
		var entry: Dictionary = entries[slot_index] if slot_index < entries.size() else {}
		_slot_entries.append(entry)
		_grid.add_child(_build_slot(slot_index, entry))


func _build_slot(slot_index: int, entry: Dictionary) -> PanelContainer:
	var has_item: bool = not entry.is_empty()
	var item: ItemData = entry.get("item", null) if has_item else null
	var quantity: int = int(entry.get("quantity", 0)) if has_item else 0
	var rarity_color: Color = item.get_rarity_color() if item != null else COLOR_EMPTY_BORDER

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0.0, SLOT_HEIGHT)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _make_slot_style(item, rarity_color, has_item, false))
	panel.name = "Slot%d" % slot_index
	if has_item:
		panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		panel.tooltip_text = _build_tooltip(item, quantity)
		panel.gui_input.connect(_on_slot_gui_input.bind(slot_index))
		panel.mouse_entered.connect(_on_slot_mouse_entered.bind(panel, item, rarity_color, has_item))
		panel.mouse_exited.connect(_on_slot_mouse_exited.bind(panel, item, rarity_color, has_item))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 9)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_right", 9)
	margin.add_theme_constant_override("margin_bottom", 6)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 2)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(layout)

	# Row 1: icon placeholder + item name.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(top)

	if item != null and item.icon != null:
		var texture_rect := TextureRect.new()
		texture_rect.texture = item.icon
		texture_rect.custom_minimum_size = Vector2(22.0, 22.0)
		texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		texture_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(texture_rect)
	else:
		var icon_rect := ColorRect.new()
		icon_rect.custom_minimum_size = Vector2(22.0, 22.0)
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.color = item.icon_color if item != null else Color(0.086275, 0.133333, 0.215686, 1.0)
		top.add_child(icon_rect)

	var name_label := Label.new()
	name_label.text = item.get_title() if item != null else "Пусто"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 14 if item != null else 12)
	name_label.add_theme_color_override("font_color", TEXT_NAME if item != null else TEXT_DIM)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(name_label)

	# Row 2: category + rarity.
	var info_label := Label.new()
	info_label.add_theme_font_size_override("font_size", 11)
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if item != null:
		info_label.text = "%s · %s" % [item.get_category_title(), item.get_rarity_title()]
		info_label.add_theme_color_override("font_color", rarity_color.lightened(0.18))
	else:
		info_label.text = ""
	layout.add_child(info_label)

	# Row 3: equipment state (left) and quantity (right).
	var bottom := HBoxContainer.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(bottom)

	var state_label := Label.new()
	state_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	state_label.size_flags_vertical = Control.SIZE_SHRINK_END
	state_label.add_theme_font_size_override("font_size", 11)
	state_label.clip_text = true
	state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var state_text: String = _slot_state_text(item)
	state_label.text = state_text
	state_label.add_theme_color_override("font_color", _slot_state_color(item))
	bottom.add_child(state_label)

	var quantity_label := Label.new()
	quantity_label.size_flags_vertical = Control.SIZE_SHRINK_END
	quantity_label.add_theme_font_size_override("font_size", 13)
	quantity_label.add_theme_color_override("font_color", TEXT_ACTIVE)
	quantity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if item != null and (item.stackable or quantity > 1):
		quantity_label.text = "×%d" % quantity
	else:
		quantity_label.text = ""
	bottom.add_child(quantity_label)

	return panel


func _make_slot_style(item: ItemData, rarity_color: Color, has_item: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(6)
	if not has_item:
		style.bg_color = COLOR_EMPTY_BG
		style.border_color = COLOR_EMPTY_BORDER
		style.set_border_width_all(1)
		return style
	style.bg_color = COLOR_SLOT_BG
	style.border_color = rarity_color
	style.set_border_width_all(2)
	if _is_active_weapon(item):
		style.bg_color = COLOR_SLOT_BG_ACTIVE
		style.border_color = TEXT_ACTIVE
		style.set_border_width_all(3)
	if hovered:
		style.border_color = COLOR_HOVER_BORDER
		style.set_border_width_all(3)
	return style


func _slot_state_text(item: ItemData) -> String:
	if item == null:
		return ""
	match item.category:
		ItemData.Category.MODULE:
			var slot_index: int = _module_slot(item)
			if slot_index >= 0:
				return "В ядре: %s" % _core.get_slot_key_name(slot_index)
			if _first_free_slot() < 0:
				return "Нет свободных слотов"
			return "Клик — установить в ядро"
		ItemData.Category.WEAPON:
			if _is_active_weapon(item):
				return "Активное оружие"
			return "Клик — экипировать"
		_:
			return "Материал для крафта"


func _slot_state_color(item: ItemData) -> Color:
	if item == null:
		return TEXT_DIM
	match item.category:
		ItemData.Category.MODULE:
			if _module_slot(item) >= 0:
				return TEXT_ACTIVE
			return TEXT_WARN if _first_free_slot() < 0 else TEXT_DIM
		ItemData.Category.WEAPON:
			return TEXT_ACTIVE if _is_active_weapon(item) else TEXT_DIM
		_:
			return TEXT_DIM


func _build_tooltip(item: ItemData, quantity: int) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("%s · %s · %s" % [item.get_title(), item.get_category_title(), item.get_rarity_title()])
	if not item.get_description().is_empty():
		lines.append(item.get_description())
	var weapon: WeaponData = item.as_weapon()
	if weapon != null:
		lines.append("Урон %d · %.1f атк/с · дальность %d px" % [
			weapon.damage, weapon.attack_speed, int(round(weapon.get_total_range()))
		])
		lines.append("Активное оружие" if _is_active_weapon(item) else "Клик — сделать активным оружием")
	elif item.category == ItemData.Category.MODULE:
		lines.append("Клик — установить в первый свободный слот ядра RE:CORE")
	else:
		lines.append("Количество: %d / %d" % [quantity, item.get_stack_limit()])
	return "\n".join(lines)


# --- Helpers ----------------------------------------------------------------

func _is_active_weapon(item: ItemData) -> bool:
	if item == null or item.category != ItemData.Category.WEAPON:
		return false
	if _inventory != null and String(_inventory.active_weapon_id) == item.get_id():
		return true
	return _player != null and _player.current_weapon == item.as_weapon()


## Index of the core slot holding this module, or -1.
func _module_slot(item: ItemData) -> int:
	if item == null or item.module == null or _core == null:
		return -1
	return _core.find_module_slot(item.module)


# --- Slot interaction -------------------------------------------------------

func _on_slot_gui_input(event: InputEvent, slot_index: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	# Deferred: the grid is rebuilt on refresh, so the clicked slot must not be
	# freed while it is still emitting gui_input.
	call_deferred("activate_slot", slot_index)


func _on_slot_mouse_entered(panel: PanelContainer, item: ItemData, rarity_color: Color, has_item: bool) -> void:
	panel.add_theme_stylebox_override("panel", _make_slot_style(item, rarity_color, has_item, true))


func _on_slot_mouse_exited(panel: PanelContainer, item: ItemData, rarity_color: Color, has_item: bool) -> void:
	panel.add_theme_stylebox_override("panel", _make_slot_style(item, rarity_color, has_item, false))


## Number of slot panels currently shown (always [constant Inventory.MAX_SLOTS]).
func get_slot_count() -> int:
	return _slot_entries.size()


## Inventory entry shown in `slot_index` ({} for an empty slot).
func get_slot_entry(slot_index: int) -> Dictionary:
	if slot_index < 0 or slot_index >= _slot_entries.size():
		return {}
	return _slot_entries[slot_index]


## Slot panel Control for `slot_index` (for styles, tooltips and tests).
func get_slot_panel(slot_index: int) -> Control:
	var node: Node = _grid.get_node_or_null("Slot%d" % slot_index) if _grid != null else null
	return node as Control


## Current text of the status line.
func get_status_text() -> String:
	return _status_label.text if _status_label != null else ""


## Runs the click action of `slot_index` (same as a left click on the slot).
func activate_slot(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= _slot_entries.size():
		return
	var entry: Dictionary = _slot_entries[slot_index]
	if entry.is_empty():
		return
	_activate_item(entry.get("item", null) as ItemData)


## Runs the action of clicking `item` in the inventory.
func _activate_item(item: ItemData) -> void:
	if item == null:
		return
	match item.category:
		ItemData.Category.MODULE:
			_equip_module(item)
		ItemData.Category.WEAPON:
			_equip_weapon(item)
		_:
			_show_resource(item)


## Installs the module into the first free core slot (or reports why not).
func _equip_module(item: ItemData) -> void:
	if _core == null:
		_set_status("Ядро RE:CORE недоступно.", TEXT_WARN)
		return
	if item.module == null:
		_set_status("У предмета «%s» нет данных модуля." % item.get_title(), TEXT_WARN)
		return
	var module: ModuleData = item.module
	# No free core slot at all: report it before the "already installed" check,
	# so a full core always answers "Нет свободных слотов".
	if _first_free_slot() < 0:
		_set_status("Нет свободных слотов", TEXT_WARN)
		print("[INVENTORY UI] Нет свободных слотов для «%s»." % module.get_title())
		return
	if _core.has_module(module):
		var equipped_slot: int = _core.find_module_slot(module)
		var where: String = (" (слот %s)" % _core.get_slot_key_name(equipped_slot)) if equipped_slot >= 0 else ""
		_set_status("«%s» уже установлен в ядро%s." % [module.get_title(), where], TEXT_ACTIVE)
		print("[INVENTORY UI] «%s» уже установлен в ядро." % module.get_title())
		return
	var slot_index: int = _core.add_module(module)
	if slot_index >= 0:
		_set_status("«%s» установлен в слот %s." % [module.get_title(), _core.get_slot_key_name(slot_index)], TEXT_GOOD)
		print("[INVENTORY UI] «%s» установлен в слот %s." % [
			module.get_title(), _core.get_slot_key_name(slot_index)
		])
	else:
		_set_status("Нет свободных слотов", TEXT_WARN)
		print("[INVENTORY UI] Нет свободных слотов для «%s»." % module.get_title())
	_refresh()


## Index of the first empty core slot, or -1 when all slots are occupied.
func _first_free_slot() -> int:
	for slot_index in range(_core.MAX_SLOTS):
		if _core.get_slot(slot_index) == null:
			return slot_index
	return -1


## Makes the weapon active for the player (and remembers it in the inventory).
func _equip_weapon(item: ItemData) -> void:
	var weapon: WeaponData = item.as_weapon()
	if weapon == null:
		_set_status("Этот предмет не является оружием.", TEXT_WARN)
		return
	_connect_player()
	if _inventory != null and not _inventory.set_active_weapon(item.get_id()):
		_set_status("Оружие «%s» не найдено в инвентаре." % weapon.get_title(), TEXT_WARN)
		return
	if _player != null:
		_player.equip_weapon(weapon)
	_set_status("Активное оружие: «%s» — %s." % [weapon.get_title(), weapon.get_stats_text()], TEXT_GOOD)
	print("[INVENTORY UI] Активное оружие: «%s» (урон %d, %.2f атк/с, дальность %d)." % [
		weapon.get_title(), weapon.damage, weapon.attack_speed, int(round(weapon.get_total_range()))
	])
	_refresh()


func _show_resource(item: ItemData) -> void:
	_set_status("Ресурс «%s» ×%d: %s" % [
		item.get_title(), _inventory.get_quantity(item.get_id()), item.get_description()
	], TEXT_DIM)


func _set_status(text: String, color: Color = TEXT_DIM) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)
