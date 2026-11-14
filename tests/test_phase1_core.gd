extends GutTest
## Automated Test Suite for Phase 1 ("The Clockwork Core"):
## Verifies `BalanceConfig`, `HeroineBody` mana and instability math,
## Complex Peak Recovery (`-x% mana_total + y% mana_max`, `40.0%` instability reset),
## SLG 30-min scheduler, 3-Tier Rolling Auto-Save, the action energy accumulator, and the `CombatSim`
## pin and tick-mode rules (driven in real time by `TickManagerBus`).

var gs: GameStateBus
var body: HeroineBody
var tm: TickManagerBus
var sim: CombatSim


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()
	body = gs.heroine

	sim = _make_sim()
	tm = autofree(TickManagerBus.new()) as TickManagerBus
	tm.bind_sim(sim)


## A sim on an empty room, protagonist and heroine far apart (no enemies).
func _make_sim() -> CombatSim:
	var s := CombatSim.new(SimGridMap.new(), body, gs.balance)
	s.place_units(Vector2i(12, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	return s


func _assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])


func test_zero_gap_mana_instability_invariant() -> void:
	_assert_approx(body.mana_total, 100.0, "Initial mana_total should be 100.0")
	_assert_approx(body.instability_gauge, 0.0, "Initial instability_gauge should be 0.0")
	_assert_approx(body.mana_current, 100.0, "Initial mana_current should be 100.0")
	assert_eq(
		body.outfit_integrity_tier,
		HeroineBody.OutfitIntegrityTier.TIER_4_INTACT,
		"Initial outfit tier should be TIER_4_INTACT"
	)

	# Gain +25% instability -> usable mana must strictly equal 100 * (1 - 0.25) = 75.0
	body.add_instability(25.0)
	_assert_approx(body.instability_gauge, 25.0, "Instability should be 25.0")
	_assert_approx(body.mana_current, 75.0, "mana_current must obey zero-gap invariant at 25% instability")
	assert_eq(
		body.outfit_integrity_tier,
		HeroineBody.OutfitIntegrityTier.TIER_4_INTACT,
		"75% effective mana ratio is still TIER_4_INTACT"
	)

	# Spend 10.0 mana with k = 0.35 while at 25% instability:
	# mana_total = 100 - 10 = 90.0
	# delta_current = 10 * ((1 - 0.35) * (1 - 0.25) + 0.35) = 8.375
	# mana_current = 75.0 - 8.375 = 66.625
	body.spend_mana(10.0)
	_assert_approx(body.mana_total, 90.0, "mana_total after spending 10.0")
	_assert_approx(body.mana_current, 66.625, "mana_current after spending 10.0 with strain factor 0.35")
	_assert_approx(
		body.mana_current,
		body.mana_total * (1.0 - body.instability_gauge / 100.0),
		"Zero-gap invariant preserved after spend_mana"
	)
	assert_eq(
		body.outfit_integrity_tier,
		HeroineBody.OutfitIntegrityTier.TIER_3_COMPROMISED,
		"66.6% effective mana ratio should transition to TIER_3_COMPROMISED"
	)


