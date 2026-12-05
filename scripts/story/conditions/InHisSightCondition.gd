@tool
class_name InHisSightCondition
extends StoryCondition
## She is in his sight (`PlayerSight.sees`: his cone, or a tile camera or fire light shows). Full-screen art in
## combat needs it. When it is the only condition that fails, the event happens unseen: it does not play, has no
## effects, and is recorded for the replay (`StoryDirector`). Outside combat there is no sight to check.


func passes(ctx: StoryEvent.Context) -> bool:
	return ctx.sim == null or ctx.sim.player_sight.sees(ctx.sim.heroine)
