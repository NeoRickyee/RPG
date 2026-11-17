class_name ProtagonistPawn
extends PawnView
## The player character: standing, or low while he is next to low cover or is down. He leans toward her during `[Hold Close]`.

## Room px he leans toward her while holding her close.
const HOLD_CLOSE_LEAN_PX: float = 6.0
## The bar that marks a covered side: how far from his tile's centre, and half its length (room px).
const COVERED_SIDE_OFFSET_PX: float = 14.0
const COVERED_SIDE_HALF_LENGTH_PX: float = 10.0


func _pose_offset() -> Vector2:
	return hold_close_offset(unit.cell, sim.heroine.cell, sim.body.is_holding_close)


## His lean toward her while `[Hold Close]` is active.
static func hold_close_offset(protagonist_cell: Vector2i, heroine_cell: Vector2i, active: bool) -> Vector2:
	if not active:
		return Vector2.ZERO
	var dir := Vector2(heroine_cell - protagonist_cell)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	return dir.normalized() * HOLD_CLOSE_LEAN_PX


func _draw_figure(_font: Font) -> void:
	var protagonist := unit as Protagonist
	var is_low: bool = sim.map.is_adjacent_to_low_cover(protagonist.cell) or protagonist.is_downed
	_draw_ellipse(Vector2(0, 10), Vector2(19, 8), Color(0, 0, 0, 0.50))

	var color := Color("#5C677D") if protagonist.is_downed else Color("#4EA8DE")
	var torso_h: float = 25.0 if is_low else 38.0
	var torso := Rect2(-13.0, 6.0 - torso_h, 26.0, torso_h - 6.0)
	var head := Vector2(0.0, torso.position.y - 7.0)
	if not is_low:
		draw_rect(Rect2(-9.0, -4.0, 7.0, 12.0), Color("#161A26"), true)
		draw_rect(Rect2(2.0, -4.0, 7.0, 12.0), Color("#161A26"), true)
	draw_rect(torso, color.darkened(0.28), true)
	draw_rect(torso, color.lightened(0.30), false, 1.8)
	draw_circle(head, 10.5, color)
	draw_line(head, head + protagonist.facing * 17.0, Color.WHITE, 2.2)

	# A bar on each side of his tile that low cover hides him from.
	for side: Vector2i in Grid.CARDINALS:
		if sim.map.is_low_cover(protagonist.cell + side):
			var mid: Vector2 = Vector2(side) * COVERED_SIDE_OFFSET_PX
			var half: Vector2 = Vector2(side.y, side.x) * COVERED_SIDE_HALF_LENGTH_PX
			draw_line(mid - half, mid + half, Palette.ALLY, 3.0)
