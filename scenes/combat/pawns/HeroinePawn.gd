class_name HeroinePawn
extends PawnView
## The heroine: standing, or low while she is next to low cover, is pinned or has collapsed. The tag above her says what
## she is about to do.

## Room px she is pulled off her tile while pinned.
const PINNED_OFFSET := Vector2(-4.0, 1.0)

## The overlay knows her next-tick path and whether she is shown through the fog (debug).
var overlay: RoomOverlay


func _is_shown() -> bool:
	return overlay.is_heroine_shown()


func _pose_offset() -> Vector2:
	return PINNED_OFFSET if sim.pins.is_held(sim.heroine) else Vector2.ZERO


func _draw_figure(font: Font) -> void:
	var body: HeroineBody = sim.body
	var is_pinned: bool = sim.pins.is_held(sim.heroine)
	var is_low: bool = sim.map.is_adjacent_to_low_cover(unit.cell) or is_pinned or body.is_heroine_collapsed()
	_draw_ellipse(Vector2(0, 10), Vector2(18, 7), Color(0, 0, 0, 0.50))

	var color := Palette.HELD if (is_pinned or body.is_heroine_collapsed()) else Palette.ALLY
	var torso_h: float = 24.0 if is_low else 36.0
	var torso := Rect2(-12.0, 6.0 - torso_h, 24.0, torso_h - 6.0)
	var head := Vector2(0.0, torso.position.y - 7.0)
	if not is_low:
		draw_rect(Rect2(-8.0, -4.0, 6.0, 12.0), Color("#1A1E2E"), true)
		draw_rect(Rect2(2.0, -4.0, 6.0, 12.0), Color("#1A1E2E"), true)
	draw_rect(torso, color.darkened(0.22), true)
	draw_rect(torso, Color.WHITE, false, 1.8)
	draw_circle(head, 10.0, color.lightened(0.18))
	draw_line(head, head + unit.facing * 16.0, Color.WHITE, 2.0)
	if font == null:
		return
	draw_string(font, Vector2(torso.position.x + 3, torso.position.y + 15), "T%d" % int(body.outfit_integrity_tier), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#0E1017"))

	var steps_queued: int = overlay.heroine_intent_cells.size() - 1
	if is_pinned:
		var text := "%s [G%d | %dT]" % [tr("UI_TAG_PINNED"), int(body.get_grab_state()), body.get_pin_ticks_to_peak()]
		_draw_tag(text, head + Vector2(-42, -22), Vector2(96, 17), font, 11, Color(0.28, 0.02, 0.12, 0.92), Color("#FF8FA3"))
	elif (unit as Heroine).stance == Heroine.Stance.HOLD_COVER:
		_draw_tag(tr("UI_TAG_HOLD"), head + Vector2(-24, -20), Vector2(54, 16), font, 10, Color(0.08, 0.12, 0.20, 0.88), Color("#A8DADC"))
	elif steps_queued >= 1:
		var text := tr("UI_TAG_NEXT_ONE" if steps_queued == 1 else "UI_TAG_NEXT_MANY") % steps_queued
		var tag_color := Palette.ALLY if steps_queued == 1 else Palette.ALLY_FAST
		_draw_tag(text, head + Vector2(-42, -20), Vector2(96, 16), font, 10, Color(0.05, 0.14, 0.20, 0.90), tag_color)
