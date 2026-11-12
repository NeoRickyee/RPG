class_name ContentGateBus
extends Node
## Content Gating Autoload (`ContentGate`).
##
## Every presenter (portrait dock, encounter pixel animations, dialogue, SLG event runner) asks this
## autoload which escalation level it may show. Game mechanics never read it: a storefront build
## plays exactly the same rules and only swaps the presentation of gated encounters.
##
## Build selection uses export-preset custom features:
## - `content_storefront_safe` -> `content_policy_storefront.tres`
## - `content_full` (or no tag, e.g. running from the editor) -> `content_policy_full.tres`
## See `docs/tech/content-gating.md` for export preset setup.

## Encounter escalation ladder (replaces the old overloaded "Stage N" wording).
## L1–L2 are surface contact; L3+ is Hard Escalation and must always be avoidable through gameplay.
enum EscalationLevel {
	L0_NONE = 0, ## No contact content (abstracted presentation only)
	L1_SURFACE_CONTACT = 1, ## Over-clothes contact (grab state GRAB_OVER_CLOTHES, train escalation 1)
	L2_EXPOSED_CONTACT = 2, ## Exposed-skin contact (grab state GRAB_EXPOSED_CONTACT, train escalation 2)
	L3_HARD_ESCALATION = 3, ## Hard escalation (grab state GRAB_HARD_ESCALATION, train cap)
	L4_HARD_ESCALATION_EXTENDED = 4, ## Isolated-room Inspector content (RIVAL_RECOVERY_EXPLOIT)
	L5_HARD_ESCALATION_MAX = 5, ## Reserved ceiling (DLC)
}

enum ConsentContext {
	CONSENSUAL_COUPLE = 0,
	NON_CONSENSUAL = 1,
}

const FEATURE_STOREFRONT_SAFE: String = "content_storefront_safe"
const FEATURE_FULL: String = "content_full"
const POLICY_FULL_PATH: String = "res://data/content_policy_full.tres"
const POLICY_STOREFRONT_PATH: String = "res://data/content_policy_storefront.tres"

signal policy_changed(policy_id: StringName)

var policy: ContentPolicy = null


func _ready() -> void:
	apply_policy(load_policy_for_build())


## Picks the policy from export feature tags. The storefront tag wins if both are present.
static func load_policy_for_build() -> ContentPolicy:
	var path: String = POLICY_STOREFRONT_PATH if OS.has_feature(FEATURE_STOREFRONT_SAFE) else POLICY_FULL_PATH
	var res: Resource = load(path) if ResourceLoader.exists(path) else null
	if res is ContentPolicy:
		return res as ContentPolicy
	# Fail closed: a missing policy file never unlocks gated content.
	var fallback := ContentPolicy.new()
	fallback.policy_id = &"fallback_locked"
	fallback.max_level_consensual = EscalationLevel.L0_NONE
	fallback.max_level_non_consensual = EscalationLevel.L0_NONE
	fallback.min_presented_outfit_tier = 4
	return fallback


## Applies a policy (hot-swappable from tests or a debug menu).
func apply_policy(new_policy: ContentPolicy) -> void:
	policy = new_policy
	if policy == null:
		return
	for path in policy.gated_translation_paths:
		if ResourceLoader.exists(path):
			var tr_res: Resource = load(path)
			if tr_res is Translation:
				TranslationServer.add_translation(tr_res as Translation)
	policy_changed.emit(policy.policy_id)


func get_max_level(context: ConsentContext) -> int:
	if policy == null:
		return EscalationLevel.L0_NONE
	if context == ConsentContext.CONSENSUAL_COUPLE:
		return policy.max_level_consensual
	return policy.max_level_non_consensual


func is_allowed(level: int, context: ConsentContext) -> bool:
	return level <= get_max_level(context)


## Returns the level a presenter should actually show (requested level clamped to the build ceiling).
func get_presented_level(level: int, context: ConsentContext) -> int:
	return clampi(level, EscalationLevel.L0_NONE, get_max_level(context))


## Outfit tier the portrait dock may draw for a real `outfit_integrity_tier` (portrait cap per build).
func get_presented_outfit_tier(real_tier: int) -> int:
	var floor_tier: int = policy.min_presented_outfit_tier if policy != null else 4
	return maxi(real_tier, floor_tier)


## True when the requested level exceeds the ceiling, so the presenter must use the abstracted variant.
func is_abstracted(level: int, context: ConsentContext) -> bool:
	return get_presented_level(level, context) < level


## Resolves a localization key for an encounter at a given escalation level.
## Looks for `<base_key>_L<n>` from the presented level downward and returns the first key that has
## a translation, falling back to `<base_key>_L0` (the abstracted text every build ships).
func resolve_text_key(base_key: String, level: int, context: ConsentContext) -> String:
	var presented: int = get_presented_level(level, context)
	for n in range(presented, -1, -1):
		var key: String = "%s_L%d" % [base_key, n]
		if TranslationServer.translate(key) != StringName(key):
			return key
	return "%s_L0" % base_key
