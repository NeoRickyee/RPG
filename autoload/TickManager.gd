class_name TickManagerBus
extends Node
## Step-Tick and Action Energy Accumulator Engine (`TickManager.gd` Autoload).
## Switches automatically between `STEP_DRIVEN`, `RESCUE_AUTO_TICK` (0.35s/tick),
## and `OBSERVATION_LOOP` (hands-free real-time stage progression with Peak fail-forward).

var _injected_game_state: GameStateBus = null


func set_game_state_override(gs: GameStateBus) -> void:
	_injected_game_state = gs


func _gs() -> GameStateBus:
	if _injected_game_state != null:
		return _injected_game_state
	if is_inside_tree():
		var node: Node = get_tree().root.get_node_or_null("GameState")
		if node is GameStateBus:
			return node as GameStateBus
	return null

# ==============================================================================
# Enums & Signals
# ==============================================================================

enum TickMode {
	STEP_DRIVEN = 0,
	RESCUE_AUTO_TICK = 1,
	OBSERVATION_LOOP = 2,
}

signal tick_mode_changed(new_mode: TickMode)
signal combat_tick_started(tick_index: int)
signal entity_action_ready(actor_id: StringName, remaining_energy: int)
signal combat_tick_completed(tick_index: int)
signal observation_stage_changed(current_stage: int, is_locked: bool)
signal observation_encounter_finished(resolved_via_peak: bool)

# ==============================================================================
# State Variables
# ==============================================================================

var current_mode: TickMode = TickMode.STEP_DRIVEN
var combat_tick_count: int = 0

## Registered actors on the 1x1 logical grid:
## `actor_id -> { "energy": int, "cost_per_action": int }`
var _actors: Dictionary = {}

## Rescue Auto-Tick state (`0.35s / tick` while protagonist is restrained)
var is_protagonist_restrained: bool = false
var _rescue_timer_sec: float = 0.0

## Observation Loop state (hands-free real-time portrait/pixel looping)
var is_heroine_pinned: bool = false
var observation_stage: int = 1 ## Stages 1..3 (Stage 3 = Peak -> incapacitates pinning enemy)
var observation_max_stage: int = 3
var observation_auto_advance: bool = true
var observation_lock_stage: bool = false
var _observation_timer_sec: float = 0.0


func _ready() -> void:
	reset_tick_manager()


func reset_tick_manager() -> void:
	current_mode = TickMode.STEP_DRIVEN
	combat_tick_count = 0
	_actors.clear()
	is_protagonist_restrained = false
	_rescue_timer_sec = 0.0
	is_heroine_pinned = false
	observation_stage = 1
	observation_max_stage = 3
	observation_auto_advance = true
	observation_lock_stage = false
	_observation_timer_sec = 0.0


func _process(delta: float) -> void:
	var gs: GameStateBus = _gs()
	if gs == null:
		return
	match current_mode:
		TickMode.RESCUE_AUTO_TICK:
			var interval: float = gs.balance.rescue_auto_tick_interval_sec
			_rescue_timer_sec += delta
			while _rescue_timer_sec >= interval and current_mode == TickMode.RESCUE_AUTO_TICK:
				_rescue_timer_sec -= interval
				advance_combat_tick()

		TickMode.OBSERVATION_LOOP:
			if observation_auto_advance and not observation_lock_stage:
				var stage_duration: float = gs.balance.observation_auto_advance_sec
				_observation_timer_sec += delta
				if _observation_timer_sec >= stage_duration:
					_observation_timer_sec = 0.0
					advance_observation_stage()


# ==============================================================================
# Actor Registration & 100-Point Action Energy Accumulator (Section 5.1)
# ==============================================================================

## Registers or updates an actor in the 100-Point Action Energy Accumulator.
## Note: In our energy system, each combat tick grants `base_tick_energy_threshold` (100 energy),
## and an action consumes `action_energy_cost` (e.g. Walk=100, Crouch=150, Sprint=50, Heroine=80).
func register_actor(actor_id: StringName, action_energy_cost: int, initial_energy: int = 0) -> void:
	_actors[actor_id] = {
		"energy": initial_energy,
		"cost": maxi(1, action_energy_cost),
	}