func test_peak_holds_instability_through_collapse_then_resets_on_stand_up() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)

	# Collapse: instability held at 100, so mana_current is 0 and the tier is TIER_0 by the normal formula.
	assert_true(body.is_heroine_collapsed(), "Peak starts the collapse")
	assert_eq(body.recovery_cooldown, gs.balance.peak_recovery_cooldown_ticks, "Collapse lasts peak_recovery_cooldown_ticks")
	_assert_approx(body.instability_gauge, 100.0, "Instability is held at 100 during the collapse")
	_assert_approx(body.mana_current, 0.0, "mana_current is 0 during the collapse")
	_assert_approx(body.mana_total, 80.0, "The reset has not happened yet")
	assert_eq(body.outfit_integrity_tier, HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED, "TIER_0 by the formula")
	body.add_instability(-30.0)
	_assert_approx(body.instability_gauge, 100.0, "Nothing moves instability while collapsed")

	var stood: Array[bool] = [false]
	body.heroine_stood_up.connect(func() -> void: stood[0] = true, CONNECT_ONE_SHOT)
	for _i in range(gs.balance.peak_recovery_cooldown_ticks):
		body.process_combat_tick()

	# Reset when she stands up: mana_total = 80 * 0.75 + 15 = 75, instability 40, mana_current = 45.
	assert_true(stood[0], "heroine_stood_up fires when the collapse ends")
	assert_false(body.is_heroine_collapsed(), "Collapse over")
	_assert_approx(body.mana_total, 75.0, "Peak reset: 80 * 0.75 + 15 = 75")
	_assert_approx(body.instability_gauge, 40.0, "Instability resets to 40 on stand-up")
	_assert_approx(body.mana_current, 45.0, "mana_current = 60% of 75")
	assert_true(body.is_heroine_weakened(), "Weakened after standing up")


func test_hold_close_peak_is_a_normal_peak_with_a_muffled_bloom() -> void:
	var blooms: Array[float] = []
	var muffled: Array[bool] = []
	body.peak_triggered.connect(func(m: bool, r: float) -> void:
		muffled.append(m)
		blooms.append(r)
	)
	body.add_instability(99.0)
	body.is_holding_close = true
	body.process_combat_tick()
	assert_eq(muffled, [true], "Hold Close Peak is reported as muffled")
	_assert_approx(blooms[0], gs.balance.peak_bloom_radius_muffled_tiles, "Muffled bloom radius")
	assert_eq(body.recovery_cooldown, gs.balance.peak_recovery_cooldown_ticks, "Same collapse length as any Peak")
	assert_false(body.is_holding_close, "The Peak ends Hold Close")


func test_aura_scent_radius_and_hold_close_muffled_peak() -> void:
	_assert_approx(body.aura_scent_radius, 3.5, "At 0% instability, aura_scent_radius is 3.5 tiles")

	body.add_instability(50.0)
	# lerpf(3.5, 8.0, 0.5) = 5.75 tiles
	_assert_approx(body.aura_scent_radius, 5.75, "At 50% instability, aura_scent_radius is 5.75 tiles")
	body.is_in_camera_light = true
	body._recalculate_invariant_and_telemetry()
	_assert_approx(body.aura_scent_radius, 5.75, "Aura ring size must be identical inside and outside camera-lit areas")
	body.is_in_camera_light = false
	body._recalculate_invariant_and_telemetry()
	assert_false(
		body.can_ai_self_suppress(),
		"Heroine AI must NOT self-suppress when instability >= 40.0%"
	)

	# Hold Close behind cover drops aura_scent_radius to 0.0 and adds +2.5 instability per combat tick
	body.is_holding_close = true
	body.process_combat_tick()
	_assert_approx(body.aura_scent_radius, 0.0, "[Hold Close] must drop aura_scent_radius to 0.0")
	_assert_approx(body.instability_gauge, 52.5, "[Hold Close] adds +2.5 instability per tick")


func test_molotov_uniform_shield_vs_depleted_friendly_fire() -> void:
	var survived_clothed: bool = body.apply_molotov_to_heroine()
	assert_true(survived_clothed, "Clothed heroine (TIER_4..1) shields Molotov via spend_mana(15.0)")
	_assert_approx(body.mana_total, 85.0, "Molotov shield spends 15.0 mana_total")

	# Now put heroine into TIER_0_DEPLETED (recovery_cooldown > 0)
	body.trigger_peak()
	var game_over_fired: Array[bool] = [false]
	var cb: Callable = func() -> void: game_over_fired[0] = true
	body.combat_friendly_fire_game_over.connect(cb, CONNECT_ONE_SHOT)
	var survived_depleted: bool = body.apply_molotov_to_heroine()
	assert_false(survived_depleted, "Molotov on TIER_0_DEPLETED heroine must trigger Friendly-Fire Game Over")
	assert_true(game_over_fired[0], "combat_friendly_fire_game_over signal must emit")


