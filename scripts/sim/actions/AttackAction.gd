class_name AttackAction
extends Action
## Her one strike of the tick on an enemy next to her (heroine.md, Dash and attack): `FightSystem.strike`, which turns
## her to it and deals her damage, and an enemy still standing next to her fights her. Free: it follows a Dash (the
## Dash-Strike), or comes before one (hit-and-run, planned by her brain only). After an attack her turn holds no
## other move than that Dash.

var target: Enemy


func _init(p_target: Enemy) -> void:
	target = p_target
	free = true


func can_apply(sim: CombatSim, actor: Unit) -> bool:
	return (
		actor == sim.heroine
		and sim.world.heroine_can_act()
		and not actor.attacked_this_tick
		and target != null
		and target.is_active()
		and sim.world.is_next_to_footprint(actor.cell, target)
	)


func apply(sim: CombatSim, _actor: Unit) -> void:
	sim.fights.strike(target)
	if target.is_active() and target.is_next_to(sim.heroine) and not sim.pins.is_holding(target):
		sim.fights.start(target)
