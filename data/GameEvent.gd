@tool
class_name GameEvent
extends Resource
## One data-driven event (`docs/design/events.md`): a trigger, conditions that only read state, chance and
## limits, a presentation, and optional effects applied through the normal state API.
## Events present what the rules already decided; they never invent outcomes.

enum Trigger {
	PEAK, ## `HeroineBody.peak_triggered`
	STOOD_UP, ## `HeroineBody.heroine_stood_up`
	HEROINE_PIN_STARTED, ## `CombatSim.heroine_pin_started` (an enemy or a trap)
	TRAP_TRIGGERED, ## `CombatSim.trap_triggered`
	TICK, ## `CombatSim.tick_completed`
}

## Tri-state condition: ignore, must be true, must be false.
enum Check { ANY, YES, NO }

@export var event_id: StringName = &""
@export var trigger: Trigger = Trigger.TICK

@export_group("Conditions")
@export var heroine_pinned: Check = Check.ANY
@export var heroine_collapsed: Check = Check.ANY
## For `PEAK`: whether it was a muffled `[Hold Close]` Peak.
@export var peak_is_hold_close: Check = Check.ANY
## Highest outfit tier at which the event may fire (4 = any).
@export_range(0, 4) var max_outfit_tier: int = 4
@export var min_chapter_day: int = 1
## For `TRAP_TRIGGERED` / `HEROINE_PIN_STARTED`: only this trap (`&""` = any).
@export var trap_id: StringName = &""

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
@export var add_instability: float = 0.0
@export var spend_mana: float = 0.0
## Bits OR-ed into `GameState.event_flags`.
@export var set_event_flags: int = 0


## What fired: the trigger plus its payload.
class Context:
	var trigger: Trigger
	var sim: CombatSim
	var body: HeroineBody
	## Campaign state; null when no `GameState` is bound (tests).
	var gs: GameStateBus
	var is_muffled_hold: bool = false
	var trap_id: StringName = &""


func conditions_pass(ctx: Context) -> bool:
	if ctx.trigger != trigger:
		return false
	if not _check(heroine_pinned, ctx.sim != null and ctx.sim.pins.is_heroine_pinned()):
		return false
	if not _check(heroine_collapsed, ctx.body.is_heroine_collapsed()):
		return false
	if trigger == Trigger.PEAK and not _check(peak_is_hold_close, ctx.is_muffled_hold):
		return false
	if int(ctx.body.outfit_integrity_tier) > max_outfit_tier:
		return false
	if ctx.gs != null and ctx.gs.chapter_day_index < min_chapter_day:
		return false
	if trap_id != &"" and ctx.trap_id != trap_id:
		return false
	return true


static func _check(check: Check, value: bool) -> bool:
	match check:
		Check.YES:
			return value
		Check.NO:
			return not value
	return true


func apply_effects(body: HeroineBody, gs: GameStateBus = null) -> void:
	if add_instability != 0.0:
		body.add_instability(add_instability)
	if spend_mana > 0.0:
		body.spend_mana(spend_mana)
	if set_event_flags != 0 and gs != null:
		gs.event_flags |= set_event_flags
