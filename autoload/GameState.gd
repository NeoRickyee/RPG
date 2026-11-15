class_name GameStateBus
extends Node
## Campaign state (`GameState` autoload): the SLG calendar, progression, what the protagonist carries and the
## rolling saves. It keeps the heroine's `HeroineBody` and his `Inventory` across days; combat rules drive that body through
## `CombatSim`, never through this node.

enum DailyPhase {
	PHASE_MORNING_COMMUTE = 0,
	PHASE_DAYTIME = 1,
	PHASE_EVENING_OPERATIONS = 2,
	PHASE_NIGHT_HOME = 3,
}

signal slg_tick_advanced(day_index: int, phase: DailyPhase, tick_in_day: int)
signal combat_curfew_reached()

const DEFAULT_BALANCE_PATH: String = "res://data/default_balance.tres"
const SAVE_DIR: String = "user://saves/"
const SAVE_PRE_COMBAT: String = "autosave_pre_combat.sav"
const SAVE_DAY_START: String = "autosave_day_start.sav"
## The save layout written today. When it changes, add 1 and write `_upgrade_save_from_v<old>`, which turns a
## save of the old layout into the next one; a load runs every step from the file's version up to this one.
const SAVE_VERSION: int = 3
## Saves older than this are refused (no upgrade step was ever written for them).
const OLDEST_LOADABLE_SAVE_VERSION: int = 2

var balance: BalanceConfig = preload(DEFAULT_BALANCE_PATH)
## The heroine's mana, Peak and aura. Handed to `CombatSim` for each encounter.
var heroine: HeroineBody = HeroineBody.new(balance)
## What the protagonist carries, and the crystal's charge. Handed to `CombatSim` too.
var inventory: Inventory = Inventory.new(balance.heavy_slots_max)

## Gates home interactions (deferred).
var intimacy_level: float = 0.0
## Spent on sprinting; regenerates while walking or waiting unalerted.
var player_stamina: int = 4

## Day within the chapter, open-ended.
var chapter_day_index: int = 1
## Current 30-minute SLG tick within the day.
var current_slg_tick_in_day: int = 0
## The part of the day `current_slg_tick_in_day` falls in.
var current_daily_phase: DailyPhase:
	get:
		return _resolve_phase_for_tick(current_slg_tick_in_day)

## Rises when she repeatedly sweeps the same area (to be designed).
var enemy_adaptation_tier: int = 0
## Inspector escalation (0 to 5), set by events.
var rival_interference_level: int = 0
## Story flags that are set, by name (`set_flag`, `has_flag`). Events set and check them.
var event_flags: Dictionary[StringName, bool] = {}
## `once_per_save` events that have played, by `event_id` (kept for `EventDirector`).
var fired_events: Dictionary[StringName, bool] = {}


func _ready() -> void:
	apply_balance_config(balance)
	reset_to_new_game()


## Applies a `BalanceConfig` here and to the heroine (can be hot-swapped in tests or the Inspector).
func apply_balance_config(cfg: BalanceConfig) -> void:
	if cfg == null:
		return
	balance = cfg
	inventory.heavy_slots_max = balance.heavy_slots_max
	player_stamina = mini(player_stamina, balance.player_stamina_max)
	heroine.balance = cfg


## Clean Day 1.
func reset_to_new_game() -> void:
	heroine.reset()
	inventory.clear()
	inventory.empty_crystal()
	inventory.heavy_slots_max = balance.heavy_slots_max
	intimacy_level = 0.0
	player_stamina = balance.player_stamina_max
	chapter_day_index = 1
	current_slg_tick_in_day = 0
	enemy_adaptation_tier = 0
	rival_interference_level = 0
	event_flags.clear()
	fired_events.clear()


func set_flag(flag: StringName) -> void:
	event_flags[flag] = true


func has_flag(flag: StringName) -> bool:
	return event_flags.has(flag)


# ==============================================================================
# SLG calendar (30-minute ticks)
# ==============================================================================

func get_total_slg_ticks_per_day() -> int:
	return (
		balance.morning_commute_ticks
		+ balance.daytime_ticks
		+ balance.evening_operations_ticks
		+ balance.night_home_ticks
	)


func advance_slg_ticks(ticks: int = 1) -> void:
	for _i in range(ticks):
		_advance_single_slg_tick()


func _advance_single_slg_tick() -> void:
	var prev_phase: DailyPhase = current_daily_phase
	current_slg_tick_in_day += 1

	if current_slg_tick_in_day >= get_total_slg_ticks_per_day():
		_process_overnight_sleep()
		chapter_day_index += 1
		current_slg_tick_in_day = 0
		save_day_start_and_history()
		slg_tick_advanced.emit(chapter_day_index, current_daily_phase, current_slg_tick_in_day)
		return

	if current_daily_phase == DailyPhase.PHASE_DAYTIME:
		heroine.decay_instability(balance.daytime_instability_decay_per_tick)

	# Curfew at the end of Evening Operations.
	if prev_phase == DailyPhase.PHASE_EVENING_OPERATIONS and current_daily_phase == DailyPhase.PHASE_NIGHT_HOME:
		combat_curfew_reached.emit()

	slg_tick_advanced.emit(chapter_day_index, current_daily_phase, current_slg_tick_in_day)


