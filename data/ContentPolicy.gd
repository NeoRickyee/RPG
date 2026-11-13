@tool
class_name ContentPolicy
extends Resource
## Per-build content ceiling consumed by the `ContentGate` autoload.
## Gameplay mechanics (instability, Peak, fail-forward, grab states) are identical in every build;
## a policy only caps what an encounter PRESENTS (portrait layers, pixel animations, dialogue keys).
##
## One policy per storefront build:
## - `content_policy_full.tres`      -> direct-sale / adult storefront build (feature tag `content_full`)
## - `content_policy_storefront.tres` -> general storefront build, e.g. Steam (feature tag `content_storefront_safe`)

## Human-readable identifier shown in the F1 telemetry overlay and logs.
@export var policy_id: StringName = &"full"

## Highest `ContentGateBus.EscalationLevel` presented for consensual couple content
## (apartment crystal-charging routines gated by `intimacy_level`).
@export_range(0, 5) var max_level_consensual: int = 5

## Highest `ContentGateBus.EscalationLevel` presented for non-consensual content
## (monster pins, Bureau Inspector encounters, train harassment).
## Encounters above the ceiling still run their full mechanics but present the abstracted variant
## (fade + crystal flatline hum telemetry only).
@export_range(0, 5) var max_level_non_consensual: int = 5

## Lowest `outfit_integrity_tier` the portrait dock may DRAW (0 = TIER_0_DEPLETED .. 4 = TIER_4_INTACT).
## The real tier still drives every mechanic; the portrait shows `max(real_tier, this)` and must convey the
## remaining mana through non-revealing cues (shader flush, tremor, crystal) below the cap.
@export_range(0, 4) var min_presented_outfit_tier: int = 0

## Translation resources holding gated text. Loaded at startup only by policies that allow them,
## and excluded from storefront export presets so the gated text never ships in that build.
@export var gated_translation_paths: PackedStringArray = PackedStringArray()
