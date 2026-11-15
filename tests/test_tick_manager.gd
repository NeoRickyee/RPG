extends "res://tests/SimTest.gd"
## `TickManager` (when a tick runs in real time) and `CombatSim`'s tick mode (what the clock is for right now).


func before_each() -> void:
	super()
	use_open_room()


func _pin_her_at_tier_2() -> void:
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)


func test_without_auto_play_time_only_moves_on_actions() -> void:
	var before: int = sim.tick_count
	for _frame in range(10):
		tm._process(0.5)
	assert_eq(sim.tick_count, before, "Real time alone advances nothing")


func test_play_runs_one_tick_per_interval() -> void:
	var before: int = sim.tick_count
	tm.toggle_play()
	tm._process(gs.balance.auto_tick_interval_sec + 0.01)
	assert_eq(sim.tick_count, before + 1, "One tick per auto_tick_interval_sec")


func test_holding_space_plays_until_it_is_released() -> void:
	var before: int = sim.tick_count
	tm.set_space_held(true)
	tm._process(gs.balance.auto_tick_interval_sec + 0.01)
	tm.set_space_held(false)
	tm._process(gs.balance.auto_tick_interval_sec + 0.01)
	assert_eq(sim.tick_count, before + 1, "One tick while held, none after")


func test_fast_runs_one_tick_per_fast_interval() -> void:
	var before: int = sim.tick_count
	tm.toggle_fast()
	tm._process(gs.balance.auto_tick_fast_interval_sec * 3.0 + 0.01)
	assert_eq(sim.tick_count, before + 3, "Three fast intervals, three ticks")


func test_a_cutaway_pauses_the_clock() -> void:
	var before: int = sim.tick_count
	tm.toggle_play()
	tm.set_paused(true)
	tm._process(5.0)
	assert_eq(sim.tick_count, before, "Nothing runs while paused")


func test_stopping_auto_play_turns_it_off() -> void:
	var before: int = sim.tick_count
	tm.toggle_fast()
	tm.stop_auto_play()
	tm._process(5.0)
	assert_eq(sim.tick_count, before, "No more ticks")
	assert_eq(tm.auto_play, TickManagerBus.AutoPlay.OFF, "Auto-play is off")


func test_every_change_of_auto_play_is_signalled_for_the_buttons() -> void:
	var modes: Array = []
	tm.auto_play_changed.connect(func(mode: int) -> void: modes.append(mode))
	tm.toggle_play()
	tm.toggle_fast()
	tm.toggle_fast()
	tm.set_auto_play(TickManagerBus.AutoPlay.PLAY)
	tm.stop_auto_play()
	assert_eq(modes, [
		TickManagerBus.AutoPlay.PLAY, TickManagerBus.AutoPlay.FAST, TickManagerBus.AutoPlay.OFF,
		TickManagerBus.AutoPlay.PLAY, TickManagerBus.AutoPlay.OFF,
	], "Toggles and switches, in order")
	assert_eq(tm.get_auto_play(), TickManagerBus.AutoPlay.OFF, "The state can be read")


func test_the_time_controls_have_keys() -> void:
	# Read the project settings, not `InputMap`: inside the editor `InputMap` holds the editor's own actions.
	assert_true(ProjectSettings.has_setting("input/time_play"), "Play")
	assert_true(ProjectSettings.has_setting("input/time_fast"), "Fast")


func test_a_pin_does_not_run_in_real_time_while_auto_play_is_off() -> void:
	_pin_her_at_tier_2()
	var before: int = sim.tick_count
	for _frame in range(100):
		tm._process(0.5)
	assert_eq(sim.tick_count, before, "No ticks advance")
	assert_approx(body.instability_gauge, 55.0, "Her instability does not rise")


func test_the_observation_loop_runs_while_she_is_pinned_and_he_is_unspotted() -> void:
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Nobody is held: step-driven")
	_pin_her_at_tier_2()
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "She is pinned and nobody has seen him")
	sim.pins.end_heroine_pin()
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Step-driven again once she is free")


func test_play_stays_step_driven_while_he_is_held() -> void:
	_pin_her_at_tier_2()
	sim.pins.set_protagonist_restrained(true)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "A held protagonist is a spotted one")
	sim.pins.set_protagonist_restrained(false)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "Back to the loop once he is free")


func test_a_held_protagonists_direction_key_advances_a_tick_without_moving_him() -> void:
	sim.pins.set_protagonist_restrained(true)
	var cell: Vector2i = sim.protagonist.cell
	var tick: int = sim.tick_count
	assert_false(sim.command_move(Vector2i.LEFT), "He does not move")
	assert_eq(sim.protagonist.cell, cell, "He stays on his cell")
	assert_eq(sim.tick_count, tick + 1, "One tick passed")
