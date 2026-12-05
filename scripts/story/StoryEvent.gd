@tool
class_name StoryEvent
extends Resource
## One story beat (`docs/design/events.md`): a trigger, conditions that only read state, chance and limits, a
## presentation, and optional effects applied through the normal state API. `StoryDirector` picks which one plays;
## events present what the rules already decided and never invent outcomes.

## How an event stands against a moment (`check`).
enum Check {
	FAILS, ## A condition other than his sight fails, or the trigger is another.
	UNSEEN, ## Everything passes but `InHisSightCondition`: it happens unseen, is only recorded, and limits ignore it.
	PLAYS, ## Everything passes.
}

## What starts an event. Today's are the combat's (`CombatStorySource`); a calendar or a location source adds its
## own with Phase 5.
enum Trigger {
	PEAK, ## `CombatEvents.Peak`
	STOOD_UP, ## `CombatEvents.StoodUp`
	HEROINE_PIN_STARTED, ## `CombatEvents.PinStarted` (an enemy or a trap)
	TRAP_TRIGGERED, ## `CombatEvents.TrapSprung`
	TICK, ## `CombatSim.tick_completed`
}

@export var event_id: StringName = &""
@export var trigger: Trigger = Trigger.TICK
## Every one must pass (`scripts/story/conditions/`).
@export var conditions: Array[StoryCondition] = []

@export_group("Chance and Limits")
@export_range(0.0, 1.0, 0.01) var chance: float = 1.0
@export var weight: float = 1.0
@export var once_per_save: bool = false
@export var cooldown_ticks: int = 0

@export_group("Presentation")
@export var cutaway: Texture2D = null
## Base localisation key; `ContentGate` picks the level suffix that may be shown.
@export var text_key: String = ""
@export var escalation_level: ContentGateBus.EscalationLevel = ContentGateBus.EscalationLevel.L0_NONE
@export var consent_context: ContentGateBus.ConsentContext = ContentGateBus.ConsentContext.NON_CONSENSUAL
## Pauses the tick clock while the presentation is on screen.
@export var pauses_clock: bool = true

@export_group("Effects")
## Applied in order when the presentation ends (`scripts/story/effects/`).
@export var effects: Array[StoryEffect] = []


## What fired, and the state conditions and effects work on.
class Context:
	var trigger: Trigger
	## The logged event behind the trigger (a `CombatEvents.Peak`, say); null for `TICK`.
	var event: CombatEvent
	## The combat it happens in; null outside combat.
	var sim: CombatSim
	var body: HeroineBody
	## Campaign state; null when no `GameState` is bound (tests).
	var campaign: GameStateBus


## Whether this event can happen now, and whether he would see it.
func check(ctx: Context) -> Check:
	if ctx.trigger != trigger:
		return Check.FAILS
	var seen: bool = true
	for condition in conditions:
		if condition == null or condition.passes(ctx):
			continue
		if condition is InHisSightCondition:
			seen = false
		else:
			return Check.FAILS
	return Check.PLAYS if seen else Check.UNSEEN


## Full-screen art: it plays only in his sight, and every time it happens, seen or not, it is kept for the
## crystal replay (`GameState.replay_events`).
func needs_his_sight() -> bool:
	for condition in conditions:
		if condition is InHisSightCondition:
			return true
	return false


func apply_effects(ctx: Context) -> void:
	for effect in effects:
		if effect != null:
			effect.apply(ctx)
