extends "res://tests/SimTest.gd"
## `PatrolBrain` and what a kind of enemy changes in it by data (`EnemyType`): a kind is its parts, not a subclass.


func test_a_kind_that_goes_for_her_back_heads_for_the_tile_behind_her() -> void:
	var sneaky: EnemyType = EnemyTypes.PATROL.duplicate() as EnemyType
	sneaky.paths_to_her_back = true
	scene([
		"#########",
		"#.......#",
		"#.@.&..a#",
		"#.......#",
		"#########",
	], {"&": Vector2.RIGHT}, {"a": sneaky})
	var walk := chaser(&"a").decide(sim.world) as WalkAction
	assert_eq(walk.target, Vector2i(3, 2), "It goes for the tile behind her, not the one in front")
	var plain: Enemy = guard(&"b", Vector2i(7, 3), Vector2.LEFT)
	alert(plain, sim.heroine)
	assert_eq((plain.decide(sim.world) as WalkAction).target, sim.heroine.cell, "A plain patrol goes for her tile")


func test_a_kind_that_a_fight_does_not_hold_keeps_deciding_while_it_fights() -> void:
	var boss_like: EnemyType = EnemyTypes.PATROL.duplicate() as EnemyType
	boss_like.fight_holds_in_place = false
	scene([
		"#######",
		"#.....#",
		"#@&a..#",
		"#.....#",
		"#######",
	], {"a": Vector2.LEFT}, {"a": boss_like})
	var fighter: Enemy = chaser(&"a")
	sim.fights.start(fighter)
	assert_false(fighter.decide(sim.world) is WaitAction, "The fight does not keep it standing")
	var plain: Enemy = guard(&"b", Vector2i(2, 3), Vector2.UP)
	alert(plain, sim.heroine)
	sim.fights.start(plain)
	assert_true(plain.decide(sim.world) is WaitAction, "A plain patrol stands and fights")


func test_a_kind_without_senses_notices_nothing() -> void:
	var blind: EnemyType = EnemyTypes.PATROL.duplicate() as EnemyType
	blind.senses = null
	scene([
		"########",
		"#@&..a.#",
		"#......#",
		"########",
	], {"a": Vector2.LEFT}, {"a": blind})
	var a: Enemy = enemy(&"a")
	sim.command_wait()
	assert_eq(a.state, Enemy.State.PATROL, "It neither sees nor smells her, its brain unchanged")
