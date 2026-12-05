class_name KnownEnemy
extends Awareness
## One entry of her record of enemies (`Heroine.awareness`, heroine.md What she knows): an enemy she has seen or heard,
## and how she knows it. Seen, she knows its kind and whether it was after her when she last saw it. Heard (a chase
## step, stealth.md Noise), it is a tile and nothing more; it becomes a seen one when it enters her cone. `last_cell`
## is the last tile she saw or heard it on.

var enemy: Enemy
## Its kind, or null while she has only heard it.
var type: EnemyType = null
## After her when she last saw it (on `!` for her, fighting her or holding her). A heard one is a chaser of someone,
## and she takes it to be after her.
var after_her: bool = true
## Inside her cone at her last look, so she sees it now.
var in_sight: bool = false
## The cone she last saw it look through, where she last saw it; null while she has only heard it, or when it was
## not watching (`Enemy.is_watching`).
var cone: Viewer = null
## The tick she last saw it on.
var seen_tick: int = -1
## It stood still when she last saw it: on the same tile at two of her looks with the enemies' turn between them.
var still: bool = false
## How many enemy turns had passed at her last sighting (`saw_on`).
var _turns_seen: int = -1


func _init(p_enemy: Enemy, p_cell: Vector2i) -> void:
	super(Awareness.Level.NONE, p_cell)
	enemy = p_enemy


## She has only heard it: she does not know its kind.
func is_heard_only() -> bool:
	return type == null


## She sees it on `cell` on `tick`; `at_tick_end` for her look after the enemies have moved this tick. Seen on another
## tile than before, it is moving; on the same tile with the enemies' turn between the two looks, it stands still.
func saw_on(cell: Vector2i, tick: int, at_tick_end: bool) -> void:
	var turns: int = tick if at_tick_end else maxi(0, tick - 1)
	if cell != last_cell:
		still = false
	elif _turns_seen >= 0 and turns > _turns_seen:
		still = true
	_turns_seen = turns
	last_cell = cell
	seen_tick = tick


## The cone she goes by on `tick` (heroine.md, Cones she knows): the one she sees, one she saw on an enemy standing
## still, or one she saw on a moving enemy no more than `memory_ticks` ago. Null otherwise.
func cone_on(tick: int, memory_ticks: int) -> Viewer:
	if cone == null or in_sight or still or tick - seen_tick <= memory_ticks:
		return cone
	return null


## She never steps into its cone: she sees it now, or it stood still.
func is_hard_edge() -> bool:
	return in_sight or still
