extends "res://tests/SimTest.gd"
## `CombatCondition`, what lasts of her for one fight: the collapse after a Peak and its reset, standing up, the
## weakened ticks, `[Hold Close]`, fire on her and the crystal (`docs/design/mana.md`, `combat.md`).

var condition: CombatCondition


func before_each() -> void:
	super()
	use_open_room()
	condition = sim.condition


## One tick of her condition alone, nothing holding her.
func _tick(times: int = 1) -> void:
	for _i in range(times):
		condition.tick(false, false)


func test_a_peak_starts_the_collapse() -> void:
	body.add_instability(100.0)
	assert_true(condition.is_down and condition.is_collapsed(), "Down, collapsed")
	assert_eq(condition.collapse_ticks, balance.collapse.peak_recovery_cooldown_ticks, "For peak_recovery_cooldown_ticks")
	assert_eq(sim.log.of_kind(CombatEvents.Peak).size(), 1, "The Peak is logged")


func test_the_end_of_the_collapse_resets_her_and_she_stands_up() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)
	_tick(balance.collapse.peak_recovery_cooldown_ticks)
	assert_eq(sim.log.of_kind(CombatEvents.CollapseEnded).size(), 1, "The collapse ends")
	assert_eq(sim.log.of_kind(CombatEvents.StoodUp).size(), 1, "And she stands up")
	assert_false(condition.is_down, "Up")
	assert_approx(body.mana_total, 75.0, "The Peak reset applied: 80 * 0.75 + 15")


func test_held_down_she_stays_down_after_the_reset() -> void:
	body.add_instability(100.0)
	for _i in range(balance.collapse.peak_recovery_cooldown_ticks):
		condition.tick(true, true)
	assert_eq(sim.log.of_kind(CombatEvents.CollapseEnded).size(), 1, "The collapse is over")
	assert_approx(body.instability_gauge, balance.mana.peak_instability_reset, "And the reset applied")
	assert_true(condition.is_down, "But she stays down")
	condition.stand_up_if_free(false)
	assert_false(condition.is_down, "Up once nothing holds her down")
	assert_true(condition.is_weakened(), "Weakened from then")


func test_she_stands_up_weakened_and_it_wears_off() -> void:
	body.spend_mana(100.0)
	_tick(balance.collapse.peak_recovery_cooldown_ticks)
	assert_true(condition.is_weakened(), "She stands up weakened")
	assert_approx(condition.move_cost_multiplier(), balance.collapse.weakened_move_cost_multiplier, "Weakened, she moves slower")
	assert_approx(condition.damage_multiplier(), balance.collapse.weakened_damage_multiplier, "And hits softer")
	_tick(balance.collapse.peak_weakened_ticks)
	assert_false(condition.is_weakened(), "It wears off after peak_weakened_ticks")


func test_a_hold_close_peak_is_a_normal_peak_with_a_muffled_bloom() -> void:
	body.add_instability(99.0)
	condition.set_holding_close(true)
	_tick()
	var peak := sim.log.last_of_kind(CombatEvents.Peak) as CombatEvents.Peak
	assert_true(peak != null and peak.is_muffled_hold, "It is reported as muffled")
	assert_approx(peak.bloom_radius_tiles, balance.collapse.peak_bloom_radius_muffled_tiles, "With the muffled bloom radius")
	assert_eq(condition.collapse_ticks, balance.collapse.peak_recovery_cooldown_ticks, "The collapse is as long as any other")
	assert_false(condition.is_holding_close, "The Peak ends Hold Close")


func test_hold_close_hides_her_scent_and_raises_instability() -> void:
	body.add_instability(50.0)
	condition.set_holding_close(true)
	_tick()
	assert_approx(condition.scent_radius(), 0.0, "No scent while he holds her close")
	assert_approx(body.instability_gauge, 50.0 + balance.collapse.hold_close_instability_per_tick, "It costs instability every tick")


func test_her_uniform_shields_her_from_fire_for_mana() -> void:
	assert_true(condition.burn(15.0), "Clothed, she survives")
	assert_approx(body.mana_total, 85.0, "The shield spends the fire's mana cost")


func test_fire_on_her_at_tier_0_is_the_game_over() -> void:
	body.trigger_peak()
	assert_false(condition.burn(15.0), "At TIER_0 nothing shields her")
	assert_true(sim.is_game_over and sim.log.last_of_kind(CombatEvents.GameOver) != null, "The Game Over is reported to the combat")


func test_a_clean_crystal_ends_a_collapse_without_the_reset() -> void:
	body.add_instability(100.0)
	sim.transfer_crystal(50.0, false, 0.0)
	assert_false(condition.is_down, "She is up at once")
	assert_false(condition.is_weakened(), "And not weakened")
	assert_approx(body.mana_current, 50.0, "The charge took the place of the reset")


func test_a_contaminated_crystal_adds_its_spike_after_the_charge() -> void:
	sim.transfer_crystal(50.0, true, 0.0)
	assert_approx(body.instability_gauge, balance.mana.crystal_contamination_instability_spike, "The spike from BalanceConfig")


func test_her_body_reports_only_to_the_newest_combat() -> void:
	var old_log: CombatLog = sim.log
	var next := CombatSim.new(SimGridMap.from_rows(["#####", "#...#", "#...#", "#####"]), body, balance)
	body.trigger_peak()
	assert_eq(old_log.of_kind(CombatEvents.Peak).size(), 0, "The old combat hears nothing")
	assert_eq(next.log.of_kind(CombatEvents.Peak).size(), 1, "The new one does")


func test_a_combat_that_starts_while_she_is_peaked_starts_her_collapsed() -> void:
	body.trigger_peak()
	var next := CombatSim.new(SimGridMap.from_rows(["#####", "#...#", "#...#", "#####"]), body, balance)
	assert_true(next.condition.is_collapsed(), "On her knees from the start")
