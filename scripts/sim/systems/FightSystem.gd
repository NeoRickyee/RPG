class_name FightSystem
extends RefCounted
## Who is fighting the heroine, and the fight rules (combat.md): starting and ending a fight, her rescue strike on
## the enemy holding him, and one exchange of blows a tick. An enemy in a fight stays `ALERT` and aware of her;
## nothing about the fight is stored on the enemy itself. When a fight starts (contact by the tile the enemy stands
## on) is decided by `DetectionSystem`.

## The combat it belongs to, held weakly (the combat owns this system).
var sim: CombatSim:
	get:
		return _sim_ref.get_ref() as CombatSim
var _sim_ref: WeakRef
var _fighters: Array[Enemy] = []


func _init(p_sim: CombatSim) -> void:
	_sim_ref = weakref(p_sim)


## True while `enemy` is in the fight. An enemy that dropped is out of it.
func has(enemy: Enemy) -> bool:
	return enemy.is_active() and _fighters.has(enemy)


## The enemies fighting her, in the sim's enemy order (which decides who she strikes first).
func get_fighters() -> Array[Enemy]:
	return sim.enemies.filter(func(enemy: Enemy) -> bool: return has(enemy))


# ==============================================================================
# Starting and ending
# ==============================================================================

## `enemy` is now in an ordinary fight with her. A fighter is always `ALERT`, and aware of her.
func start(enemy: Enemy) -> void:
	var her: Heroine = sim.heroine
	enemy.alert_on(her, her.cell)
	enemy.face_target(her.cell)
	if not _fighters.has(enemy):
		_fighters.append(enemy)
		sim.log.add(CombatEvents.FightStarted.new(enemy))


## `enemy` is out of the fight and chases her again.
func end(enemy: Enemy) -> void:
	if not _fighters.has(enemy):
		return
	_fighters.erase(enemy)
	enemy.alert_on(sim.heroine, sim.heroine.cell)
	sim.log.add(CombatEvents.FightEnded.new(enemy))


## `unit` walks out of the fight: the heroine breaks off every fight, an enemy goes back to chasing her.
func leave(unit: Unit) -> void:
	if unit == sim.heroine:
		break_off()
	elif unit is Enemy:
		end(unit as Enemy)


## Every enemy fighting her goes back to chasing her (she was pinned, she collapsed, or she moved away).
func break_off() -> void:
	for enemy in _fighters.duplicate():
		end(enemy)


# ==============================================================================
# The tick
# ==============================================================================

## The fights of this tick. Fighters she has left behind chase again; she takes on the enemy holding him once
## she is next to it or to him; then one exchange of blows. A Peak from the hits incapacitates nobody: the fighters
## let go and contact pins her.
func tick() -> void:
	var her: Heroine = sim.heroine
	for enemy in get_fighters():
		if not enemy.is_next_to(her):
			end(enemy) # She is gone (dash, knock-back): chase again
	if not sim.world.heroine_can_act():
		break_off()
		return
	_engage_protagonist_holder()
	_exchange_blows()
	if sim.condition.is_down:
		break_off()


## She reached the enemy holding him: from any tile next to it or to him (`WorldView.is_next_to_footprint`) she
## strikes it, and it lets him go (he stays down). Next to it, that strike is this tick's exchange and the fight
## goes on. From beside him it is a strike of its own, unless a fight already holds her; the enemy, now after her,
## comes for her over him.
func _engage_protagonist_holder() -> void:
	var her: Heroine = sim.heroine
	var pins: PinSystem = sim.pins
	for hold in pins.holds_on(sim.protagonist):
		var holder: Enemy = hold.holder
		if holder == null or not holder.is_active() or not sim.world.is_next_to_footprint(her.cell, holder):
			continue
		if holder.is_next_to(her):
			pins.release(hold, PinSystem.Resolution.STRUCK)
			start(holder)
		elif get_fighters().is_empty():
			strike(holder)
		return


## One exchange between her and everyone in the fight: she strikes first, at the first of them, which turns her to
## face it, unless she has struck this tick already (a Dash-Strike); then each of them still standing lands a hit
## (`hit_cost`), so a long fight drives her to a Peak. Each hit is a noise (`enemy_attack_noise_radius_tiles`).
func _exchange_blows() -> void:
	var fighters: Array[Enemy] = get_fighters()
	if fighters.is_empty():
		return
	var body: HeroineBody = sim.body
	strike(fighters[0])
	for enemy in fighters:
		if sim.condition.is_down:
			break
		if has(enemy):
			var cost: float = hit_cost(enemy, sim.heroine.side_of_unit(enemy))
			sim.log.add(CombatEvents.Hit.new(enemy, sim.heroine, cost))
			sim.noise.emit(enemy.cell, sim.balance.noise.enemy_attack_noise_radius_tiles)
			body.spend_mana(cost)


## Her one attack of the tick, on `target` (none if she has struck this tick already, `Unit.attacked_this_tick`): she
## faces the tile of its footprint next to her (`WorldView.footprint_tile_next_to`, so a strike on the enemy holding
## him from beside him faces him), pays `heroine_attack_mana_cost` and deals `strike_damage`. An enemy holding him lets
## him go (he stays down) and is after her.
func strike(target: Enemy) -> void:
	var her: Heroine = sim.heroine
	if her.attacked_this_tick:
		return
	her.attacked_this_tick = true
	var at: Vector2i = sim.world.footprint_tile_next_to(her.cell, target)
	her.face_target(at if at != Grid.NO_CELL else target.cell)
	sim.body.spend_mana(sim.balance.fights.heroine_attack_mana_cost)
	sim.damage_enemy(target, strike_damage(target), her)
	for hold in sim.pins.held_by(target):
		if hold.held == sim.protagonist:
			sim.pins.release(hold, PinSystem.Resolution.STRUCK)
			if target.is_active():
				target.alert_on(her, her.cell)


# ==============================================================================
# The numbers (no side effects, for the fight forecast)
# ==============================================================================

## What her strike deals `target`. It depends only on whether the target is aware of her (`Unit.is_aware_of`,
## combat.md): `assassination_damage` on one that is not, `heroine_attack_damage` times `alerted_damage_multiplier`
## on one that is, both times her weakened multiplier.
func strike_damage(target: Enemy) -> float:
	var damage: float = sim.balance.fights.assassination_damage
	if target.is_aware_of(sim.heroine):
		damage = sim.balance.fights.heroine_attack_damage * sim.balance.fights.alerted_damage_multiplier
	return damage * sim.condition.damage_multiplier()


## What one hit of `enemy` costs her when it stands on her `side` tile: its `attack_mana_cost`, times
## `frontal_hit_mana_multiplier` from her front tile.
func hit_cost(enemy: Enemy, side: Unit.Side) -> float:
	var cost: float = enemy.type.attack_mana_cost
	if side == Unit.Side.FRONT:
		cost *= sim.balance.fights.frontal_hit_mana_multiplier
	return cost
