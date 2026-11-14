class_name Heroine
extends Unit
## The companion on the grid. Her mana model lives in `HeroineBody`, her pin state in `PinSystem` and her
## decisions in her brain (`CompanionController`). This class holds her position, facing and stance.

enum Stance {
	PASSIVE_FOLLOW = 0,
	HOLD_COVER = 1,
	AUTONOMOUS_PURGE = 2,
}

## Set by `[Q]` (`ToggleStanceAction`).
var stance: Stance = Stance.PASSIVE_FOLLOW

## Follow steps taken in the current combat tick (drives the 2nd-step vision-cone brake).
var steps_this_tick: int = 0

var body: HeroineBody
var brain: CompanionController


func _init(p_body: HeroineBody, p_brain: CompanionController) -> void:
	body = p_body
	brain = p_brain


func decide(world: WorldView) -> Action:
	return brain.decide(world)


## `heroine_move_energy_cost` while following, `heroine_solo_energy_cost` when operating alone, multiplied by
## `weakened_move_cost_multiplier` while weakened.
func get_action_energy_cost(balance: BalanceConfig) -> int:
	var base: int = balance.heroine_move_energy_cost if stance == Stance.PASSIVE_FOLLOW else balance.heroine_solo_energy_cost
	return int(roundf(float(base) * body.get_heroine_move_cost_multiplier()))


func get_vision_range(balance: BalanceConfig) -> float:
	return balance.player_vision_crouching_tiles if is_crouching else balance.player_vision_standing_tiles


## Turns straight toward `target` (not snapped to a cardinal; no change when `target` is her cell).
func face_cell(target: Vector2i) -> void:
	var dir := Vector2(target - cell)
	if dir.length_squared() > 0.01:
		facing = dir.normalized()
