extends GutTest
## `BalanceConfig`: the game's tuning numbers, one group per system (`scripts/balance/`).


func _default() -> BalanceConfig:
	return load(GameStateBus.DEFAULT_BALANCE_PATH) as BalanceConfig


func test_the_default_file_has_every_group() -> void:
	var balance: BalanceConfig = _default()
	for group: Resource in [balance.mana, balance.collapse, balance.pins, balance.fights, balance.judgement, balance.heroine, balance.noise, balance.vision, balance.pace, balance.campaign]:
		assert_not_null(group, "Each group is there")


func test_a_deep_copy_tunes_its_groups_without_touching_the_file() -> void:
	var copy := _default().duplicate(true) as BalanceConfig
	copy.pins.pin_instability_per_tick = 99.0
	assert_ne(_default().pins.pin_instability_per_tick, 99.0, "The loaded balance keeps its own")


func test_a_group_can_be_swapped_alone() -> void:
	var copy := _default().duplicate(true) as BalanceConfig
	var pins := PinBalance.new()
	pins.self_unpin_mana_cost = 1.0
	copy.pins = pins
	assert_eq(copy.pins.self_unpin_mana_cost, 1.0, "The new group")
	assert_eq(copy.mana.mana_max, _default().mana.mana_max, "The others as they were")
