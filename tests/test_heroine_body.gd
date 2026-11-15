extends "res://tests/SimTest.gd"
## `HeroineBody`: mana and instability, outfit tiers, Peak, collapse and the weakened ticks, her scent, fire and
## the crystal (`docs/design/mana.md`).

const Tier := HeroineBody.OutfitIntegrityTier


func before_each() -> void:
	super()
	use_open_room()


func _collapse_and_stand_up() -> void:
	for _i in range(gs.balance.peak_recovery_cooldown_ticks):
		body.process_combat_tick()


func test_she_starts_the_day_full_and_intact() -> void:
	assert_approx(body.mana_total, 100.0, "mana_total")
	assert_approx(body.instability_gauge, 0.0, "instability_gauge")
	assert_approx(body.mana_current, 100.0, "mana_current")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_4_INTACT, "Outfit tier")


func test_instability_locks_away_that_share_of_her_mana() -> void:
	body.add_instability(25.0)
	assert_approx(body.instability_gauge, 25.0, "Instability")
	assert_approx(body.mana_current, 75.0, "mana_current = mana_total * (1 - 25 / 100)")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_4_INTACT, "A ratio of 0.75 is still TIER_4")


func test_spending_while_unstable_costs_more_usable_mana() -> void:
	body.add_instability(25.0)
	# delta_current = 10 * ((1 - 0.35) * (1 - 0.25) + 0.35) = 8.375
	body.spend_mana(10.0)
	assert_approx(body.mana_total, 90.0, "mana_total drops by what was spent")
	assert_approx(body.mana_current, 66.625, "mana_current drops by the strained amount")
	assert_approx(body.mana_current, body.mana_total * (1.0 - body.instability_gauge / 100.0), "The invariant holds after a spend")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_3_COMPROMISED, "A ratio of 0.67 is TIER_3")


func test_a_peak_holds_instability_at_100_through_the_collapse() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)
	assert_true(body.is_heroine_collapsed(), "A Peak starts the collapse")
	assert_eq(body.recovery_cooldown, gs.balance.peak_recovery_cooldown_ticks, "It lasts peak_recovery_cooldown_ticks")
	assert_approx(body.instability_gauge, 100.0, "Instability is held at 100")
	assert_approx(body.mana_current, 0.0, "So mana_current is 0")
	assert_approx(body.mana_total, 80.0, "The reset has not happened yet")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_0_DEPLETED, "TIER_0 by the normal formula")
	body.add_instability(-30.0)
	assert_approx(body.instability_gauge, 100.0, "Nothing moves instability while she is collapsed")


func test_standing_up_applies_the_peak_reset() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)
	_collapse_and_stand_up()
	assert_eq(sim.log.of_kind(CombatEvents.StoodUp).size(), 1, "She reports standing up")
	assert_false(body.is_heroine_collapsed(), "The collapse is over")
	assert_approx(body.mana_total, 75.0, "mana_total = 80 * 0.75 + 15")
	assert_approx(body.instability_gauge, 40.0, "Instability resets to 40")
	assert_approx(body.mana_current, 45.0, "mana_current = 60% of 75")


func test_she_stands_up_weakened_and_it_wears_off() -> void:
	body.spend_mana(100.0)
	assert_true(body.is_heroine_collapsed(), "Spending to zero is a Peak")
	_collapse_and_stand_up()
	assert_true(body.is_heroine_weakened(), "She stands up weakened")
	assert_approx(body.get_heroine_move_cost_multiplier(), gs.balance.weakened_move_cost_multiplier, "Weakened, she moves slower")
	assert_approx(body.get_heroine_damage_multiplier(), gs.balance.weakened_damage_multiplier, "And hits softer")
	for _i in range(gs.balance.peak_weakened_ticks):
		body.process_combat_tick()
	assert_false(body.is_heroine_weakened(), "It wears off after peak_weakened_ticks")


func test_a_hold_close_peak_is_a_normal_peak_with_a_muffled_bloom() -> void:
	body.add_instability(99.0)
	body.is_holding_close = true
	body.process_combat_tick()
	var peak := sim.log.last_of_kind(CombatEvents.Peak) as CombatEvents.Peak
	assert_true(peak != null and peak.is_muffled_hold, "It is reported as muffled")
	assert_approx(peak.bloom_radius_tiles, gs.balance.peak_bloom_radius_muffled_tiles, "With the muffled bloom radius")
	assert_eq(body.recovery_cooldown, gs.balance.peak_recovery_cooldown_ticks, "The collapse is as long as any other")
	assert_false(body.is_holding_close, "The Peak ends Hold Close")


