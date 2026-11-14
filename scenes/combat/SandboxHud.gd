class_name SandboxHud
extends Control
## The right-hand dock of the sandbox and, with `F1`, the telemetry panel. Screen space; reads the sim.

const DOCK_RECT := Rect2(1344.0, 0.0, 576.0, 1080.0)

var sim: CombatSim = null
var show_telemetry: bool = false


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(DOCK_RECT, Color("#181824"), true)
	draw_rect(DOCK_RECT.grow(-2.0), Color("#4A4E69"), false, 2.0)
	var font: Font = ThemeDB.fallback_font
	if sim == null or not show_telemetry or font == null:
		return
	var y_off: float = 40.0
	for line in _telemetry_lines():
		draw_string(font, Vector2(DOCK_RECT.position.x + 24.0, y_off), line, HORIZONTAL_ALIGNMENT_LEFT, 530, 14, Color("#F2E9E4"))
		y_off += 28.0


func _telemetry_lines() -> Array[String]:
	var body: HeroineBody = sim.body
	var inventory: Inventory = sim.protagonist.inventory
	var lines: Array[String] = [
		"=== KLEI STEALTH SANDBOX (F1 TELEMETRY) ===",
		"Tick: %d | Mode: %s" % [sim.tick_count, CombatSim.TickMode.keys()[sim.get_tick_mode()]],
		"Mana Total: %.1f / %.1f | Usable (Current): %.1f" % [body.mana_total, body.mana_max, body.mana_current],
		"Instability: %.1f%% | Outfit Tier: %s" % [body.instability_gauge, HeroineBody.OutfitIntegrityTier.keys()[body.outfit_integrity_tier]],
		"Aura Scent Radius: %.2f tiles | Collapse: %d | Weakened: %d | Crystal [1]: %.0f" % [
			body.aura_scent_radius, body.recovery_cooldown, body.weakened_ticks, inventory.crystal_charge
		],
		"Crouching [Ctrl/C]: %s (2 ticks/step) | Hold Close [E]: %s" % [str(sim.protagonist.is_crouching), str(body.is_holding_close)],
		"Heroine Stance [Q]: %s | Sees Player: %s" % [
			Heroine.Stance.keys()[sim.heroine.stance], str(sim.companion.can_heroine_see_protagonist(sim.world))
		],
		"Heroine Pinned: %s (%s, Peak in %d ticks) | Fighting: %s | Dash CD [F]: %d" % [
			str(sim.pins.is_heroine_pinned()),
			HeroineBody.GrabState.keys()[body.get_grab_state()],
			body.get_pin_ticks_to_peak(),
			_fight_summary(),
			body.heroine_dash_cd,
		],
		"Protagonist: %s%s | Heroine: %s | Molotovs [2]: %d" % [
			str(sim.protagonist.cell),
			" (HELD)" if sim.pins.is_protagonist_restrained() else (" (DOWN)" if sim.protagonist.is_downed else ""),
			str(sim.heroine.cell),
			inventory.count(Items.MOLOTOV),
		],
		"Controls: [WASD] Move | [Space] Wait (hold = play) | [P] Play | [O] Fast",
		"          [C] Crouch | [Q] Mode | [E] Hold | [F] Dash | [1] Crystal | [2] Molotov",
	]
	if sim.is_game_over:
		lines.append(tr("UI_GAME_OVER_FRIENDLY_FIRE"))
	return lines


func _fight_summary() -> String:
	var parts: Array[String] = []
	for enemy in sim.world.get_fighting_enemies():
		parts.append("%s %.0f/%.0f HP" % [enemy.enemy_id, enemy.hp, enemy.type.max_hp])
	return "none" if parts.is_empty() else ", ".join(parts)
