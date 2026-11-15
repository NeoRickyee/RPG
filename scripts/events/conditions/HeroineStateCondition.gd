@tool
class_name HeroineStateCondition
extends EventCondition
## She is (or is not) pinned or collapsed right now.

enum State { PINNED, COLLAPSED }

@export var state: State = State.PINNED
## Untick for "she is not".
@export var expected: bool = true


func passes(ctx: GameEvent.Context) -> bool:
	var actual: bool = ctx.body.is_heroine_collapsed() if state == State.COLLAPSED else ctx.body.is_heroine_pinned()
	return actual == expected
