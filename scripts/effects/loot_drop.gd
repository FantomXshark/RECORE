class_name LootDrop
extends Node2D
## RE:CORE / Part 4: a physical item lying on the floor.
##
## Spawned by a defeated enemy or an opened chest (scenes/effects/loot_drop.tscn).
## Behaviour:
##   1. Scatter: [method scatter_from] gives the drop an outward velocity; it
##      slides on the floor and slows down with [constant FRICTION].
##   2. Magnet: when the living player is within [constant PICKUP_RADIUS]
##      (50 px) and the inventory can accept the item, the drop accelerates
##      towards the player.
##   3. Collect: once within [constant COLLECT_RADIUS] the item is stored via
##      the Inventory autoload. If the inventory is full (or the stack is
##      complete) the drop stays on the ground and reports it at most once per
##      [constant SPACE_MESSAGE_INTERVAL] seconds.
##
## Physics is kinematic (velocity + friction, no collision body): drops never
## block the player or enemies, walls are ignored, and behaviour is identical
## in headless tests. The node is drawn procedurally in [method _draw].

## Emitted right before the drop frees itself.
signal picked_up(item_id: String, amount: int)

## Group of all active drops (useful for debugging and tests).
const GROUP_LOOT: StringName = &"loot_drops"
## Radius in which the drop starts flying to the player (px).
const PICKUP_RADIUS: float = 50.0
## Distance at which the drop is stored into the inventory (px).
const COLLECT_RADIUS: float = 16.0
## Deceleration of a scattered drop on the floor (px/s²).
const FRICTION: float = 900.0
## How quickly the magnet pulls the drop towards the player (px/s²).
const MAGNET_ACCELERATION: float = 1600.0
## Top speed of the magnet (px/s).
const MAGNET_MAX_SPEED: float = 640.0
## Random scatter speed range (px/s).
const SCATTER_SPEED_MIN: float = 150.0
const SCATTER_SPEED_MAX: float = 300.0
## Minimum delay between two "no space" messages for one drop (s).
const SPACE_MESSAGE_INTERVAL: float = 2.5

## Item id from the ItemDatabase (e.g. "scrap_metal", "module_pulse").
var item_id: String = ""
## How many units this drop carries.
var amount: int = 1
## Current kinematic velocity (px/s).
var velocity: Vector2 = Vector2.ZERO

var _item: ItemData = null
var _inventory: Node = null
var _player: Node2D = null
var _collected: bool = false
var _time: float = 0.0
var _phase: float = 0.0
var _space_message_cooldown: float = 0.0
var _retry_delay: float = 0.0


## Configures the drop. Call it before adding the node to the tree (or call
## again after, `_ready` re-resolves the item when [member item_id] changed).
func setup(id: String, quantity: int = 1) -> void:
	item_id = id
	amount = maxi(quantity, 1)
	_item = ItemDatabase.get_item(item_id)
	if _item == null:
		push_warning("LootDrop: unknown item id '%s'" % item_id)


## Gives the drop an outward impulse away from `origin` (px/s), with a random
## angle spread so several drops from one source fan out.
func scatter_from(origin: Vector2) -> void:
	var direction: Vector2 = global_position - origin
	if direction.length_squared() < 0.01:
		direction = Vector2.RIGHT.rotated(randf() * TAU)
	direction = direction.normalized().rotated(randf_range(-0.45, 0.45))
	velocity = direction * randf_range(SCATTER_SPEED_MIN, SCATTER_SPEED_MAX)


func get_item() -> ItemData:
	return _item


