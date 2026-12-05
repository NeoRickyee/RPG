extends GutTest
## `HeroineBody`, what lasts of her from day to day: mana and instability, outfit tiers, her scent, the Peak and its
## reset, and a crystal's charge (`docs/design/mana.md`). No combat is needed.

const Tier := HeroineBody.OutfitIntegrityTier

var balance: BalanceConfig
var body: HeroineBody


func before_each() -> void:
	balance = BalanceConfig.new()
	body = HeroineBody.new(balance)


func test_she_starts_the_day_full_and_intact() -> void:
	assert_almost_eq(body.mana_total, 100.0, 0.01, "mana_total")
	assert_almost_eq(body.instability_gauge, 0.0, 0.01, "instability_gauge")
	assert_almost_eq(body.mana_current, 100.0, 0.01, "mana_current")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_4_INTACT, "Outfit tier")


func test_instability_locks_away_that_share_of_her_mana() -> void:
	body.add_instability(25.0)
	assert_almost_eq(body.instability_gauge, 25.0, 0.01, "Instability")
	assert_almost_eq(body.mana_current, 75.0, 0.01, "mana_current = mana_total * (1 - 25 / 100)")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_4_INTACT, "A ratio of 0.75 is still TIER_4")


func test_spending_while_unstable_costs_more_usable_mana() -> void:
	body.add_instability(25.0)
	# delta_current = 10 * ((1 - 0.35) * (1 - 0.25) + 0.35) = 8.375
	body.spend_mana(10.0)
	assert_almost_eq(body.mana_total, 90.0, 0.01, "mana_total drops by what was spent")
	assert_almost_eq(body.mana_current, 66.625, 0.01, "mana_current drops by the strained amount")
	assert_almost_eq(body.mana_current, body.mana_total * (1.0 - body.instability_gauge / 100.0), 0.01, "The invariant holds after a spend")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_3_COMPROMISED, "A ratio of 0.67 is TIER_3")


func test_a_spend_or_instability_says_whether_it_peaked_her() -> void:
	assert_false(body.spend_mana(10.0), "A small spend")
	assert_false(body.add_instability(10.0), "A little instability")
	assert_true(body.add_instability(100.0), "Up to 100: a Peak")
	var fresh := HeroineBody.new(balance)
	assert_true(fresh.spend_mana(100.0), "Spending to zero is a Peak")


func test_a_peak_holds_instability_at_100_until_the_reset() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)
	assert_true(body.is_peaked, "Peaked")
	assert_almost_eq(body.instability_gauge, 100.0, 0.01, "Instability is held at 100")
	assert_almost_eq(body.mana_current, 0.0, 0.01, "So mana_current is 0")
	assert_eq(body.outfit_integrity_tier, Tier.TIER_0_DEPLETED, "TIER_0 by the normal formula")
	body.add_instability(-30.0)
	assert_almost_eq(body.instability_gauge, 100.0, 0.01, "Nothing moves instability until the reset")
	body.spend_mana(10.0)
	assert_almost_eq(body.mana_total, 70.0, 0.01, "A spend only lowers mana_total")


func test_the_peak_reset() -> void:
	body.mana_total = 80.0
	body.add_instability(100.0)
	body.reset_after_peak()
	assert_false(body.is_peaked, "Over")
	assert_almost_eq(body.mana_total, 75.0, 0.01, "mana_total = 80 * 0.75 + 15")
	assert_almost_eq(body.instability_gauge, 40.0, 0.01, "Instability resets to 40")
	assert_almost_eq(body.mana_current, 45.0, 0.01, "mana_current = 60% of 75")


func test_a_peak_is_announced_with_its_cause() -> void:
	var heard: Array[bool] = []
	body.peaked.connect(func(is_muffled_hold: bool) -> void: heard.append(is_muffled_hold))
	body.add_instability(100.0, true)
	assert_eq(heard, [true] as Array[bool], "Once, as a [Hold Close] Peak")


func test_her_scent_radius_grows_with_instability() -> void:
	assert_almost_eq(body.aura_scent_radius, balance.mana.aura_scent_radius_min, 0.01, "The minimum at 0 instability")
	body.add_instability(50.0)
	assert_almost_eq(body.aura_scent_radius, 5.75, 0.01, "Halfway between 3.5 and 8 at 50")


func test_a_charge_takes_the_place_of_the_peak_reset() -> void:
	body.add_instability(100.0)
	body.take_charge(50.0)
	assert_false(body.is_peaked, "No longer held at 100")
	assert_almost_eq(body.mana_current, 50.0, 0.01, "The charge flows into usable mana")
	assert_ne(body.outfit_integrity_tier, Tier.TIER_0_DEPLETED, "No longer TIER_0")


func test_she_knows_whether_a_spend_would_peak_her() -> void:
	assert_false(body.would_peak(10.0), "Full of mana")
	body.spend_mana(95.0)
	assert_true(body.would_peak(10.0), "More than she has left")


func test_a_save_keeps_what_lasts() -> void:
	body.add_instability(100.0)
	var loaded := HeroineBody.new(balance)
	loaded.from_save_dictionary(body.to_save_dictionary())
	assert_true(loaded.is_peaked, "Still peaked")
	assert_almost_eq(loaded.instability_gauge, 100.0, 0.01, "At 100")
