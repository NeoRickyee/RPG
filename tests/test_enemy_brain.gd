extends "res://tests/SimTest.gd"
## `EnemyBrain` and what a kind of enemy changes in it by data (`EnemyType`): a kind is its parts, not a subclass.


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


## The patrol's own tasks in another order: it walks only on `!`, so it holds its post until it is alerted.
func _a_post_guard_tree() -> BehaviorTree:
	var root := BTSelector.new()
	for branch: Array in [["in_fire", "walk_out_of_fire"], ["held_in_place", "stand_still"]]:
		root.add_child(_sequence(branch))
	var chase: BTSequence = _sequence(["state_is", "has_goal", "walk_to_goal"])
	root.add_child(chase)
	root.add_child(_task("look_or_rest"))
	var tree := BehaviorTree.new()
	tree.root_task = root
	tree.blackboard_plan = BlackboardPlan.new()
	return tree


func _task(file: String) -> BTTask:
	return (load("res://ai/tasks/enemy/%s.gd" % file) as GDScript).new() as BTTask


func _sequence(files: Array) -> BTSequence:
	var sequence := BTSequence.new()
	for file: String in files:
		sequence.add_child(_task(file))
	return sequence


func test_the_patrol_decides_by_its_behavior_tree() -> void:
	assert_not_null(EnemyTypes.PATROL.behavior_tree, "Its kind names a LimboAI tree")
	assert_eq(EnemyTypes.PATROL.behavior_tree.resource_path, "res://ai/trees/patrol.tres", "The one in ai/trees/")


func test_a_new_tree_from_the_same_tasks_makes_a_new_kind_without_code() -> void:
	var post_guard: EnemyType = EnemyTypes.PATROL.duplicate() as EnemyType
	post_guard.behavior_tree = _a_post_guard_tree()
	scene([
		"############",
		"#a.........#",
		"############",
		"############",
		"############",
		"############",
		"#@&........#",
		"############",
	], {}, {"a": post_guard}) # The pair is out of reach of her scent
	var guard_a: Enemy = enemy(&"a")
	guard_a.patrol_waypoints = [Vector2i(1, 1), Vector2i(10, 1)] as Array[Vector2i]
	for _i in range(3):
		sim.command_wait()
	assert_eq(guard_a.cell, Vector2i(1, 1), "It has a route, but holds its post")
	alert(guard_a, sim.protagonist, Vector2i(6, 1))
	sim.command_wait()
	assert_ne(guard_a.cell, Vector2i(1, 1), "Alerted, the same tasks send it after him")