func _ready() -> void:
	add_to_group(GROUP_LOOT)
	if _item == null:
		_item = ItemDatabase.get_item(item_id)
	_phase = randf() * TAU
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _physics_process(delta: float) -> void:
	if _collected or _item == null:
		return

	_space_message_cooldown = maxf(_space_message_cooldown - delta, 0.0)
	_retry_delay = maxf(_retry_delay - delta, 0.0)
	if _inventory == null or not is_instance_valid(_inventory):
		_inventory = get_node_or_null("/root/Inventory")
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node2D

	# Where is the player and can we fly to it?
	var to_player: Vector2 = Vector2.ZERO
	var player_distance: float = INF
	if _player != null and is_instance_valid(_player):
		to_player = _player.global_position - global_position
		player_distance = to_player.length()
	var player_alive: bool = not (_player != null and _player.has_method("is_dead") and _player.is_dead())

	# Only the amount the inventory can actually accept is magnetised.
	var can_store: bool = false
	if _inventory != null and _retry_delay <= 0.0:
		can_store = int(_inventory.call("get_addable_amount", item_id, amount)) > 0

	if player_alive and player_distance <= PICKUP_RADIUS and can_store:
		var desired: Vector2 = Vector2.ZERO
		if player_distance > 0.001:
			desired = to_player / player_distance * MAGNET_MAX_SPEED
		velocity = velocity.move_toward(desired, MAGNET_ACCELERATION * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
		if player_alive and player_distance <= PICKUP_RADIUS and _retry_delay <= 0.0:
			_report_no_space()

	global_position += velocity * delta

	if player_alive and player_distance <= COLLECT_RADIUS and _retry_delay <= 0.0:
		_try_collect()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## Tries to store the carried amount. Frees the node when everything was
## stored, keeps a partially accepted remainder on the ground, and leaves the
## drop untouched when the inventory has no room.
func _try_collect() -> void:
	if _inventory == null or _item == null:
		return
	var accepted: int = int(_inventory.call("add_item", item_id, amount))
	if accepted >= amount:
		_collected = true
		var picked: int = amount
		print("[LOOT] Подобрано: «%s» ×%d." % [_item.get_title(), picked])
		_play_pickup_sfx()
		picked_up.emit(item_id, picked)
		queue_free()
		return
	if accepted > 0:
		amount -= accepted
		_play_pickup_sfx()
		print("[LOOT] Подобрано частично: «%s» ×%d, на земле осталось ×%d." % [
			_item.get_title(), accepted, amount
		])
		# Partial pickup: hop away and pause the magnet for a moment so the
		# remainder does not get collected while still inside the player.
		if velocity.length() > 10.0:
			velocity = -velocity.normalized() * 110.0
		else:
			velocity = Vector2.RIGHT.rotated(randf() * TAU) * 110.0
		_retry_delay = 0.6
		return
	_report_no_space()


## Part 8: pickup sound effect (forwarded to the AudioManager autoload).
func _play_pickup_sfx() -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", "loot_pickup")


## Prints why the drop cannot be picked up (at most once per interval).
func _report_no_space() -> void:
	if _space_message_cooldown > 0.0 or _item == null:
		return
	_space_message_cooldown = SPACE_MESSAGE_INTERVAL
	print("[LOOT] Не удалось подобрать «%s»: инвентарь заполнен или предмет уже есть." % _item.get_title())


# --- Procedural visual ------------------------------------------------------

func _draw() -> void:
	if _item == null:
		return
	var rarity: Color = _item.get_rarity_color()
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.2 + _phase)
	var origin := Vector2(0.0, sin(_time * 2.6 + _phase) * 1.5)

	# Soft rarity glow and a ground shadow.
	draw_circle(origin, 17.0 + pulse * 2.5, Color(rarity.r, rarity.g, rarity.b, 0.12 + 0.08 * pulse))
	draw_circle(Vector2(0.0, 10.0), 8.0, Color(0.0, 0.0, 0.0, 0.32))

	var icon_color: Color = _item.icon_color
	match _item.category:
		ItemData.Category.MODULE:
			_draw_diamond(origin, 9.5, rarity)
			_draw_diamond(origin, 6.5, icon_color)
			draw_circle(origin + Vector2(-2.0, -2.0), 1.8, Color(1.0, 1.0, 1.0, 0.7))
		ItemData.Category.WEAPON:
			draw_rect(Rect2(origin + Vector2(-9.0, -9.0), Vector2(18.0, 18.0)), rarity, true)
			draw_rect(Rect2(origin + Vector2(-6.0, -6.0), Vector2(12.0, 12.0)), icon_color, true)
			draw_rect(Rect2(origin + Vector2(-6.0, -6.0), Vector2(12.0, 3.0)), Color(1.0, 1.0, 1.0, 0.35), true)
		_:
			draw_circle(origin, 9.5, rarity)
			draw_circle(origin, 6.5, icon_color)
			draw_circle(origin + Vector2(-2.0, -2.0), 2.0, Color(1.0, 1.0, 1.0, 0.55))
			if amount > 1:
				# Tiny count tick marks for stacks (1-3 dots).
				var dots: int = clampi(amount, 1, 3)
				for index in range(dots):
					draw_circle(origin + Vector2(6.0 + float(index) * 3.5, 8.0), 1.6, Color(1.0, 1.0, 1.0, 0.85))


func _draw_diamond(center: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0.0, -radius),
		center + Vector2(radius, 0.0),
		center + Vector2(0.0, radius),
		center + Vector2(-radius, 0.0),
	])
	draw_colored_polygon(points, color)
