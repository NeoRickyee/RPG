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
	sim.detection.check_contact(fighter)
	return fighter


func test_a_self_unpin_turns_the_pin_into_a_fight() -> void:
	scene([
		"#######",
		"#.....#",
		"#..a..#",
		"#..&@.#",
		"#.....#",
		"#######",
	], {"&": Vector2.DOWN}, {"a": type_with_hp(60.0)}) # Sturdy enough to survive the self-unpin damage and her strike
	var pinner: PatrolEnemy = chaser(&"a") # Above her while she faces down: her back tile
	sim.detection.check_contact(pinner)
	assert_true(sim.pins.is_held(sim.heroine), "Pinned from behind")
	sim.command_wait()
	assert_false(sim.pins.is_held(sim.heroine), "At TIER_4 she breaks free")
	assert_true(sim.fights.has(pinner), "Her attacker is now fighting her")
	assert_true(sim.world.is_heroine_fighting(), "And she it")


func test_breaking_free_she_turns_to_face_her_attacker() -> void:
	scene([
		"#######",
		"#.....#",
		"#..a..#",
		"#..&@.#",
		"#.....#",
		"#######",
	], {"&": Vector2.DOWN})
	var pinner: PatrolEnemy = chaser(&"a")
	sim.detection.check_contact(pinner)
	sim.command_wait()
	assert_eq(sim.heroine.side_of(pinner.cell), Unit.Side.FRONT, "It is on her front tile")
	assert_false(sim.pins.is_held(sim.heroine), "So it does not pin her again at the end of the tick")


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
	assert_false(sim.world.is_heroine_fighting(), "The fight breaks off")
	sim.command_wait()
	assert_eq(her_holder(), brute, "On its next turn it makes contact and, as she is collapsed, pins her")


## Her Hits of `events`, as [attacker, cost] pairs in order, the enemies' and hers.
func _hits(events: Array[CombatEvent]) -> Array:
	var result: Array = []
	for event in events:
		if event is CombatEvents.Hit:
			var hit := event as CombatEvents.Hit
			result.append([hit.attacker, hit.amount])
	return result


func test_an_enemy_that_arrives_hits_once_that_tick_after_her_strike() -> void:
	scene([
		"#######",
		"#.&.a.#",
		"#.@...#",
		"#######",
	], {"a": Vector2.LEFT})
	hold_her_still()
	var arriving: PatrolEnemy = chaser(&"a")
	var events: Array[CombatEvent] = []
	sim.tick_completed.connect(func(_tick: int, logged: Array[CombatEvent]) -> void: events.append_array(logged))
	sim.command_wait()
	assert_true(sim.fights.has(arriving), "It reached her front tile and fights her")
	var hits: Array = _hits(events)
	assert_eq(hits.size(), 2, "One strike each")
	assert_eq(hits[0][0], sim.heroine, "Hers first")
	assert_eq(hits[1][0], arriving, "Then its hit")


func test_a_hit_from_her_front_tile_costs_her_less_than_one_from_her_side_or_back() -> void:
	# b is struck first, so she turns up to it: a is then beside her and c behind her.
	scene([
		"######",
		"#..b.#",
		"#..&a#",
		"#..c.#",
		"#@...#",
		"######",
	])
	for id: StringName in [&"b", &"a", &"c"]:
		sim.detection.check_contact(chaser(id))
	var events: Array[CombatEvent] = []
	sim.tick_completed.connect(func(_tick: int, logged: Array[CombatEvent]) -> void: events.append_array(logged))
	sim.command_wait()
	assert_eq(sim.heroine.facing, Vector2.UP, "She faces the one she strikes")
	var full: float = enemy(&"a").type.attack_mana_cost
	var cost_by: Dictionary = {}
	for hit: Array in _hits(events):
		cost_by[hit[0]] = hit[1]
	assert_approx(cost_by[enemy(&"b")], full * gs.balance.frontal_hit_mana_multiplier, "From her front: frontal_hit_mana_multiplier")
	assert_approx(cost_by[enemy(&"a")], full, "From her side: the full cost")
	assert_approx(cost_by[enemy(&"c")], full, "From her back: the full cost")


func test_a_fighter_she_turns_her_back_on_pins_her() -> void:
	scene([
		"######",
		"#..b.#",
		"#..&a#",
		"#..c.#",
		"#@...#",
		"######",
	])
	for id: StringName in [&"b", &"a", &"c"]:
		sim.detection.check_contact(chaser(id))
	sim.command_wait()
	assert_eq(sim.heroine.side_of(enemy(&"c").cell), Unit.Side.BACK, "Striking b turned her back to c")
	assert_eq(her_holder(), enemy(&"c"), "At the end of the tick c pins her")


## An enemy next to her (on her front tile), for her strike: `aware_of_her` is how alert it is to her.
func _next_to_her(level: Awareness.Level) -> PatrolEnemy:
	scene([
		"#######",
		"#.&a..#",
		"#.....#",
		"#.@...#",
		"#######",
	], {}, {"a": type_with_hp(200.0)})
	var target: PatrolEnemy = enemy(&"a")
	alert(target, sim.protagonist) # It chases him
	if level != Awareness.Level.NONE:
		target.remember(sim.heroine, sim.heroine.cell, level)
	return target


func test_her_strike_on_an_enemy_unaware_of_her_deals_assassination_damage() -> void:
	var target: PatrolEnemy = _next_to_her(Awareness.Level.NONE)
	sim.fights.strike(target)
	assert_approx(200.0 - target.hp, gs.balance.assassination_damage, "Chasing him, it never noticed her")


func test_an_enemy_on_question_mark_for_her_still_takes_surprise_damage() -> void:
	var target: PatrolEnemy = _next_to_her(Awareness.Level.SUSPICIOUS)
	sim.fights.strike(target)
	assert_approx(200.0 - target.hp, gs.balance.assassination_damage, "Only `!` is aware of her")


func test_her_strike_on_an_enemy_aware_of_her_is_a_normal_hit() -> void:
	var target: PatrolEnemy = _next_to_her(Awareness.Level.ALERT)
	sim.fights.strike(target)
	assert_approx(200.0 - target.hp, gs.balance.heroine_attack_damage * gs.balance.alerted_damage_multiplier, "On `!` for her")
