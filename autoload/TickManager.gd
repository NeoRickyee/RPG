class_name TickManagerBus
extends Node
## Step-Tick and Action Energy Accumulator Engine (`TickManager.gd` Autoload).
## Switches automatically between `STEP_DRIVEN`, `RESCUE_AUTO_TICK` (0.35s/tick),
## and `OBSERVATION_LOOP` (hands-free real-time combat ticks while the heroine is pinned).
##
## Pin resolution is purely mechanical: each tick adds `pin_instability_per_tick` through
## `GameState.process_combat_tick()`. The pin ends when (a) instability reaches 100% and she Peaks,
## or (b) she self-unpins while her outfit is TIER_3 or better. The protagonist cannot shove the attacker off:
## his only tool is the Resonance Crystal, whose mana can lift her back to TIER_3 so she breaks free herself.

var _injected_game_state: GameStateBus = null
var _bound_game_state: GameStateBus = null


func set_game_state_override(gs: GameStateBus) -> void:
	_injected_game_state = gs
	_bind_game_state(gs)


func _bind_game_state(gs: GameStateBus) -> void:
	if _bound_game_state == gs:
		return
	if _bound_game_state != null and _bound_game_state.peak_triggered.is_connected(_on_peak_triggered):
		_bound_game_state.peak_triggered.disconnect(_on_peak_triggered)
	_bound_game_state = gs
	if gs != null and not gs.peak_triggered.is_connected(_on_peak_triggered):
		gs.peak_triggered.connect(_on_peak_triggered)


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
signal observation_state_changed(grab_state: int, is_hold_loop: bool)
signal observation_encounter_finished(resolution: PinResolution)

## How an active pin on the heroine ended.
enum PinResolution {
	PEAK = 0, ## Instability reached 100% -> Peak incapacitates the pinning enemy (fail-forward)
	SELF_UNPIN = 1, ## She spent mana to break free (TIER_3+) -> attacker is locked into a Hard Fight
}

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
## Combat ticks elapsed in the current pin (drives only the self-unpin delay).
var heroine_pin_ticks: int = 0
## `[Auto-Advance]`: when true, OBSERVATION_LOOP advances 1 combat tick every `observation_tick_interval_sec`.
var observation_auto_advance: bool = true
## `[Hold / Loop]`: pauses auto-advance so the current grab state loops on screen (time stands still).
var observation_hold_loop: bool = false
var _observation_timer_sec: float = 0.0


func _ready() -> void:
	reset_tick_manager()
	if _injected_game_state == null:
		_bind_game_state(_gs())


func reset_tick_manager() -> void:
	current_mode = TickMode.STEP_DRIVEN
	combat_tick_count = 0
	_actors.clear()
	is_protagonist_restrained = false
	_rescue_timer_sec = 0.0
	is_heroine_pinned = false
	heroine_pin_ticks = 0
	observation_auto_advance = true
	observation_hold_loop = false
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
			if observation_auto_advance and not observation_hold_loop:
				var interval: float = maxf(0.05, gs.balance.observation_tick_interval_sec)
				_observation_timer_sec += delta
				while _observation_timer_sec >= interval and current_mode == TickMode.OBSERVATION_LOOP:
					_observation_timer_sec -= interval
					advance_combat_tick()


# ==============================================================================
# Actor Registration & 100-Point Action Energy Accumulator (Section 5.1)
# ==============================================================================

## Registers or updates an actor in the 100-Point Action Energy Accumulator.
## Note: In our energy system, each combat tick grants `base_tick_energy_threshold` (100 energy),
## and an action consumes `action_energy_cost` (values come from `BalanceConfig`).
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
		gs.process_combat_tick() # May Peak via pin instability -> `_on_peak_triggered` ends the pin
		energy_grant = gs.balance.base_tick_energy_threshold
		_evaluate_self_unpin(gs)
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
## - In `OBSERVATION_LOOP`, any player action advances 1 combat tick (`[Advance >>]`); the pin itself only
##   ends through Peak or self-unpin. (`_interrupt_presentation` is reserved for the Phase 3 portrait dock.)
func request_player_step(_interrupt_presentation: bool = false, ticks_to_advance: int = 1) -> void:
	var count: int = maxi(1, ticks_to_advance)
	if current_mode == TickMode.OBSERVATION_LOOP:
		for _i in range(count):
			if not is_heroine_pinned:
				break
			advance_observation_tick()
		return

	if current_mode == TickMode.STEP_DRIVEN:
		for _i in range(count):
			if current_mode == TickMode.STEP_DRIVEN:
				advance_combat_tick()


