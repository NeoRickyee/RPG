class_name EventDirectorBus
extends Node
## Picks and plays `GameEvent` resources when something happens in combat (`EventDirector` autoload).
## Reads the bound `CombatSim`'s log: a trigger is a kind of `CombatEvent` (`_trigger_context`). For each trigger
## it collects the events whose
## conditions and limits pass, rolls each one's chance, picks one by weight, presents it (pausing the clock
## while a cutaway is up) and then applies its effects. See `docs/design/events.md`.

## A presentation starts. `text_key` is already resolved by `ContentGate` (falls back to `_L0`).
signal event_started(event: GameEvent, text_key: String)
signal event_finished(event: GameEvent)

const EVENTS_DIR: String = "res://data/events/"

var events: Array[GameEvent] = []
var sim: CombatSim = null
## Without a presentation UI, finish each event right away (effects still apply).
var auto_finish: bool = true
var rng := RandomNumberGenerator.new()
var current_event: GameEvent = null

var _tick_manager: TickManagerBus = null
var _content_gate: ContentGateBus = null
var _game_state: GameStateBus = null
var _fired_once: Dictionary = {} ## event_id -> true
var _last_fired_tick: Dictionary = {} ## event_id -> tick


func _ready() -> void:
	if events.is_empty():
		load_events_from_dir(EVENTS_DIR)


func load_events_from_dir(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		var clean: String = file_name.trim_suffix(".remap")
		if clean.ends_with(".tres"):
			var ev := load(dir_path + clean) as GameEvent
			if ev != null:
				events.append(ev)


## `campaign` gives conditions the calendar and effects the event flags (optional in tests).
func bind_sim(p_sim: CombatSim, tm: TickManagerBus = null, gate: ContentGateBus = null, campaign: GameStateBus = null) -> void:
	if sim != null:
		sim.log.logged.disconnect(_on_event_logged)
		sim.tick_completed.disconnect(_on_tick_completed)
	sim = p_sim
	_tick_manager = tm
	_content_gate = gate
	_game_state = campaign
	if sim != null:
		sim.log.logged.connect(_on_event_logged)
		sim.tick_completed.connect(_on_tick_completed)


## Fires `trigger` and returns the event that played, or null.
func fire(ctx: GameEvent.Context) -> GameEvent:
	if current_event != null:
		return null # One presentation at a time
	var candidates: Array[GameEvent] = []
	var total_weight: float = 0.0
	for ev in events:
		if not ev.conditions_pass(ctx) or not _limits_pass(ev):
			continue
		if ev.chance < 1.0 and rng.randf() >= ev.chance:
			continue
		candidates.append(ev)
		total_weight += maxf(0.0, ev.weight)
	if candidates.is_empty():
		return null
	var pick: GameEvent = candidates[0]
	var roll: float = rng.randf() * total_weight
	for ev in candidates:
		roll -= maxf(0.0, ev.weight)
		if roll <= 0.0:
			pick = ev
			break
	_play(pick)
	return pick


## Called by the presentation UI when a cutaway is dismissed or skipped.
func finish_current_event() -> void:
	var ev: GameEvent = current_event
	if ev == null:
		return
	current_event = null
	if ev.pauses_clock and _tick_manager != null:
		_tick_manager.set_paused(false)
	if sim != null:
		ev.apply_effects(sim.body, _game_state)
	event_finished.emit(ev)


func _limits_pass(ev: GameEvent) -> bool:
	if ev.once_per_save and _fired_once.has(ev.event_id):
		return false
	if ev.cooldown_ticks > 0 and _last_fired_tick.has(ev.event_id) and sim != null:
		if sim.tick_count - int(_last_fired_tick[ev.event_id]) < ev.cooldown_ticks:
			return false
	return true


func _play(ev: GameEvent) -> void:
	current_event = ev
	_fired_once[ev.event_id] = true
	if sim != null:
		_last_fired_tick[ev.event_id] = sim.tick_count
	if ev.pauses_clock and _tick_manager != null:
		_tick_manager.set_paused(true)
	var key: String = ev.text_key + "_L0"
	if _content_gate != null and not ev.text_key.is_empty():
		key = _content_gate.resolve_text_key(ev.text_key, ev.escalation_level, ev.consent_context)
	event_started.emit(ev, key)
	if auto_finish:
		finish_current_event()


func _context(trigger: GameEvent.Trigger) -> GameEvent.Context:
	var ctx := GameEvent.Context.new()
	ctx.trigger = trigger
	ctx.sim = sim
	ctx.body = sim.body
	ctx.gs = _game_state
	return ctx


## The trigger a logged event stands for, with what conditions need to know about it; null when it is none.
## A new trigger is a new branch here and a new `GameEvent.Trigger`.
func _trigger_context(event: CombatEvent) -> GameEvent.Context:
	if event is CombatEvents.TrapSprung:
		var ctx := _context(GameEvent.Trigger.TRAP_TRIGGERED)
		ctx.trap_id = (event as CombatEvents.TrapSprung).trap_id
		return ctx
	if event is CombatEvents.PinStarted:
		var ctx := _context(GameEvent.Trigger.HEROINE_PIN_STARTED)
		ctx.trap_id = (event as CombatEvents.PinStarted).trap_id
		return ctx
	if event is CombatEvents.Peak:
		var ctx := _context(GameEvent.Trigger.PEAK)
		ctx.is_muffled_hold = (event as CombatEvents.Peak).is_muffled_hold
		return ctx
	if event is CombatEvents.StoodUp:
		return _context(GameEvent.Trigger.STOOD_UP)
	return null


func _on_event_logged(event: CombatEvent) -> void:
	var ctx: GameEvent.Context = _trigger_context(event)
	if ctx != null:
		fire(ctx)


func _on_tick_completed(_tick_index: int, _events: Array[CombatEvent]) -> void:
	fire(_context(GameEvent.Trigger.TICK))
