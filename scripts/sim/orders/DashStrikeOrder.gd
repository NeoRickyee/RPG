class_name DashStrikeOrder
extends Order
## `[F]` on a marked enemy (heroine.md, Dash and attack): she Dash-Strikes it at once, on the key press, a Dash next to
## it (`DashAction`) and then an attack (`AttackAction`), or only the attack when she stands next to it. No time passes
## and his own action of the tick stays his; the price is her next turn, which it uses up (`Heroine.turn_spent`), with
## the Dash's mana and cooldown. Valid on an enemy she could Dash-Strike for the player
## (`CompanionController.can_dash_strike`) while her next turn is still hers. She obeys it whatever she expects of the
## fight that follows.

var target: Enemy


func _init(p_target: Enemy) -> void:
	target = p_target


func can_apply(sim: CombatSim, _actor: Unit) -> bool:
	return target != null and not sim.heroine.turn_spent and sim.companion.can_dash_strike(sim.world, target, true)


## Paying for the Dash may Peak her: then the strike is dropped, as on her own turn.
func apply(sim: CombatSim, _actor: Unit) -> void:
	var her: Heroine = sim.heroine
	her.turn_spent = true
	var move: Action = sim.companion.plan_dash_strike(sim.world, target)
	if move is DashAction:
		move.apply(sim, her)
		if (move as DashAction).peaked:
			her.look(sim.world)
			return
	var attack := AttackAction.new(target)
	if attack.can_apply(sim, her):
		attack.apply(sim, her)
	her.look(sim.world)
