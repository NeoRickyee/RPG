extends "res://tests/SimTest.gd"
## `HeroinePresenter`: what the crystal widget and the portrait show of her body (`docs/design/ui.md`).


func before_each() -> void:
	super()
	use_open_room()


func test_the_crystal_glows_with_her_mana_and_fades_with_distance() -> void:
	assert_approx(HeroinePresenter.crystal_brightness(body, 1.0), 1.0, "Full mana next to her: full glow")
	assert_approx(HeroinePresenter.crystal_brightness(body, 4.0), 0.25, "A quarter of it four tiles away")
	body.spend_mana(50.0)
	assert_approx(HeroinePresenter.crystal_brightness(body, 1.0), 0.5, "Half her mana, half the glow")


func test_the_crystal_beats_faster_as_instability_rises() -> void:
	assert_approx(HeroinePresenter.crystal_flicker_hz(body, sim.pins.is_held(sim.heroine)), HeroinePresenter.CRYSTAL_FLICKER_MIN_HZ, "Calm at 0 instability")
	body.add_instability(50.0)
	var halfway: float = (HeroinePresenter.CRYSTAL_FLICKER_MIN_HZ + HeroinePresenter.CRYSTAL_FLICKER_MAX_HZ) * 0.5
	assert_approx(HeroinePresenter.crystal_flicker_hz(body, sim.pins.is_held(sim.heroine)), halfway, "Halfway at 50")


func test_the_crystal_flatlines_while_she_is_pinned() -> void:
	pin_her()
	assert_approx(HeroinePresenter.crystal_flicker_hz(body, sim.pins.is_held(sim.heroine)), 0.0, "A steady hum, no beat")


func test_a_spoiled_crystal_changes_colour() -> void:
	assert_eq(HeroinePresenter.crystal_tint(inventory), HeroinePresenter.CRYSTAL_CLEAN_TINT, "Clean")
	inventory.contaminate_crystal()
	assert_eq(HeroinePresenter.crystal_tint(inventory), HeroinePresenter.CRYSTAL_CONTAMINATED_TINT, "Contaminated")


func test_the_portrait_follows_her_tier_and_instability() -> void:
	assert_approx(float(HeroinePresenter.portrait_shader_params(body, sim.pins.is_held(sim.heroine))["fabric_opacity"]), 1.0, "An intact outfit is opaque")
	body.add_instability(55.0)
	var exposed: Dictionary = HeroinePresenter.portrait_shader_params(body, sim.pins.is_held(sim.heroine))
	assert_eq(int(exposed["outfit_integrity_tier"]), HeroineBody.OutfitIntegrityTier.TIER_2_EXPOSED, "55 instability is TIER_2")
	assert_approx(float(exposed["fabric_opacity"]), HeroinePresenter.FABRIC_OPACITY[2], "With that tier's opacity")
	assert_approx(float(exposed["flush_intensity"]), 0.55, "Her flush follows instability")


func test_a_pin_makes_the_portrait_tremble() -> void:
	pin_her()
	assert_approx(float(HeroinePresenter.portrait_shader_params(body, sim.pins.is_held(sim.heroine))["tremor_px"]), HeroinePresenter.PINNED_TREMOR_PX, "Even at TIER_4")


func test_the_grab_state_maps_to_a_content_level() -> void:
	assert_eq(HeroinePresenter.grab_escalation_level(sim.pins.grab_state(sim.heroine)), ContentGateBus.EscalationLevel.L0_NONE, "Nobody holds her: L0")
	pin_her()
	assert_eq(HeroinePresenter.grab_escalation_level(sim.pins.grab_state(sim.heroine)), ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT, "Pinned at TIER_4: L1")
	body.add_instability(55.0)
	assert_eq(HeroinePresenter.grab_escalation_level(sim.pins.grab_state(sim.heroine)), ContentGateBus.EscalationLevel.L2_EXPOSED_CONTACT, "At TIER_2: L2")
	free_her()
	body.trigger_peak()
	pin_her()
	assert_eq(HeroinePresenter.grab_escalation_level(sim.pins.grab_state(sim.heroine)), ContentGateBus.EscalationLevel.L3_HARD_ESCALATION, "Pinned again during the collapse: L3")
