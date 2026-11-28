class_name PinSystem
extends RefCounted
## Who holds whom, and the rules of holding (combat.md, mana.md): starting a hold, its clock, the instability it
## adds, breaking free, the Peak discharge, fire, the crystal, and the one way any hold ends (`release`). A hold is
## an enemy's grab, a room trap or a scripted hold (`Hold`); a unit can be under several at once, and every
## question takes the unit it is about.

## Emitted whenever a hold starts or ends.
signal changed()

## How a hold ended.
enum Resolution {
	PEAK = 0, ## Her Peak discharge knocked its holder out (a boss takes `peak_discharge_damage` instead)
	SELF_UNPIN = 1, ## She spent mana to break free (TIER_3+); the holder is now in a fight with her
	FIRE = 2, ## Molotov fire on the holder made it let go
	CRYSTAL = 3, ## The crystal freed her: any tier, no mana, every hold on her
	EXPIRED = 4, ## A trap's hold ran its course
	STRUCK = 5, ## She struck the enemy holding him: it lets go and he stays down
	LET_GO = 6, ## The holder let go by itself (it saw her at TIER_0 while holding him)
}

## Every hold in the combat, oldest first.
var holds: Array[Hold] = []
## The enemy she freed him from while he is still down: she brings him back once it is out of it (combat.md, target
## priority 4), so a holder she struck from beside him does not find her kneeling.
var protagonist_freed_from: Enemy = null

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


# ==============================================================================
# Questions
# ==============================================================================

## The holds on `unit`, oldest first.
func holds_on(unit: Unit) -> Array[Hold]:
	return holds.filter(func(hold: Hold) -> bool: return hold.held == unit)


## The holds `unit` has on others.
func held_by(unit: Unit) -> Array[Hold]:
	return holds.filter(func(hold: Hold) -> bool: return hold.holder == unit)


func is_held(unit: Unit) -> bool:
	return holds.any(func(hold: Hold) -> bool: return hold.held == unit)


## True while `unit` holds anyone.
func is_holding(unit: Unit) -> bool:
	return unit != null and holds.any(func(hold: Hold) -> bool: return hold.holder == unit)


## True while `holder` holds `held`.
func is_holding_unit(holder: Unit, held: Unit) -> bool:
	return holds.any(func(hold: Hold) -> bool: return hold.holder == holder and hold.held == held)


## The enemies holding `unit`, oldest hold first.
func holders_of(unit: Unit) -> Array[Enemy]:
	var result: Array[Enemy] = []
	for hold in holds_on(unit):
		if hold.holder != null:
			result.append(hold.holder)
	return result


## True while a room trap holds `unit`.
func is_held_by_trap(unit: Unit) -> bool:
	return holds.any(func(hold: Hold) -> bool: return hold.held == unit and hold.trap != null)


## The one place that says whether `enemy` may hold `held` on top of the holds already on it: always when nothing
## holds it, never next to another enemy's hold (no kind shares a hold yet) or a scripted one, and next to a trap
## as the kind of trap allows (`TrapType.allows_joining`).
func can_join(enemy: Enemy, held: Unit) -> bool:
	for hold in holds_on(held):
		if hold.trap == null or not hold.trap.allows_joining(enemy.type.type_id):
			return false
	return true


## The instability per tick the holds on `held` add, counted once for all of them. An enemy's hold adds
## `pin_instability_per_tick`, unless a trap holding her too sets its own rate with an enemy
## (`TrapType.sets_rate_with_enemy`); traps alone add the highest of their own rates.
func instability_per_tick(held: Unit) -> float:
	var on: Array[Hold] = holds_on(held)
	var by_enemy: bool = on.any(func(hold: Hold) -> bool: return hold.holder != null)
	var rate: float = 0.0
	for hold in on:
		if hold.trap == null:
			continue
		if by_enemy and hold.trap.sets_rate_with_enemy:
			return hold.trap.instability_with_enemy_per_tick
		rate = maxf(rate, hold.trap.instability_per_tick)
	if by_enemy:
		return sim.balance.pin_instability_per_tick
	if on.any(func(hold: Hold) -> bool: return hold.holder == null and hold.trap == null):
		return sim.balance.pin_instability_per_tick # A scripted hold climbs like a pin
	return rate


## She can break free of what holds her (self-unpin): something holds her and no trap does. A scripted hold breaks
## like an enemy's.
func can_break_free(held: Unit) -> bool:
	return is_held(held) and not is_held_by_trap(held)


# ==============================================================================
# Starting a hold
# ==============================================================================

## `holder` grabs `held` (a null holder is a scripted hold). Grabbing her breaks off her fights and ends
## `[Hold Close]`.
func grab(holder: Enemy, held: Unit) -> void:
	if holder != null:
		holder.alert_on(held, held.cell)
		holder.face_target(held.cell)
	_start(Hold.new(holder, held))


## A room trap of kind `trap` catches `held`. The spring is logged once the hold is on, so a story event it triggers
## sees her held.
func spring_trap(held: Unit, trap: TrapType, trap_id: StringName, cell: Vector2i) -> void:
	_start(Hold.new(null, held, trap, trap_id), CombatEvents.TrapSprung.new(trap_id, cell))