func set_actor_energy_cost(actor_id: StringName, action_energy_cost: int) -> void:
	if _actors.has(actor_id):
		_actors[actor_id]["cost"] = maxi(1, action_energy_cost)


func unregister_actor(actor_id: StringName) -> void:
	_actors.erase(actor_id)


func get_actor_energy(actor_id: StringName) -> int:
	if not _actors.has(actor_id):
		return 0
	return int(_actors[actor_id]["energy"])


func set_actor_energy(actor_id: StringName, energy: int) -> void:
	if _actors.has(actor_id):
		_actors[actor_id]["energy"] = maxi(0, energy)


## Returns how many actions (`1` or `2` for an `80-Energy` actor) `actor_id` will execute on the next combat tick.
func get_actor_actions_next_tick(actor_id: StringName) -> int:
	if not _actors.has(actor_id):
		return 0
	var gs: GameStateBus = _gs()
	var energy_grant: int = gs.balance.base_tick_energy_threshold if gs != null else 100
	var entry: Dictionary = _actors[actor_id]
	var next_energy: int = int(entry["energy"]) + energy_grant
	var action_cost: int = maxi(1, int(entry["cost"]))
	return next_energy / action_cost


## Advances 1 discrete combat tick (`+100 Energy Units` to all registered actors).
func advance_combat_tick() -> void:
	combat_tick_count += 1
	combat_tick_started.emit(combat_tick_count)

	var gs: GameStateBus = _gs()
	var energy_grant: int = 100
	if gs != null:
		gs.process_combat_tick()
		energy_grant = gs.balance.base_tick_energy_threshold
	var actor_ids: Array = _actors.keys()
	for raw_id in actor_ids:
		var actor_id: StringName = raw_id as StringName
		if not _actors.has(actor_id):
			continue
		var entry: Dictionary = _actors[actor_id]
		var current_energy: int = int(entry["energy"]) + energy_grant
		var action_cost: int = int(entry["cost"])
		while current_energy >= action_cost:
			current_energy -= action_cost
			entry["energy"] = current_energy
			entity_action_ready.emit(actor_id, current_energy)
			current_energy = int(entry["energy"])
		entry["energy"] = current_energy

	combat_tick_completed.emit(combat_tick_count)


## Called when the protagonist moves (`WASD`), uses an item (`1-6`), or waits (`Space`).
## - Standing walk advances `1` combat tick (`100` Energy).
## - Crouching walk advances `2` combat ticks (`200` Energy, i.e., `0.5 tiles/tick`).
## - If currently in `OBSERVATION_LOOP`:
##   - `interrupt_observation_if_active == true` (melee rescue or rescue item) exits observation immediately.
##   - Otherwise, pressing `Space` (`wait_tick`) advances the observation stage (`[Next Stage >>]`).
func request_player_step(interrupt_observation_if_active: bool = false, ticks_to_advance: int = 1) -> void:
	var count: int = maxi(1, ticks_to_advance)
	if current_mode == TickMode.OBSERVATION_LOOP:
		if interrupt_observation_if_active:
			exit_observation_loop(false)
			for _i in range(count):
				if current_mode == TickMode.STEP_DRIVEN:
					advance_combat_tick()
			return
		else:
			advance_observation_stage()
			return

	if current_mode == TickMode.STEP_DRIVEN:
		for _i in range(count):
			if current_mode == TickMode.STEP_DRIVEN:
				advance_combat_tick()


