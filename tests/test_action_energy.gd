extends GutTest
## `ActionEnergy`: what a unit saves up each tick and what its actions cost.


## How many actions a unit paying `cost` per action gets over `ticks` ticks of 100 energy.
func _actions_in(ticks: int, cost: int) -> int:
	var meter := ActionEnergy.new()
	var count: Array[int] = [0]
	for _i in range(ticks):
		meter.run_turn(100, cost, func() -> void: count[0] += 1)
	return count[0]


func test_energy_left_over_carries_into_the_next_tick() -> void:
	assert_eq(_actions_in(4, 80), 5, "80 per step: five steps in four ticks")
	assert_eq(_actions_in(3, 80), 3, "The extra step comes on the fourth tick")


func test_a_cheap_action_happens_twice_a_tick_and_a_dear_one_every_other_tick() -> void:
	assert_eq(_actions_in(4, 50), 8, "50 per action: twice a tick")
	assert_eq(_actions_in(4, 200), 2, "200 per action: every other tick")
