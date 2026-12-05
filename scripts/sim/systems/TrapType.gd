@tool
class_name TrapType
extends Resource
## The numbers of one kind of room trap, one `.tres` per kind in `data/traps/` (combat.md, Room traps). A trap's hold
## has no holder: it lets go by itself after `hold_ticks`, she cannot break free of it at any tier, and the crystal
## or he can free her.

## Which enemies may hold her as well while this trap holds her.
enum Joining {
	ANY = 0, ## Every kind of enemy that reaches her grabs her, from any side
	LISTED_KINDS = 1, ## Only the kinds in `joining_kinds`
	NONE = 2, ## No enemy can hold her while the trap does
}

@export var trap_kind: StringName = &"trap"
## Ticks the trap holds her before it lets go by itself.
@export var hold_ticks: int = 6
## Instability per tick while the trap alone holds her.
@export var instability_per_tick: float = 0.0
## Radius of the noise it makes when it springs (stealth.md, Noise).
@export var spring_noise_radius_tiles: float = 6.0

@export_group("Held with an enemy")
@export var joining: Joining = Joining.ANY
## `EnemyType.type_id`s that may join, when `joining` is `LISTED_KINDS`.
@export var joining_kinds: Array[StringName] = []
## While an enemy holds her too, the instability per tick is this trap's `instability_with_enemy_per_tick` instead
## of the enemy's own rate.
@export var sets_rate_with_enemy: bool = false
@export var instability_with_enemy_per_tick: float = 0.0


## Whether an enemy of the kind `kind_id` (`EnemyType.type_id`) may hold her while this trap holds her. It takes the
## id, not the type, so this file depends on nothing in the combat (`CombatSim` loads the basic trap).
func allows_joining(kind_id: StringName) -> bool:
	match joining:
		Joining.ANY:
			return true
		Joining.LISTED_KINDS:
			return joining_kinds.has(kind_id)
	return false
