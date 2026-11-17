extends GutTest
## The `ContentGate` policies: what each build presents (`docs/tech/content-gating.md`).

const NON_CONSENSUAL := ContentGateBus.ConsentContext.NON_CONSENSUAL
const COUPLE := ContentGateBus.ConsentContext.CONSENSUAL_COUPLE
const L1 := ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT
const L3 := ContentGateBus.EscalationLevel.L3_HARD_ESCALATION


func _gate(policy_path: String) -> ContentGateBus:
	var gate := autofree(ContentGateBus.new()) as ContentGateBus
	gate.apply_policy(load(policy_path) as ContentPolicy if not policy_path.is_empty() else null)
	return gate


func test_the_storefront_build_abstracts_non_consensual_content() -> void:
	var gate: ContentGateBus = _gate("res://data/content_policy_storefront.tres")
	assert_false(gate.is_allowed(L1, NON_CONSENSUAL), "L1 and above is not shown")
	assert_true(gate.is_abstracted(L3, NON_CONSENSUAL), "An L3 pin is abstracted")
	assert_eq(gate.resolve_text_key("ENC_PIN_MONSTER", L3, NON_CONSENSUAL), "ENC_PIN_MONSTER_L0", "Its text falls back to the L0 key")


func test_couple_content_has_its_own_ceiling() -> void:
	var gate: ContentGateBus = _gate("res://data/content_policy_storefront.tres")
	assert_true(gate.is_allowed(L3, COUPLE), "The storefront build allows it")


func test_the_full_build_presents_what_the_rules_decided() -> void:
	var gate: ContentGateBus = _gate("res://data/content_policy_full.tres")
	assert_eq(gate.get_presented_level(L3, NON_CONSENSUAL), L3, "L3 is shown as L3")


func test_no_policy_fails_closed() -> void:
	assert_false(_gate("").is_allowed(L1, COUPLE), "Nothing above L0 without a policy")


func test_the_storefront_portrait_never_draws_below_tier_2() -> void:
	var gate: ContentGateBus = _gate("res://data/content_policy_storefront.tres")
	assert_eq(gate.get_presented_outfit_tier(0), 2, "TIER_0 is drawn as TIER_2")
	assert_eq(gate.get_presented_outfit_tier(4), 4, "Higher tiers are drawn as they are")


func test_the_full_build_portrait_draws_every_tier() -> void:
	assert_eq(_gate("res://data/content_policy_full.tres").get_presented_outfit_tier(0), 0, "TIER_0 is TIER_0")