## Puts `hold` on, then logs `first` (if any) and the start of the hold.
func _start(hold: Hold, first: CombatEvent = null) -> void:
	if hold.held == sim.heroine:
		sim.fights.break_off()
		sim.body.set_holding_close(false)
	holds.append(hold)
	if first != null:
		sim.log.add(first)
	if hold.held == sim.protagonist:
		sim.log.add(CombatEvents.ProtagonistHeld.new(hold.holder))
	else:
		sim.log.add(CombatEvents.PinStarted.new(hold.holder, hold.trap_id))
	changed.emit()


# ==============================================================================
# The clock
# ==============================================================================

## Once a tick, after her body's tick: the holds on her add their instability (a Peak resolves at once), every
## hold counts a tick, a trap whose time is up lets go, and she breaks free if she can.
func tick() -> void:
	var her: Heroine = sim.heroine
	if is_held(her) and not sim.body.is_heroine_collapsed():
		sim.body.add_instability(instability_per_tick(her), false)
	for hold in holds.duplicate():
		hold.ticks += 1
		if hold.trap != null and hold.ticks >= hold.trap.hold_ticks and holds.has(hold):
			release(hold, Resolution.EXPIRED)
	_try_self_unpin(her)


## Self-unpin (combat.md): after `self_unpin_delay_ticks` held by enemies only, at `TIER_3` or better, she spends
## `self_unpin_mana_cost`, deals `self_unpin_damage` to every enemy holding her and breaks free; those that are
## still up fight her. A spend that Peaks her has already been resolved by the discharge.
func _try_self_unpin(her: Heroine) -> void:
	if not can_break_free(her):
		return
	var held_for: int = 0
	for hold in holds_on(her):
		held_for = maxi(held_for, hold.ticks)
	if not sim.body.can_heroine_self_unpin(held_for) or not sim.body.perform_self_unpin():
		return
	burst(her, sim.balance.self_unpin_damage, Resolution.SELF_UNPIN)
	for holder in holders_of(her):
		if holder.is_active():
			sim.fights.start(holder)
	_release_all(her, Resolution.SELF_UNPIN)


# ==============================================================================
# Ending holds
# ==============================================================================

## Every enemy holding `held` takes `damage` (`CombatSim.damage_enemy`). A holder it drops lets go, ending its hold
## with `resolution`; the caller decides what happens to the others.
func burst(held: Unit, damage: float, resolution: Resolution) -> void:
	for hold in holds_on(held):
		if hold.holder != null and hold.holder.is_active() and sim.damage_enemy(hold.holder, damage, held):
			release(hold, resolution)


## Her Peak discharge (mana.md): every enemy holding her is knocked out, except a kind that resists it (a boss),
## which takes `peak_discharge_damage` and keeps holding her if it is still up. A trap keeps holding her; a scripted
## hold ends.
func discharge_peak(held: Unit) -> void:
	for hold in holds_on(held):
		var holder: Enemy = hold.holder
		if holder == null:
			if hold.trap == null:
				release(hold, Resolution.PEAK)
			continue
		if not holder.is_active():
			continue
		if holder.type.resists_peak_discharge:
			if sim.damage_enemy(holder, sim.balance.peak_discharge_damage, held):
				release(hold, Resolution.PEAK)
		else:
			holder.incapacitate()
			sim.log.add(CombatEvents.EnemyDown.new(holder))
			release(hold, Resolution.PEAK)


## The crystal frees `held` (mana.md): every hold on it ends, a trap's included, at any tier and for no mana, and
## every enemy holding it takes `damage` (`crystal_unpin_damage`, or `contaminated_crystal_unpin_damage` for a
## contaminated one). Those still up are after her again.
func free_with_crystal(held: Unit, damage: float) -> void:
	if not is_held(held):
		return
	burst(held, damage, Resolution.CRYSTAL)
	for holder in holders_of(held):
		if holder.is_active():
			holder.alert_on(held, held.cell)
	_release_all(held, Resolution.CRYSTAL)


## An enemy holding someone while it stands in fire lets go, and is after whoever it held.
func release_holders_in_fire() -> void:
	for hold in holds.duplicate():
		if hold.holder != null and sim.world.is_in_fire(hold.holder) and holds.has(hold):
			if hold.held == sim.heroine:
				hold.holder.alert_on(sim.heroine, sim.heroine.cell)
			release(hold, Resolution.FIRE)


func _release_all(held: Unit, resolution: Resolution) -> void:
	for hold in holds_on(held):
		release(hold, resolution)


## The one way a hold ends. Ending a hold on him leaves him down when she struck his holder (`STRUCK`), and his
## holder is after him again. Once nothing holds her any more, she reacts once (`CombatSim.on_heroine_freed`),
## whatever freed her.
func release(hold: Hold, resolution: Resolution) -> void:
	if not holds.has(hold):
		return
	holds.erase(hold)
	var holder: Enemy = hold.holder
	if hold.held == sim.protagonist:
		var leaves_him_down: bool = resolution == Resolution.STRUCK
		sim.protagonist.is_downed = sim.protagonist.is_downed or leaves_him_down
		if leaves_him_down:
			protagonist_freed_from = holder
		if holder != null and holder.is_active():
			holder.alert_on(sim.protagonist, sim.protagonist.cell)
		sim.log.add(CombatEvents.ProtagonistReleased.new(holder, leaves_him_down))
	else:
		sim.log.add(CombatEvents.PinEnded.new(resolution, holder))
	changed.emit()
	if hold.held == sim.heroine and not is_held(sim.heroine):
		sim.on_heroine_freed(holder)
