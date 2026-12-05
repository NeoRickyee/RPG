@tool
class_name SpendManaEffect
extends StoryEffect
## `spend_mana(amount)` on her body.

@export var amount: float = 0.0


func apply(ctx: StoryEvent.Context) -> void:
	ctx.body.spend_mana(amount)
