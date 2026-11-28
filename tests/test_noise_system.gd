extends "res://tests/SimTest.gd"
## `NoiseSystem`: who makes noise, who hears it, and investigating it (`docs/design/stealth.md`, Noise).


## A guard looking away from him, with him two tiles to its left and her shut away.
func _a_guard_with_him_behind() -> PatrolEnemy:
	scene([
		"##########",
		"#.@..a...#",
		"#........#",
		"##########",
		"#&########",
		"##########",
	], {"a": Vector2.RIGHT})
	return enemy(&"a")


## The noises made since the start, as [cell, radius] pairs.
func _noises() -> Array:
	var result: Array = []
	for event: CombatEvents.NoiseMade in sim.log.of_kind(CombatEvents.NoiseMade):
		result.append([event.cell, event.radius_tiles])
	return result


func test_his_walking_step_right_behind_a_guard_makes_it_investigate() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_behind()
	sim.command_move(Vector2i.RIGHT)
	sim.command_move(Vector2i.RIGHT) # Now on the tile next to it
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE_NOISE, "It heard him")
	assert_eq(guard_a.investigate_target_cell, sim.protagonist.cell, "And heads for where the step was")


func test_a_step_two_tiles_away_is_not_heard() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_behind()
	sim.command_move(Vector2i.RIGHT) # Two tiles from it
	assert_eq(guard_a.state, PatrolEnemy.State.PATROL, "walking_step_noise_radius_tiles covers only the 8 tiles around him")


func test_the_newest_noise_replaces_the_one_it_investigates() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_behind()
	sim.noise.emit(guard_a.cell + Vector2i(3, 0), 4.0)
	sim.command_wait()
	sim.noise.emit(guard_a.cell + Vector2i(0, 1), 4.0)
	sim.command_wait()
	assert_eq(guard_a.investigate_target_cell, Vector2i(5, 2), "The newer source")
	assert_eq(guard_a.state, PatrolEnemy.State.INVESTIGATE_NOISE, "Still investigating")


func test_it_gives_up_once_it_sees_the_source_tile_empty() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_behind()
	sim.noise.emit(guard_a.cell + Vector2i(2, 0), 3.0) # Ahead of it, in its cone
	tick_until(func() -> bool: return guard_a.state != PatrolEnemy.State.INVESTIGATE_NOISE, 6)
	assert_eq(guard_a.state, PatrolEnemy.State.PATROL, "Nothing there: back to its patrol")


func test_an_alerted_enemy_ignores_noise() -> void:
	var guard_a: PatrolEnemy = _a_guard_with_him_behind()
	alert(guard_a, sim.protagonist)
	sim.noise.emit(guard_a.cell + Vector2i(1, 1), 3.0)
	sim.command_wait()
	assert_eq(guard_a.state, PatrolEnemy.State.ALERT, "It keeps chasing")


func test_an_enemys_hit_on_her_makes_a_noise_where_it_stands() -> void:
	scene([
		"#######",
		"#.&a..#",
		"#.....#",
		"#.@...#",
		"#######",
	])
	var fighter: PatrolEnemy = chaser(&"a")
	sim.detection.check_contact(fighter)
	sim.command_wait()
	assert_true(_noises().has([fighter.cell, gs.balance.enemy_attack_noise_radius_tiles]), "enemy_attack_noise_radius_tiles")


func test_a_molotov_impact_makes_a_noise_where_it_lands() -> void:
	_a_guard_with_him_behind()
	inventory.add(Items.MOLOTOV)
	var target: Vector2i = sim.protagonist.cell + Vector2i(3, 1) # Far enough that its fire misses him
	assert_true(sim.command_use_item(Items.MOLOTOV, target), "Thrown")
	assert_true(_noises().has([target, gs.balance.molotov_noise_radius_tiles]), "molotov_noise_radius_tiles")


func test_a_trap_springing_makes_its_kinds_noise() -> void:
	use_open_room()
	var spring_at: Vector2i = sim.heroine.cell + Vector2i.RIGHT
	sim.traps.add(&"plate", spring_at)
	dash(sim.heroine, spring_at)
	assert_true(_noises().has([spring_at, TrapTypes.BASIC.spring_noise_radius_tiles]), "spring_noise_radius_tiles of the basic trap")


func test_her_peak_bloom_is_a_noise() -> void:
	use_open_room()
	body.trigger_peak()
	assert_true(_noises().has([sim.heroine.cell, gs.balance.peak_bloom_radius_open_tiles]), "peak_bloom_radius_open_tiles")
