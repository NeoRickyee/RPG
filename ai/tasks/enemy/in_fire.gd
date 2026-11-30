@tool
extends BTCondition
## Succeeds while the enemy stands in fire and holds nobody (`WorldView.is_in_fire`).


func _generate_name() -> String:
	return "In fire"


func _tick(_delta: float) -> Status:
	var a := agent as SimAgent
	return SUCCESS if a.world.is_in_fire(a.unit) and not a.world.pins.is_holding(a.unit) else FAILURE
