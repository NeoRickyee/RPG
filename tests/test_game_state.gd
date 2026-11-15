extends "res://tests/SimTest.gd"
## `GameState`: the SLG calendar, the night's sleep and the rolling saves (`docs/design/campaign.md`). Story
## flags and save upgrades are in `test_events.gd`.


func before_each() -> void:
	super()
	use_open_room()


func _ticks_until_evening() -> int:
	return gs.balance.morning_commute_ticks + gs.balance.daytime_ticks


func test_the_evening_starts_after_the_commute_and_the_day() -> void:
	gs.advance_slg_ticks(_ticks_until_evening())
	assert_eq(gs.current_daily_phase, GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS, "17:00 is evening operations")


func test_instability_decays_on_every_daytime_tick() -> void:
	body.add_instability(50.0)
	gs.advance_slg_ticks(_ticks_until_evening())
	var decay: float = gs.balance.daytime_ticks * gs.balance.daytime_instability_decay_per_tick
	assert_approx(body.instability_gauge, 50.0 - decay, "16 daytime ticks at 0.5 each")


func test_the_curfew_is_signalled_when_the_evening_ends() -> void:
	watch_signals(gs)
	gs.advance_slg_ticks(_ticks_until_evening() + gs.balance.evening_operations_ticks)
	assert_signal_emitted(gs, "combat_curfew_reached", "At 21:00")


func test_a_night_of_sleep_refills_her_mana_and_keeps_a_share_of_instability() -> void:
	body.spend_mana(30.0)
	body.add_instability(50.0)
	var instability_at_night: float = 0.0
	for _i in range(gs.get_total_slg_ticks_per_day()):
		instability_at_night = body.instability_gauge
		gs.advance_slg_ticks(1)
	assert_eq(gs.chapter_day_index, 2, "The next day")
	assert_eq(gs.current_slg_tick_in_day, 0, "At 07:00")
	assert_approx(body.mana_total, gs.balance.mana_max, "mana_total is back to mana_max")
	assert_approx(body.instability_gauge, instability_at_night * gs.balance.overnight_instability_retention, "15% of the day's instability stays")


func test_a_save_restores_the_day_the_body_and_what_he_carries() -> void:
	body.add_instability(30.0)
	gs.inventory.add(Items.RESONANCE_CRYSTAL)
	gs.inventory.add(Items.MOLOTOV)
	gs.inventory.set_crystal_charge(95.0)
	assert_eq(gs.save_pre_combat(), OK, "Saved")
	gs.advance_slg_ticks(gs.get_total_slg_ticks_per_day())
	gs.inventory.clear()
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "Loaded")
	assert_eq(gs.chapter_day_index, 1, "Day 1 again")
	assert_approx(body.instability_gauge, 30.0, "Her instability")
	assert_approx(gs.inventory.crystal_charge, 95.0, "The crystal's charge")
	assert_eq(gs.inventory.count(Items.MOLOTOV), 1, "His items")


func test_a_missing_save_is_reported() -> void:
	assert_eq(gs.load_save_slot("no_such_save.sav"), ERR_FILE_NOT_FOUND, "No file, no load")


func test_a_new_day_writes_the_day_start_save() -> void:
	gs.advance_slg_ticks(gs.get_total_slg_ticks_per_day())
	gs.chapter_day_index = 9
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_DAY_START), OK, "The 07:00 save exists")
	assert_eq(gs.chapter_day_index, 2, "It holds the morning of day 2")


func test_a_peak_costs_no_calendar_time() -> void:
	gs.current_slg_tick_in_day = 20
	body.spend_mana(100.0)
	for _i in range(gs.balance.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_eq(gs.current_slg_tick_in_day, 20, "Combat ticks are not SLG ticks")


func test_a_pin_that_ends_in_a_peak_costs_no_calendar_time() -> void:
	gs.current_slg_tick_in_day = 20
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	tick_until(func() -> bool: return not sim.pins.is_heroine_pinned())
	assert_eq(gs.current_slg_tick_in_day, 20, "Still the same half hour")
