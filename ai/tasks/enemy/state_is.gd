@tool
extends BTCondition
## Succeeds while the enemy is in `state` (stealth.md, Detection).

@export var state: Enemy.State = Enemy.State.ALERT


func _generate_name() -> String:
	return "State is %s" % Enemy.State.keys()[state]


func _tick(_delta: float) -> Status:
	return SUCCESS if (agent as SimAgent).unit.state == state else FAILURE