## Called when the protagonist moves (`WASD`) while the heroine is pinned in `OBSERVATION_LOOP`:
## each step advances combat ticks exactly like waiting, so pin instability keeps rising.
func advance_ticks_while_pinned(ticks_to_advance: int = 1) -> void:
	var count: int = maxi(1, ticks_to_advance)
	for _i in range(count):
		if not is_heroine_pinned:
			break
		advance_combat_tick()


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
func start_observation_loop() -> void:
	is_heroine_pinned = true
	heroine_pin_ticks = 0
	var gs: GameStateBus = _gs()
	if gs != null:
		gs.is_being_harassed = true
		gs._recalculate_invariant_and_telemetry()
	_observation_timer_sec = 0.0
	_evaluate_execution_mode()
	_emit_observation_state()


## One-hand UI control `[Advance >> (Space)]`: advances 1 combat tick immediately.
func advance_observation_tick() -> void:
	if not is_heroine_pinned:
		return
	_observation_timer_sec = 0.0
	advance_combat_tick()


## One-hand UI control `[Hold / Loop]`: freezes time so the current grab state loops.
func toggle_observation_hold_loop() -> void:
	observation_hold_loop = not observation_hold_loop
	_observation_timer_sec = 0.0
	_emit_observation_state()


func set_observation_auto_advance(enabled: bool) -> void:
	observation_auto_advance = enabled
	_observation_timer_sec = 0.0


func exit_observation_loop(resolution: PinResolution) -> void:
	if not is_heroine_pinned and current_mode != TickMode.OBSERVATION_LOOP:
		return
	is_heroine_pinned = false
	heroine_pin_ticks = 0
	var gs: GameStateBus = _gs()
	if gs != null:
		gs.is_being_harassed = false
		gs._recalculate_invariant_and_telemetry()
	_observation_timer_sec = 0.0
	# Switch mode before notifying, so a listener that chains a new pin (Enemy #2 during
	# recovery_cooldown) re-enters OBSERVATION_LOOP cleanly.
	_evaluate_execution_mode()
	observation_encounter_finished.emit(resolution)


## Fail-Forward Peak Resolution (Zero Game Over, Zero Knockback):
## Any Peak while pinned ends the pin. The listener incapacitates only the pinning enemy; if the
## protagonist is also restrained (Double-Pin), mode falls through to `RESCUE_AUTO_TICK`.
func _on_peak_triggered(_is_muffled_hold: bool, _bloom_radius_tiles: float) -> void:
	if is_heroine_pinned:
		exit_observation_loop(PinResolution.PEAK)


## Re-checks the self-unpin rule immediately (e.g. right after a Crystal hand-off restored her mana).
func try_self_unpin_now() -> bool:
	var gs: GameStateBus = _gs()
	if gs == null or not is_heroine_pinned or not gs.can_heroine_self_unpin(heroine_pin_ticks):
		return false
	if gs.perform_self_unpin():
		exit_observation_loop(PinResolution.SELF_UNPIN)
	return true


## Counts pin ticks and lets the heroine break free on her own while her outfit is still TIER_3+.
func _evaluate_self_unpin(gs: GameStateBus) -> void:
	if not is_heroine_pinned:
		return
	heroine_pin_ticks += 1
	if gs.can_heroine_self_unpin(heroine_pin_ticks):
		if gs.perform_self_unpin():
			exit_observation_loop(PinResolution.SELF_UNPIN)
		# Otherwise the spend itself caused a Peak, already resolved by `_on_peak_triggered`.
	elif is_heroine_pinned:
		_emit_observation_state()


func _emit_observation_state() -> void:
	var gs: GameStateBus = _gs()
	var grab: int = int(gs.get_grab_state()) if gs != null else 0
	observation_state_changed.emit(grab, observation_hold_loop)


func _evaluate_execution_mode() -> void:
	if is_heroine_pinned:
		set_tick_mode(TickMode.OBSERVATION_LOOP)
	elif is_protagonist_restrained:
		set_tick_mode(TickMode.RESCUE_AUTO_TICK)
	else:
		set_tick_mode(TickMode.STEP_DRIVEN)
