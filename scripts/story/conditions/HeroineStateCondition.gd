@tool
class_name HeroineStateCondition
extends StoryCondition
## She is (or is not) pinned or down after a Peak right now, in a combat.

enum State { PINNED, COLLAPSED }

@export var state: State = State.PINNED
## Untick for "she is not".
@export var expected: bool = true


func passes(ctx: StoryEvent.Context) -> bool:
	if ctx.sim == null:
		return not expected # Out of combat she is neither
	var actual: bool = ctx.sim.condition.is_down if state == State.COLLAPSED else ctx.sim.pins.is_held(ctx.sim.heroine)
	return actual == expected
