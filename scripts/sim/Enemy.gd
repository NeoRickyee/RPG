class_name Enemy
extends Unit
## Base class for hostile units: identity, alert state and the energy cost that state implies.
## Behaviour (patrol, scent, vision, movement) lives in subclasses such as `PatrolEnemy`.

enum State {
	PATROL = 0,
	SCENT_DRIFT = 1, ## `~` drifts at half speed toward a scent origin
	SUSPICIOUS = 2, ## `?` 1-tick freeze after first spotting a target
	ALERT = 3, ## `!` full chase; alerts allies in range
	PINNING_HEROINE = 4, ## Holding the heroine (see `PinSystem`)
	PINNING_PROTAGONIST = 5, ## Holding the protagonist (see `PinSystem`)
	INCAPACITATED = 6, ## Out of the fight
	HARD_FIGHT = 7, ## Locked in a Hard Fight with the heroine after she self-unpinned
}

var enemy_id: StringName = &"enemy"
var state: State = State.PATROL
## Cell the enemy is heading to while drifting or chasing (`-1, -1` = none).
var investigate_target_cell: Vector2i = Vector2i(-1, -1)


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


func incapacitate() -> void:
	state = State.INCAPACITATED


## Energy cost per action for the accumulator, derived from the current state.
func get_action_energy_cost(balance: BalanceConfig) -> int:
	match state:
		State.SCENT_DRIFT:
			return balance.enemy_scent_drift_energy_cost
		State.ALERT:
			return balance.enemy_alert_chase_energy_cost
		_:
			return balance.enemy_patrol_energy_cost


## Badge text above the pawn (`""`, `"~"`, `"?"`, `"!"`, `"PIN"`, `"VS"`, `"KO"`).
func get_status_badge() -> String:
	match state:
		State.SCENT_DRIFT:
			return "~"
		State.SUSPICIOUS:
			return "?"
		State.ALERT:
			return "!"
		State.PINNING_HEROINE, State.PINNING_PROTAGONIST:
			return "PIN"
		State.HARD_FIGHT:
			return "VS"
		State.INCAPACITATED:
			return "KO"
		_:
			return ""
