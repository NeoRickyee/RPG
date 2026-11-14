@tool
class_name EnemyType
extends Resource
## The numbers of one kind of enemy, one `.tres` per kind in `data/enemies/`. How a kind behaves is its `Enemy`
## subclass (`PatrolEnemy`); several kinds can share a behaviour and differ only here.

@export var type_id: StringName = &"enemy"

@export_group("Fights")
@export var max_hp: float = 30.0
## `spend_mana` per hit that lands on the heroine.
@export var attack_mana_cost: float = 6.0

@export_group("Senses")
@export var vision_tiles: float = 5.0

@export_group("Speed (energy per action; 100 = 1 tile per tick)")
@export var patrol_energy_cost: int = 100
@export var scent_drift_energy_cost: int = 200 ## 0.5 tiles/tick
@export var alert_chase_energy_cost: int = 80 ## 1.25 tiles/tick
