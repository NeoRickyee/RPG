class_name Enemy
extends Unit
## Base class for hostile units: identity, alert state, HP, what it remembers seeing, and the energy cost
## its state implies. `CombatSim` only knows this class. Its numbers are its `type` (an `EnemyType` file); how it
## behaves is a subclass that overrides `decide` (from `Unit`), `evaluate_vision`, `receive_mana_scent_pulse` and
## `get_intent_preview_cells`, as `PatrolEnemy` does. Contact, fights and pins are applied by `CombatSim`.

## What it knows. Whether it is holding someone or fighting her is not stored here: ask `PinSystem` and
## `FightSystem` (an enemy doing either stays `ALERT`).
enum State {
	PATROL = 0,
	SCENT_DRIFT = 1, ## `~` drifts at half speed toward a scent origin
	SUSPICIOUS = 2, ## `?` 1-tick freeze after first spotting a target
	ALERT = 3, ## `!` chases the last place it saw a target; alerts allies in range
}

## Who an alerted enemy is going for (`docs/design/combat.md`, target priority).
enum ChaseTarget { NONE, HEROINE, PROTAGONIST }


## Result of one sight check.
class VisionResult:
	var spotted: bool = false
	var transitioned_to_alert: bool = false
	var target_cell: Vector2i = Grid.NO_CELL
	var target_is_heroine: bool = false


## Its numbers (`data/enemies/`). Setting it refills its HP.
var type: EnemyType = EnemyType.new():
	set(value):
		type = value
		hp = value.max_hp
var hp: float = type.max_hp
var state: State = State.PATROL
## Out of the fight (HP 0, or a Peak discharge).
var is_incapacitated: bool = false
## Cell a drifting enemy is heading to.
var investigate_target_cell: Vector2i = Grid.NO_CELL
## Last cells where it saw each target (`Grid.NO_CELL` = no memory). The chase only reacts to these.
var last_seen_heroine_cell: Vector2i = Grid.NO_CELL
var last_seen_protagonist_cell: Vector2i = Grid.NO_CELL

## Board shared by every enemy in the combat (set by `CombatSim.add_enemy`).
var blackboard: SquadBlackboard = null


## Scent pulse from the heroine's aura. Returns true when this pulse made the enemy pick up the scent.
func receive_mana_scent_pulse(_world: WorldView) -> bool:
	return false


## A look for its target before one of its actions in its turn (`steps_left` counts that action), `first` before the
## first. Not shown, and it changes what the enemy remembers only, except that it may freeze it on `?` for someone
## new (stealth.md, A new target). Returns true when the rest of its turn is dropped.
func look_mid_turn(_world: WorldView, _steps_left: int, _first: bool) -> bool:
	return false


## One sight check at the end of a tick: updates what it remembers and how alert it is.
func evaluate_vision(_world: WorldView) -> VisionResult:
	return VisionResult.new()


## The path it intends to walk (starting with `cell`), shown under light.
func get_intent_preview_cells(_world: WorldView, _steps: int) -> Array[Vector2i]:
	return [cell]


func is_active() -> bool:
	return not is_incapacitated


## Knocked out, it lies on its tile and others step over it.
func is_standing() -> bool:
	return is_active()


func is_alerted() -> bool:
	return is_active() and state == State.ALERT


func incapacitate() -> void:
	is_incapacitated = true


## Applies damage; returns true when this drops it to 0 HP (it is then incapacitated).
func take_damage(amount: float) -> bool:
	if not is_active():
		return false
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		incapacitate()
		return true
	return false


## Raises `!` with a memory of where the target was seen.
func alert_on(target_cell: Vector2i, target_is_heroine: bool) -> void:
	state = State.ALERT
	remember_sighting(target_cell, target_is_heroine)


func remember_sighting(target_cell: Vector2i, target_is_heroine: bool) -> void:
	if target_is_heroine:
		last_seen_heroine_cell = target_cell
	else:
		last_seen_protagonist_cell = target_cell


## Target priority: the free heroine first, then the protagonist; only targets it has seen. He is no target while
## he is down, except for kinds that grab him then (`EnemyType.grabs_downed_protagonist`).
func select_chase_target(world: WorldView) -> ChaseTarget:
	if not world.pins.is_held(world.heroine) and last_seen_heroine_cell != Grid.NO_CELL:
		return ChaseTarget.HEROINE
	if last_seen_protagonist_cell != Grid.NO_CELL and (not world.protagonist.is_downed or type.grabs_downed_protagonist):
		return ChaseTarget.PROTAGONIST
	return ChaseTarget.NONE


func get_chase_goal(world: WorldView) -> Vector2i:
	match select_chase_target(world):
		ChaseTarget.HEROINE:
			return last_seen_heroine_cell
		ChaseTarget.PROTAGONIST:
			return last_seen_protagonist_cell
	return Grid.NO_CELL


## Energy cost per action for the accumulator, derived from the current state.
func get_action_energy_cost(_world: WorldView) -> int:
	match state:
		State.SCENT_DRIFT:
			return type.scent_drift_energy_cost
		State.ALERT:
			return type.chase_speed
		_:
			return type.patrol_energy_cost

