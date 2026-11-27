class_name FightSystem
extends RefCounted
## Single owner of "who is fighting the heroine", the way `PinSystem` owns who is pinned. An enemy in the roster
## stays `ALERT`; nothing about the fight is stored on the enemy itself.
##
## It records the roster and runs the exchange of blows. When a fight starts and ends (contact by the tile the enemy
## arrives on, self-unpin, she moves away, she is pinned or collapses) is decided by `CombatSim`.

var _fighters: Array[Enemy] = []


func start(enemy: Enemy) -> void:
	if not _fighters.has(enemy):
		_fighters.append(enemy)


func end(enemy: Enemy) -> void:
	_fighters.erase(enemy)


## True while `enemy` is in the fight. An enemy that dropped is out of it.
func has(enemy: Enemy) -> bool:
	return enemy.is_active() and _fighters.has(enemy)


## One exchange per tick between her and everyone in the fight (in the sim's enemy order). She strikes first, at
## the first of them, which turns her to face it; then each of them lands a hit. Each of her attacks costs
## `heroine_attack_mana_cost` and each hit on her costs that enemy's `EnemyType.attack_mana_cost`, times
## `frontal_hit_mana_multiplier` from her front tile (read again every exchange), so a long fight drives her to a
## Peak.
func exchange_blows(sim: CombatSim) -> void:
	var fighters: Array[Enemy] = sim.world.get_fighting_enemies()
	if fighters.is_empty():
		return
	var body: HeroineBody = sim.body
	strike(sim, fighters[0])
	for enemy in fighters:
		if body.is_heroine_collapsed():
			break
		if has(enemy):
			var cost: float = enemy.type.attack_mana_cost
			if sim.heroine.side_of_unit(enemy) == Unit.Side.FRONT:
				cost *= sim.balance.frontal_hit_mana_multiplier
			sim.log.add(CombatEvents.Hit.new(enemy, sim.heroine, cost))
			body.spend_mana(cost)


## Her one attack, on `target`: she faces the tile of its footprint next to her (`WorldView.footprint_tile_next_to`,
## so a strike on the enemy holding him from beside him faces him) and pays `heroine_attack_mana_cost`. Its damage
## depends only on whether the target is aware of her (`Unit.is_aware_of`, combat.md): `assassination_damage` on
## one that is not, `heroine_attack_damage` times `alerted_damage_multiplier` on one that is, both times her
## weakened multiplier.
func strike(sim: CombatSim, target: Enemy) -> void:
	var body: HeroineBody = sim.body
	var at: Vector2i = sim.world.footprint_tile_next_to(sim.heroine.cell, target)
	sim.heroine.face_target(at if at != Grid.NO_CELL else target.cell)
	var damage: float = sim.balance.assassination_damage
	if target.is_aware_of(sim.heroine):
		damage = sim.balance.heroine_attack_damage * sim.balance.alerted_damage_multiplier
	damage *= body.get_heroine_damage_multiplier()
	body.spend_mana(sim.balance.heroine_attack_mana_cost)
	sim.damage_enemy(target, damage, sim.heroine)
