extends GutTest
## `Calendar`: the day, the half hour and the part of the day it falls in (`docs/design/campaign.md`).

var balance: BalanceConfig
var calendar: Calendar


func before_each() -> void:
	balance = load(GameStateBus.DEFAULT_BALANCE_PATH) as BalanceConfig
	calendar = Calendar.new(balance)


func _ticks_until_evening() -> int:
	return balance.campaign.morning_commute_ticks + balance.campaign.daytime_ticks


func test_the_day_starts_with_the_commute() -> void:
	assert_eq(calendar.phase, Calendar.DailyPhase.PHASE_MORNING_COMMUTE, "07:00 is the commute")


func test_the_evening_starts_after_the_commute_and_the_day() -> void:
	calendar.advance(_ticks_until_evening())
	assert_eq(calendar.phase, Calendar.DailyPhase.PHASE_EVENING_OPERATIONS, "17:00 is evening operations")


func test_the_curfew_is_signalled_when_the_evening_ends() -> void:
	watch_signals(calendar)
	calendar.advance(_ticks_until_evening() + balance.campaign.evening_operations_ticks - 1)
	assert_signal_not_emitted(calendar, "curfew_reached", "Not before 21:00")
	calendar.advance()
	assert_signal_emitted(calendar, "curfew_reached", "At 21:00")


func test_the_last_tick_of_the_night_starts_the_next_day() -> void:
	watch_signals(calendar)
	calendar.advance(calendar.ticks_per_day())
	assert_eq(calendar.day_index, 2, "The next day")
	assert_eq(calendar.tick_in_day, 0, "At 07:00")
	assert_signal_emitted_with_parameters(calendar, "day_started", [2])


func test_a_save_keeps_the_day_and_the_half_hour() -> void:
	calendar.advance(calendar.ticks_per_day() + 3)
	var loaded := Calendar.new(balance)
	loaded.from_save_dictionary(calendar.to_save_dictionary())
	assert_eq([loaded.day_index, loaded.tick_in_day], [2, 3], "Day 2, 08:30")