func test_slg_daily_decay_overnight_sleep_and_rolling_saves() -> void:
	body.add_instability(50.0)
	# Advance 4 morning ticks (07:00->09:00) + 16 daytime ticks (09:00->17:00)
	gs.advance_slg_ticks(20)
	assert_eq(
		gs.current_daily_phase,
		GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS,
		"After 20 ticks (17:00), phase should be PHASE_EVENING_OPERATIONS"
	)
	# 16 daytime ticks decay 16 * 0.5 = 8.0 instability (50.0 -> 42.0)
	_assert_approx(body.instability_gauge, 42.0, "Daytime passive decay should subtract 8.0% across 16 ticks")

	# Test pre-combat save and reload
	gs.inventory.add(Items.MOLOTOV)
	gs.inventory.set_crystal_charge(95.0)
	assert_eq(gs.save_pre_combat(), OK, "save_pre_combat should succeed")

	# Advance remaining 14 ticks (8 evening + 6 night) to roll into Day 2 morning (07:00)
	gs.advance_slg_ticks(14)
	assert_eq(gs.chapter_day_index, 2, "Day index should advance to Day 2")
	_assert_approx(body.mana_total, 100.0, "Overnight sleep restores mana_total to 100.0")
	_assert_approx(body.instability_gauge, 42.0 * 0.15, "Overnight sleep retains 15% of instability")

	# Reload pre-combat save and verify restoration
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "load_save_slot should succeed")
	assert_eq(gs.chapter_day_index, 1, "Loaded save restores Day 1")
	_assert_approx(gs.inventory.crystal_charge, 95.0, "Loaded save restores crystal_charge = 95.0")
	assert_eq(gs.inventory.count(Items.MOLOTOV), 1, "Loaded save restores what he carries")


func test_action_energy_accumulator_cadence() -> void:
	var action_counts: Dictionary = {
		"protagonist_sprint": 0,
		"protagonist_crouch": 0,
		"heroine": 0,
		"enemy_scent": 0,
	}
	var on_ready: Callable = func(actor_id: StringName, _rem: int) -> void:
		var key: String = String(actor_id)
		if action_counts.has(key):
			action_counts[key] = int(action_counts[key]) + 1

	var costs: Dictionary = {
		&"protagonist_sprint": gs.balance.protagonist_sprint_energy_cost, # 50
		&"protagonist_crouch": gs.balance.protagonist_crouch_energy_cost, # 200
		&"heroine": gs.balance.heroine_move_energy_cost, # 80
		&"enemy_scent": PatrolEnemy.DEFAULT_TYPE.scent_drift_energy_cost, # 200
	}
	var meters: Dictionary = {}
	for actor_id in costs.keys():
		meters[actor_id] = ActionEnergy.new()
	for _i in range(4):
		for actor_id in costs.keys():
			(meters[actor_id] as ActionEnergy).run_turn(gs.balance.base_tick_energy_threshold, int(costs[actor_id]), on_ready.bind(actor_id, 0))

	assert_eq(int(action_counts["protagonist_sprint"]), 8, "Sprint (50 cost) executes 8 times in 4 ticks")
	assert_eq(int(action_counts["protagonist_crouch"]), 2, "Crouch (150 cost) executes 2 times in 4 ticks")
	assert_eq(int(action_counts["heroine"]), 5, "Heroine (80 cost) executes 5 times in 4 ticks")
	assert_eq(int(action_counts["enemy_scent"]), 2, "Scent Drift (200 cost) executes 2 times in 4 ticks")


