@tool
class_name PeakKindCondition
extends StoryCondition
## The Peak that fired the trigger was (or was not) a muffled `[Hold Close]` Peak. Fails on any other trigger.

@export var is_hold_close: bool = true


func passes(ctx: StoryEvent.Context) -> bool:
	var peak := ctx.event as CombatEvents.Peak
	return peak != null and peak.is_muffled_hold == is_hold_close
