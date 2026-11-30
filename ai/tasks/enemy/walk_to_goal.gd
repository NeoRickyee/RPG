@tool
extends BTAction
## Picks a walk toward its goal (`EnemyBrain.walk_to_goal`). Fails when it has none.


func _generate_name() -> String:
	return "Walk to its goal"


func _tick(_delta: float) -> Status:
	var a := agent as SimAgent
	var walk: WalkAction = a.brain().walk_to_goal(a.unit, a.world)
	if walk == null:
		return FAILURE
	blackboard.set_var(SimAgent.ACTION_VAR, walk)
	return SUCCESS
