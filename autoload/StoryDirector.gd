class_name StoryDirectorBus
extends Node
## Picks which story event plays (`StoryDirector` autoload). A source calls `fire(trigger, context)` when something
## happens (`CombatStorySource` in combat). The director collects the events that can happen then, under their
## limits, rolls each one's chance and picks one by weight. One that he would see plays: `story_started`, and its
## effects apply when it finishes. One that happens out of his sight is only recorded for the replay, and does not
## count for its limits, so it still plays live the first time he sees it. Showing it is not the
## director's job: whoever listens to `story_started` presents it. See `docs/design/events.md`.

## A presentation starts. `text_key` is already resolved by `ContentGate` (falls back to `_L0`).
signal story_started(event: StoryEvent, text_key: String)
signal story_finished(event: StoryEvent)

var events: Array[StoryEvent] = []
## Picks the text level that may be shown; null shows `_L0` (tests).
var content_gate: ContentGateBus = null
## Without a presentation UI, finish each event right away (effects still apply).
var auto_finish: bool = true
var rng := RandomNumberGenerator.new()
var current_event: StoryEvent = null

var _current_context: StoryEvent.Context = null
## Tick each event last happened on, for `cooldown_ticks`, in the combat `_cooldown_sim` (ticks count per combat).
var _last_tick: Dictionary[StringName, int] = {}
var _cooldown_sim: CombatSim = null


## Every event in the game (`Catalog.story_events()`); a test sets its own.
func _ready() -> void:
	if events.is_empty():
		events.assign(Catalog.story_events().all)
	if content_gate == null:
		content_gate = get_node_or_null("/root/ContentGate") as ContentGateBus


## Something happened: picks one of the events that can happen now. Returns the one that plays, or null when none
## does (nothing can happen, or what happens is out of his sight).
func fire(trigger: StoryEvent.Trigger, ctx: StoryEvent.Context) -> StoryEvent:
	if current_event != null:
		return null # One presentation at a time
	ctx.trigger = trigger
	var candidates: Array[StoryEvent] = []
	var total_weight: float = 0.0
	for ev in events:
		if ev.check(ctx) == StoryEvent.Check.FAILS or not _limits_pass(ev, ctx):
			continue
		if ev.chance < 1.0 and rng.randf() >= ev.chance:
			continue
		candidates.append(ev)
		total_weight += maxf(0.0, ev.weight)
	if candidates.is_empty():
		return null
	var pick: StoryEvent = candidates[0]
	var roll: float = rng.randf() * total_weight
	for ev in candidates:
		roll -= maxf(0.0, ev.weight)
		if roll <= 0.0:
			pick = ev
			break
	if pick.needs_his_sight() and ctx.campaign != null and not ctx.campaign.replay_events.has(pick.event_id):
		ctx.campaign.replay_events.append(pick.event_id)
	if pick.check(ctx) == StoryEvent.Check.UNSEEN:
		return null
	_count_limits(pick, ctx)
	_play(pick, ctx)
	return pick


## Called by the presentation when it is dismissed or skipped.
func finish_current_event() -> void:
	var ev: StoryEvent = current_event
	if ev == null:
		return
	var ctx: StoryEvent.Context = _current_context
	current_event = null
	_current_context = null
	ev.apply_effects(ctx)
	story_finished.emit(ev)


## `once_per_save` reads the campaign's record (none without a campaign); `cooldown_ticks` the combat's ticks.
func _limits_pass(ev: StoryEvent, ctx: StoryEvent.Context) -> bool:
	if ev.once_per_save and ctx.campaign != null and ctx.campaign.fired_events.has(ev.event_id):
		return false
	if ev.cooldown_ticks > 0 and ctx.sim != null and ctx.sim == _cooldown_sim and _last_tick.has(ev.event_id):
		if ctx.sim.tick_count - _last_tick[ev.event_id] < ev.cooldown_ticks:
			return false
	return true


## An event played: its limits count it.
func _count_limits(ev: StoryEvent, ctx: StoryEvent.Context) -> void:
	if ctx.sim != null:
		if ctx.sim != _cooldown_sim:
			_cooldown_sim = ctx.sim
			_last_tick.clear()
		_last_tick[ev.event_id] = ctx.sim.tick_count
	if ev.once_per_save and ctx.campaign != null:
		ctx.campaign.fired_events[ev.event_id] = true


func _play(ev: StoryEvent, ctx: StoryEvent.Context) -> void:
	current_event = ev
	_current_context = ctx
	var key: String = ev.text_key + "_L0"
	if content_gate != null and not ev.text_key.is_empty():
		key = content_gate.resolve_text_key(ev.text_key, ev.escalation_level, ev.consent_context)
	story_started.emit(ev, key)
	if auto_finish:
		finish_current_event()
