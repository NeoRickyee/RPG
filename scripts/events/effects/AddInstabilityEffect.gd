@tool
class_name AddInstabilityEffect
extends EventEffect
## `add_instability(amount)` on her body (negative calms her).

@export var amount: float = 0.0


func apply(ctx: GameEvent.Context) -> void:
	ctx.body.add_instability(amount)
