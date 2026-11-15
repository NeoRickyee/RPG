@tool
class_name SetFlagEffect
extends EventEffect
## Sets a story flag (`GameState.event_flags`). Does nothing without a campaign.

@export var flag: StringName = &""


func apply(ctx: GameEvent.Context) -> void:
	if ctx.campaign != null:
		ctx.campaign.set_flag(flag)
