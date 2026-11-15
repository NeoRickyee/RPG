@tool
class_name EventCondition
extends Resource
## One check an event makes before it may play (`GameEvent.conditions`). A condition only reads state. A new
## kind of check is a new script in `conditions/` that overrides `passes`.


func passes(_ctx: GameEvent.Context) -> bool:
	return true
