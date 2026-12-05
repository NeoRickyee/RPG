class_name CombatStorySource
extends RefCounted
## What a combat tells the `StoryDirector`: a trigger for each kind of logged event that stands for one
## (`_trigger_of`) and one for every tick, with the combat in the context. It also pauses the combat's clock while
## an event that asks for it is on screen. The combat scene makes one per combat and lets it go (`unbind`) when
## the combat ends.

var sim: CombatSim
var director: StoryDirectorBus
var _clock: TickManager
var _campaign: GameStateBus


## `clock` is paused during events (optional); `campaign` gives conditions the calendar and flags (optional).
func _init(p_sim: CombatSim, p_director: StoryDirectorBus, p_clock: TickManager = null, p_campaign: GameStateBus = null) -> void:
	sim = p_sim
	director = p_director
	_clock = p_clock
	_campaign = p_campaign
	sim.log.logged.connect(_on_event_logged)
	sim.tick_completed.connect(_on_tick_completed)
	director.story_started.connect(_on_story_started)
	director.story_finished.connect(_on_story_finished)


## The combat is over: it tells the director nothing more.
func unbind() -> void:
	sim.log.logged.disconnect(_on_event_logged)
	sim.tick_completed.disconnect(_on_tick_completed)
	director.story_started.disconnect(_on_story_started)
	director.story_finished.disconnect(_on_story_finished)


## The trigger a logged event stands for, or -1 when it is none. A new trigger is a new line here and a new
## `StoryEvent.Trigger`; conditions read the event itself from the context.
static func _trigger_of(event: CombatEvent) -> int:
	if event is CombatEvents.TrapSprung:
		return StoryEvent.Trigger.TRAP_TRIGGERED
	if event is CombatEvents.PinStarted:
		return StoryEvent.Trigger.HEROINE_PIN_STARTED
	if event is CombatEvents.Peak:
		return StoryEvent.Trigger.PEAK
	if event is CombatEvents.StoodUp:
		return StoryEvent.Trigger.STOOD_UP
	return -1


func _context(event: CombatEvent = null) -> StoryEvent.Context:
	var ctx := StoryEvent.Context.new()
	ctx.event = event
	ctx.sim = sim
	ctx.body = sim.body
	ctx.campaign = _campaign
	return ctx


func _on_event_logged(event: CombatEvent) -> void:
	var trigger: int = _trigger_of(event)
	if trigger >= 0:
		director.fire(trigger as StoryEvent.Trigger, _context(event))


func _on_tick_completed(_tick_index: int, _events: Array[CombatEvent]) -> void:
	director.fire(StoryEvent.Trigger.TICK, _context())


func _on_story_started(event: StoryEvent, _text_key: String) -> void:
	if event.pauses_clock and _clock != null:
		_clock.set_paused(true)


func _on_story_finished(event: StoryEvent) -> void:
	if event.pauses_clock and _clock != null:
		_clock.set_paused(false)
