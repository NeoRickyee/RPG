class_name EnemyPawn
extends PawnView
## An enemy: its colour is what it knows, the line is where it looks (none while it looks for no one, busy with her),
## the badge is what it is doing.

## Share of a tile it leans into the unit it is holding, so the grab reads at a glance.
const GRAB_LEAN: float = 0.35

var enemy: Enemy:
	get:
		return unit as Enemy


func _is_shown() -> bool:
	return sim.player_sight.sees(enemy)


func _pose_offset() -> Vector2:
	var holding: Array[Hold] = sim.pins.held_by(enemy)
	if holding.is_empty():
		return Vector2.ZERO
	var held: Unit = holding[0].held
	var touching: Vector2i = enemy.cell_next_to(held)
	if touching == Grid.NO_CELL:
		return Vector2.ZERO
	return Vector2(held.cell_next_to(enemy) - touching) * float(Grid.TILE_PX) * GRAB_LEAN


func _draw_figure(font: Font) -> void:
	_draw_ellipse(Vector2(0, 10), Vector2(20, 8), Color(0, 0, 0, 0.55))

	var color := Palette.THREAT if enemy.is_active() else Color(0.42, 0.44, 0.50, 0.55)
	if enemy.state == Enemy.State.SCENT_DRIFT:
		color = Palette.SCENT
	elif enemy.state in [Enemy.State.SUSPICIOUS, Enemy.State.INVESTIGATE]:
		color = Palette.SUSPICION

	var height_px: float = 52.0 if enemy.is_active() else 22.0
	var body_rect := Rect2(-15.0, 10.0 - height_px, 30.0, height_px - 12.0)
	var head := Vector2(0.0, body_rect.position.y - 6.0)
	draw_rect(Rect2(-10.0, -4.0, 8.0, 14.0), Color("#14161F"), true)
	draw_rect(Rect2(2.0, -4.0, 8.0, 14.0), Color("#14161F"), true)
	draw_rect(body_rect, color.darkened(0.30), true)
	draw_rect(body_rect, color.lightened(0.20), false, 2.0)
	draw_circle(head, 11.0, color)
	if enemy.is_watching(sim.world):
		draw_line(head, head + enemy.facing * 18.0, Color.WHITE, 2.5)

	var badge: String = status_badge(sim, enemy)
	if font != null and not badge.is_empty():
		var at := head + Vector2(-10, -18)
		draw_rect(Rect2(at + Vector2(-4, -14), Vector2(32, 18)), Color(0.06, 0.07, 0.11, 0.88), true)
		draw_string(font, at, badge, HORIZONTAL_ALIGNMENT_CENTER, 26, 13, color.lightened(0.35))


## Badge above an enemy: `~`, `?` and `!` are symbols, the rest go through `tr()`; `""` for none.
static func status_badge(p_sim: CombatSim, p_enemy: Enemy) -> String:
	if not p_enemy.is_active():
		return TranslationServer.translate("UI_BADGE_INCAPACITATED")
	if p_sim.pins.is_holding(p_enemy):
		return TranslationServer.translate("UI_BADGE_PINNING")
	if p_sim.fights.has(p_enemy):
		return TranslationServer.translate("UI_BADGE_FIGHTING")
	match p_enemy.state:
		Enemy.State.SCENT_DRIFT:
			return "~"
		Enemy.State.SUSPICIOUS, Enemy.State.INVESTIGATE:
			return "?"
		Enemy.State.ALERT:
			return "!"
	return ""
