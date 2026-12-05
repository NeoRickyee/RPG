class_name TickManager
extends Node
## Real-time clock for one combat, a child of its `CombatScene`. Holds no game state.
## Time controls (`docs/design/stealth.md`): acting and `Space` advance ticks through the sim; holding `Space`
## or **Play** runs 1 tick every `auto_tick_interval_sec`, **Fast** every `auto_tick_fast_interval_sec`.
## Pressing the active button again, moving, or using an item stops auto-play. Event cutaways pause the clock.

signal auto_play_changed(mode: AutoPlay)

enum AutoPlay { OFF, PLAY, FAST }

var sim: CombatSim = null
## The auto-play rates.
var controls: ControlSettings
var auto_play: AutoPlay = AutoPlay.OFF
## True while the player holds `Space`.
var space_held: bool = false
## Set by `CombatStorySource` while a story event that pauses the clock is on screen.
var paused: bool = false
var _timer_sec: float = 0.0


func _init(p_sim: CombatSim, p_controls: ControlSettings = null) -> void:
	sim = p_sim
	controls = p_controls if p_controls != null else ControlSettings.new()
	name = "TickManager"


## Seconds between automatic ticks right now, or 0 when time only moves on actions.
func get_auto_interval_sec() -> float:
	if sim == null or paused:
		return 0.0
	if auto_play == AutoPlay.FAST:
		return maxf(0.05, controls.auto_tick_fast_interval_sec)
	if auto_play == AutoPlay.PLAY or space_held:
		return maxf(0.05, controls.auto_tick_interval_sec)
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
