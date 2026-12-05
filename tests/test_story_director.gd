extends GutTest
## `StoryDirector` with `StoryEvent` conditions and effects, told by a combat (`CombatStorySource`); story flags, the
## replay record, and what the campaign saves about them.

var gs: GameStateBus
var body: HeroineBody
var sim: CombatSim
var director: StoryDirectorBus
var source: CombatStorySource
## Ids of the events that played, in order.
var played: Array[StringName] = []


func before_each() -> void:
	gs = autofree(GameStateBus.new()) as GameStateBus
	gs.apply_balance_config(gs.balance)
	gs.reset_to_new_game()
	body = gs.heroine
	sim = CombatSim.new(SimGridMap.new(), body, gs.balance)
	sim.place_units(Vector2i(12, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	director = autofree(StoryDirectorBus.new()) as StoryDirectorBus
	source = CombatStorySource.new(sim, director, null, gs)
	played = []
	director.story_started.connect(func(event: StoryEvent, _key: String) -> void: played.append(event.event_id))


## A combat in an open corridor, him at (5, 1) facing right, her at `heroine_cell`, told to the director instead of
## the one from `before_each`.
func _corridor(heroine_cell: Vector2i) -> void:
	source.unbind()
	sim = CombatSim.new(SimGridMap.from_rows(["##########", "#........#", "#........#", "##########"]), body, gs.balance)
	sim.place_units(Vector2i(5, 1), Vector2.RIGHT, heroine_cell, Vector2.RIGHT)
	source = CombatStorySource.new(sim, director, null, gs)


func _event(id: StringName, trigger: StoryEvent.Trigger, conditions: Array[StoryCondition] = [], effects: Array[StoryEffect] = []) -> StoryEvent:
	var event := StoryEvent.new()
	event.event_id = id
	event.trigger = trigger
	event.conditions = conditions
	event.effects = effects
	director.events.append(event)
	return event


func _peak_kind(is_hold_close: bool) -> PeakKindCondition:
	var condition := PeakKindCondition.new()
	condition.is_hold_close = is_hold_close
	return condition


func _flag(flag: StringName, expected: bool = true) -> FlagCondition:
	var condition := FlagCondition.new()
	condition.flag = flag
	condition.expected = expected
	return condition


func _set_flag(flag: StringName) -> SetFlagEffect:
	var effect := SetFlagEffect.new()
	effect.flag = flag
	return effect


func _spend(amount: float) -> SpendManaEffect:
	var effect := SpendManaEffect.new()
	effect.amount = amount
	return effect


func test_a_condition_reads_the_logged_event_that_fired_the_trigger() -> void:
	_event(&"open_peak", StoryEvent.Trigger.PEAK, [_peak_kind(false)])
	_event(&"held_peak", StoryEvent.Trigger.PEAK, [_peak_kind(true)])
	body.spend_mana(100.0)
	assert_eq(played, [&"open_peak"] as Array[StringName], "An open Peak plays the open event only")


func test_every_condition_must_pass() -> void:
	var collapsed := HeroineStateCondition.new()
	collapsed.state = HeroineStateCondition.State.COLLAPSED
	var tier := OutfitTierCondition.new()
	tier.max_tier = 0
	var late := ChapterDayCondition.new()
	late.min_day = 3
	_event(&"day_three_collapse", StoryEvent.Trigger.PEAK, [collapsed, tier, late])
	body.spend_mana(100.0)
	assert_eq(played, [] as Array[StringName], "Day 1: the day condition fails")
	for _i in range(gs.balance.collapse.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	gs.calendar.day_index = 3
	body.trigger_peak()
	assert_eq(played, [&"day_three_collapse"] as Array[StringName], "Day 3, collapsed at TIER_0: all three pass")


func test_the_room_trap_event_file_loads_with_its_condition() -> void:
	var event := load("res://data/story/room_trap_basic.tres") as StoryEvent
	assert_eq(event.conditions.size(), 1, "One condition in the file")
	assert_true(event.conditions[0] is HeroineStateCondition, "She must be pinned")
	var trap := TrapCondition.new()
	trap.trap_id = &"plate_01"
	var ctx := StoryEvent.Context.new()
	ctx.event = CombatEvents.TrapSprung.new(&"plate_01", Vector2i(3, 7))
	assert_true(trap.passes(ctx), "The trap condition matches the trap in the logged event")
	ctx.event = CombatEvents.TrapSprung.new(&"plate_02", Vector2i(3, 7))
	assert_false(trap.passes(ctx), "And not another trap")


func test_effects_set_named_flags_and_go_through_the_mana_rules() -> void:
	_event(&"first_peak", StoryEvent.Trigger.PEAK, [], [_set_flag(&"saw_first_peak")])
	_event(&"aftermath", StoryEvent.Trigger.STOOD_UP, [_flag(&"saw_first_peak")], [_spend(10.0)])
	_event(&"never", StoryEvent.Trigger.STOOD_UP, [_flag(&"saw_first_peak", false)])
	assert_false(gs.has_flag(&"saw_first_peak"), "Not set at the start")
	body.spend_mana(100.0)
	assert_true(gs.has_flag(&"saw_first_peak"), "The Peak event set the flag")
	for _i in range(gs.balance.collapse.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_eq(played, [&"first_peak", &"aftermath"] as Array[StringName], "The flag lets one event play and stops the other")
	var reset_total: float = gs.balance.mana.peak_max_mana_gain_ratio * gs.balance.mana.mana_max
	assert_almost_eq(body.mana_total, reset_total - 10.0, 0.01, "The effect spent mana through spend_mana")


func test_a_once_only_event_and_the_flags_survive_a_save_and_load() -> void:
	var once: StoryEvent = _event(&"first_peak", StoryEvent.Trigger.PEAK, [], [_set_flag(&"saw_first_peak")])
	once.once_per_save = true
	body.spend_mana(100.0)
	for _i in range(gs.balance.collapse.peak_recovery_cooldown_ticks):
		sim.advance_tick()
	assert_eq(gs.save_pre_combat(), OK, "Saved")
	gs.reset_to_new_game()
	assert_false(gs.has_flag(&"saw_first_peak"), "A new game has no flags")
	assert_true(gs.fired_events.is_empty(), "And no events played")
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "Loaded")
	assert_true(gs.has_flag(&"saw_first_peak"), "The flag is back")
	body.trigger_peak()
	assert_eq(played, [&"first_peak"] as Array[StringName], "The once-only event does not play again after the load")


func test_an_older_save_is_upgraded_step_by_step() -> void:
	var v2: Dictionary = gs.to_save_dictionary()
	v2["version"] = 2
	v2["event_flags"] = 4
	v2["current_daily_phase"] = 2
	v2["chapter_day_index"] = 5
	v2.erase("fired_events")
	var upgraded: Dictionary = gs.saves.upgrade(v2)
	assert_eq(int(upgraded["version"]), GameStateBus.SAVE_VERSION, "Brought up to the current version")
	assert_false(upgraded.has("current_daily_phase"), "The stored phase is dropped")
	gs.from_save_dictionary(upgraded)
	assert_eq(gs.calendar.day_index, 5, "The rest of the save is kept")
	assert_true(gs.event_flags.is_empty(), "A flag bitmask had no names to carry over")
	assert_eq(gs.saves.upgrade({"version": 1}), {}, "Too old: refused")
	assert_eq(gs.saves.upgrade({"version": GameStateBus.SAVE_VERSION + 1}), {}, "From a newer build: refused")


func test_a_sprung_trap_plays_its_event_once_and_the_clock_resumes() -> void:
	var tm := autofree(TickManager.new(sim)) as TickManager
	source.unbind()
	source = CombatStorySource.new(sim, director, tm, gs)
	director.events.append(load("res://data/story/room_trap_basic.tres") as StoryEvent)
	var keys: Array[String] = []
	director.story_started.connect(func(_event: StoryEvent, key: String) -> void: keys.append(key))
	sim.place_units(Vector2i(3, 7), Vector2.RIGHT, Vector2i(2, 7), Vector2.RIGHT)
	sim.traps.add(&"plate_01", Vector2i(3, 7))
	body.add_instability(55.0) # TIER_2: she stays pinned
	sim.perform(MoveAction.new(Vector2i.RIGHT)) # She steps into the cell he left: the trap
	assert_eq(keys, ["EVT_ROOM_TRAP_BASIC_L0"] as Array[String], "The trap's event plays, at L0 without a content gate")
	assert_false(tm.paused, "The clock resumes once the event finishes")
	sim.perform(WaitAction.new())
	assert_eq(keys.size(), 1, "It does not repeat while she is held")


func test_full_screen_art_out_of_his_sight_happens_unseen() -> void:
	_corridor(Vector2i(1, 1)) # Four tiles behind him
	_event(&"unseen_peak", StoryEvent.Trigger.PEAK, [InHisSightCondition.new()], [_set_flag(&"saw_it")])
	body.spend_mana(100.0)
	assert_eq(played, [] as Array[StringName], "It does not play")
	assert_false(gs.has_flag(&"saw_it"), "And it has no effects")
	assert_eq(gs.replay_events, [&"unseen_peak"] as Array[StringName], "It is kept for the replay")


func test_full_screen_art_in_his_sight_plays_and_is_kept_for_the_replay() -> void:
	_corridor(Vector2i(6, 1)) # Next to him, in his cone
	_event(&"seen_peak", StoryEvent.Trigger.PEAK, [InHisSightCondition.new()])
	body.spend_mana(100.0)
	assert_eq(played, [&"seen_peak"] as Array[StringName], "It plays")
	assert_eq(gs.replay_events, [&"seen_peak"] as Array[StringName], "And is kept for the replay too")


func test_a_once_only_event_first_unseen_plays_live_when_he_sees_it() -> void:
	_corridor(Vector2i(1, 1)) # Four tiles behind him
	var once: StoryEvent = _event(&"once", StoryEvent.Trigger.PEAK, [InHisSightCondition.new()])
	once.once_per_save = true
	body.trigger_peak()
	assert_eq(played, [] as Array[StringName], "Unseen, it does not play")
	assert_false(gs.fired_events.has(&"once"), "And does not count as played")
	sim.heroine.place(Vector2i(6, 1), Vector2.RIGHT) # Next to him, in his cone
	body.trigger_peak()
	assert_eq(played, [&"once"] as Array[StringName], "Seen, it plays live")
	assert_eq(gs.replay_events, [&"once"] as Array[StringName], "The replay keeps it once")
	body.trigger_peak()
	assert_eq(played.size(), 1, "Once played, once per save holds")


func test_the_replay_record_is_saved() -> void:
	gs.replay_events.append(&"seen_peak")
	assert_eq(gs.save_pre_combat(), OK, "Saved")
	gs.reset_to_new_game()
	assert_true(gs.replay_events.is_empty(), "A new game has none")
	assert_eq(gs.load_save_slot(GameStateBus.SAVE_PRE_COMBAT), OK, "Loaded")
	assert_eq(gs.replay_events, [&"seen_peak"] as Array[StringName], "The record is back")


func test_a_combat_that_has_ended_tells_the_director_nothing() -> void:
	_event(&"any_peak", StoryEvent.Trigger.PEAK)
	source.unbind()
	body.spend_mana(100.0)
	assert_eq(played, [] as Array[StringName], "Nothing plays")
