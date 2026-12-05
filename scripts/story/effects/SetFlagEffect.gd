@tool
class_name SetFlagEffect
extends StoryEffect
## Sets a story flag (`GameState.event_flags`). Does nothing without a campaign.

@export var flag: StringName = &""


func apply(ctx: StoryEvent.Context) -> void:
	if ctx.campaign != null:
		ctx.campaign.set_flag(flag)
