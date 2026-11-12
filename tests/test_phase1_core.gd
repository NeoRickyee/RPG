@tool
extends McpTestSuite
## Automated Test Suite for Phase 1 ("The Clockwork Core"):
## Verifies `BalanceConfig`, `GameStateBus` Zero-Gap Mana/Instability math,
## Complex Peak Recovery (`-x% mana_total + y% mana_max`, `40.0%` instability reset),
## SLG 30-min scheduler, 3-Tier Rolling Auto-Save, the action energy accumulator, and the `CombatSim`
## pin and tick-mode rules (driven in real time by `TickManagerBus`).

var gs: GameStateBus
var tm: TickManagerBus
var sim: CombatSim


func suite_name() -> String:
	return "phase1_core"


func setup() -> void:
	gs = track(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()

	sim = _make_sim()
	tm = track(TickManagerBus.new()) as TickManagerBus
	tm.bind_sim(sim)


## A sim on an empty room, protagonist and heroine far apart (no enemies).
func _make_sim() -> CombatSim:
	var s := CombatSim.new(SimGridMap.new(), gs, gs.balance)
	s.place_units(Vector2i(12, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	return s


func _assert_approx(actual: float, expected: float, message: String, eps: float = 0.01) -> void:
	assert_true(absf(actual - expected) <= eps, "%s (expected %.4f, got %.4f)" % [message, expected, actual])


func test_zero_gap_mana_instability_invariant() -> void:
	_assert_approx(gs.mana_total, 100.0, "Initial mana_total should be 100.0")
	_assert_approx(gs.instability_gauge, 0.0, "Initial instability_gauge should be 0.0")
	_assert_approx(gs.mana_current, 100.0, "Initial mana_current should be 100.0")
	assert_eq(
		gs.outfit_integrity_tier,
		GameStateBus.OutfitIntegrityTier.TIER_4_INTACT,
		"Initial outfit tier should be TIER_4_INTACT"
	)

	# Gain +25% instability -> usable mana must strictly equal 100 * (1 - 0.25) = 75.0
	gs.add_instability(25.0)
	_assert_approx(gs.instability_gauge, 25.0, "Instability should be 25.0")
	_assert_approx(gs.mana_current, 75.0, "mana_current must obey zero-gap invariant at 25% instability")
	assert_eq(
		gs.outfit_integrity_tier,
		GameStateBus.OutfitIntegrityTier.TIER_4_INTACT,
		"75% effective mana ratio is still TIER_4_INTACT"
	)

	# Spend 10.0 mana with k = 0.35 while at 25% instability:
	# mana_total = 100 - 10 = 90.0
	# delta_current = 10 * ((1 - 0.35) * (1 - 0.25) + 0.35) = 8.375
	# mana_current = 75.0 - 8.375 = 66.625
	gs.spend_mana(10.0)
	_assert_approx(gs.mana_total, 90.0, "mana_total after spending 10.0")
	_assert_approx(gs.mana_current, 66.625, "mana_current after spending 10.0 with strain factor 0.35")
	_assert_approx(
		gs.mana_current,
		gs.mana_total * (1.0 - gs.instability_gauge / 100.0),
		"Zero-gap invariant preserved after spend_mana"
	)
	assert_eq(
		gs.outfit_integrity_tier,
		GameStateBus.OutfitIntegrityTier.TIER_3_COMPROMISED,
		"66.6% effective mana ratio should transition to TIER_3_COMPROMISED"
	)


func test_complex_peak_recovery_and_40_percent_reset() -> void:
	# Set mana_total to 80.0 and push instability to 100% (Peak)
	gs.mana_total = 80.0
	gs.add_instability(100.0)

	# Complex recovery formula:
	# mana_total = 80.0 * (1 - 0.25) + (0.15 * 100.0) = 60.0 + 15.0 = 75.0
	# instability_gauge resets to 40.0
	# mana_current = 75.0 * (1 - 0.40) = 45.0
	_assert_approx(gs.mana_total, 75.0, "Complex Peak formula: 80 * 0.75 + 15 = 75.0")
	_assert_approx(gs.instability_gauge, 40.0, "Post-Peak instability must reset to 40.0%")
	_assert_approx(gs.mana_current, 45.0, "Post-Peak mana_current must be 60% of 75.0 = 45.0")
	assert_eq(gs.recovery_cooldown, 6, "Combat Peak should set recovery_cooldown = 6 ticks")
	assert_eq(
		gs.outfit_integrity_tier,
		GameStateBus.OutfitIntegrityTier.TIER_0_DEPLETED,
		"During recovery_cooldown, outfit tier must remain TIER_0_DEPLETED"
	)


func test_aura_scent_radius_and_hold_close_muffled_peak() -> void:
	_assert_approx(gs.aura_scent_radius, 3.5, "At 0% instability, aura_scent_radius is 3.5 tiles")

	gs.add_instability(50.0)
	# lerpf(3.5, 8.0, 0.5) = 5.75 tiles
	_assert_approx(gs.aura_scent_radius, 5.75, "At 50% instability, aura_scent_radius is 5.75 tiles")
	gs.is_in_camera_light = true
	gs._recalculate_invariant_and_telemetry()
	_assert_approx(gs.aura_scent_radius, 5.75, "Aura ring size must be identical inside and outside camera-lit areas")
	gs.is_in_camera_light = false
	gs._recalculate_invariant_and_telemetry()
	assert_false(
		gs.can_ai_self_suppress(),
		"Heroine AI must NOT self-suppress when instability >= 40.0%"
	)

	# Hold Close behind cover drops aura_scent_radius to 0.0 and adds +2.5 instability per combat tick
	gs.is_holding_close = true
	gs.process_combat_tick()
	_assert_approx(gs.aura_scent_radius, 0.0, "[Hold Close] must drop aura_scent_radius to 0.0")
	_assert_approx(gs.instability_gauge, 52.5, "[Hold Close] adds +2.5 instability per tick")


func test_molotov_uniform_shield_vs_depleted_friendly_fire() -> void:
	var survived_clothed: bool = gs.apply_molotov_to_heroine()
	assert_true(survived_clothed, "Clothed heroine (TIER_4..1) shields Molotov via spend_mana(15.0)")
	_assert_approx(gs.mana_total, 85.0, "Molotov shield spends 15.0 mana_total")

	# Now put heroine into TIER_0_DEPLETED (recovery_cooldown > 0)
	gs.trigger_peak(false, false)
	var game_over_fired: Array[bool] = [false]
	var cb: Callable = func() -> void: game_over_fired[0] = true
	gs.combat_friendly_fire_game_over.connect(cb, CONNECT_ONE_SHOT)
	var survived_depleted: bool = gs.apply_molotov_to_heroine()
	assert_false(survived_depleted, "Molotov on TIER_0_DEPLETED heroine must trigger Friendly-Fire Game Over")
	assert_true(game_over_fired[0], "combat_friendly_fire_game_over signal must emit")


func test_slg_daily_decay_overnight_sleep_and_rolling_saves() -> void:
	gs.add_instability(50.0)
	# Advance 4 morning ticks (07:00->09:00) + 16 daytime ticks (09:00->17:00)
	gs.advance_slg_ticks(20)
	assert_eq(
		gs.current_daily_phase,
		GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS,
		"After 20 ticks (17:00), phase should be PHASE_EVENING_OPERATIONS"
	)
	# 16 daytime ticks decay 16 * 0.5 = 8.0 instability (50.0 -> 42.0)
	_assert_approx(gs.instability_gauge, 42.0, "Daytime passive decay should subtract 8.0% across 16 ticks")

	# Test pre-combat save and reload
	gs.crystal_charge = 95.0
	assert_eq(gs.save_pre_combat(), OK, "save_pre_combat should succeed")

	# Advance remaining 14 ticks (8 evening + 6 night) to roll into Day 2 morning (07:00)
	gs.advance_slg_ticks(14)
	assert_eq(gs.chapter_day_index, 2, "Day index should advance to Day 2")
	_assert_approx(gs.mana_total, 100.0, "Overnight sleep restores mana_total to 100.0")
	_assert_approx(gs.instability_gauge, 42.0 * 0.15, "Overnight sleep retains 15% of instability")

	# Reload pre-combat save and verify restoration
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "load_save_slot should succeed")
	assert_eq(gs.chapter_day_index, 1, "Loaded save restores Day 1")
	_assert_approx(gs.crystal_charge, 95.0, "Loaded save restores crystal_charge = 95.0")


func test_tick_manager_energy_accumulator_and_double_pin_fail_forward() -> void:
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
		&"enemy_scent": gs.balance.enemy_scent_drift_energy_cost, # 200
	}
	var meters: Dictionary = {}
	for actor_id in costs.keys():
		var meter := ActionEnergy.new()
		meter.cost = int(costs[actor_id])
		meters[actor_id] = meter
	for _i in range(4):
		for actor_id in costs.keys():
			(meters[actor_id] as ActionEnergy).run_turn(gs.balance.base_tick_energy_threshold, on_ready.bind(actor_id, 0))

	assert_eq(int(action_counts["protagonist_sprint"]), 8, "Sprint (50 cost) executes 8 times in 4 ticks")
	assert_eq(int(action_counts["protagonist_crouch"]), 2, "Crouch (150 cost) executes 2 times in 4 ticks")
	assert_eq(int(action_counts["heroine"]), 5, "Heroine (80 cost) executes 5 times in 4 ticks")
	assert_eq(int(action_counts["enemy_scent"]), 2, "Scent Drift (200 cost) executes 2 times in 4 ticks")

	# Test Double-Pin Fail-Forward (Protagonist Restrained + Heroine Pinned)
	sim.pins.set_protagonist_restrained(true)
	assert_eq(
		sim.get_tick_mode(),
		CombatSim.TickMode.RESCUE_AUTO_TICK,
		"Restrained protagonist switches TickManager to RESCUE_AUTO_TICK"
	)

	gs.add_instability(55.0) # TIER_2: too compromised to self-unpin
	sim.pins.start_heroine_pin(null)
	assert_eq(
		sim.get_tick_mode(),
		CombatSim.TickMode.OBSERVATION_LOOP,
		"Pinning heroine switches TickManager to OBSERVATION_LOOP"
	)
	_assert_approx(gs.get_crystal_flicker_hz(), 0.0, "Crystal locks into flatline hum (0.0 Hz) while harassed")

	# Pin instability: 55 -> 70 -> 85 -> 100 (Peak!)
	tm.advance_observation_tick()
	tm.advance_observation_tick()
	assert_true(sim.pins.is_heroine_pinned(), "Still pinned at 85% instability")
	tm.advance_observation_tick()

	# Peak Fail-Forward and transitions back to RESCUE_AUTO_TICK because protagonist is still restrained
	assert_false(sim.pins.is_heroine_pinned(), "Heroine is freed via Peak enemy incapacitation")
	assert_eq(
		sim.get_tick_mode(),
		CombatSim.TickMode.RESCUE_AUTO_TICK,
		"After heroine Peaks in a Double-Pin, mode automatically switches to RESCUE_AUTO_TICK to rescue protagonist"
	)

	# Heroine reaches protagonist cell -> returns to STEP_DRIVEN
	sim.pins.set_protagonist_restrained(false)
	assert_eq(
		sim.get_tick_mode(),
		CombatSim.TickMode.STEP_DRIVEN,
		"Once protagonist is freed, mode returns to STEP_DRIVEN"
	)


func test_pin_rescue_window_is_purely_instability_driven() -> void:
	# Pin at TIER_2 (no self-unpin): only pin_instability_per_tick moves her toward Peak.
	gs.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	assert_eq(gs.get_grab_state(), GameStateBus.GrabState.GRAB_EXPOSED_CONTACT, "TIER_2 pin presents as exposed contact")
	assert_eq(gs.get_pin_ticks_to_peak(), 3, "Rescue window = ceil((100 - 55) / 15) = 3 ticks")

	# Hold / Loop freezes time: real-time frames advance nothing.
	tm.toggle_observation_hold_loop()
	var ticks_before: int = sim.tick_count
	for _frame in range(100):
		tm._process(0.5)
	assert_eq(sim.tick_count, ticks_before, "[Hold / Loop] pauses OBSERVATION_LOOP ticks")
	_assert_approx(gs.instability_gauge, 55.0, "Instability does not rise while held")

	# Auto-Advance resumes real-time ticking at observation_tick_interval_sec.
	tm.toggle_observation_hold_loop()
	tm._process(gs.balance.observation_tick_interval_sec + 0.01)
	assert_eq(sim.tick_count, ticks_before + 1, "Auto-advance runs 1 tick per interval")
	_assert_approx(gs.instability_gauge, 70.0, "Each pinned tick adds pin_instability_per_tick")
	assert_true(sim.pins.is_heroine_pinned(), "Still pinned below 100% instability")

	var resolutions: Array = []
	var on_finish: Callable = func(res: int) -> void: resolutions.append(res)
	sim.pin_resolved.connect(on_finish)
	tm.advance_observation_tick() # 85
	tm.advance_observation_tick() # 100 -> Peak
	sim.pin_resolved.disconnect(on_finish)
	assert_false(sim.pins.is_heroine_pinned(), "Pin ends exactly when instability reaches 100%")
	assert_eq(resolutions, [PinSystem.Resolution.PEAK], "Resolution reported as PEAK")
	_assert_approx(gs.instability_gauge, 40.0, "Peak resets instability to 40%")


func test_self_unpin_requires_tier_3_or_better() -> void:
	# Healthy (TIER_4): after self_unpin_delay_ticks she spends self_unpin_mana_cost and breaks free.
	sim.pins.start_heroine_pin(null)
	assert_eq(gs.get_grab_state(), GameStateBus.GrabState.GRAB_OVER_CLOTHES, "Healthy pin presents as over-clothes contact")
	var resolutions: Array = []
	var on_finish: Callable = func(res: int) -> void: resolutions.append(res)
	sim.pin_resolved.connect(on_finish)
	var total_before: float = gs.mana_total
	tm.advance_observation_tick()
	sim.pin_resolved.disconnect(on_finish)
	assert_false(sim.pins.is_heroine_pinned(), "TIER_4 heroine self-unpins after 1 pinned tick")
	assert_eq(resolutions, [PinSystem.Resolution.SELF_UNPIN], "Resolution reported as SELF_UNPIN")
	_assert_approx(gs.mana_total, total_before - gs.balance.self_unpin_mana_cost, "Self-unpin spends its mana cost")
	assert_eq(sim.get_tick_mode(), CombatSim.TickMode.STEP_DRIVEN, "Back to STEP_DRIVEN")

	# Compromised past TIER_3 (ratio < 0.50): she cannot break free on her own.
	gs.reset_to_new_game()
	sim.reset_encounter()
	gs.add_instability(45.0) # ratio 0.55 -> TIER_3, but +15 on the first pinned tick drops her to TIER_2
	sim.pins.start_heroine_pin(null)
	tm.advance_observation_tick()
	assert_true(sim.pins.is_heroine_pinned(), "Once instability drops her below TIER_3 she needs player rescue")
	assert_eq(gs.get_grab_state(), GameStateBus.GrabState.GRAB_EXPOSED_CONTACT, "Grab state follows her outfit tier live")


func test_hard_escalation_only_reachable_when_repinned_during_recovery() -> void:
	gs.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	var max_grab: int = 0
	while sim.pins.is_heroine_pinned():
		max_grab = maxi(max_grab, int(gs.get_grab_state()))
		tm.advance_observation_tick()
	assert_true(
		max_grab < GameStateBus.GrabState.GRAB_HARD_ESCALATION,
		"A first pin always resolves at Peak before reaching hard escalation"
	)
	assert_gt(gs.recovery_cooldown, 0, "Peak leaves her in recovery_cooldown")
	sim.pins.start_heroine_pin(null) # Enemy #2 re-pins during recovery_cooldown
	assert_eq(gs.get_grab_state(), GameStateBus.GrabState.GRAB_HARD_ESCALATION, "Re-pin at TIER_0 is hard escalation")
	assert_eq(
		gs.get_grab_escalation_level(),
		ContentGateBus.EscalationLevel.L3_HARD_ESCALATION,
		"Hard escalation maps to content level L3"
	)


func test_content_gate_caps_presentation_not_mechanics() -> void:
	var gate := track(ContentGateBus.new()) as ContentGateBus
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


func test_peak_collapse_then_weakened_and_slg_cost_only_with_attacker() -> void:
	gs.current_slg_tick_in_day = 20
	gs.current_daily_phase = GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS

	# Attacker-less Peak (mana spent to zero): collapse + weakened, but no SLG tick.
	gs.spend_mana(100.0)
	assert_eq(gs.current_slg_tick_in_day, 20, "Attacker-less Peak costs no SLG tick")
	assert_true(gs.is_heroine_collapsed(), "Peak starts the collapse")
	_assert_approx(gs.instability_gauge, 40.0, "Instability resets at the moment of Peak")
	for _i in range(gs.balance.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_false(gs.is_heroine_collapsed(), "Collapse ends after peak_recovery_cooldown_ticks")
	assert_true(gs.is_heroine_weakened(), "She stands up weakened")
	_assert_approx(gs.get_heroine_move_cost_multiplier(), gs.balance.weakened_move_cost_multiplier, "Weakened moves slower")
	_assert_approx(gs.get_heroine_damage_multiplier(), gs.balance.weakened_damage_multiplier, "Weakened hits softer")
	for _i in range(gs.balance.peak_weakened_ticks):
		sim.advance_tick()
	assert_false(gs.is_heroine_weakened(), "Weakened state wears off")

	# Peak driven by an attacker (pin) costs the SLG tick.
	gs.reset_to_new_game()
	sim.reset_encounter()
	gs.current_slg_tick_in_day = 20
	gs.current_daily_phase = GameStateBus.DailyPhase.PHASE_EVENING_OPERATIONS
	gs.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	while sim.pins.is_heroine_pinned():
		tm.advance_observation_tick()
	assert_eq(gs.current_slg_tick_in_day, 20 + gs.balance.peak_slg_tick_cost, "Pin Peak costs peak_slg_tick_cost")


func test_crystal_call_spends_through_spend_mana_and_keeps_ceiling() -> void:
	gs.add_instability(20.0)
	var total_before: float = gs.mana_total
	var current_before: float = gs.mana_current
	gs.perform_crystal_call()
	var cost: float = gs.balance.crystal_call_mana_ratio * total_before
	_assert_approx(gs.mana_total, total_before - cost, "Call lowers mana_total by its cost")
	assert_true(gs.mana_current < current_before, "Call lowers usable mana")
	_assert_approx(gs.mana_max, 100.0, "mana_max (the ceiling) is unchanged")
	_assert_approx(gs.mana_current, gs.mana_total * (1.0 - gs.instability_gauge / 100.0), "Zero-gap invariant holds")


func test_crystal_absorb_ends_collapse() -> void:
	gs.add_instability(100.0)
	assert_true(gs.is_heroine_collapsed(), "Collapsed after Peak")
	gs.crystal_charge = 50.0
	assert_true(gs.try_absorb_crystal(0.0), "Crystal absorbed")
	assert_false(gs.is_heroine_collapsed(), "Clean crystal ends the collapse")
	assert_true(gs.is_heroine_weakened(), "She is standing but weakened")
	assert_ne(gs.outfit_integrity_tier, GameStateBus.OutfitIntegrityTier.TIER_0_DEPLETED, "No longer TIER_0")


func test_content_gate_portrait_cap() -> void:
	var gate := track(ContentGateBus.new()) as ContentGateBus
	gate.apply_policy(load("res://data/content_policy_storefront.tres") as ContentPolicy)
	assert_eq(gate.get_presented_outfit_tier(0), 2, "Storefront portrait never draws below TIER_2")
	assert_eq(gate.get_presented_outfit_tier(4), 4, "Higher tiers draw as-is")
	gate.apply_policy(load("res://data/content_policy_full.tres") as ContentPolicy)
	assert_eq(gate.get_presented_outfit_tier(0), 0, "Full build draws every tier")
