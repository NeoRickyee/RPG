class_name GameStateBus
extends Node
## Campaign state (`GameState` autoload): the campaign's variables and story flags, what lasts of the heroine
## (`HeroineBody`) and what he carries (`Inventory`), the balance in use, and the two parts it owns: the SLG
## `Calendar` and the rolling saves (`SaveStore`). Combat rules drive her body through `CombatSim`, never through
## this node.

const DEFAULT_BALANCE_PATH: String = "res://data/default_balance.tres"
const SAVE_DIR: String = "user://saves/"
const SAVE_PRE_COMBAT: String = "autosave_pre_combat.sav"
const SAVE_DAY_START: String = "autosave_day_start.sav"
## The save layout written today. When it changes, add 1 and add a step at the end of the list `saves` is made with
## (in `_init`), which turns a save of the old layout into the next one.
const SAVE_VERSION: int = 4

var balance: BalanceConfig = preload(DEFAULT_BALANCE_PATH)
## The heroine's mana, Peak and aura. Handed to `CombatSim` for each encounter.
var heroine: HeroineBody = HeroineBody.new(balance)
## What the protagonist carries, and the crystal's charge. Handed to `CombatSim` too.
var inventory: Inventory = Inventory.new(balance.campaign.heavy_slots_max)
## The day and the half hour (`Calendar`). A daytime tick calms her; a new day is a night's sleep and a save.
var calendar: Calendar = Calendar.new(balance)
## The save files and how an older one is upgraded.
var saves: SaveStore

## Gates home interactions (deferred).
var intimacy_level: float = 0.0
## Spent on sprinting; regenerates while walking or waiting unalerted.
var player_stamina: int = 4

## Rises when she repeatedly sweeps the same area (to be designed).
var enemy_adaptation_tier: int = 0
## Inspector escalation (0 to 5), set by events.
var rival_interference_level: int = 0
## Story flags that are set, by name (`set_flag`, `has_flag`). Events set and check them.
var event_flags: Dictionary[StringName, bool] = {}
## `once_per_save` events that have played, by `event_id` (kept for `StoryDirector`). Viewing one in the crystal
## replay will count too.
var fired_events: Dictionary[StringName, bool] = {}
## Full-screen events that have happened since the crystal was last recharged, seen or not, each once, in the order
## they first happened: the next recharge makes them viewable (events.md, Replay through the crystal).
var replay_events: Array[StringName] = []


func _init() -> void:
	saves = SaveStore.new(SAVE_DIR, SAVE_VERSION, [_upgrade_save_from_v2, _upgrade_save_from_v3] as Array[Callable])
	calendar.tick_advanced.connect(_on_calendar_tick)
	calendar.day_started.connect(_on_day_started)


func _ready() -> void:
	apply_balance_config(balance)
	reset_to_new_game()


## Applies a `BalanceConfig` here, to the heroine and to the calendar (can be hot-swapped in tests or the Inspector).
func apply_balance_config(cfg: BalanceConfig) -> void:
	if cfg == null:
		return
	balance = cfg
	inventory.heavy_slots_max = balance.campaign.heavy_slots_max
	player_stamina = mini(player_stamina, balance.campaign.player_stamina_max)
	heroine.balance = cfg
	calendar.balance = cfg


## Clean Day 1.
func reset_to_new_game() -> void:
	heroine.reset()
	inventory.clear()
	inventory.empty_crystal()
	inventory.heavy_slots_max = balance.campaign.heavy_slots_max
	intimacy_level = 0.0
	player_stamina = balance.campaign.player_stamina_max
	calendar.reset()
	enemy_adaptation_tier = 0
	rival_interference_level = 0
	event_flags.clear()
	fired_events.clear()
	replay_events.clear()


func set_flag(flag: StringName) -> void:
	event_flags[flag] = true


func has_flag(flag: StringName) -> bool:
	return event_flags.has(flag)


# ==============================================================================
# What the calendar does to the campaign
# ==============================================================================

## A daytime tick: her instability decays.
func _on_calendar_tick(_day_index: int, phase: Calendar.DailyPhase, _tick_in_day: int) -> void:
	if phase == Calendar.DailyPhase.PHASE_DAYTIME:
		heroine.decay_instability(balance.mana.daytime_instability_decay_per_tick)


