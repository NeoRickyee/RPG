extends "res://tests/SimTest.gd"
## `GameState`: the SLG calendar, the night's sleep and the rolling saves (`docs/design/campaign.md`). Story
## flags and save upgrades are in `test_events.gd`.


var gs: GameStateBus


## A campaign on this test's balance, and a combat with its heroine.
func before_each() -> void:
	super()
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(balance)
	gs.reset_to_new_game()
	body = gs.heroine
	use_open_room()


func _ticks_until_evening() -> int:
	return balance.campaign.morning_commute_ticks + balance.campaign.daytime_ticks


func test_instability_decays_on_every_daytime_tick() -> void:
	body.add_instability(50.0)
	gs.calendar.advance(_ticks_until_evening())
	var decay: float = balance.campaign.daytime_ticks * balance.mana.daytime_instability_decay_per_tick
	assert_approx(body.instability_gauge, 50.0 - decay, "16 daytime ticks at 0.5 each")


func test_a_night_of_sleep_refills_her_mana_and_keeps_a_share_of_instability() -> void:
	body.spend_mana(30.0)
	body.add_instability(50.0)
	var instability_at_night: float = 0.0
	for _i in range(gs.calendar.ticks_per_day()):
		instability_at_night = body.instability_gauge
		gs.calendar.advance(1)
	assert_eq(gs.calendar.day_index, 2, "The next day")
	assert_eq(gs.calendar.tick_in_day, 0, "At 07:00")
	assert_approx(body.mana_total, balance.mana.mana_max, "mana_total is back to mana_max")
	assert_approx(body.instability_gauge, instability_at_night * balance.mana.overnight_instability_retention, "15% of the day's instability stays")


func test_a_save_restores_the_day_the_body_and_what_he_carries() -> void:
	body.add_instability(30.0)
	gs.inventory.add(Items.RESONANCE_CRYSTAL)
	gs.inventory.add(Items.MOLOTOV)
	gs.inventory.set_crystal_charge(95.0)
	assert_eq(gs.save_pre_combat(), OK, "Saved")
	gs.calendar.advance(gs.calendar.ticks_per_day())
	gs.inventory.clear()
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "Loaded")
	assert_eq(gs.calendar.day_index, 1, "Day 1 again")
	assert_approx(body.instability_gauge, 30.0, "Her instability")
	assert_approx(gs.inventory.crystal_charge, 95.0, "The crystal's charge")
	assert_eq(gs.inventory.count(Items.MOLOTOV), 1, "His items")


func test_a_missing_save_is_reported() -> void:
	assert_eq(gs.load_save_slot("no_such_save.sav"), ERR_FILE_NOT_FOUND, "No file, no load")


func test_a_new_day_writes_the_day_start_save() -> void:
	gs.calendar.advance(gs.calendar.ticks_per_day())
	gs.calendar.day_index = 9
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_DAY_START), OK, "The 07:00 save exists")
	assert_eq(gs.calendar.day_index, 2, "It holds the morning of day 2")


func test_a_peak_costs_no_calendar_time() -> void:
	gs.calendar.tick_in_day = 20
	body.spend_mana(100.0)
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_eq(gs.calendar.tick_in_day, 20, "Combat ticks are not SLG ticks")


func test_a_pin_that_ends_in_a_peak_costs_no_calendar_time() -> void:
	gs.calendar.tick_in_day = 20
	body.add_instability(55.0)
	pin_her()
	tick_until(func() -> bool: return not sim.pins.is_held(sim.heroine))
	assert_eq(gs.calendar.tick_in_day, 20, "Still the same half hour")
