class_name TickManagerBus
extends Node
## Real-time clock for the bound `CombatSim` (`TickManager` autoload). Holds no game state.
## Time controls (`docs/design/stealth.md`): acting and `Space` advance ticks through the sim; holding `Space`
## or **Play** runs 1 tick every `auto_tick_interval_sec`, **Fast** every `auto_tick_fast_interval_sec`.
## Pressing the active button again, moving, or using an item stops auto-play. Event cutaways pause the clock.

signal tick_mode_changed(new_mode: CombatSim.TickMode)
signal auto_play_changed(mode: AutoPlay)
signal observation_state_changed(grab_state: int, is_paused: bool)
signal observation_encounter_finished(resolution: PinSystem.Resolution)

enum AutoPlay { OFF, PLAY, FAST }

var sim: CombatSim = null
var auto_play: AutoPlay = AutoPlay.OFF
## True while the player holds `Space`.
var space_held: bool = false
## Set by `EventDirector` while a cutaway is on screen.
var paused: bool = false
var _timer_sec: float = 0.0


func bind_sim(p_sim: CombatSim) -> void:
	if sim == p_sim:
		return
	if sim != null:
		sim.tick_mode_changed.disconnect(_on_tick_mode_changed)
		sim.tick_completed.disconnect(_on_tick_completed)
		sim.log.logged.disconnect(_on_event_logged)
	sim = p_sim
	reset_tick_manager()
	if sim != null:
		sim.tick_mode_changed.connect(_on_tick_mode_changed)
		sim.tick_completed.connect(_on_tick_completed)
		sim.log.logged.connect(_on_event_logged)


func reset_tick_manager() -> void:
	auto_play = AutoPlay.OFF
	space_held = false
	paused = false
	_timer_sec = 0.0


func get_tick_mode() -> CombatSim.TickMode:
	return sim.get_tick_mode() if sim != null else CombatSim.TickMode.STEP_DRIVEN


## Seconds between automatic ticks right now, or 0 when time only moves on actions.
func get_auto_interval_sec() -> float:
	if sim == null or paused:
		return 0.0
	if auto_play == AutoPlay.FAST:
		return maxf(0.05, sim.balance.auto_tick_fast_interval_sec)
	if auto_play == AutoPlay.PLAY or space_held:
		return maxf(0.05, sim.balance.auto_tick_interval_sec)
	return 0.0


func _process(delta: float) -> void:
	var interval: float = get_auto_interval_sec()
	if interval <= 0.0:
		_timer_sec = 0.0
		return
	_timer_sec += delta
	while _timer_sec >= interval and get_auto_interval_sec() > 0.0 and not sim.is_game_over:
		_timer_sec -= interval
		sim.advance_tick()


## Current auto-play mode, for an on-screen Play / Fast button pair (listen to `auto_play_changed`).
func get_auto_play() -> AutoPlay:
	return auto_play


## Sets auto-play directly (a UI with separate Play, Fast and Pause buttons can call this).
func set_auto_play(mode: AutoPlay) -> void:
	_set_auto_play(mode)


## **Play** button: toggles 1 tick per second.
func toggle_play() -> void:
	_set_auto_play(AutoPlay.OFF if auto_play == AutoPlay.PLAY else AutoPlay.PLAY)


## **Fast** button: toggles 3 ticks per second.
func toggle_fast() -> void:
	_set_auto_play(AutoPlay.OFF if auto_play == AutoPlay.FAST else AutoPlay.FAST)


## Moving or using an item stops auto-play.
func stop_auto_play() -> void:
	_set_auto_play(AutoPlay.OFF)


func set_space_held(held: bool) -> void:
	space_held = held
	_timer_sec = 0.0


func set_paused(value: bool) -> void:
	paused = value
	_timer_sec = 0.0


func _set_auto_play(mode: AutoPlay) -> void:
	if auto_play == mode:
		return
	auto_play = mode
	_timer_sec = 0.0
	auto_play_changed.emit(mode)
	_emit_observation_state()


func _on_tick_mode_changed(new_mode: CombatSim.TickMode) -> void:
	tick_mode_changed.emit(new_mode)
	if new_mode == CombatSim.TickMode.OBSERVATION_LOOP:
		_emit_observation_state()


func _on_tick_completed(_tick_index: int, _events: Array[CombatEvent]) -> void:
	if sim.pins.is_heroine_pinned():
		_emit_observation_state()


func _on_event_logged(event: CombatEvent) -> void:
	if event is CombatEvents.PinEnded:
		observation_encounter_finished.emit((event as CombatEvents.PinEnded).resolution)


## In `OBSERVATION_LOOP`, "paused" (auto-play off) loops the current grab animation.
func _emit_observation_state() -> void:
	var grab: int = int(sim.body.get_grab_state()) if sim != null else 0
	observation_state_changed.emit(grab, auto_play == AutoPlay.OFF and not space_held)
