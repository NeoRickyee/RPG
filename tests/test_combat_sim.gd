extends "res://tests/SimTest.gd"
## `CombatSim` itself: the protagonist's steps, what the player can see, and the event log each tick returns.
## The systems it runs have their own files (pins, fights, fire, the companion, enemies).


func _room_with_a_chair_row() -> void:
	use_room(SimGridMap.from_rows([
		"#######",
		"#.....#",
		"#..--.#",
		"#.....#",
		"#######",
	]), Vector2i(3, 1), Vector2i(1, 1))


## The step an enemy took among `events`, or null.
func _step_of(enemy: Enemy, events: Array[CombatEvent]) -> CombatEvents.UnitMoved:
	for event in events:
		if event is CombatEvents.UnitMoved and (event as CombatEvents.UnitMoved).unit == enemy:
			return event
	return null


## An enemy two tiles behind her reaches her and pins her at TIER_2 on the first tick.
func _sneak_behind_her() -> PatrolEnemy:
	place(Vector2i(4, 3), Vector2i(3, 3))
	body.add_instability(60.0)
	return alerted_enemy(&"sneak", Vector2i(1, 3))


# ==============================================================================
# His steps
# ==============================================================================

func test_a_blocked_step_costs_no_time() -> void:
	_room_with_a_chair_row()
	assert_false(sim.command_move(Vector2i.DOWN), "A chair row is not entered across its axis")
	assert_eq(sim.tick_count, 0, "No tick passed")


func test_he_enters_a_chair_row_along_its_axis() -> void:
	_room_with_a_chair_row()
	sim.protagonist.cell = Vector2i(2, 2)
	assert_true(sim.command_move(Vector2i.RIGHT), "From the side")
	assert_eq(sim.protagonist.cell, Vector2i(3, 2), "He is on the chair row")


func test_a_step_takes_one_tick() -> void:
	place(Vector2i(3, 7), Vector2i(2, 7))
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.tick_count, 1, "Walking is one tile per tick")


func test_stepping_into_contaminated_water_spoils_the_crystal_he_carries() -> void:
	place(Vector2i(9, 12), Vector2i(8, 12))
	sim.command_move(Vector2i.RIGHT) # (10,12) is water
	assert_true(inventory.crystal_is_contaminated, "The charged crystal is contaminated")


# ==============================================================================
# What the player sees
# ==============================================================================

func test_an_enemy_in_the_dark_outside_his_sight_is_hidden() -> void:
	place(Vector2i(2, 7), Vector2i(1, 7))
	sim.protagonist.facing = Vector2.LEFT
	assert_false(sim.is_enemy_visible_to_player(guard(&"fog_guard", Vector2i(8, 12), Vector2.UP)), "No light, not in his cone")


func test_an_enemy_in_camera_light_is_shown_wherever_he_looks() -> void:
	place(Vector2i(2, 7), Vector2i(1, 7))
	sim.protagonist.facing = Vector2.LEFT
	assert_true(sim.is_enemy_visible_to_player(guard(&"cam_guard", Vector2i(14, 3), Vector2.DOWN)), "The wall camera lights it")


func test_he_senses_what_is_right_behind_him() -> void:
	place(Vector2i(2, 7), Vector2i(1, 7))
	sim.protagonist.facing = Vector2.LEFT
	assert_true(sim.is_enemy_visible_to_player(guard(&"behind", Vector2i(3, 6), Vector2.UP)), "Diagonally behind him is inside his halo")
	assert_false(sim.is_enemy_visible_to_player(guard(&"far_behind", Vector2i(5, 7), Vector2.UP)), "Three tiles behind him is not")


func test_her_sight_reveals_nothing_to_the_player() -> void:
	place(Vector2i(2, 7), Vector2i(6, 12))
	sim.protagonist.facing = Vector2.LEFT
	sim.heroine.facing = Vector2.RIGHT
	assert_false(sim.is_enemy_visible_to_player(guard(&"fog_guard", Vector2i(8, 12), Vector2.UP)), "Two tiles in front of her, still hidden")


# ==============================================================================
# The log
# ==============================================================================

func test_a_tick_returns_what_happened_in_order() -> void:
	var sneak: PatrolEnemy = _sneak_behind_her()
	var events: Array[CombatEvent] = sim.advance_tick()
	var moved: CombatEvents.UnitMoved = _step_of(sneak, events)
	assert_true(moved != null and moved.is_step, "The enemy's step")
	assert_eq(moved.to_cell, Vector2i(2, 3), "With where it went")
	var pinned := sim.log.last_of_kind(CombatEvents.PinStarted) as CombatEvents.PinStarted
	assert_true(pinned != null and pinned.attacker == sneak, "She was pinned by the enemy behind her")
	assert_eq(pinned.tick, 1, "On tick 1")
	assert_true(events.find(moved) < events.find(pinned), "The step comes before the pin")


func test_a_tick_returns_only_what_happened_since_the_last_one() -> void:
	_sneak_behind_her()
	sim.advance_tick()
	var pinned: CombatEvent = sim.log.last_of_kind(CombatEvents.PinStarted)
	assert_true(sim.advance_tick().find(pinned) < 0, "The pin is not returned twice")
	assert_true(sim.log.history.has(pinned), "It stays in the history")


func test_a_pin_that_ends_in_a_peak_is_logged_as_peak_discharge_and_release() -> void:
	var sneak: PatrolEnemy = _sneak_behind_her()
	for _i in range(10):
		sim.advance_tick()
		if sim.log.last_of_kind(CombatEvents.PinEnded) != null:
			break
	var history: Array[CombatEvent] = sim.log.history
	var peak: CombatEvent = sim.log.last_of_kind(CombatEvents.Peak)
	var ended := sim.log.last_of_kind(CombatEvents.PinEnded) as CombatEvents.PinEnded
	var down := sim.log.last_of_kind(CombatEvents.EnemyDown) as CombatEvents.EnemyDown
	assert_true(peak != null and ended != null and down != null, "All three are logged")
	assert_eq(ended.resolution, PinSystem.Resolution.PEAK, "The pin ended by her Peak")
	assert_eq(down.enemy, sneak, "The discharge dropped the pinner")
	assert_true(history.find(peak) < history.find(down) and history.find(down) < history.find(ended), "In that order")


func test_the_log_prints_as_a_readable_story() -> void:
	_sneak_behind_her()
	sim.advance_tick()
	assert_true(str(sim.log).contains("she is pinned by sneak"), "One line per event, in plain words")
