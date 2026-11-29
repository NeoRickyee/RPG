extends "res://tests/SimTest.gd"
## `CombatSim` itself: the protagonist's steps and the event log each tick returns.
## The systems it runs have their own files (pins, fights, fire, the companion, enemies).


## The step an enemy took among `events`, or null.
func _step_of(enemy: Enemy, events: Array[CombatEvent]) -> CombatEvents.UnitMoved:
	for event in events:
		if event is CombatEvents.UnitMoved and (event as CombatEvents.UnitMoved).unit == enemy:
			return event
	return null


## An enemy two tiles behind her reaches her and pins her at TIER_2 on the first tick.
func _sneak_behind_her() -> PatrolEnemy:
	scene([
		"######",
		"#a.&@#",
		"#....#",
		"######",
	])
	body.add_instability(60.0)
	return chaser(&"a")


# ==============================================================================
# His steps
# ==============================================================================

func test_a_blocked_step_costs_no_time() -> void:
	scene([
		"#######",
		"#&.@..#",
		"#..--.#",
		"#.....#",
		"#######",
	])
	assert_false(sim.command_move(Vector2i.DOWN), "A chair row is not entered across its axis")
	assert_eq(sim.tick_count, 0, "No tick passed")


func test_he_enters_a_chair_row_along_its_axis() -> void:
	scene([
		"#######",
		"#&....#",
		"#.@--.#",
		"#.....#",
		"#######",
	])
	assert_true(sim.command_move(Vector2i.RIGHT), "From the side")
	assert_eq(sim.protagonist.cell, Vector2i(3, 2), "He is on the chair row")


func test_a_step_takes_one_tick() -> void:
	scene([
		"######",
		"#&@..#",
		"#....#",
		"######",
	])
	sim.command_move(Vector2i.RIGHT)
	assert_eq(sim.tick_count, 1, "Walking is one tile per tick")


func test_stepping_into_contaminated_water_spoils_the_crystal_he_carries() -> void:
	scene([
		"######",
		"#&@~.#",
		"#....#",
		"######",
	])
	sim.command_move(Vector2i.RIGHT)
	assert_true(inventory.crystal_is_contaminated, "The charged crystal is contaminated")


# ==============================================================================
# The log
# ==============================================================================

func test_a_tick_returns_what_happened_in_order() -> void:
	var sneak: PatrolEnemy = _sneak_behind_her()
	var events: Array[CombatEvent] = sim.advance_tick()
	var moved: CombatEvents.UnitMoved = _step_of(sneak, events)
	assert_true(moved != null and moved.is_step, "The enemy's step")
	assert_eq(moved.to_cell, sim.heroine.cell + Vector2i.LEFT, "With where it went: right behind her")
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
	assert_true(str(sim.log).contains("she is pinned by a"), "One line per event, in plain words")


func test_an_enemy_noticing_her_is_logged_on_the_tick_it_happens() -> void:
	scene([
		"########",
		"#@&..a.#",
		"#......#",
		"########",
	], {"a": Vector2.LEFT})
	hold_her_still()
	sim.command_wait()
	var change := sim.log.last_of_kind(CombatEvents.AwarenessChanged) as CombatEvents.AwarenessChanged
	assert_true(change != null and change.enemy == enemy(&"a"), "Its change is logged")
	assert_eq([change.from_state, change.to_state], [Enemy.State.SCENT_DRIFT, Enemy.State.SUSPICIOUS], "From the drift her scent started that tick to ?")
	assert_eq(change.tick, 1, "On the tick it saw her")


func test_a_state_change_is_logged_once() -> void:
	scene([
		"######",
		"#@&.a#",
		"#....#",
		"######",
	])
	alert(enemy(&"a"), sim.heroine)
	alert(enemy(&"a"), sim.heroine)
	var changes: Array = sim.log.history.filter(func(e: CombatEvent) -> bool: return e is CombatEvents.AwarenessChanged)
	assert_eq(changes.size(), 1, "Raising ! twice is one change")


func test_a_free_order_is_logged_and_reported_without_a_tick() -> void:
	var reported: Array[CombatEvent] = []
	sim.changed.connect(func(events: Array[CombatEvent]) -> void: reported.append_array(events))
	sim.command_toggle_heroine_mode()
	assert_eq(sim.tick_count, 0, "No tick passed")
	assert_eq(reported.size(), 1, "The order reports what it logged")
	assert_true(reported[0] is CombatEvents.StanceChanged, "Her stance change")
	assert_eq((reported[0] as CombatEvents.StanceChanged).stance, Heroine.Stance.HOLD_COVER, "To holding cover")


func test_hold_close_ending_with_her_peak_is_logged() -> void:
	body.set_holding_close(true)
	body.trigger_peak(true)
	var change := sim.log.last_of_kind(CombatEvents.HoldCloseChanged) as CombatEvents.HoldCloseChanged
	assert_true(change != null and not change.enabled, "Her Peak turns it off, and the log says so")


func test_his_turn_in_place_is_logged() -> void:
	sim.perform(TurnAction.new(Vector2.UP))
	var turned := sim.log.last_of_kind(CombatEvents.Turned) as CombatEvents.Turned
	assert_true(turned != null and turned.unit == sim.protagonist, "His turn is logged")
	assert_eq([turned.from_facing, turned.to_facing], [Vector2.RIGHT, Vector2.UP], "From right to up")


func _turns_of(unit: Unit) -> Array[CombatEvents.Turned]:
	var turns: Array[CombatEvents.Turned] = []
	for event: CombatEvents.Turned in sim.log.of_kind(CombatEvents.Turned):
		if event.unit == unit:
			turns.append(event)
	return turns


func test_a_turn_that_comes_with_an_action_is_logged() -> void:
	scene([
		"######",
		"#@&a.#",
		"#....#",
		"######",
	], {"a": Vector2.UP})
	sim.fights.start(enemy(&"a"))
	var turns: Array[CombatEvents.Turned] = _turns_of(enemy(&"a"))
	assert_eq(turns.size(), 1, "Starting a fight turns it to her, and the log says so")
	assert_eq([turns[0].from_facing, turns[0].to_facing], [Vector2.UP, Vector2.LEFT], "From up to facing her")


func test_a_step_that_changes_the_facing_is_logged_as_a_turn() -> void:
	sim.command_move(Vector2i.DOWN)
	var turns: Array[CombatEvents.Turned] = _turns_of(sim.protagonist)
	assert_eq(turns.size(), 1, "Stepping down turns him down")
	assert_eq(turns[0].to_facing, Vector2.DOWN, "To the way he stepped")


func test_keeping_or_placing_a_facing_logs_no_turn() -> void:
	sim.protagonist.facing = sim.protagonist.facing
	sim.protagonist.place(sim.protagonist.cell, Vector2.UP)
	assert_eq(_turns_of(sim.protagonist).size(), 0, "The same facing is no turn, and placing a unit is not turning it")


func test_in_a_tick_she_moves_before_the_enemies() -> void:
	scene([
		"##############",
		"#&......@...a#",
		"#............#",
		"##############",
	], {"a": Vector2.LEFT})
	alert(enemy(&"a"), sim.protagonist)
	var events: Array[CombatEvent] = sim.advance_tick()
	var moves: Array[Unit] = []
	for event in events:
		if event is CombatEvents.UnitMoved:
			moves.append((event as CombatEvents.UnitMoved).unit)
	assert_true(moves.has(enemy(&"a")) and moves.has(sim.heroine), "Both moved")
	assert_lt(moves.find(sim.heroine), moves.find(enemy(&"a")), "Her first")
