@tool
class_name OutfitTierCondition
extends StoryCondition
## Her outfit tier is at most `max_tier` (0 = `TIER_0_DEPLETED`, 4 = `TIER_4_INTACT`).

@export_range(0, 4) var max_tier: int = 4


func passes(ctx: StoryEvent.Context) -> bool:
	return int(ctx.body.outfit_integrity_tier) <= max_tier