func test_her_scent_radius_grows_with_instability() -> void:
	assert_approx(body.aura_scent_radius, gs.balance.aura_scent_radius_min, "The minimum at 0 instability")
	body.add_instability(50.0)
	assert_approx(body.aura_scent_radius, 5.75, "Halfway between 3.5 and 8 at 50")


func test_hold_close_hides_her_scent_and_raises_instability() -> void:
	body.add_instability(50.0)
	body.is_holding_close = true
	body.process_combat_tick()
	assert_approx(body.aura_scent_radius, 0.0, "No scent while he holds her close")
	assert_approx(body.instability_gauge, 50.0 + gs.balance.hold_close_instability_per_tick, "It costs instability every tick")


func test_her_ai_self_suppresses_only_below_the_safe_threshold() -> void:
	assert_true(body.can_ai_self_suppress(), "Calm: she may")
	body.add_instability(gs.balance.self_suppress_safe_threshold)
	assert_false(body.can_ai_self_suppress(), "At the threshold: she may not")


func test_the_rescue_window_is_her_instability_alone() -> void:
	body.add_instability(55.0)
	sim.pins.start_heroine_pin(null)
	assert_eq(body.get_pin_ticks_to_peak(), 3, "ceil((100 - 55) / 15) ticks until the Peak")


func test_the_grab_state_follows_her_outfit_tier() -> void:
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_NONE, "Nobody holds her")
	sim.pins.start_heroine_pin(null)
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_OVER_CLOTHES, "Pinned at TIER_4")
	body.add_instability(55.0)
	assert_eq(body.get_grab_state(), HeroineBody.GrabState.GRAB_EXPOSED_CONTACT, "The same pin at TIER_2")


func test_her_uniform_shields_her_from_fire_for_mana() -> void:
	assert_true(body.apply_molotov_to_heroine(), "Clothed, she survives")
	assert_approx(body.mana_total, 100.0 - gs.balance.molotov_heroine_shield_mana_cost, "The shield spends its mana cost")


func test_fire_on_her_at_tier_0_is_the_game_over() -> void:
	body.trigger_peak()
	assert_false(body.apply_molotov_to_heroine(), "At TIER_0 nothing shields her")
	assert_true(sim.is_game_over and sim.log.last_of_kind(CombatEvents.GameOver) != null, "The Game Over is reported to the combat")


func test_a_contaminated_crystal_adds_its_instability_spike() -> void:
	body.absorb_crystal(50.0, true)
	assert_approx(body.instability_gauge, gs.balance.crystal_contamination_instability_spike, "The spike from BalanceConfig")
	assert_eq(body.status_effect, HeroineBody.StatusEffect.STATUS_AGITATED, "She is agitated")


func test_a_clean_crystal_ends_a_collapse() -> void:
	body.add_instability(100.0)
	body.absorb_crystal(50.0, false)
	assert_false(body.is_heroine_collapsed(), "She is up")
	assert_true(body.instability_gauge < gs.balance.peak_instability_reset, "The Peak reset applied, then the charge lowered instability further")
	assert_true(body.is_heroine_weakened(), "Standing, but weakened")
	assert_ne(body.outfit_integrity_tier, Tier.TIER_0_DEPLETED, "No longer TIER_0")


func test_a_crystal_call_spends_through_spend_mana() -> void:
	body.add_instability(20.0)
	var total_before: float = body.mana_total
	var current_before: float = body.mana_current
	body.perform_crystal_call()
	assert_approx(body.mana_total, total_before * (1.0 - gs.balance.crystal_call_mana_ratio), "mana_total drops by the call's cost")
	assert_true(body.mana_current < current_before, "Usable mana drops too")
	assert_approx(body.mana_max, 100.0, "The ceiling does not move")
	assert_approx(body.mana_current, body.mana_total * (1.0 - body.instability_gauge / 100.0), "The invariant holds")


func test_her_body_reports_only_to_the_current_combat() -> void:
	var old_log: CombatLog = sim.log
	var next := CombatSim.new(SimGridMap.from_rows(["#####", "#...#", "#...#", "#####"]), body, gs.balance)
	next.place_units(Vector2i(1, 1), Vector2.RIGHT, Vector2i(2, 1), Vector2.RIGHT)
	sim.pins.start_heroine_pin(null)
	assert_false(body.is_heroine_pinned(), "A pin in the old combat no longer holds her")
	body.trigger_peak()
	assert_eq(old_log.of_kind(CombatEvents.Peak).size(), 0, "The old combat hears nothing")
	assert_eq(next.log.of_kind(CombatEvents.Peak).size(), 1, "The new one does")
	next.pins.start_heroine_pin(null)
	assert_true(body.is_heroine_pinned(), "She reads the new combat's pins")
	next = null
	assert_false(body.is_heroine_pinned(), "When the combat is dropped she is in none")