func test_tick_mode_is_observation_only_while_she_is_pinned_and_he_is_unspotted() -> void:
	body.add_instability(55.0) # TIER_2: too compromised to self-unpin
	sim.pins.start_heroine_pin(null)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "Pinned heroine, unspotted protagonist -> OBSERVATION_LOOP")
	_assert_approx(body.get_crystal_flicker_hz(), 0.0, "Crystal locks into flatline hum (0.0 Hz) while she is pinned")

	sim.pins.set_protagonist_restrained(true)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "A held protagonist is spotted: play stays STEP_DRIVEN")

	# Time works the same: the held protagonist's direction key advances a tick without moving him.
	var cell_before: Vector2i = sim.protagonist.cell
	var tick_before: int = sim.tick_count
	assert_false(sim.command_move(Vector2i.LEFT), "A held protagonist does not move")
	assert_eq(sim.protagonist.cell, cell_before, "He stays on his cell")
	assert_eq(sim.tick_count, tick_before + 1, "The direction key still advanced one tick")

	sim.pins.set_protagonist_restrained(false)
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.OBSERVATION_LOOP, "Back to OBSERVATION_LOOP once he is free")
	sim.pins.end_heroine_pin()
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "STEP_DRIVEN once nobody is held")


func test_pin_rescue_window_is_purely_instability_driven() -> void:
	# Pin at TIER_2 (no self-unpin): only pin_instability_per_tick moves her toward Peak.
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_EXPOSED_CONTACT, "TIER_2 pin presents as exposed contact")
	assert_eq(body.get_pin_ticks_to_peak(), 3, "Rescue window = ceil((100 - 55) / 15) = 3 ticks")

	# Auto-play off (pause): real-time frames advance nothing, the grab animation just loops.
	var ticks_before: int = sim.tick_count
	for _frame in range(100):
		tm._process(0.5)
	assert_eq(sim.tick_count, ticks_before, "Paused: no ticks advance in real time")
	_assert_approx(body.instability_gauge, 55.0, "Instability does not rise while paused")

	# Play runs 1 tick per auto_tick_interval_sec.
	tm.toggle_play()
	tm._process(gs.balance.auto_tick_interval_sec + 0.01)
	tm.toggle_play()
	assert_eq(sim.tick_count, ticks_before + 1, "Play runs 1 tick per interval")
	_assert_approx(body.instability_gauge, 70.0, "Each pinned tick adds pin_instability_per_tick")
	assert_true(sim.pins.is_heroine_pinned(), "Still pinned below 100% instability")

	var resolutions: Array = []
	var on_finish: Callable = func(res: int) -> void: resolutions.append(res)
	sim.pin_resolved.connect(on_finish)
	sim.command_wait() # 85
	sim.command_wait() # 100 -> Peak
	sim.pin_resolved.disconnect(on_finish)
	assert_false(sim.pins.is_heroine_pinned(), "Pin ends exactly when instability reaches 100%")
	assert_eq(resolutions, [PinSystem.Resolution.PEAK], "Resolution reported as PEAK")
	_assert_approx(body.instability_gauge, 100.0, "Instability is held at 100 through the collapse")


func test_time_controls_play_fast_hold_space_and_pause() -> void:
	var t0: int = sim.tick_count
	for _i in range(10):
		tm._process(0.5)
	assert_eq(sim.tick_count, t0, "Without auto-play time only moves on actions")

	tm.set_space_held(true)
	tm._process(gs.balance.auto_tick_interval_sec + 0.01)
	tm.set_space_held(false)
	assert_eq(sim.tick_count, t0 + 1, "Holding Space runs 1 tick per auto_tick_interval_sec")

	tm.toggle_fast()
	tm._process(gs.balance.auto_tick_fast_interval_sec * 3.0 + 0.01)
	assert_eq(sim.tick_count, t0 + 4, "Fast runs 1 tick per auto_tick_fast_interval_sec")

	tm.set_paused(true)
	tm._process(5.0)
	assert_eq(sim.tick_count, t0 + 4, "An event cutaway pauses the clock")
	tm.set_paused(false)

	tm.stop_auto_play()
	tm._process(5.0)
	assert_eq(sim.tick_count, t0 + 4, "Moving or using an item stops auto-play")
	assert_eq(tm.auto_play, TickManagerBus.AutoPlay.OFF, "Auto-play is off")


