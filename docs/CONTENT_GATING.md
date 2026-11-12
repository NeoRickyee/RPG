# Content Gating (`docs/CONTENT_GATING.md`)

The game ships as two builds from one codebase:

| Build | Export feature tag | Policy resource | Intent |
| :--- | :--- | :--- | :--- |
| Full (direct sale / adult storefront) | `content_full` (or none, e.g. editor runs) | `res://data/content_policy_full.tres` | Every escalation level presented. |
| Storefront-safe (Steam) | `content_storefront_safe` | `res://data/content_policy_storefront.tres` | Non-consensual encounters presented only at `L0_NONE` (abstracted). |

> [!IMPORTANT]
> The storefront ceilings are a starting point, not legal or policy advice. Re-check the storefront's current
> content rules before every submission and adjust `content_policy_storefront.tres` (and these docs) to match.

## Core rule: gate presentation, never mechanics

`GameState`, `TickManager`, enemy AI and pin resolution behave identically in both builds. A pin still raises
`instability_gauge`, still Peaks, still fails forward. Only the **presenters** change what they show:

- Portrait dock (`outfit_integrity_tier` layers during an encounter)
- Encounter pixel animations (`64x64` flat-baseline sprites)
- Dialogue / event text (Dialogue Manager files, `translations.csv`)
- SLG event runner (train commute, Inspector scenes, apartment routines)

This keeps one balance sheet, one test suite and no "Steam-only" gameplay bugs.

## API (`ContentGate` autoload, class `ContentGateBus`)

```gdscript
var level: int = GameState.get_grab_escalation_level()            # e.g. L2_EXPOSED_CONTACT
var ctx := ContentGateBus.ConsentContext.NON_CONSENSUAL
if ContentGate.is_abstracted(level, ctx):
    _play_abstracted_encounter()   # fade + crystal flatline hum telemetry only
else:
    _play_encounter(ContentGate.get_presented_level(level, ctx))
var key: String = ContentGate.resolve_text_key("ENC_PIN_MONSTER", level, ctx)
label.text = tr(key)
```

- `EscalationLevel`: `L0_NONE`, `L1_SURFACE_CONTACT`, `L2_EXPOSED_CONTACT`, `L3_HARD_ESCALATION`,
  `L4_HARD_ESCALATION_EXTENDED`, `L5_HARD_ESCALATION_MAX`.
- `ConsentContext`: `CONSENSUAL_COUPLE` (apartment routines gated by `intimacy_level`) vs `NON_CONSENSUAL`
  (monster pins, Inspector, train). Each has its own ceiling in the policy.
- `resolve_text_key(base, level, ctx)` looks for `<base>_L<n>` from the presented level down to `L0`.
  **Every encounter must ship an `_L0` key** in `data/translations.csv`; it is the abstracted text both builds share.
- A missing policy file fails closed (`L0` everywhere, portrait floor `TIER_4`).
- **Portrait cap**: `get_presented_outfit_tier(real_tier)` returns `max(real_tier, min_presented_outfit_tier)`.
  Full build floor `0`, storefront floor `2` (`TIER_2_EXPOSED`). Below the cap the portrait must still convey
  falling mana through non-revealing cues (flush, tremor, crystal), because the portrait is the mana display.

Grab state to level mapping (`GameState.get_grab_escalation_level()`): `GRAB_OVER_CLOTHES -> L1`,
`GRAB_EXPOSED_CONTACT -> L2`, `GRAB_HARD_ESCALATION -> L3`. Inspector `RIVAL_RECOVERY_EXPLOIT` requests `L4`.

## File layout (keep gated content physically separate)

Excluding content at export time matters more than hiding it at runtime: data that ships in the `.pck`
can be extracted.

| Content | Location | In storefront build |
| :--- | :--- | :--- |
| Abstracted (`_L0`) text, UI | `res://data/translations.csv` | Yes |
| Gated text (`_L1`+, non-consensual) | `res://content/gated/translations_gated.csv` (create when needed) | **Excluded** |
| Gated portrait layers / encounter sprites | `res://content/gated/**` | **Excluded** |
| Consensual couple content | `res://content/couple/**` | Yes (subject to its own ceiling) |

Gated translations are not registered in Project Settings. List their imported `.translation` paths in the full
policy's `gated_translation_paths`; `ContentGate` loads them at startup only when the policy allows them.

## Export preset setup (Project → Export)

For the storefront preset:
1. **Features → Custom**: `content_storefront_safe`
2. **Resources → Filters to exclude files/folders**: `content/gated/*, data/content_policy_full.tres`

For the full preset:
1. **Features → Custom**: `content_full`

Tests: `test_content_gate_caps_presentation_not_mechanics` (in `tests/test_phase1_core.gd`) checks both policies.
