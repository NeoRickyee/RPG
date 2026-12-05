class_name Calendar
extends RefCounted
## The SLG calendar (campaign.md): the day of the chapter and the 30-minute tick within it, and the part of the day
## that tick falls in. It only counts; what a tick or a new day does to the campaign is up to whoever listens
## (`GameState`). Combat ticks are not calendar ticks.

enum DailyPhase {
	PHASE_MORNING_COMMUTE = 0,
	PHASE_DAYTIME = 1,
	PHASE_EVENING_OPERATIONS = 2,
	PHASE_NIGHT_HOME = 3,
}

## A tick passed. On a new day it comes after `day_started`.
signal tick_advanced(day_index: int, phase: DailyPhase, tick_in_day: int)
## The night ended: `day_index` is the new day, at 07:00.
signal day_started(day_index: int)
## Evening operations ended (21:00).
signal curfew_reached()

## The phase lengths come from here.
var balance: BalanceConfig
## Day within the chapter, open-ended.
var day_index: int = 1
## Current 30-minute tick within the day, 0 at 07:00.
var tick_in_day: int = 0
## The part of the day `tick_in_day` falls in.
var phase: DailyPhase:
	get:
		return phase_of(tick_in_day)


func _init(p_balance: BalanceConfig) -> void:
	balance = p_balance


## Day 1, 07:00.
func reset() -> void:
	day_index = 1
	tick_in_day = 0


func ticks_per_day() -> int:
	return balance.campaign.morning_commute_ticks + balance.campaign.daytime_ticks + balance.campaign.evening_operations_ticks + balance.campaign.night_home_ticks


func advance(ticks: int = 1) -> void:
	for _i in range(ticks):
		_advance_one()


func _advance_one() -> void:
	var before: DailyPhase = phase
	tick_in_day += 1
	if tick_in_day >= ticks_per_day():
		day_index += 1
		tick_in_day = 0
		day_started.emit(day_index)
	elif before == DailyPhase.PHASE_EVENING_OPERATIONS and phase == DailyPhase.PHASE_NIGHT_HOME:
		curfew_reached.emit()
	tick_advanced.emit(day_index, phase, tick_in_day)


## The part of the day tick `tick_index` falls in.
func phase_of(tick_index: int) -> DailyPhase:
	var t_morning: int = balance.campaign.morning_commute_ticks
	var t_daytime: int = t_morning + balance.campaign.daytime_ticks
	var t_evening: int = t_daytime + balance.campaign.evening_operations_ticks
	if tick_index < t_morning:
		return DailyPhase.PHASE_MORNING_COMMUTE
	if tick_index < t_daytime:
		return DailyPhase.PHASE_DAYTIME
	if tick_index < t_evening:
		return DailyPhase.PHASE_EVENING_OPERATIONS
	return DailyPhase.PHASE_NIGHT_HOME


func to_save_dictionary() -> Dictionary:
	return {"day_index": day_index, "tick_in_day": tick_in_day}


func from_save_dictionary(data: Dictionary) -> void:
	day_index = int(data.get("day_index", 1))
	tick_in_day = int(data.get("tick_in_day", 0))
