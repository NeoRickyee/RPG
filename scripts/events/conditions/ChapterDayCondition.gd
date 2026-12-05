@tool
class_name ChapterDayCondition
extends EventCondition
## It is at least day `min_day` of the chapter. Passes when no campaign is bound (a combat run on its own).

@export var min_day: int = 1


func passes(ctx: GameEvent.Context) -> bool:
	return ctx.campaign == null or ctx.campaign.calendar.day_index >= min_day
