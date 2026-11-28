class_name DetectionSystem
extends RefCounted
## How enemies find the pair and reach them (stealth.md, combat.md): her scent pulse, the enemies' look at the end of
## each tick and the alerts it spreads, and contact, which starts a fight or a hold by the tile an enemy stands on.

## Ticks a scent ping stays on the map.
const SCENT_PING_TTL_TICKS: int = 2

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## Her scent pulse, then every enemy looks and alerts spread.
func tick() -> void:
	_emit_scent_pulse()
	_look()


## Every `aura_pulse_interval_ticks`, enemies inside her scent ring pick up her scent (`Enemy.receive_mana_scent_pulse`)
## and leave a fog ping where they stand.
func _emit_scent_pulse() -> void:
	var interval: int = sim.balance.aura_pulse_interval_ticks
	if interval <= 0 or sim.tick_count % interval != 0:
		return
	for enemy in sim.enemies:
		if enemy.receive_mana_scent_pulse(sim.world):
			sim.fog_pings.append(CombatSim.FogPing.new(enemy.cell, CombatSim.FogPing.Kind.SCENT, SCENT_PING_TTL_TICKS))
			sim.log.add(CombatEvents.ScentPicked.new(enemy))


## Every enemy looks (`Enemy.evaluate_vision`); one that raised `!` alerts its allies. An enemy holding him looks all
## around instead.
func _look() -> void:
	for enemy in sim.enemies:
		if enemy.is_active() and sim.pins.is_holding_unit(enemy, sim.protagonist):
			_look_while_holding_him(enemy)
			continue
		var seen: Enemy.VisionResult = enemy.evaluate_vision(sim.world)
		if seen.transitioned_to_alert:
			_broadcast_alert(enemy, seen.target, seen.target_cell)


## An enemy holding him watches all around (stealth.md, Vision). Seeing her, it notices her a step at a time (`?`,
## then `!`), so she can only surprise it when it has not seen her coming; and it lets go of him for her as soon
## as it sees her at `TIER_0_DEPLETED` (target priority rule 5).
func _look_while_holding_him(enemy: Enemy) -> void:
	var her: Heroine = sim.heroine
	if sim.pins.is_held(her) or not enemy.sees_all_round(sim.world, her.cell):
		return
	enemy.notice(her, her.cell)
	if sim.body.outfit_integrity_tier != HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED:
		return
	for hold in sim.pins.held_by(enemy):
		sim.pins.release(hold, PinSystem.Resolution.LET_GO)
	enemy.alert_on(her, her.cell)


## An enemy that raised `!` on `target` alerts its allies in range, about that target only.
func _broadcast_alert(source: Enemy, target: Unit, target_cell: Vector2i) -> void:
	for other in sim.enemies:
		if other == source or not other.is_active() or sim.world.is_engaged(other):
			continue
		if Grid.within(source.cell, other.cell, sim.balance.enemy_alert_broadcast_tiles):
			other.alert_on(target, target_cell)


## Contact for every enemy (`check_contact`), except those in `skipped` (they spent the tick getting out of fire).
func make_contacts(skipped: Array[Enemy]) -> void:
	for enemy in sim.enemies:
		if not skipped.has(enemy):
			check_contact(enemy)


## Contact, checked for every enemy at the end of the tick. An ALERT enemy next to the free heroine turns to her and
## makes contact. The tile decides, from her facing (`Unit.side_of_unit`): on her back tile, or on any while she is
## collapsed, it pins her; on her front or side tile a fight starts. That holds for an enemy already fighting her:
## one she has turned her back on pins her. While something holds her, it grabs her too from any side if the holds
## on her let it (`PinSystem.can_join`, as next to a trap), and otherwise leaves her be. An ALERT enemy going for the
## protagonist pins him on contact. Enemies standing in fire cannot grab anyone.
func check_contact(enemy: Enemy) -> void:
	var her: Heroine = sim.heroine
	var him: Protagonist = sim.protagonist
	var pins: PinSystem = sim.pins
	if not enemy.is_alerted() or pins.is_holding(enemy) or sim.world.is_in_fire(enemy):
		return
	var side: Unit.Side = her.side_of_unit(enemy)
	if side != Unit.Side.NONE:
		if not pins.is_held(her):
			if sim.body.is_heroine_collapsed() or side == Unit.Side.BACK:
				pins.grab(enemy, her)
			elif not sim.fights.has(enemy):
				sim.fights.start(enemy)
			return
		if pins.can_join(enemy, her):
			pins.grab(enemy, her)
			return
	if sim.fights.has(enemy) or pins.is_held(him):
		return
	if not enemy.get_cells().has(him.cell) and not enemy.is_next_to(him):
		return
	if enemy.select_chase_target(sim.world) == him:
		pins.grab(enemy, him)