func test_self_unpin_requires_tier_3_or_better() -> void:
	# Healthy (TIER_4): after self_unpin_delay_ticks she spends self_unpin_mana_cost and breaks free.
	sim.pins.start_heroine_pin(null)
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_OVER_CLOTHES, "Healthy pin presents as over-clothes contact")
	var resolutions: Array = []
	var on_finish: Callable = func(res: int) -> void: resolutions.append(res)
	sim.pin_resolved.connect(on_finish)
	var total_before: float = body.mana_total
	sim.command_wait()
	sim.pin_resolved.disconnect(on_finish)
	assert_false(sim.pins.is_heroine_pinned(), "TIER_4 heroine self-unpins after 1 pinned tick")
	assert_eq(resolutions, [PinSystem.Resolution.SELF_UNPIN], "Resolution reported as SELF_UNPIN")
	_assert_approx(body.mana_total, total_before - gs.balance.self_unpin_mana_cost, "Self-unpin spends its mana cost")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Back to STEP_DRIVEN")

	# Compromised past TIER_3 (ratio < 0.50): she cannot break free on her own.
	gs.reset_to_new_game()
	sim.reset_encounter()
	body.add_instability(45.0) # ratio 0.55 -> TIER_3, but +15 on the first pinned tick drops her to TIER_2
	sim.pins.start_heroine_pin(null)
	sim.command_wait()
	assert_true(sim.pins.is_heroine_pinned(), "Once instability drops her below TIER_3 she needs player rescue")
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_EXPOSED_CONTACT, "Grab state follows her outfit tier live")


func test_hard_escalation_only_reachable_when_repinned_during_recovery() -> void:
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	var max_grab: int = 0
	while sim.pins.is_heroine_pinned():
		max_grab = maxi(max_grab, int(body.get_grab_state()))
		sim.command_wait()
	assert_true(
		max_grab < HeroineBody.GrabState.GRAB_HARD_ESCALATION,
		"A first pin always resolves at Peak before reaching hard escalation"
	)
	assert_gt(body.recovery_cooldown, 0, "Peak leaves her in recovery_cooldown")
	sim.pins.start_heroine_pin(null) # Enemy #2 re-pins during recovery_cooldown
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_HARD_ESCALATION, "Re-pin at TIER_0 is hard escalation")
	assert_eq(
		body.get_grab_escalation_level(),
		ContentGateBus.EscalationLevel.L3_HARD_ESCALATION,
		"Hard escalation maps to content level L3"
	)


func test_content_gate_caps_presentation_not_mechanics() -> void:
	var gate := autofree(ContentGateBus.new()) as ContentGateBus
	var storefront: ContentPolicy = load("res://data/content_policy_storefront.tres") as ContentPolicy
	assert_true(storefront != null, "Storefront policy resource loads")
	gate.apply_policy(storefront)
	var NC := ContentGateBus.ConsentContext.NON_CONSENSUAL
	var CC := ContentGateBus.ConsentContext.CONSENSUAL_COUPLE
	assert_false(gate.is_allowed(ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT, NC), "Storefront blocks non-consensual L1+")
	assert_true(gate.is_abstracted(ContentGateBus.EscalationLevel.L3_HARD_ESCALATION, NC), "L3 pin is abstracted")
	assert_eq(gate.resolve_text_key("ENC_PIN_MONSTER", 3, NC), "ENC_PIN_MONSTER_L0", "Falls back to the L0 key")
	assert_true(gate.is_allowed(ContentGateBus.EscalationLevel.L3_HARD_ESCALATION, CC), "Couple content follows its own ceiling")

	var full: ContentPolicy = load("res://data/content_policy_full.tres") as ContentPolicy
	gate.apply_policy(full)
	assert_eq(gate.get_presented_level(3, NC), 3, "Full build presents L3")

	gate.apply_policy(null)
	assert_false(gate.is_allowed(1, CC), "No policy fails closed")