func _resolve_phase_for_tick(tick_index: int) -> DailyPhase:
	var t_morning: int = balance.morning_commute_ticks
	var t_daytime: int = t_morning + balance.daytime_ticks
	var t_evening: int = t_daytime + balance.evening_operations_ticks
	if tick_index < t_morning:
		return DailyPhase.PHASE_MORNING_COMMUTE
	elif tick_index < t_daytime:
		return DailyPhase.PHASE_DAYTIME
	elif tick_index < t_evening:
		return DailyPhase.PHASE_EVENING_OPERATIONS
	return DailyPhase.PHASE_NIGHT_HOME


func _process_overnight_sleep() -> void:
	heroine.rest_overnight()
	player_stamina = balance.player_stamina_max


# ==============================================================================
# Rolling saves: pre-combat, day start, and a 15-day history
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"heroine": heroine.to_save_dictionary(),
		"inventory": inventory.to_save_dictionary(),
		"intimacy_level": intimacy_level,
		"player_stamina": player_stamina,
		"chapter_day_index": chapter_day_index,
		"current_slg_tick_in_day": current_slg_tick_in_day,
		"enemy_adaptation_tier": enemy_adaptation_tier,
		"rival_interference_level": rival_interference_level,
		"event_flags": _names_to_save(event_flags),
		"fired_events": _names_to_save(fired_events),
	}


func from_save_dictionary(data: Dictionary) -> void:
	heroine.from_save_dictionary(data.get("heroine", {}) as Dictionary)
	intimacy_level = float(data.get("intimacy_level", 0.0))
	inventory.from_save_dictionary(data.get("inventory", {}) as Dictionary, balance.heavy_slots_max)
	player_stamina = int(data.get("player_stamina", balance.player_stamina_max))
	chapter_day_index = int(data.get("chapter_day_index", 1))
	current_slg_tick_in_day = int(data.get("current_slg_tick_in_day", 0))
	enemy_adaptation_tier = int(data.get("enemy_adaptation_tier", 0))
	rival_interference_level = int(data.get("rival_interference_level", 0))
	event_flags = _names_from_save(data.get("event_flags", []))
	fired_events = _names_from_save(data.get("fired_events", []))


static func _names_to_save(names: Dictionary[StringName, bool]) -> Array[String]:
	var result: Array[String] = []
	for flag: StringName in names:
		result.append(String(flag))
	return result


static func _names_from_save(saved: Variant) -> Dictionary[StringName, bool]:
	var result: Dictionary[StringName, bool] = {}
	if saved is Array:
		for flag: Variant in saved as Array:
			result[StringName(str(flag))] = true
	return result


## Brings a save of any loadable version up to `SAVE_VERSION`, one step per version. Returns `{}` when the
## save is too old, or newer than this build.
func upgrade_save(data: Dictionary) -> Dictionary:
	var version: int = int(data.get("version", 0))
	if version < OLDEST_LOADABLE_SAVE_VERSION or version > SAVE_VERSION:
		return {}
	while version < SAVE_VERSION:
		data = call("_upgrade_save_from_v%d" % version, data) as Dictionary
		version += 1
		data["version"] = version
	return data


## Version 2 kept story flags as a bitmask (no flag had a name yet, so none carries over), did not record
## which once-only events had played, and stored the daily phase next to the tick it is derived from.
func _upgrade_save_from_v2(data: Dictionary) -> Dictionary:
	data["event_flags"] = []
	data["fired_events"] = []
	data.erase("current_daily_phase")
	return data


func save_pre_combat() -> Error:
	return _write_save_file(SAVE_PRE_COMBAT)


func save_day_start_and_history() -> Error:
	var err_start: Error = _write_save_file(SAVE_DAY_START)
	var history_slot: int = ((chapter_day_index - 1) % 15) + 1
	var history_filename: String = "history_day_%02d.sav" % history_slot
	var err_hist: Error = _write_save_file(history_filename)
	return err_start if err_start != OK else err_hist


func load_save_slot(filename: String) -> Error:
	var full_path: String = SAVE_DIR + filename
	if not FileAccess.file_exists(full_path):
		return ERR_FILE_NOT_FOUND
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(full_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return ERR_PARSE_ERROR
	var data: Dictionary = upgrade_save(parsed as Dictionary)
	if data.is_empty():
		return ERR_FILE_UNRECOGNIZED
	from_save_dictionary(data)
	return OK


## Writes to a temp file first and then renames it, so a crash mid-write never leaves a broken save.
func _write_save_file(filename: String) -> Error:
	var dir_err: Error = DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
		return dir_err
	var full_path: String = SAVE_DIR + filename
	var temp_path: String = full_path + ".tmp"
	var file: FileAccess = FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(to_save_dictionary(), "\t"))
	file.close()
	return DirAccess.rename_absolute(temp_path, full_path)
