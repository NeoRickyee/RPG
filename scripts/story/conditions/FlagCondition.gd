@tool
class_name FlagCondition
extends StoryCondition
## A story flag is (or is not) set (`GameState.event_flags`). Without a campaign no flag is set.

@export var flag: StringName = &""
## Untick for "the flag is not set".
@export var expected: bool = true


func passes(ctx: StoryEvent.Context) -> bool:
	return (ctx.campaign != null and ctx.campaign.has_flag(flag)) == expected
