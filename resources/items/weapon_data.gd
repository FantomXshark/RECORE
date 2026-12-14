class_name WeaponData
extends ItemData
## RE:CORE / Part 4: data of a weapon item.
##
## The player's normal attack (LMB) reads these parameters:
##   [member damage]         - damage of one swing (before the Overload bonus);
##   [member attack_speed]   - attacks per second; cooldown = 1 / attack_speed;
##   [member reach]          - distance from the player's centre to the hitbox;
##   [member hitbox_radius]  - radius of the circular melee/pulse hitbox;
##   [member effect_color]   - colour of the slash visual of this weapon.
##
## The defaults (10 damage, 2.857 attacks/s, reach 36, radius 26) reproduce the
## tuned Part 2 melee attack, so the base "energy_blade" keeps the old feel.

## Damage of one swing.
@export_range(1, 1000, 1) var damage: int = 10
## Attacks per second. The attack cooldown is 1.0 / attack_speed seconds.
@export_range(0.1, 20.0, 0.05, "suffix:attacks/s") var attack_speed: float = 2.857
## Distance from the player's centre to the centre of the hitbox (px).
@export_range(1.0, 600.0, 1.0, "suffix:px") var reach: float = 36.0
## Radius of the circular hitbox (px).
@export_range(1.0, 200.0, 1.0, "suffix:px") var hitbox_radius: float = 26.0
## Colour of the attack visual.
@export var effect_color: Color = Color("4cd7ea")


func _init() -> void:
	category = Category.WEAPON
	stackable = false
	max_stack = 1


## Seconds between two swings with this weapon.
func get_attack_cooldown() -> float:
	return 1.0 / maxf(attack_speed, 0.1)


## Maximum distance from the player's centre to a target the swing can touch.
func get_total_range() -> float:
	return reach + hitbox_radius


## Short stats line for tooltips and the details panel.
func get_stats_text() -> String:
	return "Урон %d · %.1f атк/с · дальность %d px" % [
		damage, attack_speed, int(round(get_total_range()))
	]
