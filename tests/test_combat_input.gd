extends "res://tests/SimTest.gd"
## `CombatInput`: the player's keys, what each gives, and the input rules around them (stealth.md, Time).

var input: CombatInput


func before_each() -> void:
	super()
	input = CombatInput.new(sim, tm)
	add_child_autofree(input)


func _press(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _release(action: StringName) -> InputEventAction:
	var event := _press(action)
	event.pressed = false
	return event


func test_each_key_gives_its_action_or_order() -> void:
	assert_true(input.action_for(_press(&"wait_tick")) is WaitAction, "Space")
	assert_true(input.action_for(_press(&"stance_toggle")) is StanceOrder, "Q")
	assert_true(input.action_for(_press(&"hold_close")) is HoldCloseOrder, "E")
	assert_true(input.action_for(_press(&"free_from_trap")) is FreeFromTrapOrder, "R")
	assert_true(input.action_for(_press(&"dash_target_next")) is AimDashOrder, "Tab")
	assert_true(input.action_for(_press(&"dash_strike")) is DashStrikeOrder, "F")
	assert_true(input.action_for(_press(&"item_slot_1")) is UseItemAction, "1, the crystal he carries")
	assert_true(input.action_for(_press(&"move_up")) is MoveAction, "A direction key")


func test_a_key_with_nothing_to_give_gives_nothing() -> void:
	assert_null(input.action_for(_press(&"item_slot_2")), "Nothing on that hotkey")
	assert_null(input.action_for(_press(&"debug_telemetry")), "Not one of its keys")


func test_alt_and_a_direction_turns_him_in_place() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_D
	key.alt_pressed = true
	key.pressed = true
	var action: Action = input.action_for(key)
	assert_true(action is TurnAction, "A turn")
	assert_eq((action as TurnAction).direction, Vector2.RIGHT, "To the right")


func test_a_direction_key_while_he_is_held_passes_a_tick() -> void:
	hold_him()
	assert_true(input.action_for(_press(&"move_left")) is WaitAction, "Held: a tick passes")
	assert_true(CombatInput.direction_action(sim, Vector2i.LEFT, true) is WaitAction, "With Alt too")


func test_moving_stops_auto_play_and_an_order_does_not() -> void:
	tm.toggle_play()
	input._unhandled_input(_press(&"stance_toggle"))
	assert_eq(tm.auto_play, TickManager.AutoPlay.PLAY, "An order leaves it playing")
	input._unhandled_input(_press(&"move_up"))
	assert_eq(tm.auto_play, TickManager.AutoPlay.OFF, "A step stops it")


func test_space_passes_a_tick_and_plays_on_while_held() -> void:
	var start_tick: int = sim.tick_count
	input._unhandled_input(_press(&"wait_tick"))
	assert_eq(sim.tick_count, start_tick + 1, "One tick at once")
	assert_true(tm.space_held, "Then it plays on")
	input._unhandled_input(_release(&"wait_tick"))
	assert_false(tm.space_held, "Until it is released")


# ==============================================================================
# Hold to move
# ==============================================================================

func _hold(action: StringName, seconds: float) -> void:
	input._unhandled_input(_press(action))
	input._process(seconds)


func test_a_held_direction_key_keeps_him_walking() -> void:
	var start: Vector2i = sim.protagonist.cell
	_hold(&"move_up", gs.balance.move_repeat_delay_sec + 0.01)
	assert_eq(sim.protagonist.cell, start + Vector2i.UP * 2, "The press, then a repeat")
	input._unhandled_input(_release(&"move_up"))
	input._process(5.0)
	assert_eq(sim.protagonist.cell, start + Vector2i.UP * 2, "Released: he stops")


func test_holding_a_key_while_he_is_held_does_not_fast_forward_the_pin() -> void:
	hold_him()
	var start_tick: int = sim.tick_count
	_hold(&"move_up", 5.0)
	assert_eq(sim.tick_count, start_tick + 1, "Only the press passes a tick")


func test_a_visible_enemy_raising_a_mark_stops_the_walk_and_an_unseen_one_does_not() -> void:
	scene([
		"############",
		"#..........#",
		"#..&@...a..#",
		"#..........#",
		"#.....#....#",
		"#.b...#....#",
		"############",
	], {"@": Vector2.RIGHT, "a": Vector2.DOWN, "b": Vector2.DOWN})
	assert_true(sim.player_sight.sees(enemy(&"a")), "He sees a")
	assert_false(sim.player_sight.sees(enemy(&"b")), "Not b, behind him")
	var unseen: Array[CombatEvent] = [CombatEvents.AwarenessChanged.new(enemy(&"b"), Enemy.State.PATROL, Enemy.State.SUSPICIOUS)]
	var seen: Array[CombatEvent] = [CombatEvents.AwarenessChanged.new(enemy(&"a"), Enemy.State.PATROL, Enemy.State.SUSPICIOUS)]
	assert_false(CombatInput.stops_walk(sim, unseen), "An unseen ? is no stop: no free radar")
	assert_true(CombatInput.stops_walk(sim, seen), "A ? he sees stops him")
	var calmer: Array[CombatEvent] = [CombatEvents.AwarenessChanged.new(enemy(&"a"), Enemy.State.ALERT, Enemy.State.INVESTIGATE)]
	assert_false(CombatInput.stops_walk(sim, calmer), "Calming down is no stop")
