@tool
extends McpTestSuite
## Automated Test Suite for Phase 1 ("The Clockwork Core"):
## Verifies `BalanceConfig`, `GameStateBus` Zero-Gap Mana/Instability math,
## Complex Peak Recovery (`-x% mana_total + y% mana_max`, `40.0%` instability reset),
## SLG 30-min scheduler, 3-Tier Rolling Auto-Save, and `TickManagerBus` Action Energy & Fail-Forward modes.

var gs: GameStateBus
var tm: TickManagerBus


func suite_name() -> String:
	return "phase1_core"


func setup() -> void:
	gs = track(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()

	tm = track(TickManagerBus.new()) as TickManagerBus
	tm.set_game_state_override(gs)
	tm.reset_tick_manager()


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

	tm.entity_action_ready.connect(on_ready)
	tm.register_actor(&"protagonist_sprint", gs.balance.protagonist_sprint_energy_cost) # 50
	tm.register_actor(&"protagonist_crouch", gs.balance.protagonist_crouch_energy_cost) # 150
	tm.register_actor(&"heroine", gs.balance.heroine_move_energy_cost) # 80
	tm.register_actor(&"enemy_scent", gs.balance.enemy_scent_drift_energy_cost) # 200

	for _i in range(4):
		tm.advance_combat_tick()

	tm.entity_action_ready.disconnect(on_ready)

	assert_eq(int(action_counts["protagonist_sprint"]), 8, "Sprint (50 cost) executes 8 times in 4 ticks")
	assert_eq(int(action_counts["protagonist_crouch"]), 2, "Crouch (150 cost) executes 2 times in 4 ticks")
	assert_eq(int(action_counts["heroine"]), 5, "Heroine (80 cost) executes 5 times in 4 ticks")
	assert_eq(int(action_counts["enemy_scent"]), 2, "Scent Drift (200 cost) executes 2 times in 4 ticks")

	# Test Double-Pin Fail-Forward (Protagonist Restrained + Heroine Pinned)
	tm.set_protagonist_restrained(true)
	assert_eq(
		tm.current_mode,
		TickManagerBus.TickMode.RESCUE_AUTO_TICK,
		"Restrained protagonist switches TickManager to RESCUE_AUTO_TICK"
	)

	tm.start_observation_loop(3)
	assert_eq(
		tm.current_mode,
		TickManagerBus.TickMode.OBSERVATION_LOOP,
		"Pinning heroine switches TickManager to OBSERVATION_LOOP"
	)
	_assert_approx(gs.get_crystal_flicker_hz(), 0.0, "Crystal locks into flatline hum (0.0 Hz) while harassed")

	# Advance Stage 1 -> Stage 2 -> Stage 3 (Peak!)
	tm.advance_observation_stage()
	assert_eq(tm.observation_stage, 2, "Observation advances to Stage 2")
	tm.advance_observation_stage()

	# Stage 3 triggers Peak Fail-Forward and transitions back to RESCUE_AUTO_TICK because protagonist is still restrained
	assert_false(tm.is_heroine_pinned, "Heroine is freed via Peak enemy incapacitation")
	assert_eq(
		tm.current_mode,
		TickManagerBus.TickMode.RESCUE_AUTO_TICK,
		"After heroine Peaks in a Double-Pin, mode automatically switches to RESCUE_AUTO_TICK to rescue protagonist"
	)

	# Heroine reaches protagonist cell -> returns to STEP_DRIVEN
	tm.set_protagonist_restrained(false)
	assert_eq(
		tm.current_mode,
		TickManagerBus.TickMode.STEP_DRIVEN,
		"Once protagonist is freed, mode returns to STEP_DRIVEN"
	)
