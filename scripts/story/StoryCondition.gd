@tool
class_name StoryCondition
extends Resource
## One check an event makes before it may play (`StoryEvent.conditions`). A condition only reads state. A new
## kind of check is a new script in `conditions/` that overrides `passes`.


func passes(_ctx: StoryEvent.Context) -> bool:
	return true
