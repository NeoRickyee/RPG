class_name HeroinePresenter
extends RefCounted
## How the heroine's state looks on screen: the crystal widget, the portrait shader and the content level a pin
## asks `ContentGate` for. It only reads `HeroineBody`, `Inventory` and what the pins show; nothing here changes a rule. The looks
## are specified in `docs/design/ui.md`.

const CRYSTAL_CLEAN_TINT := Color("#00E5FF")
const CRYSTAL_CONTAMINATED_TINT := Color("#D500F9")
## Crystal heartbeat at 0 and at 100 instability.
const CRYSTAL_FLICKER_MIN_HZ: float = 0.5
const CRYSTAL_FLICKER_MAX_HZ: float = 12.0
const CRYSTAL_MIN_BRIGHTNESS: float = 0.05
## Portrait fabric opacity per outfit tier, `TIER_0_DEPLETED` first.
const FABRIC_OPACITY: Array[float] = [0.0, 0.50, 0.35, 0.75, 1.0]
## Portrait tremor in pixels per outfit tier, `TIER_0_DEPLETED` first.
const TREMOR_PX: Array[float] = [4.0, 3.0, 1.0, 0.0, 0.0]
## While she is pinned the portrait trembles at least this much.
const PINNED_TREMOR_PX: float = 3.0


## Crystal glow (0..1): her `mana_total`, fading with her distance from the crystal in tiles.
static func crystal_brightness(body: HeroineBody, distance_tiles: float) -> float:
	return clampf((body.mana_total / body.mana_max) / maxf(distance_tiles, 1.0), CRYSTAL_MIN_BRIGHTNESS, 1.0)


## Crystal heartbeat in Hz, faster as instability rises; 0.0 is the flatline hum while she is pinned.
static func crystal_flicker_hz(body: HeroineBody, is_pinned: bool) -> float:
	if is_pinned:
		return 0.0
	return lerpf(CRYSTAL_FLICKER_MIN_HZ, CRYSTAL_FLICKER_MAX_HZ, body.instability_gauge / 100.0)


static func crystal_tint(inventory: Inventory) -> Color:
	return CRYSTAL_CONTAMINATED_TINT if inventory.crystal_is_contaminated else CRYSTAL_CLEAN_TINT


## Parameters for `portrait_status.gdshader`.
static func portrait_shader_params(body: HeroineBody, is_pinned: bool) -> Dictionary:
	var tier: int = body.outfit_integrity_tier
	var tremor_px: float = TREMOR_PX[tier]
	if is_pinned:
		tremor_px = maxf(tremor_px, PINNED_TREMOR_PX)
	return {
		"outfit_integrity_tier": tier,
		"fabric_opacity": FABRIC_OPACITY[tier],
		"flush_intensity": body.instability_gauge / 100.0,
		"tremor_px": tremor_px,
	}


## The escalation level an active pin asks `ContentGate` for, from her grab state (`PinSystem.grab_state`).
static func grab_escalation_level(grab_state: PinSystem.GrabState) -> ContentGateBus.EscalationLevel:
	match grab_state:
		PinSystem.GrabState.GRAB_OVER_CLOTHES:
			return ContentGateBus.EscalationLevel.L1_SURFACE_CONTACT
		PinSystem.GrabState.GRAB_EXPOSED_CONTACT:
			return ContentGateBus.EscalationLevel.L2_EXPOSED_CONTACT
		PinSystem.GrabState.GRAB_HARD_ESCALATION:
			return ContentGateBus.EscalationLevel.L3_HARD_ESCALATION
		_:
			return ContentGateBus.EscalationLevel.L0_NONE
