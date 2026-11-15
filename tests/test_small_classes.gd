extends GutTest
## The small classes that need no combat: `ActionEnergy`, `Inventory`, `SquadBlackboard`, `EnemyType` and the
## `ContentGate` policies.

const NON_CONSENSUAL := ContentGateBus.ConsentContext.NON_CONSENSUAL
const COUPLE := ContentGateBus.ConsentContext.CONSENSUAL_COUPLE
const L1 := ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT
const L3 := ContentGateBus.EscalationLevel.L3_HARD_ESCALATION


## How many actions a unit paying `cost` per action gets over `ticks` ticks of 100 energy.
func _actions_in(ticks: int, cost: int) -> int:
	var meter := ActionEnergy.new()
	var count: Array[int] = [0]
	for _i in range(ticks):
		meter.run_turn(100, cost, func() -> void: count[0] += 1)
	return count[0]


func _gate(policy_path: String) -> ContentGateBus:
	var gate := autofree(ContentGateBus.new()) as ContentGateBus
	gate.apply_policy(load(policy_path) as ContentPolicy if not policy_path.is_empty() else null)
	return gate


# ==============================================================================
# ActionEnergy
# ==============================================================================

func test_energy_left_over_carries_into_the_next_tick() -> void:
	assert_eq(_actions_in(4, 80), 5, "80 per step: five steps in four ticks")
	assert_eq(_actions_in(3, 80), 3, "The extra step comes on the fourth tick")


func test_a_cheap_action_happens_twice_a_tick_and_a_dear_one_every_other_tick() -> void:
	assert_eq(_actions_in(4, 50), 8, "50 per action: twice a tick")
	assert_eq(_actions_in(4, 200), 2, "200 per action: every other tick")


# ==============================================================================
# Inventory
# ==============================================================================

func test_heavy_items_fill_the_heavy_slots() -> void:
	var inv := Inventory.new(2)
	assert_true(inv.add(Items.RESONANCE_CRYSTAL), "The crystal takes a heavy slot")
	assert_true(inv.add(Items.MOLOTOV), "A Molotov takes the second")
	assert_false(inv.add(Items.MOLOTOV), "No heavy slot left")
	assert_eq(inv.get_heavy_slots_used(), 2, "Both are used")


func test_he_carries_one_crystal_at_most() -> void:
	var inv := Inventory.new(3)
	inv.add(Items.RESONANCE_CRYSTAL)
	assert_false(inv.add(Items.RESONANCE_CRYSTAL), "A second crystal is refused")


func test_items_keep_the_order_he_picked_them_up_in() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.add(Items.MOLOTOV)
	assert_eq(inv.get_items(), [Items.RESONANCE_CRYSTAL, Items.MOLOTOV] as Array[Item], "Hotkey order is pick-up order")


func test_a_used_item_frees_its_slot() -> void:
	var inv := Inventory.new(1)
	inv.add(Items.MOLOTOV)
	assert_true(inv.remove(Items.MOLOTOV), "Used up")
	assert_false(inv.remove(Items.MOLOTOV), "He has none left to remove")
	assert_true(inv.add(Items.MOLOTOV), "The slot is free again")


func test_only_a_charged_crystal_can_be_spoiled() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.contaminate_crystal()
	assert_false(inv.crystal_is_contaminated, "An empty crystal cannot be spoiled")
	inv.set_crystal_charge(40.0)
	inv.contaminate_crystal()
	assert_true(inv.crystal_is_contaminated, "A charged one can")


func test_an_inventory_survives_a_save() -> void:
	var inv := Inventory.new(2)
	inv.add(Items.RESONANCE_CRYSTAL)
	inv.add(Items.MOLOTOV)
	inv.set_crystal_charge(40.0)
	inv.contaminate_crystal()
	var copy := Inventory.new(1)
	copy.from_save_dictionary(inv.to_save_dictionary(), 1)
	assert_eq(copy.heavy_slots_max, 2, "Its slots")
	assert_eq(copy.count(Items.MOLOTOV), 1, "Its items")
	assert_true(copy.crystal_is_contaminated, "The crystal's state")


# ==============================================================================
# SquadBlackboard
# ==============================================================================

func test_the_blackboard_shares_values_with_everyone() -> void:
	var board := SquadBlackboard.new()
	board.set_shared(&"alarm_cell", Vector2i(4, 4))
	assert_eq(board.get_shared(&"alarm_cell"), Vector2i(4, 4), "Anyone can read it")


func test_posts_are_kept_and_withdrawn_per_enemy() -> void:
	var board := SquadBlackboard.new()
	board.post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	board.post(&"b", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET, Vector2i(1, 1))
	assert_eq(board.get_posts(SquadBlackboard.KEY_FIRE_ESCAPE_TARGET).size(), 2, "Every enemy can read every post")
	board.clear_post(&"a", SquadBlackboard.KEY_FIRE_ESCAPE_TARGET)
	assert_eq(board.get_posts(SquadBlackboard.KEY_FIRE_ESCAPE_TARGET).keys(), [&"b"], "One enemy's post is withdrawn")


# ==============================================================================
# EnemyType
# ==============================================================================

func test_an_enemys_numbers_come_from_its_type() -> void:
	var type := EnemyTypes.PATROL.duplicate() as EnemyType
	type.max_hp = 77.0
	type.alert_chase_energy_cost = 40
	var enemy := PatrolEnemy.new(&"fast", Vector2i(3, 3), Vector2.LEFT, [], type)
	assert_almost_eq(enemy.hp, 77.0, 0.01, "Its HP")
	enemy.state = Enemy.State.ALERT
	assert_eq(enemy.get_action_energy_cost(BalanceConfig.new()), 40, "Its speed when chasing")


func test_an_enemy_without_a_type_is_the_standard_patrol() -> void:
	assert_almost_eq(PatrolEnemy.new(&"standard").hp, EnemyTypes.PATROL.max_hp, 0.01, "The patrol's HP")


func test_a_type_builds_an_enemy_of_its_behaviour() -> void:
	var enemy: Enemy = EnemyTypes.PATROL.create(&"made", Vector2i(2, 2), Vector2.DOWN, [Vector2i(2, 2)])
	assert_true(enemy is PatrolEnemy, "The behaviour script named in the type file")
	assert_eq(enemy.type, EnemyTypes.PATROL, "It keeps its type")


# ==============================================================================
# ContentGate
# ==============================================================================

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
