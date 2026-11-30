@tool
extends BTAction
## Not walking: the free turn it may take (`EnemyBrain.idle_action`), or nothing. Always succeeds.


func _generate_name() -> String:
	return "Look, or rest"


func _tick(_delta: float) -> Status:
	var a := agent as SimAgent
	blackboard.set_var(SimAgent.ACTION_VAR, a.brain().idle_action(a.unit, a.world))
	return SUCCESS
