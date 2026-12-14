class_name Chest
extends StaticBody2D
## RE:CORE / Part 4: one-time loot chest (scenes/interactables/chest.tscn).
##
## States:
##   CLOSED - interactable. The player must be within [member interact_radius]
##            (60 px by default). Interaction: the "interact" action (E / F) or
##            a left click on the chest while the player is close enough.
##            Opening tilts the lid (Tween), spawns 1-3 loot_drop.tscn items
##            around the chest and switches to OPENED.
##   OPENED - the lid stays open, the "[E] Открыть" prompt disappears and the
##            chest never gives loot again.
##
## The chest is a StaticBody2D on the World layer (1) with a round collider, so
## the player and enemies cannot walk through it. It joins the "interactables"
## group: the player's controller suppresses the slot-1 (E) ability while an
## interactable is in range and the "interact" action is pressed, so E opens
## the chest instead of casting the ability. Other actions (tests pressing
## "ability_e") still cast normally.
##
## The node uses the default PAUSABLE process mode, so it freezes while an
## inventory / core menu pauses the SceneTree.

## Emitted after the chest opened and its loot drops were spawned.
signal opened(loot: Array)

enum State { CLOSED, OPENED }

## Group shared with the player controller (E-key priority).
const GROUP_INTERACTABLES: StringName = &"interactables"
## Scene spawned for every loot entry.
const LOOT_DROP_SCENE: PackedScene = preload("res://scenes/effects/loot_drop.tscn")
## Final lid tilt (radians) of the open animation.
const OPEN_LID_ANGLE: float = -1.05
## How far the lid lifts while opening (px).
const OPEN_LID_LIFT: float = 6.0

@export_group("Interaction")
## Maximum distance from the player's centre to the chest's centre (px).
@export_range(10.0, 400.0, 1.0, "suffix:px") var interact_radius: float = 60.0
## Radius around the chest centre that accepts a mouse click (px).
@export_range(10.0, 200.0, 1.0, "suffix:px") var click_radius: float = 40.0
## Text of the world-space prompt shown while the player is in range.
@export var prompt_text: String = "[E] Открыть"

@export_group("Loot")
## Minimum number of items spawned on opening.
@export_range(1, 3, 1) var min_loot_items: int = 1
## Maximum number of items spawned on opening.
@export_range(1, 3, 1) var max_loot_items: int = 3

@export_group("Animation")
## Duration of the lid opening animation (seconds).
@export_range(0.0, 3.0, 0.05, "suffix:s") var open_animation_duration: float = 0.35

@onready var _lid: Node2D = $Visual/Lid
@onready var _interior: ColorRect = $Visual/Interior
@onready var _interior_glow: ColorRect = $Visual/InteriorGlow
@onready var _lock_plate: ColorRect = $Visual/LockPlate
@onready var _lock_core: ColorRect = $Visual/LockCore
@onready var _prompt: Label = $Prompt

## Current state. CLOSED until the first successful [method open].
var state: State = State.CLOSED

var _lid_closed_position: Vector2 = Vector2.ZERO
var _prompt_visible: bool = false
var _time: float = 0.0


func _ready() -> void:
	add_to_group(GROUP_INTERACTABLES)
	_lid_closed_position = _lid.position
	_prompt.text = prompt_text
	_set_prompt_visible(false)
	_apply_state_visuals()


func _process(delta: float) -> void:
	_time += delta
	if state == State.OPENED:
		# Soft shimmer of the golden glow inside the open chest.
		if _interior_glow.visible:
			var shimmer: float = 0.65 + 0.25 * sin(_time * 4.0)
			_interior_glow.color = Color(1.0, 0.827451, 0.529412, shimmer)
		return
	var near: bool = is_player_in_range()
	if near != _prompt_visible:
		_set_prompt_visible(near)


func _unhandled_input(event: InputEvent) -> void:
	if state != State.CLOSED:
		return
	if event.is_action_pressed("interact"):
		if is_player_in_range() and open():
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			var world_click: Vector2 = get_global_mouse_position()
			if world_click.distance_to(global_position) <= click_radius and is_player_in_range():
				if open():
					get_viewport().set_input_as_handled()


# --- Public API -------------------------------------------------------------

func get_state() -> State:
	return state


func is_opened() -> bool:
	return state == State.OPENED


## True while the player stands within [member interact_radius] of the chest,
## regardless of the chest state. Used by the player controller to give the
## "interact" action priority over the E ability.
func is_player_in_range() -> bool:
	var player: PlayerController = _get_player()
	if player == null:
		return false
	return player.global_position.distance_to(global_position) <= interact_radius


## Opens the chest once: requires a player within [member interact_radius];
## spawns the loot drops, starts the lid animation and switches to OPENED.
## Returns false when already opened or when the player is too far away.
func open() -> bool:
	if state != State.CLOSED:
		return false
	var player: PlayerController = _get_player()
	if player == null or player.global_position.distance_to(global_position) > interact_radius:
		return false

	state = State.OPENED
	_set_prompt_visible(false)
	_apply_state_visuals()
	_play_open_animation()
	var loot: Array = LootTable.roll_chest_loot(min_loot_items, max_loot_items)
	_spawn_loot(loot)
	# Part 8: chest-opening sound effect.
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", "chest_open")
	opened.emit(loot)
	print("[CHEST] Сундук открыт: %s." % _describe_loot(loot))
	return true


# --- Loot -------------------------------------------------------------------

## Instantiates one loot drop per rolled entry around the chest and scatters
## them outwards.
func _spawn_loot(loot: Array) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	for entry in loot:
		var item_id: String = String(entry.get("id", ""))
		var amount: int = int(entry.get("amount", 1))
		if item_id.is_empty() or amount <= 0:
			continue
		var drop := LOOT_DROP_SCENE.instantiate() as LootDrop
		if drop == null:
			continue
		drop.setup(item_id, amount)
		host.add_child(drop)
		drop.global_position = global_position + Vector2(randf_range(-8.0, 8.0), randf_range(-6.0, 6.0))
		drop.scatter_from(global_position)


func _describe_loot(loot: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for entry in loot:
		var item_id: String = String(entry.get("id", ""))
		var item: ItemData = ItemDatabase.get_item(item_id)
		var title: String = item.get_title() if item != null else item_id
		parts.append("%s ×%d" % [title, int(entry.get("amount", 1))])
	if parts.is_empty():
		return "пусто"
	return ", ".join(parts)


# --- Helpers ----------------------------------------------------------------

func _get_player() -> PlayerController:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("player") as PlayerController


func _apply_state_visuals() -> void:
	var is_open: bool = state == State.OPENED
	_interior.visible = is_open
	_interior_glow.visible = is_open
	_lock_plate.visible = not is_open
	_lock_core.visible = not is_open
	if not is_open:
		_lid.rotation = 0.0
		_lid.position = _lid_closed_position


func _play_open_animation() -> void:
	if open_animation_duration <= 0.0:
		_lid.rotation = OPEN_LID_ANGLE
		_lid.position = _lid_closed_position + Vector2(0.0, -OPEN_LID_LIFT)
		return
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(_lid, "rotation", OPEN_LID_ANGLE, open_animation_duration) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_lid, "position", _lid_closed_position + Vector2(0.0, -OPEN_LID_LIFT), open_animation_duration) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _set_prompt_visible(visible_now: bool) -> void:
	_prompt_visible = visible_now
	if _prompt != null:
		_prompt.visible = visible_now
