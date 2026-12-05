@tool
class_name CampaignBalance
extends Resource
## The campaign (campaign.md, items.md): what he can carry, his stamina, and the length of each part of the day.

@export var heavy_slots_max: int = 2
@export var player_stamina_max: int = 4
@export var morning_commute_ticks: int = 4 ## 07:00 - 09:00
@export var daytime_ticks: int = 16 ## 09:00 - 17:00
@export var evening_operations_ticks: int = 8 ## 17:00 - 21:00
@export var night_home_ticks: int = 6 ## 21:00 - 24:00
