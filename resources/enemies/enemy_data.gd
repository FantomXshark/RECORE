class_name EnemyData
extends Resource
## RE:CORE / Part 6: data-driven tuning of one enemy type.
##
## Every enemy scene assigns one EnemyData resource to
## [member BaseEnemy.data]. The base class copies the stats in _ready(), so the
## same behaviour script can be re-tuned just by swapping the resource.
##
## Loot table format: an Array of Dictionaries
##   { "id": String, "min_amount": int, "max_amount": int, "chance": float }
## where "id" is an item id from ItemDatabase, or the special value
## "random_module" (a random base module: Pulse / Distortion / Overload).
## "chance" is rolled independently for every entry (1.0 = guaranteed).

@export_group("Identity")
## Stable id, e.g. "scout", "guardian", "hunter", "ruin_guardian".
@export var id: String = ""
## Russian name shown in logs and on the boss health bar.
@export var display_name: String = ""
## Short flavour / behaviour summary for tooling and docs.
@export_multiline var description: String = ""

@export_group("Combat")
@export_range(1, 100000, 1) var max_health: int = 50
@export_range(0.0, 2000.0, 1.0, "suffix:px/s") var move_speed: float = 120.0
## Base damage of the enemy's attack (one hit, one slam or one projectile).
@export_range(0, 10000, 1) var damage: int = 5
## Fraction of incoming damage ignored: 0.3 = 30% damage reduction (armor).
@export_range(0.0, 0.9, 0.01) var armor: float = 0.0
## Radius of the detection zone: the player inside it starts the chase (px).
@export_range(16.0, 4000.0, 1.0, "suffix:px") var detection_radius: float = 300.0
## Distance at which a melee enemy switches to ATTACK / starts an attack (px).
@export_range(0.0, 2000.0, 1.0, "suffix:px") var attack_range: float = 40.0
## Cooldown between attacks or attack series (s).
@export_range(0.0, 60.0, 0.01, "suffix:s") var attack_interval: float = 1.5
## Wind-up time of a telegraphed attack (s): 0 = no telegraph.
@export_range(0.0, 10.0, 0.01, "suffix:s") var telegraph_time: float = 0.0
## How long the HURT stagger lasts (s).
@export_range(0.0, 10.0, 0.01, "suffix:s") var hurt_duration: float = 0.2
## How long the death animation lasts before the node frees itself (s).
@export_range(0.0, 10.0, 0.01, "suffix:s") var death_duration: float = 0.8
## Scales the knockback applied when hit (0 = immovable, 1 = full knockback).
@export_range(0.0, 3.0, 0.05) var knockback_scale: float = 1.0
## When false the enemy cannot be staggered: hits only flash it, its current
## action keeps running (bosses, heavy elites).
@export var staggerable: bool = true

@export_group("Rewards (Part 7)")
## Experience granted to the player when this enemy dies.
@export_range(0, 100000, 1) var xp_reward: int = 10

@export_group("Loot")
## Entries: { "id": String, "min_amount": int, "max_amount": int, "chance": float }.
@export var loot_table: Array[Dictionary] = []


## True when this data describes a boss (used by tooling / UI).
func is_boss() -> bool:
	return id == "ruin_guardian"


## Total number of guaranteed loot units (min amounts of chance == 1 entries).
func guaranteed_loot_count() -> int:
	var total: int = 0
	for entry in loot_table:
		if float(entry.get("chance", 0.0)) >= 1.0:
			total += maxi(int(entry.get("min_amount", 1)), 1)
	return total