## The night's sleep, then the morning saves.
func _on_day_started(_day_index: int) -> void:
	heroine.rest_overnight()
	player_stamina = balance.campaign.player_stamina_max
	save_day_start_and_history()


# ==============================================================================
# Rolling saves: pre-combat, day start, and a 15-day history
# ==============================================================================

func to_save_dictionary() -> Dictionary:
	return {
		"heroine": heroine.to_save_dictionary(),
		"inventory": inventory.to_save_dictionary(),
		"calendar": calendar.to_save_dictionary(),
		"intimacy_level": intimacy_level,
		"player_stamina": player_stamina,
		"enemy_adaptation_tier": enemy_adaptation_tier,
		"rival_interference_level": rival_interference_level,
		"event_flags": _names_to_save(event_flags),
		"fired_events": _names_to_save(fired_events),
		"replay_events": _ids_to_save(replay_events),
	}


func from_save_dictionary(data: Dictionary) -> void:
	heroine.from_save_dictionary(data.get("heroine", {}) as Dictionary)
	intimacy_level = float(data.get("intimacy_level", 0.0))
	inventory.from_save_dictionary(data.get("inventory", {}) as Dictionary, balance.campaign.heavy_slots_max)
	calendar.from_save_dictionary(data.get("calendar", {}) as Dictionary)
	player_stamina = int(data.get("player_stamina", balance.campaign.player_stamina_max))
	enemy_adaptation_tier = int(data.get("enemy_adaptation_tier", 0))
	rival_interference_level = int(data.get("rival_interference_level", 0))
	event_flags = _names_from_save(data.get("event_flags", []))
	fired_events = _names_from_save(data.get("fired_events", []))
	replay_events = _ids_from_save(data.get("replay_events", []))


static func _names_to_save(names: Dictionary[StringName, bool]) -> Array[String]:
	var result: Array[String] = []
	for flag: StringName in names:
		result.append(String(flag))
	return result


static func _ids_to_save(ids: Array[StringName]) -> Array[String]:
	var result: Array[String] = []
	for id in ids:
		result.append(String(id))
	return result


static func _ids_from_save(saved: Variant) -> Array[StringName]:
	var result: Array[StringName] = []
	if saved is Array:
		for id: Variant in saved as Array:
			result.append(StringName(str(id)))
	return result


static func _names_from_save(saved: Variant) -> Dictionary[StringName, bool]:
	var result: Dictionary[StringName, bool] = {}
	if saved is Array:
		for flag: Variant in saved as Array:
			result[StringName(str(flag))] = true
	return result


## Version 2 kept story flags as a bitmask (no flag had a name yet, so none carries over), did not record
## which once-only events had played, and stored the daily phase next to the tick it is derived from.
func _upgrade_save_from_v2(data: Dictionary) -> Dictionary:
	data["event_flags"] = []
	data["fired_events"] = []
	data.erase("current_daily_phase")
	return data


## Version 3 kept the day and the half hour at the top level, and her collapse and Dash cooldown in her body.
func _upgrade_save_from_v3(data: Dictionary) -> Dictionary:
	data["calendar"] = {
		"day_index": data.get("chapter_day_index", 1),
		"tick_in_day": data.get("current_slg_tick_in_day", 0),
	}
	data.erase("chapter_day_index")
	data.erase("current_slg_tick_in_day")
	var heroine_data: Dictionary = data.get("heroine", {})
	for key in ["recovery_cooldown", "weakened_ticks", "heroine_dash_cd"]:
		heroine_data.erase(key)
	return data


func save_pre_combat() -> Error:
	return saves.save(SAVE_PRE_COMBAT, self)


func save_day_start_and_history() -> Error:
	var err_start: Error = saves.save(SAVE_DAY_START, self)
	var history_slot: int = ((calendar.day_index - 1) % 15) + 1
	var err_hist: Error = saves.save("history_day_%02d.sav" % history_slot, self)
	return err_start if err_start != OK else err_hist


func load_save_slot(filename: String) -> Error:
	return saves.load_into(filename, self)
