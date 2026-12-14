class_name CombatConstants
extends RefCounted
## Central tuning table for RE:CORE FOUNDATION / Part 2 (combat).
##
## Read-only: scripts preload this file as `Combat` and read the constants.
## Physics layers are mirrored here as bit masks so code never uses magic
## numbers; the engine-side layer names live in project.godot.

# --- Physics layers (bit values) -------------------------------------------
## Layer 1 "World": walls and obstacles.
const LAYER_WORLD: int = 1 << 0
## Layer 2 "Player": the player's CharacterBody2D.
const LAYER_PLAYER: int = 1 << 1
## Layer 3 "Enemy": enemy CharacterBody2D nodes.
const LAYER_ENEMY: int = 1 << 2
## Layer 4 "PlayerAttack": the player's short-lived melee hitbox.
const LAYER_PLAYER_ATTACK: int = 1 << 3

# --- Player: health ---------------------------------------------------------
const PLAYER_MAX_HEALTH: int = 100
## Seconds the death fade lasts before the scene restarts (when enabled).
const PLAYER_DEATH_RELOAD_DELAY: float = 0.6

# --- Player: normal attack --------------------------------------------------
const PLAYER_ATTACK_DAMAGE: int = 10
## How long the hitbox stays active after a click.
const PLAYER_ATTACK_DURATION: float = 0.15
## Minimum time between two swings (prevents holding LMB from spamming).
const PLAYER_ATTACK_COOLDOWN: float = 0.35
## Distance from the player's centre to the hitbox centre along the facing.
const PLAYER_ATTACK_REACH: float = 36.0
## Radius of the circular hitbox.
const PLAYER_ATTACK_RADIUS: float = 26.0

# --- Player: dodge ----------------------------------------------------------
## Duration of the dash itself.
const DODGE_DURATION: float = 0.2
## Extra invulnerability granted after the dash ends (i-frames tail).
const DODGE_IFRAME_TAIL: float = 0.2
## Time between two dodges, measured from the start of a dodge.
const DODGE_COOLDOWN: float = 1.5
## Dash speed multiplier applied to the player's normal max speed.
const DODGE_SPEED_MULTIPLIER: float = 2.5
## Sprite opacity while dashing.
const DODGE_ALPHA: float = 0.45

# --- Player: receiving damage ----------------------------------------------
## Total length of the damage blink.
const PLAYER_HURT_BLINK_DURATION: float = 0.35
## Time between blink on/off phases.
const PLAYER_HURT_BLINK_INTERVAL: float = 0.055
## Tint used for the "on" phase of the blink.
const PLAYER_HURT_TINT: Color = Color(1.0, 0.36, 0.3, 1.0)
## Initial knockback speed applied when hit (px/s); decays by normal braking.
const PLAYER_KNOCKBACK_SPEED: float = 320.0

# --- Test enemy -------------------------------------------------------------
const ENEMY_MAX_HEALTH: int = 50
const ENEMY_SPEED: float = 120.0
const ENEMY_DETECTION_RADIUS: float = 300.0
## Centre-to-centre distance below which the enemy switches to ATTACK.
const ENEMY_ATTACK_RANGE: float = 40.0
const ENEMY_ATTACK_DAMAGE: int = 5
const ENEMY_ATTACK_INTERVAL: float = 1.5
## Duration of the HURT (staggered) state.
const ENEMY_HURT_DURATION: float = 0.2
## Initial speed of the knockback applied on HURT (px/s).
const ENEMY_HURT_KNOCKBACK_SPEED: float = 360.0
## How fast the knockback bleeds off while staggered (px/s²).
const ENEMY_HURT_KNOCKBACK_DECEL: float = 1400.0
## Total time from death to queue_free (fade + hidden hold).
const ENEMY_DEATH_DURATION: float = 1.0

# --- VFX --------------------------------------------------------------------
## Lifetime of hit_spark.tscn.
const HIT_SPARK_DURATION: float = 0.3
