@tool
extends BTCondition
## Succeeds while a hold, or a fight its kind stands in (`EnemyType.fight_holds_in_place`), keeps it on its tile.


func _generate_name() -> String:
	return "Held in place"


func _tick(_delta: float) -> Status:
	var a := agent as SimAgent
	return SUCCESS if a.brain().is_held_in_place(a.unit, a.world) else FAILURE
