class_name Projectile
extends Area2D
## RE:CORE / Part 6: enemy energy projectile (Hunter shot, boss fan shot).
##
## Flies in a straight line at [member speed] px/s, never changes direction and
## is destroyed when it:
##   - touches the player: the player takes [member damage] (i-frames apply)
##     and the projectile bursts; or
##   - touches any World-layer body (walls, columns, chests): it bursts without
##     dealing damage; or
##   - travels [member max_distance] px or survives [member lifetime] seconds.
##
## The Area2D only monitors: its body_entered signal drives all collisions, so
## the projectile does not block movement or other physics bodies.
## Setup order used by enemies: instantiate -> setup(...) -> add_child ->
## set global_position. The node joins the "enemy_projectiles" group.

## Emitted when the projectile hits the player; `damage_dealt` is 0 when the
## hit was avoided with dodge i-frames.
signal hit_player(damage_dealt: int)
## Emitted once when the projectile is destroyed: "player", "wall", "expired".
signal destroyed(reason: StringName)

## Group of all live enemy projectiles.
const GROUP_PROJECTILES: StringName = &"enemy_projectiles"
## Collision mask: World (layer 1) + Player (layer 2).
const COLLISION_MASK_WORLD_PLAYER: int = (1 << 0) | (1 << 1)
## Distance after which the projectile expires (px).
const DEFAULT_MAX_DISTANCE: float = 1200.0
## Time after which the projectile expires (s).
const DEFAULT_LIFETIME: float = 4.0
## Small impact burst spawned when the projectile is destroyed.
const EXPLOSION_SCENE: PackedScene = preload("res://scenes/effects/explosion.tscn")

## Normalized flight direction.
var direction: Vector2 = Vector2.RIGHT
## Flight speed (px/s).
var speed: float = 250.0
## Damage dealt to the player.
var damage: int = 8
## Collision and visual radius (px).
var radius: float = 8.0
## Main glow colour.
var color: Color = Color("ff5c9a")
## Hot core colour.
var accent: Color = Color("ffe0ee")
## Where the shot came from (used as the knockback source).
var source_position: Vector2 = Vector2.ZERO
## Maximum travel distance (px).
var max_distance: float = DEFAULT_MAX_DISTANCE
## Maximum lifetime (s).
var lifetime: float = DEFAULT_LIFETIME

var _traveled: float = 0.0
var _age: float = 0.0
var _destroyed: bool = false


## Configures the projectile. Call before adding it to the tree.
func setup(p_direction: Vector2, p_speed: float, p_damage: int, p_radius: float = 8.0,
		p_color: Color = Color("ff5c9a"), p_accent: Color = Color("ffe0ee"),
		p_source_position: Vector2 = Vector2.ZERO) -> void:
	direction = p_direction.normalized() if p_direction.length_squared() > 0.0001 else Vector2.RIGHT
	speed = maxf(p_speed, 1.0)
	damage = maxi(p_damage, 0)
	radius = maxf(p_radius, 2.0)
	color = p_color
	accent = p_accent
	source_position = p_source_position


func _ready() -> void:
	add_to_group(GROUP_PROJECTILES)
	collision_layer = 0
	collision_mask = COLLISION_MASK_WORLD_PLAYER
	monitoring = true
	# Godot 4.8 only reports body overlaps for an Area2D while it is monitorable,
	# so keep monitorable = true (the projectile has no collision layer and is
	# ignored by enemy/player areas anyway).
	monitorable = true
	z_index = 6
	# Energy shots glow on their own in dark rooms.
	var mat := CanvasItemMaterial.new()
	mat.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = mat
	# Per-instance collision circle so several projectile types can differ.
	var shape_node := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node != null:
		var circle := shape_node.shape as CircleShape2D
		if circle != null:
			var own_circle := circle.duplicate() as CircleShape2D
			own_circle.radius = radius
			shape_node.shape = own_circle
	body_entered.connect(_on_body_entered)
	queue_redraw()


func _physics_process(delta: float) -> void:
	if _destroyed:
		return
	_age += delta
	var step: float = speed * delta
	global_position += direction * step
	_traveled += step
	if _traveled >= max_distance or _age >= lifetime:
		_destroy(&"expired")
		return
	queue_redraw()


## True after the projectile was destroyed (it is queued for deletion then).
func is_destroyed() -> bool:
	return _destroyed


func _on_body_entered(body: Node2D) -> void:
	if _destroyed or body == null:
		return
	if body is PlayerController:
		var player := body as PlayerController
		var origin: Vector2 = source_position if source_position != Vector2.ZERO else global_position - direction * 24.0
		var accepted: bool = player.take_damage(damage, origin)
		hit_player.emit(damage if accepted else 0)
		_spawn_impact(18.0, 0.22)
		_destroy(&"player")
		return
	if body is CollisionObject2D:
		# Any World-layer body (walls, columns, chests) stops the shot.
		var collider := body as CollisionObject2D
		if (collider.collision_layer & 1) != 0:
			_spawn_impact(22.0, 0.24)
			_destroy(&"wall")


func _spawn_impact(impact_radius: float, impact_duration: float) -> void:
	var host: Node = get_parent()
	if host == null:
		return
	var burst := EXPLOSION_SCENE.instantiate() as Node2D
	if burst == null:
		return
	host.add_child(burst)
	burst.global_position = global_position
	burst.call("setup", impact_radius, impact_duration, color, accent, 6)


func _destroy(reason: StringName) -> void:
	if _destroyed:
		return
	_destroyed = true
	set_deferred("monitoring", false)
	collision_layer = 0
	collision_mask = 0
	destroyed.emit(reason)
	queue_free()


func _draw() -> void:
	# Soft halo and a fading three-dot tail opposite to the flight direction.
	draw_circle(Vector2.ZERO, radius * 2.0, _alpha(color, 0.15), true, -1.0, true)
	for index in range(3):
		var offset: Vector2 = -direction * (radius * 1.1 + float(index) * radius * 0.85)
		draw_circle(offset, radius * (0.72 - 0.18 * float(index)), _alpha(color, 0.34 - 0.09 * float(index)), true, -1.0, true)
	# Dark rim, glowing body, hot core, white glint.
	draw_circle(Vector2.ZERO, radius + 1.5, Color(0.07, 0.03, 0.13, 0.95), true, -1.0, true)
	draw_circle(Vector2.ZERO, radius, color, true, -1.0, true)
	draw_circle(Vector2.ZERO, radius * 0.62, accent, true, -1.0, true)
	draw_circle(-direction * radius * 0.18 + Vector2(-1.0, -1.0), radius * 0.25, Color(1.0, 1.0, 1.0, 0.9), true, -1.0, true)


func _alpha(c: Color, alpha_multiplier: float) -> Color:
	return Color(c.r, c.g, c.b, clampf(c.a * alpha_multiplier, 0.0, 1.0))
