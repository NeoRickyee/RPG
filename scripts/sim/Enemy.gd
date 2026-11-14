class_name Enemy
extends Unit
## Base class for hostile units: identity, alert state, HP, what it remembers seeing, and the energy cost
## its state implies. `CombatSim` only knows this class. A kind of enemy is a subclass that overrides `decide`
## (from `Unit`), `evaluate_vision`, `receive_mana_scent_pulse` and `get_intent_preview_cells`, as `PatrolEnemy`
## does; contact, fights and pins are applied by `CombatSim`.

enum State {
	PATROL = 0,
	SCENT_DRIFT = 1, ## `~` drifts at half speed toward a scent origin
	SUSPICIOUS = 2, ## `?` 1-tick freeze after first spotting a target
	ALERT = 3, ## `!` chases the last place it saw a target; alerts allies in range
	PINNING_HEROINE = 4, ## Holding the heroine (see `PinSystem`)
	PINNING_PROTAGONIST = 5, ## Holding the protagonist (see `PinSystem`)
	INCAPACITATED = 6, ## Out of the fight (HP 0, Peak discharge)
	HARD_FIGHT = 7, ## In a fight with the heroine (she saw it coming, or she self-unpinned)
}

## Who an alerted enemy is going for (`docs/design/combat.md`, target priority).
enum ChaseTarget { NONE, HEROINE, PROTAGONIST }


## Result of one sight check.
class VisionResult:
	var spotted: bool = false
	var transitioned_to_alert: bool = false
	var target_cell: Vector2i = Grid.NO_CELL
	var target_is_heroine: bool = false


var enemy_id: StringName = &"enemy"
var state: State = State.PATROL
## Cell a drifting enemy is heading to.
var investigate_target_cell: Vector2i = Grid.NO_CELL
## Last cells where it saw each target (`Grid.NO_CELL` = no memory). The chase only reacts to these.
var last_seen_heroine_cell: Vector2i = Grid.NO_CELL
var last_seen_protagonist_cell: Vector2i = Grid.NO_CELL

## Board shared by every enemy in the combat (set by `CombatSim.add_enemy`).
var blackboard: SquadBlackboard = null

var max_hp: float = 1.0
var hp: float = 1.0
## `spend_mana` per hit that lands on the heroine.
var attack_mana_cost: float = 0.0


## Sets HP and hit cost for this enemy type from `balance`. Subclasses override.
func apply_type_stats(_balance: BalanceConfig) -> void:
	pass


## Scent pulse from the heroine's aura. Returns true when this pulse made the enemy pick up the scent.
func receive_mana_scent_pulse(_world: WorldView) -> bool:
	return false


## One sight check at the end of a tick: updates what it remembers and how alert it is.
func evaluate_vision(_world: WorldView) -> VisionResult:
	return VisionResult.new()


## The path it intends to walk (starting with `cell`), shown under light.
func get_intent_preview_cells(_world: WorldView, _steps: int) -> Array[Vector2i]:
	return [cell]


func is_active() -> bool:
	return state != State.INCAPACITATED


func is_alerted() -> bool:
	return (
		state == State.ALERT
		or state == State.PINNING_HEROINE
		or state == State.PINNING_PROTAGONIST
		or state == State.HARD_FIGHT
	)


func is_pinning() -> bool:
	return state == State.PINNING_HEROINE or state == State.PINNING_PROTAGONIST


## Holding someone or fighting her: not free to react to alerts.
func is_engaged() -> bool:
	return is_pinning() or state == State.HARD_FIGHT


func incapacitate() -> void:
	state = State.INCAPACITATED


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


## Target priority: the free heroine first, then the protagonist; only targets it has seen.
func select_chase_target(heroine_is_pinned: bool) -> ChaseTarget:
	if not heroine_is_pinned and last_seen_heroine_cell != Grid.NO_CELL:
		return ChaseTarget.HEROINE
	if last_seen_protagonist_cell != Grid.NO_CELL:
		return ChaseTarget.PROTAGONIST
	return ChaseTarget.NONE


func get_chase_goal(heroine_is_pinned: bool) -> Vector2i:
	match select_chase_target(heroine_is_pinned):
		ChaseTarget.HEROINE:
			return last_seen_heroine_cell
		ChaseTarget.PROTAGONIST:
			return last_seen_protagonist_cell
	return Grid.NO_CELL


## Energy cost per action for the accumulator, derived from the current state.
func get_action_energy_cost(balance: BalanceConfig) -> int:
	match state:
		State.SCENT_DRIFT:
			return balance.enemy_scent_drift_energy_cost
		State.ALERT:
			return balance.enemy_alert_chase_energy_cost
		_:
			return balance.enemy_patrol_energy_cost

