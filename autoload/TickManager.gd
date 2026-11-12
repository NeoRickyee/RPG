class_name TickManagerBus
extends Node
## Real-time tick driver (`TickManager` autoload).
## Holds no game state: the bound `CombatSim` owns units, pins, energy and the tick mode.
## In `STEP_DRIVEN` time only moves on player actions (`CombatSim.spend_player_ticks`). In the two
## real-time modes this node advances the sim on a timer:
## - `RESCUE_AUTO_TICK`: one tick every `rescue_auto_tick_interval_sec` while she comes for him.
## - `OBSERVATION_LOOP`: one tick every `observation_tick_interval_sec` while she is pinned, unless the
##   player pauses it (`[Hold / Loop]`) or turns off `[Auto-Advance]`.

signal tick_mode_changed(new_mode: CombatSim.TickMode)
signal observation_state_changed(grab_state: int, is_hold_loop: bool)
signal observation_encounter_finished(resolution: PinSystem.Resolution)

var sim: CombatSim = null

## `[Auto-Advance]`: when true, OBSERVATION_LOOP advances 1 combat tick every `observation_tick_interval_sec`.
var observation_auto_advance: bool = true
## `[Hold / Loop]`: pauses auto-advance so the current grab state loops on screen (time stands still).
var observation_hold_loop: bool = false
var _rescue_timer_sec: float = 0.0
var _observation_timer_sec: float = 0.0


func bind_sim(p_sim: CombatSim) -> void:
	if sim == p_sim:
		return
	if sim != null:
		sim.tick_mode_changed.disconnect(_on_tick_mode_changed)
		sim.tick_completed.disconnect(_on_tick_completed)
		sim.pin_resolved.disconnect(_on_pin_resolved)
	sim = p_sim
	reset_tick_manager()
	if sim != null:
		sim.tick_mode_changed.connect(_on_tick_mode_changed)
		sim.tick_completed.connect(_on_tick_completed)
		sim.pin_resolved.connect(_on_pin_resolved)


func reset_tick_manager() -> void:
	observation_auto_advance = true
	observation_hold_loop = false
	_rescue_timer_sec = 0.0
	_observation_timer_sec = 0.0


func get_tick_mode() -> CombatSim.TickMode:
	return sim.get_tick_mode() if sim != null else CombatSim.TickMode.STEP_DRIVEN


func _process(delta: float) -> void:
	if sim == null:
		return
	match sim.get_tick_mode():
		CombatSim.TickMode.RESCUE_AUTO_TICK:
			var interval: float = sim.balance.rescue_auto_tick_interval_sec
			_rescue_timer_sec += delta
			while _rescue_timer_sec >= interval and sim.get_tick_mode() == CombatSim.TickMode.RESCUE_AUTO_TICK:
				_rescue_timer_sec -= interval
				sim.advance_tick()
		CombatSim.TickMode.OBSERVATION_LOOP:
			if observation_auto_advance and not observation_hold_loop:
				var interval: float = maxf(0.05, sim.balance.observation_tick_interval_sec)
				_observation_timer_sec += delta
				while _observation_timer_sec >= interval and sim.get_tick_mode() == CombatSim.TickMode.OBSERVATION_LOOP:
					_observation_timer_sec -= interval
					sim.advance_tick()


## `[Advance >> (Space)]` while pinned: advances 1 combat tick immediately and restarts the countdown.
func advance_observation_tick() -> void:
	if sim == null or not sim.pins.is_heroine_pinned():
		return
	_observation_timer_sec = 0.0
	sim.advance_tick()


## `[Hold / Loop]`: freezes time so the current grab state loops.
func toggle_observation_hold_loop() -> void:
	observation_hold_loop = not observation_hold_loop
	_observation_timer_sec = 0.0
	_emit_observation_state()


func set_observation_auto_advance(enabled: bool) -> void:
	observation_auto_advance = enabled
	_observation_timer_sec = 0.0


func _on_tick_mode_changed(new_mode: CombatSim.TickMode) -> void:
	_rescue_timer_sec = 0.0
	_observation_timer_sec = 0.0
	tick_mode_changed.emit(new_mode)
	if new_mode == CombatSim.TickMode.OBSERVATION_LOOP:
		_emit_observation_state()


func _on_tick_completed(_tick_index: int) -> void:
	if sim.pins.is_heroine_pinned():
		_emit_observation_state()


func _on_pin_resolved(resolution: PinSystem.Resolution) -> void:
	observation_encounter_finished.emit(resolution)


func _emit_observation_state() -> void:
	var grab: int = int(sim.gs.get_grab_state()) if sim != null else 0
	observation_state_changed.emit(grab, observation_hold_loop)
