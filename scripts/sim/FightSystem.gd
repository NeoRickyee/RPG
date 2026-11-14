class_name FightSystem
extends RefCounted
## Single owner of "who is fighting the heroine", the way `PinSystem` owns who is pinned. An enemy in the roster
## stays `ALERT`; nothing about the fight is stored on the enemy itself.
##
## It records the roster and runs the exchange of blows. When a fight starts and ends (contact by her facing,
## self-unpin, she moves away, she is pinned or collapses) is decided by `CombatSim`.

var _fighters: Array[Enemy] = []


func start(enemy: Enemy) -> void:
	if not _fighters.has(enemy):
		_fighters.append(enemy)


func end(enemy: Enemy) -> void:
	_fighters.erase(enemy)


## True while `enemy` is in the fight. An enemy that dropped is out of it.
func has(enemy: Enemy) -> bool:
	return enemy.is_active() and _fighters.has(enemy)


func clear() -> void:
	_fighters.clear()


## One exchange per tick between her and everyone in the fight (in the sim's enemy order). She strikes first, at
## the first of them; then each of them lands a hit. Each of her attacks costs `heroine_attack_mana_cost` and each
## hit on her costs that enemy's `EnemyType.attack_mana_cost`, so a long fight drives her to a Peak.
func exchange_blows(sim: CombatSim) -> void:
	var fighters: Array[Enemy] = sim.world.get_fighting_enemies()
	if fighters.is_empty():
		return
	var body: HeroineBody = sim.body
	var target: Enemy = fighters[0]
	sim.heroine.face_cell(target.cell)
	var damage: float = sim.balance.heroine_attack_damage * body.get_heroine_damage_multiplier()
	if target.is_alerted():
		damage *= sim.balance.alerted_damage_multiplier
	body.spend_mana(sim.balance.heroine_attack_mana_cost)
	sim.damage_enemy(target, damage, sim.heroine)
	for enemy in fighters:
		if body.is_heroine_collapsed():
			break
		if has(enemy):
			sim.log.add(CombatEvents.Hit.new(enemy, sim.heroine, enemy.type.attack_mana_cost))
			body.spend_mana(enemy.type.attack_mana_cost)
