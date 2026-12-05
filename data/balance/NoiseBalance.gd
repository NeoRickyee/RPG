@tool
class_name NoiseBalance
extends Resource
## Noise radii (stealth.md, Noise). A radius of 0 makes no noise.

@export var walking_step_noise_radius_tiles: float = 1.5 ## His or her walking step: the 8 tiles around the walker
@export var heroine_run_noise_radius_tiles: float = 0.0 ## Her running step
@export var enemy_attack_noise_radius_tiles: float = 4.0 ## Each hit an enemy lands on her
@export var chase_step_noise_radius_tiles: float = 3.0 ## A chasing enemy's step, heard by her only: the fastest chase move plus one tile