## Called when the protagonist moves (`WASD`) while the heroine is pinned in `OBSERVATION_LOOP`:
## Advances combat ticks (which increments her pin instability by `+15.0/tick` toward `100%` Peak)
## without instantly skipping observation stages in 2 steps!
func advance_ticks_while_pinned(ticks_to_advance: int = 1) -> void:
	var count: int = maxi(1, ticks_to_advance)
	for _i in range(count):
		if not is_heroine_pinned:
			break
		advance_combat_tick()
		var gs: GameStateBus = _gs()
		if gs != null and is_heroine_pinned:
			if gs.instability_gauge >= 70.0 and observation_stage < 2:
				observation_stage = 2
				observation_stage_changed.emit(observation_stage, observation_lock_stage)


# ==============================================================================
# Automatic Mode Switching & Fail-Forward Anti-Deadlock Resolution
# ==============================================================================

func set_tick_mode(new_mode: TickMode) -> void:
	if current_mode == new_mode:
		return
	current_mode = new_mode
	_rescue_timer_sec = 0.0
	_observation_timer_sec = 0.0
	tick_mode_changed.emit(current_mode)


## Triggered when an enemy pins/restrains the protagonist.
## Switches to `RESCUE_AUTO_TICK` (unless heroine is also pinned, which resolves via her Peak first).
func set_protagonist_restrained(restrained: bool) -> void:
	is_protagonist_restrained = restrained
	_evaluate_execution_mode()


## Triggered when the heroine enters a pin/trap encounter.
func start_observation_loop(max_stage: int = 3) -> void:
	is_heroine_pinned = true
	var gs: GameStateBus = _gs()
	if gs != null:
		gs.is_being_harassed = true
	observation_stage = 1
	observation_max_stage = maxi(1, max_stage)
	_observation_timer_sec = 0.0
	_evaluate_execution_mode()
	observation_stage_changed.emit(observation_stage, observation_lock_stage)


## One-hand UI control: `[Next Stage >> (Space)]` or automatic timer progression.
## Reaching Stage 3 (`Peak`) triggers Fail-Forward Enemy Incapacitation (0 knockback),
## resets `instability_gauge` to 40.0%, and transitions out of the pin.
func advance_observation_stage() -> void:
	if not is_heroine_pinned:
		return
	_observation_timer_sec = 0.0
	if observation_stage < observation_max_stage:
		observation_stage += 1
		observation_stage_changed.emit(observation_stage, observation_lock_stage)
		if observation_stage >= observation_max_stage:
			_resolve_observation_peak_fail_forward()
	else:
		_resolve_observation_peak_fail_forward()


func toggle_observation_lock_stage() -> void:
	observation_lock_stage = not observation_lock_stage
	_observation_timer_sec = 0.0
	observation_stage_changed.emit(observation_stage, observation_lock_stage)


func set_observation_auto_advance(enabled: bool) -> void:
	observation_auto_advance = enabled
	_observation_timer_sec = 0.0


func exit_observation_loop(resolved_via_peak: bool) -> void:
	if not is_heroine_pinned and current_mode != TickMode.OBSERVATION_LOOP:
		return
	is_heroine_pinned = false
	var gs: GameStateBus = _gs()
	if gs != null:
		gs.is_being_harassed = false
	_observation_timer_sec = 0.0
	observation_encounter_finished.emit(resolved_via_peak)
	_evaluate_execution_mode()


## Fail-Forward Peak Resolution (Zero Game Over, Zero Knockback):
## Incapacitates the 1 pinning enemy, triggers complex mana recovery (`-x% mana_total + y% mana_max`),
## resets `instability_gauge` to 40.0%, and if the protagonist is also restrained (Double-Pin),
## automatically transitions to `RESCUE_AUTO_TICK` so she charges over to free him.
func _resolve_observation_peak_fail_forward() -> void:
	var gs: GameStateBus = _gs()
	if gs != null:
		gs.trigger_peak(false, true)
	exit_observation_loop(true)


func _evaluate_execution_mode() -> void:
	if is_heroine_pinned:
		set_tick_mode(TickMode.OBSERVATION_LOOP)
	elif is_protagonist_restrained:
		set_tick_mode(TickMode.RESCUE_AUTO_TICK)
	else:
		set_tick_mode(TickMode.STEP_DRIVEN)
