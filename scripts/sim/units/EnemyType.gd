@tool
class_name EnemyType
extends Resource
## One kind of enemy, one `.tres` per kind in `data/enemies/`: its numbers, its brain (what it does) and its senses
## (what it notices). Kinds mix those parts; several can share a brain and differ only in numbers.

## Energy per tile of the three chase speeds, on a 120-energy tick.
enum ChaseSpeed {
	ONE_TILE = 120, ## 1 tile per tick
	ONE_AND_A_HALF_TILES = 80, ## 1, 2, 1, 2 tiles on successive ticks
	TWO_TILES = 60, ## 2 tiles per tick
}

@export var type_id: StringName = &"enemy"
## Its `Brain` script (`EnemyBrain.gd`); each enemy gets its own.
@export var brain: Script
## Its `Senses` script (`PatrolSenses.gd`); each enemy gets its own.
@export var senses: Script
## The LimboAI behavior tree its brain runs (`ai/trees/`), edited in the LimboAI editor.
@export var behavior_tree: BehaviorTree

@export_group("Fights")
@export var max_hp: float = 25.0
## `spend_mana` per hit that lands on the heroine.
@export var attack_mana_cost: float = 6.0
## Her Peak discharge does not knock it out: it takes `peak_discharge_damage` instead (bosses, mana.md).
@export var resists_peak_discharge: bool = false
## It goes for him and holds him even while he is down (combat.md, target priority). Most kinds leave him lying.
@export var grabs_downed_protagonist: bool = false
## A fight with her holds it in place (every kind but bosses, combat.md).
@export var fight_holds_in_place: bool = true
## Going for her, it heads for her back tile instead of the nearest tile next to her (special kinds only, combat.md).
@export var paths_to_her_back: bool = false

@export_group("Senses")
@export var vision_tiles: float = 5.0

@export_group("Speed (energy per action; 120 = 1 tile per tick)")
@export var patrol_energy_cost: int = 120
@export var scent_drift_energy_cost: int = 240 ## 0.5 tiles per tick
## One of the three chase speeds allowed (stealth.md); no kind chases at any other.
@export var chase_speed: ChaseSpeed = ChaseSpeed.ONE_AND_A_HALF_TILES


## A new enemy of this kind, patrolling `waypoints`.
func create(enemy_id: StringName, cell: Vector2i, facing: Vector2, waypoints: Array[Vector2i]) -> Enemy:
	return Enemy.new(enemy_id, cell, facing, waypoints, self)
