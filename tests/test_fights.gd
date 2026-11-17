extends "res://tests/SimTest.gd"
## `FightSystem`: HP fights between her and the enemies that reach her from the front (`docs/design/combat.md`).


## An enemy in front of her, already fighting her.
func _fighter(max_hp: float = EnemyTypes.PATROL.max_hp) -> PatrolEnemy:
	scene([
		"#######",
		"#.&a..#",
		"#.....#",
		"#.@...#",
		"#######",
	], {}, {"a": type_with_hp(max_hp)})
	var fighter: PatrolEnemy = chaser(&"a")
	sim.check_contact(fighter)
	return fighter


func test_a_self_unpin_turns_the_pin_into_a_fight() -> void:
	scene([
		"#######",
		"#.....#",
		"#..a..#",
		"#..&@.#",
		"#.....#",
		"#######",
	])
	var pinner: PatrolEnemy = chaser(&"a") # Above her: her blind spot
	sim.check_contact(pinner)
	assert_true(sim.pins.is_heroine_pinned(), "Pinned from behind")
	sim.command_wait()
	assert_false(sim.pins.is_heroine_pinned(), "At TIER_4 she breaks free")
	assert_true(sim.fights.has(pinner), "Her attacker is now fighting her")
	assert_true(sim.world.is_heroine_fighting(), "And she it")


func test_each_exchange_deals_her_attack_damage_scaled_for_an_alerted_target() -> void:
	var enemy: PatrolEnemy = _fighter()
	sim.command_wait()
	var hit: float = gs.balance.heroine_attack_damage * gs.balance.alerted_damage_multiplier
	assert_approx(enemy.hp, enemy.type.max_hp - hit, "One exchange, one hit")
	var logged := sim.log.last_of_kind(CombatEvents.Hit) as CombatEvents.Hit
	assert_true(logged != null, "The hit is in the log")


func test_she_stays_where_she_is_while_she_fights() -> void:
	_fighter()
	var fought_on: Vector2i = sim.heroine.cell
	sim.command_move(Vector2i.RIGHT)
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.heroine.cell, fought_on, "She does not follow him")


func test_a_fight_ends_when_the_enemy_is_out_of_hp() -> void:
	var enemy: PatrolEnemy = _fighter()
	var mana_before: float = body.mana_total
	tick_until(func() -> bool: return not enemy.is_active())
	assert_false(enemy.is_active(), "It drops at 0 HP")
	assert_false(sim.world.is_heroine_fighting(), "Nobody is left fighting her")
	assert_true(body.mana_total < mana_before, "Its hits cost her mana")
	assert_eq((sim.log.last_of_kind(CombatEvents.EnemyDown) as CombatEvents.EnemyDown).enemy, enemy, "Its fall is in the log")


func test_an_enemy_that_drops_is_out_of_the_fight_at_once() -> void:
	var enemy: PatrolEnemy = _fighter()
	assert_eq(enemy.state, Enemy.State.ALERT, "A fighter stays ALERT: the fight is not kept on the enemy")
	enemy.take_damage(999.0)
	assert_false(sim.fights.has(enemy), "Dropped by something else, it no longer fights")
	assert_false(sim.world.is_heroine_fighting(), "And neither does she")


func test_a_long_fight_drains_her_to_a_peak_that_drops_nobody() -> void:
	var brute: PatrolEnemy = _fighter(1000.0)
	tick_until(func() -> bool: return body.is_heroine_collapsed(), 60)
	assert_true(body.is_heroine_collapsed(), "Its hits drained her to a Peak")
	assert_true(brute.is_active(), "A Peak from hits has no discharge")
	assert_eq(sim.pins.heroine_pinner, brute, "She collapses and it pins her")
