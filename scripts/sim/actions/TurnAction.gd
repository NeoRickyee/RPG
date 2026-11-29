class_name TurnAction
extends Action
## Turns the actor in place to face `direction` (stealth.md, Turning). For him (`Alt` + a direction) it is his key
## press, so it passes one tick. For an AI unit it is free: it costs no energy and does not end its turn, so it can
## still step and attack on that tick (`CombatSim._take_action`), but it turns in place at most once a tick
## (`Unit.turned_in_place`).

var direction: Vector2


func _init(p_direction: Vector2) -> void:
	direction = p_direction


## Refused, passing no time, when it would not change where the actor looks, when he is held or down, or when an AI
## unit has already turned in place this tick.
func can_apply(sim: CombatSim, actor: Unit) -> bool:
	if direction.length_squared() < 0.01 or actor.facing.dot(direction.normalized()) > 0.999:
		return false
	if actor == sim.protagonist:
		return not (sim.pins.is_held(sim.protagonist) or sim.protagonist.is_downed)
	return not actor.turned_in_place


func apply(sim: CombatSim, actor: Unit) -> void:
	var before: Vector2 = actor.facing
	actor.turn_to(direction)
	sim.log.add(CombatEvents.Turned.new(actor, before, actor.facing))
	actor.turned_in_place = actor != sim.protagonist
