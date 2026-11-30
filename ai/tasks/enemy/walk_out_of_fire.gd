@tool
extends BTAction
## Picks a walk to the nearest tile that does not burn, dropping whatever it was doing, a fight included.


func _generate_name() -> String:
	return "Walk out of the fire"


func _tick(_delta: float) -> Status:
	blackboard.set_var(SimAgent.ACTION_VAR, WalkAction.out_of_the_fire())
	return SUCCESS
