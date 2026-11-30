@tool
extends BTAction
## Picks a wait: it stays on its tile this action.


func _generate_name() -> String:
	return "Stand still"


func _tick(_delta: float) -> Status:
	blackboard.set_var(SimAgent.ACTION_VAR, WaitAction.new())
	return SUCCESS