func test_peak_collapse_then_weakened_and_no_calendar_cost() -> void:
	gs.current_slg_tick_in_day = 20
	gs.current_daily_phase = GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS

	# Peak from spending mana to zero: collapse, then weakened.
	body.spend_mana(100.0)
	assert_eq(gs.current_slg_tick_in_day, 20, "A Peak costs no SLG time")
	assert_true(body.is_heroine_collapsed(), "Peak starts the collapse")
	_assert_approx(body.instability_gauge, 100.0, "Instability is held at 100 until she stands up")
	for _i in range(gs.balance.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_false(body.is_heroine_collapsed(), "Collapse ends after peak_recovery_cooldown_ticks")
	assert_true(body.is_heroine_weakened(), "She stands up weakened")
	_assert_approx(body.get_heroine_move_cost_multiplier(), gs.balance.weakened_move_cost_multiplier, "Weakened moves slower")
	_assert_approx(body.get_heroine_damage_multiplier(), gs.balance.weakened_damage_multiplier, "Weakened hits softer")
	for _i in range(gs.balance.peak_weakened_ticks):
		sim.advance_tick()
	assert_false(body.is_heroine_weakened(), "Weakened state wears off")

	# A Peak driven by a pin costs no calendar time either.
	gs.reset_to_new_game()
	sim.reset_encounter()
	gs.current_slg_tick_in_day = 20
	gs.current_daily_phase = GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	while sim.pins.is_heroine_pinned():
		sim.command_wait()
	assert_eq(gs.current_slg_tick_in_day, 20, "A pin Peak costs no SLG time")


func test_pin_during_collapse_holds_then_runs_normal_rules_after_reset() -> void:
	body.mana_total = 100.0
	body.add_instability(100.0) # Peak, collapsed
	sim.pins.start_heroine_pin(null) # Re-pinned during the collapse
	for _i in range(gs.balance.peak_recovery_cooldown_ticks - 1):
		sim.command_wait()
		assert_true(sim.pins.is_heroine_pinned(), "The pin holds through the collapse")
		_assert_approx(body.instability_gauge, 100.0, "The pin cannot push her past 100 while she is collapsed")
	assert_eq(body.peak_count, 1, "No second Peak while collapsed")

	# Stand-up tick: reset (100 * 0.75 + 15 = 90 total, 40 instability), then the pin adds its tick.
	sim.command_wait()
	assert_false(body.is_heroine_collapsed(), "She stood up")
	_assert_approx(body.mana_total, 90.0, "Peak reset applied on stand-up")
	_assert_approx(body.instability_gauge, 40.0 + gs.balance.pin_instability_per_tick, "The pin continues on the same tick")
	assert_true(sim.pins.is_heroine_pinned(), "Below TIER_3 she cannot self-unpin; the pin runs on")
	while sim.pins.is_heroine_pinned():
		sim.command_wait()
	assert_eq(body.peak_count, 2, "The pin climbs to the next Peak under the normal rules")


func test_contaminated_crystal_adds_its_instability_spike() -> void:
	body.absorb_crystal(50.0, true)
	_assert_approx(body.instability_gauge, gs.balance.crystal_contamination_instability_spike, "Spike from BalanceConfig")
	_assert_approx(gs.balance.crystal_contamination_instability_spike, 50.0, "Design value is +50")
	assert_eq(body.status_effect, HeroineBody.StatusEffect.STATUS_AGITATED, "Agitated")


func test_crystal_call_spends_through_spend_mana_and_keeps_ceiling() -> void:
	body.add_instability(20.0)
	var total_before: float = body.mana_total
	var current_before: float = body.mana_current
	body.perform_crystal_call()
	var cost: float = gs.balance.crystal_call_mana_ratio * total_before
	_assert_approx(body.mana_total, total_before - cost, "Call lowers mana_total by its cost")
	assert_true(body.mana_current < current_before, "Call lowers usable mana")
	_assert_approx(body.mana_max, 100.0, "mana_max (the ceiling) is unchanged")
	_assert_approx(body.mana_current, body.mana_total * (1.0 - body.instability_gauge / 100.0), "Zero-gap invariant holds")


func test_crystal_absorb_ends_collapse() -> void:
	body.add_instability(100.0)
	assert_true(body.is_heroine_collapsed(), "Collapsed after Peak")
	body.absorb_crystal(50.0, false)
	assert_false(body.is_heroine_collapsed(), "Clean crystal ends the collapse")
	assert_true(body.instability_gauge < 40.0, "The Peak reset applied, then the charge lowered instability further")
	assert_true(body.is_heroine_weakened(), "She is standing but weakened")
	assert_ne(body.outfit_integrity_tier, HeroineBody.OutfitIntegrityTier.TIER_0_DEPLETED, "No longer TIER_0")


func test_content_gate_portrait_cap() -> void:
	var gate := autofree(ContentGateBus.new()) as ContentGateBus
	gate.apply_policy(load("res://data/content_policy_storefront.tres") as ContentPolicy)
	assert_eq(gate.get_presented_outfit_tier(0), 2, "Storefront portrait never draws below TIER_2")
	assert_eq(gate.get_presented_outfit_tier(4), 4, "Higher tiers draw as-is")
	gate.apply_policy(load("res://data/content_policy_full.tres") as ContentPolicy)
	assert_eq(gate.get_presented_outfit_tier(0), 0, "Full build draws every tier")


func test_inventory_heavy_slots_item_caps_and_crystal_contamination() -> void:
	var inv := Inventory.new(2)
	assert_true(inv.add(Items.RESONANCE_CRYSTAL), "The crystal takes a heavy slot")
	assert_false(inv.add(Items.RESONANCE_CRYSTAL), "He carries one crystal at most")
	assert_true(inv.add(Items.MOLOTOV), "A Molotov takes the second heavy slot")
	assert_false(inv.add(Items.MOLOTOV), "No heavy slot left")
	assert_eq(inv.get_heavy_slots_used(), 2, "Both slots are used")
	assert_eq(inv.get_items(), [Items.RESONANCE_CRYSTAL, Items.MOLOTOV] as Array[Item], "Hotkey order is pick-up order")
	assert_true(inv.remove(Items.MOLOTOV), "Used up")
	assert_false(inv.remove(Items.MOLOTOV), "He has none left to remove")
	assert_true(inv.add(Items.MOLOTOV), "The slot is free again")

	inv.contaminate_crystal()
	assert_false(inv.crystal_is_contaminated, "An empty crystal cannot be spoiled")
	inv.set_crystal_charge(40.0)
	inv.contaminate_crystal()
	assert_true(inv.crystal_is_contaminated, "A charged crystal he carries is spoiled")

	var copy := Inventory.new(1)
	copy.from_save_dictionary(inv.to_save_dictionary(), 1)
	assert_eq(copy.heavy_slots_max, 2, "Slots survive a save")
	assert_eq(copy.count(Items.MOLOTOV), 1, "Items survive a save")
	assert_true(copy.crystal_is_contaminated, "The crystal's state survives a save")


func test_enemy_numbers_come_from_its_type() -> void:
	var type := PatrolEnemy.DEFAULT_TYPE.duplicate() as EnemyType
	type.max_hp = 77.0
	type.alert_chase_energy_cost = 40
	var enemy := PatrolEnemy.new(&"fast", Vector2i(3, 3), Vector2.LEFT, [], type)
	_assert_approx(enemy.hp, 77.0, "HP comes from the type")
	enemy.state = Enemy.State.ALERT
	assert_eq(enemy.get_action_energy_cost(gs.balance), 40, "So does its speed")
	var standard := PatrolEnemy.new(&"standard")
	_assert_approx(standard.hp, PatrolEnemy.DEFAULT_TYPE.max_hp, "Without a type it is the standard patrol")
