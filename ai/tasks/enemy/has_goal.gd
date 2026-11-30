@tool
extends BTCondition
## Succeeds when it has somewhere to go (`EnemyBrain.goal`): a waypoint, a scent origin, a tile to investigate, or
## the last place it saw its target.


func _generate_name() -> String:
	return "Has a goal"


func _tick(_delta: float) -> Status:
	var a := agent as SimAgent
	return SUCCESS if a.brain().goal(a.unit, a.world) != Grid.NO_CELL else FAILURE
