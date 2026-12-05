@tool
class_name VisionBalance
extends Resource
## Sight and light (stealth.md): cones, his sense halo, how much of a tile a shape must cover, alerting allies, and
## wall cameras.

@export var vision_cone_angle_deg: float = 145.0
@export var player_vision_tiles: float = 6.0 ## His cone, and hers
@export var player_sense_halo_tiles: float = 1.5 ## He also senses all around him out to this radius (1.5 = the 8 tiles around him; walls still block)
@export_range(0.05, 1.0, 0.05) var vision_tile_min_coverage: float = 0.25 ## Share of a tile a vision or light shape must cover for the tile to count as seen (every viewer and camera)
@export var enemy_alert_broadcast_tiles: float = 8.0 ## An alerted enemy alerts its allies within this range
@export var wall_camera_radius_tiles: float = 7.0
