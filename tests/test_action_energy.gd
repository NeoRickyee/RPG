extends GutTest
## `ActionEnergy`: what a unit saves up each tick and what its actions cost.

const TICK: int = 120


## How many actions a unit paying `cost` per action takes on each of `ticks` ticks of 120 energy.
func _actions_per_tick(ticks: int, cost: int, meter := ActionEnergy.new()) -> Array[int]:
	var counts: Array[int] = []
	for _i in range(ticks):
		var count: Array[int] = [0]
		meter.run_turn(TICK, cost, func() -> void: count[0] += 1)
		counts.append(count[0])
	return counts


func test_energy_left_over_carries_into_the_next_tick() -> void:
	assert_eq(_actions_per_tick(4, 80), [1, 2, 1, 2] as Array[int], "80 per step: 1.5 tiles a tick")


func test_each_allowed_speed_repeats_in_a_short_exact_pattern() -> void:
	assert_eq(_actions_per_tick(2, 120), [1, 1] as Array[int], "120: one a tick")
	assert_eq(_actions_per_tick(2, 60), [2, 2] as Array[int], "60: two a tick")
	assert_eq(_actions_per_tick(4, 240), [0, 1, 0, 1] as Array[int], "240: every other tick")


func test_a_skipped_turn_starts_the_tick_after_with_no_energy() -> void:
	var meter := ActionEnergy.new()
	meter.value = 60
	meter.skip_next_turn()
	assert_eq(meter.actions_after_grant(TICK, 80), 0, "The preview knows the turn is skipped")
	assert_eq(_actions_per_tick(3, 80, meter), [0, 1, 2] as Array[int], "Nothing on the skipped tick, then the pattern from zero")
