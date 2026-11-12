# Architecture

Godot 4.x Standard (GDScript, static typing). The game rules live in `docs/design/`; this file covers how the code is organised.

## Engine stack

| Area | Target | Graybox today |
|---|---|---|
| Pathfinding | `AStarGrid2D`, 4 directions | Same |
| Map | `TileMapLayer` painted in the editor, `RoomProp` scenes for furniture | Same (see [room-authoring.md](room-authoring.md)) |
| Vision and fog | `PointLight2D` cones + `CanvasModulate`, occluders on walls | Grid raycasts and drawn tile overlays |
| AI | `LimboAI` behaviour trees and state machines | Hand-written state machines (`PatrolEnemy`, `CompanionController`) |
| UI | `CanvasLayer` + global `Theme` | Not built (Phase 3) |
| Tests | Headless suites | `McpTestSuite` (Godot AI plugin): `tests/test_phase1_core.gd`, `tests/test_phase2_stealth_sandbox.gd` |

## Autoloads

- **`GameState`** (`GameStateBus`): mana, instability, outfit tier, Peak, collapse, crystal, SLG clock. Enums: `OutfitIntegrityTier`, `GrabState`, `HeroineStance`, `DailyPhase`, `StatusEffect`.
- **`TickManager`** (`TickManagerBus`): the energy accumulator and the `TickMode` (`STEP_DRIVEN`, `OBSERVATION_LOOP`; the code still has `RESCUE_AUTO_TICK`, which is due for removal). Reports `PinResolution` (`PEAK`, `SELF_UNPIN`).
- **`ContentGate`** (`ContentGateBus`): presentation ceilings per build. See [content-gating.md](content-gating.md).
- **`EventDirector`** (planned): picks and plays `GameEvent` resources when game signals fire. See [events.md](../design/events.md).

## Tuning values

Every number in the design docs is a field on `data/BalanceConfig.gd`, with defaults in `data/default_balance.tres`. Add new thresholds there instead of hard-coding them.

## State glossary

These are the canonical names; use them in code, scenes and docs.

| Name | Type | Meaning |
|---|---|---|
| `mana_max` | float, 100 | Ceiling of her mana pool. |
| `mana_total` | float, 0..`mana_max` | Today's reserve. |
| `instability_gauge` | float, 0..100 | Share of `mana_total` locked away. Drives scent radius, blush and crystal pulse. |
| `mana_current` | float | Always `mana_total * (1 - instability_gauge / 100)`. |
| `spell_strain_factor` | float, 0.35 | How much spending while unstable raises instability. |
| `outfit_integrity_tier` | enum | Presentation of `mana_current`. |
| `recovery_cooldown` | ticks | The collapse after a Peak. |
| `aura_scent_radius` | float, 3.5..8 tiles | Her scent ring. |
| `crystal_charge` | float, 0..150 | Mana stored in the crystal. |
| `crystal_is_contaminated` | bool | Contaminated crystals raise instability instead of restoring mana. |
| `heavy_slots_max` | int, 2 | Protagonist's heavy carry slots. |
| `player_stamina` | int, 0..4 | Spent on sprinting; regenerates while walking or waiting unalerted. |
| `heroine_dash_cd` | ticks, 0..8 | Dash-Strike cooldown. |
| `intimacy_level` | float, 0..100 | Gates home interactions (deferred). |
| `chapter_day_index` | int | Day within the chapter, open-ended. |
| `enemy_adaptation_tier` | int, 0..3 | Rises when she repeatedly sweeps the same area (to be designed). |
| `rival_interference_level` | int, 0..5 | Inspector escalation, set by events. |
| `event_flags` | bitmask | Story event triggers. |

## Localisation

User-facing text goes through `tr("KEY")` with keys in `data/translations.csv` (English base column; `zh_CN`, `zh_TW` and `ja` later). Gated text lives in separate files that the storefront build excludes.
