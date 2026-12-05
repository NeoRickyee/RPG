class_name SandboxHud
extends PanelContainer
## The right-hand dock of the sandbox and, with `F1`, the telemetry panel. Its size comes from the screen layout
## (`CombatScene`) and its panel from the combat theme; it draws inside its own rect. It shows the
## `TacticalReadout` the room view hands it; only the debug telemetry reads the sim.

## Space between the dock's edge and what it draws.
const MARGIN_PX: float = 24.0
## The `[F]` key, in the bottom-left corner (ui.md).
const DASH_KEY_SIZE_PX: float = 56.0
## How long the grey fill of the `[F]` key takes to sink by one tick of the cooldown.
const DASH_FILL_SECONDS_PER_TICK: float = 0.2

## For the debug telemetry only.
var sim: CombatSim = null
## What the player knows, as of the room's last refresh.
var readout: TacticalReadout = null:
	set(value):
		readout = value
		_follow_cooldown()
		queue_redraw()
var show_telemetry: bool = false:
	set(value):
		show_telemetry = value
		queue_redraw()
## The share of the `[F]` key the grey fill covers, sinking smoothly toward what is left of the cooldown.
var dash_fill: float = 0.0:
	set(value):
		dash_fill = value
		queue_redraw()
var _fill_tween: Tween = null


func _draw() -> void:
	var font: Font = get_theme_default_font()
	if readout == null or font == null:
		return
	_draw_dash_key(font)
	if not show_telemetry or sim == null:
		return
	var y_off: float = 40.0
	for line in _telemetry_lines():
		draw_string(font, Vector2(MARGIN_PX, y_off), line, HORIZONTAL_ALIGNMENT_LEFT, size.x - 2.0 * MARGIN_PX, 14, Color("#F2E9E4"))
		y_off += 28.0


## The `[F]` key: grey from the bottom up to what is left of the cooldown, filling it at once when she Dashes and
## sinking as it runs out. Bright while `[F]` would act (the Dash is ready, or a target stands next to her during
## the cooldown), dim otherwise, dark while she is held or down.
func _draw_dash_key(font: Font) -> void:
	var rect := Rect2(MARGIN_PX, size.y - MARGIN_PX - DASH_KEY_SIZE_PX, DASH_KEY_SIZE_PX, DASH_KEY_SIZE_PX)
	var colour: Color = Palette.ALLY
	match readout.dash_key:
		TacticalReadout.DashKey.DARK:
			colour = Color("#4A4E69")
		TacticalReadout.DashKey.DIM:
			colour = Palette.ALLY.darkened(0.55)
	draw_rect(rect, Color("#10121A"), true)
	if dash_fill > 0.0:
		var height: float = rect.size.y * dash_fill
		draw_rect(Rect2(rect.position.x, rect.end.y - height, rect.size.x, height), Color(0.55, 0.55, 0.6, 0.85), true)
	draw_rect(rect, colour, false, 2.0)
	draw_string(font, rect.position + Vector2(0.0, rect.size.y * 0.5 + 10.0), "F", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 28, colour)


## The grey fill follows the cooldown: up at once when she Dashes, down by `DASH_FILL_SECONDS_PER_TICK` a tick.
func _follow_cooldown() -> void:
	var left: float = readout.dash_cooldown_left if readout != null else 0.0
	if _fill_tween != null:
		_fill_tween.kill()
		_fill_tween = null
	if left >= dash_fill or sim == null or not is_inside_tree():
		dash_fill = left
		return
	var total: int = maxi(sim.balance.heroine.heroine_dash_cooldown_ticks, 1)
	_fill_tween = create_tween()
	_fill_tween.tween_property(self, "dash_fill", left, (dash_fill - left) * DASH_FILL_SECONDS_PER_TICK * float(total))


func _telemetry_lines() -> Array[String]:
	var body: HeroineBody = sim.body
	var inventory: Inventory = sim.protagonist.inventory
	var lines: Array[String] = [
		"=== KLEI STEALTH SANDBOX (F1 TELEMETRY) ===",
		"Tick: %d" % sim.tick_count,
		"Mana Total: %.1f / %.1f | Usable (Current): %.1f" % [body.mana_total, body.mana_max, body.mana_current],
		"Instability: %.1f%% | Outfit Tier: %s" % [body.instability_gauge, HeroineBody.OutfitIntegrityTier.keys()[body.outfit_integrity_tier]],
		"Aura Scent Radius: %.2f tiles | Collapse: %d | Weakened: %d | Crystal [1]: %.0f" % [
			sim.condition.scent_radius(), sim.condition.collapse_ticks, sim.condition.weakened_ticks, inventory.crystal_charge
		],
		"Hold Close [E]: %s" % str(sim.condition.is_holding_close),
		"Heroine Stance [Q]: %s | Sees Player: %s" % [
			Heroine.Stance.keys()[sim.heroine.stance], str(StanceOrder.she_could_see_him(sim.world))
		],
		"Heroine Pinned: %s (%s, Peak in %d ticks) | Fighting: %s | Dash CD [F]: %d" % [
			str(sim.pins.is_held(sim.heroine)),
			PinSystem.GrabState.keys()[sim.pins.grab_state(sim.heroine)],
			sim.pins.ticks_to_peak(sim.heroine),
			_fight_summary(),
			sim.condition.dash_cooldown,
		],
		"Protagonist: %s%s | Heroine: %s | Molotovs [2]: %d" % [
			str(sim.protagonist.cell),
			" (HELD)" if sim.pins.is_held(sim.protagonist) else (" (DOWN)" if sim.protagonist.is_downed else ""),
			str(sim.heroine.cell),
			inventory.count(Items.MOLOTOV),
		],
		"Controls: [WASD] Move | [Space] Wait (hold = play) | [P] Play | [O] Fast",
		"          [Q] Mode | [E] Hold | [F] Dash | [Tab] Next target | [R] Free her | [1] Crystal | [2] Molotov",
	]
	if sim.is_game_over:
		lines.append(tr("UI_GAME_OVER_FRIENDLY_FIRE"))
	return lines


func _fight_summary() -> String:
	var parts: Array[String] = []
	for enemy in sim.world.get_fighting_enemies():
		parts.append("%s %.0f/%.0f HP" % [enemy.id, enemy.hp, enemy.type.max_hp])
	return "none" if parts.is_empty() else ", ".join(parts)
