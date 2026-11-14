class_name WaitAction
extends Action
## Do nothing. For the protagonist it passes one tick; for an AI unit it ends the turn.


func _init() -> void:
	ends_turn = true
