class_name Senses
extends RefCounted
## What a unit notices, and how that changes what it knows and how alert it is: sight, scent and hearing. One per
## unit (`Unit.senses`); a kind of enemy names its senses in its `EnemyType` (`PatrolSenses`), and hers are
## `HeroineSenses`: her cone, and hearing for chase steps.


## The look at the end of a tick: updates what it remembers and how alert it is.
func look(_unit: Unit, _world: WorldView) -> Enemy.VisionResult:
	return Enemy.VisionResult.new()


## A look before its turn, before its pace is read. Returns who it raised `!` on, or null.
func look_before_turn(_unit: Unit, _world: WorldView) -> Unit:
	return null


## A look before one of its actions (`steps_left` counts that action), `first` before the first. Returns true when
## the rest of its turn is dropped.
func look_mid_turn(_unit: Unit, _world: WorldView, _steps_left: int, _first: bool) -> bool:
	return false


## Her scent ring, every tick. Returns true when it picks up her scent on this tick.
func smell(_unit: Unit, _world: WorldView) -> bool:
	return false


## A noise on `noise_cell` reaches it (`NoiseSystem`); `source` made it, or null.
func hear(_unit: Unit, _world: WorldView, _noise_cell: Vector2i, _source: Unit) -> void:
	pass
