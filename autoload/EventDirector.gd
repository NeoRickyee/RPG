class_name EventDirectorBus
extends Node
## Picks and plays `GameEvent` resources when something happens in combat (`EventDirector` autoload).
## Reads the bound `CombatSim`'s log: a trigger is a kind of `CombatEvent` (`_trigger_of`). For each trigger it
## collects the events whose conditions and limits pass, rolls each one's chance, picks one by weight, presents
## it (pausing the clock while a cutaway is up) and then applies its effects. See `docs/design/events.md`.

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
var _current_context: GameEvent.Context = null
## `once_per_save` events that have played, kept here only while no campaign is bound (it keeps and saves them).
var _fired_without_campaign: Dictionary[StringName, bool] = {}
## Tick each event last played on in this combat, for `cooldown_ticks`.
var _last_fired_tick: Dictionary[StringName, int] = {}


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
	_last_fired_tick.clear() # Ticks are counted per combat
	_tick_manager = tm
	_content_gate = gate
	_game_state = campaign
	if sim != null:
		sim.log.logged.connect(_on_event_logged)
		sim.tick_completed.connect(_on_tick_completed)


## Plays one of the events `ctx` allows and returns it, or null when none plays.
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
	_play(pick, ctx)
	return pick


## Called by the presentation UI when a cutaway is dismissed or skipped.
func finish_current_event() -> void:
	var ev: GameEvent = current_event
	if ev == null:
		return
	var ctx: GameEvent.Context = _current_context
	current_event = null
	_current_context = null
	if ev.pauses_clock and _tick_manager != null:
		_tick_manager.set_paused(false)
	ev.apply_effects(ctx)
	event_finished.emit(ev)


func _limits_pass(ev: GameEvent) -> bool:
	if ev.once_per_save and _fired_once().has(ev.event_id):
		return false
	if ev.cooldown_ticks > 0 and _last_fired_tick.has(ev.event_id):
		if sim.tick_count - _last_fired_tick[ev.event_id] < ev.cooldown_ticks:
			return false
	return true


## The `once_per_save` events that have played: the campaign's record, which is saved.
func _fired_once() -> Dictionary[StringName, bool]:
	return _game_state.fired_events if _game_state != null else _fired_without_campaign


func _play(ev: GameEvent, ctx: GameEvent.Context) -> void:
	current_event = ev
	_current_context = ctx
	if ev.once_per_save:
		_fired_once()[ev.event_id] = true
	_last_fired_tick[ev.event_id] = sim.tick_count
	if ev.pauses_clock and _tick_manager != null:
		_tick_manager.set_paused(true)
	var key: String = ev.text_key + "_L0"
	if _content_gate != null and not ev.text_key.is_empty():
		key = _content_gate.resolve_text_key(ev.text_key, ev.escalation_level, ev.consent_context)
	event_started.emit(ev, key)
	if auto_finish:
		finish_current_event()


func _context(trigger: GameEvent.Trigger, event: CombatEvent = null) -> GameEvent.Context:
	var ctx := GameEvent.Context.new()
	ctx.trigger = trigger
	ctx.event = event
	ctx.sim = sim
	ctx.body = sim.body
	ctx.campaign = _game_state
	return ctx


## The trigger a logged event stands for, or -1 when it is none. A new trigger is a new line here and a new
## `GameEvent.Trigger`; conditions read the event itself from the context.
func _trigger_of(event: CombatEvent) -> int:
	if event is CombatEvents.TrapSprung:
		return GameEvent.Trigger.TRAP_TRIGGERED
	if event is CombatEvents.PinStarted:
		return GameEvent.Trigger.HEROINE_PIN_STARTED
	if event is CombatEvents.Peak:
		return GameEvent.Trigger.PEAK
	if event is CombatEvents.StoodUp:
		return GameEvent.Trigger.STOOD_UP
	return -1


func _on_event_logged(event: CombatEvent) -> void:
	var trigger: int = _trigger_of(event)
	if trigger >= 0:
		fire(_context(trigger as GameEvent.Trigger, event))


func _on_tick_completed(_tick_index: int, _events: Array[CombatEvent]) -> void:
	fire(_context(GameEvent.Trigger.TICK))
