@tool
class_name GameEvent
extends Resource
## One data-driven event (`docs/design/events.md`): a trigger, conditions that only read state, chance and
## limits, a presentation, and optional effects applied through the normal state API.
## Events present what the rules already decided; they never invent outcomes.

enum Trigger {
	PEAK, ## `CombatEvents.Peak`
	STOOD_UP, ## `CombatEvents.StoodUp`
	HEROINE_PIN_STARTED, ## `CombatEvents.PinStarted` (an enemy or a trap)
	TRAP_TRIGGERED, ## `CombatEvents.TrapSprung`
	TICK, ## `CombatSim.tick_completed`
}

@export var event_id: StringName = &""
@export var trigger: Trigger = Trigger.TICK
## Every one must pass (`scripts/events/conditions/`).
@export var conditions: Array[EventCondition] = []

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
## Applied in order when the presentation ends (`scripts/events/effects/`).
@export var effects: Array[EventEffect] = []


## What fired, and the state conditions and effects work on.
class Context:
	var trigger: Trigger
	## The logged event behind the trigger (a `CombatEvents.Peak`, say); null for `TICK`.
	var event: CombatEvent
	var sim: CombatSim
	var body: HeroineBody
	## Campaign state; null when no `GameState` is bound (tests).
	var campaign: GameStateBus


func conditions_pass(ctx: Context) -> bool:
	if ctx.trigger != trigger:
		return false
	for condition in conditions:
		if condition == null or not condition.passes(ctx):
			return false
	return true


func apply_effects(ctx: Context) -> void:
	for effect in effects:
		if effect != null:
			effect.apply(ctx)
