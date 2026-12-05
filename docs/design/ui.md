# Screen, Portrait and Crystal

The HUD has no HP, mana or instability bars. The heroine's portrait and the crystal carry all of her status.

## Layout (1920x1080, `canvas_items` stretch)

- **Left 70%** (1344x1080, `SubViewportContainer`): the tactical view at 2x zoom, about 21x16 tiles. It holds the darkness, the light cones, the scent ring and the floor arrows.
- **Right 30%** (576x1080): the portrait fills the top 75% (576x810). The bottom 25% (576x270) holds the crystal widget, the SLG clock and the time controls.
- **Bottom strip**: two heavy-slot icons, pocket hotkeys, stance toggles, `[F]` Dash target and `[Hold Close]`. The `[F]` key turns grey from the bottom up when she Dashes, and the grey sinks as the cooldown runs out, until the key is bright again. It is bright whenever `[F]` would act, which includes a strike on an enemy next to her during the cooldown, and dark while she is held or down. The `[F]` mark on enemies is gone while she is held or down.
- **Palette**: background `#181824`, borders `#4A4E69`, text `#F2E9E4`. Cyan `#00E5FF` stands for mana and vision; magenta `#D500F9` for instability and danger. Everything is skinned through one global `Theme` with 9-slice borders.

## Portrait (shows `mana_current`)

| Tier | Look |
|---|---|
| `TIER_4_INTACT` | Full uniform, `fabric_opacity` 1.0, no flush. |
| `TIER_3_COMPROMISED` | Inner layer gone, shorter skirt, stockings at 0.75. |
| `TIER_2_EXPOSED` | Short top at 0.8, stockings at 0.35, blush overlay. |
| `TIER_1_CRITICAL` | Top at 0.5, shortest skirt, trembling. |
| `TIER_0_DEPLETED` | The magical layers dissolve during the collapse. |

The shader is `portrait_status.gdshader`, with these uniforms:

- `wear_mask_tex`: which fabric regions thin first
- `fabric_opacity`: driven by the tier
- `flush_intensity`: `instability_gauge / 100`
- `tremor_px`: during encounters and the collapse

The portrait asks `ContentGate.get_presented_outfit_tier(real_tier)` what to draw. The storefront build never draws below `TIER_2`, so below that cap the portrait must show falling mana through flush, tremor and the crystal instead (see `docs/tech/content-gating.md`).

**In and out of his sight.** While she is in his sight (his cone, or camera or fire light, the same rule as enemies), the portrait shows her as she is: her tier, and while an enemy holds her, that kind of enemy's art for the hold's grab tier (see [combat.md](combat.md)), gated like every encounter. Out of his sight her sprite is hidden and the portrait switches to a vague version of the same art, a dark silhouette (`#1A1A24`) that still follows her tier and the grab tier, so the player can tell how far a hold has gone without seeing it. The rim spark on the crystal widget still points to her.

## Crystal widget

- **Brightness shows `mana_total`.** There are no rings or steps, only one glow. It grows with `mana_total`, and distance does not change it.
- **Pulse shows `instability_gauge`.** It beats like a heart from 0.5 Hz to 12 Hz. While she is being harassed or pinned, it locks into a steady magenta hum instead.
- **Tint**: cyan when clean, magenta when contaminated.
- **Menu.** Clicking the widget opens a menu: call her, hand the crystal to her, throw it (see [mana.md](mana.md)), or open the replay (see [events.md](events.md)). Choosing an entry is the confirmation, so a stray click never spends her mana or the charge.
- **Sensory call.** Her portrait shows in full colour for 3 ticks with a one-line room clue. The call makes no noise and costs `spend_mana(0.10 * mana_total)`, so anxious calls have a price. From the second evening on, she also calls him at 17:00: the widget rocks 12° and chimes.
- **Rim spark.** A spark on the rim of the widget points toward her (N, NE, E, and so on) and sharpens within 12 tiles. It is a silent compass.

The exact mapping of crystal visuals is expected to change in playtests.

## Time controls

The controls are **Pause**, **Play** (1 tick/s), **Fast** (3 ticks/s) and **Step** (`Space`; hold it for 1 tick/s). They are always visible, and the active speed is highlighted. See [stealth.md](stealth.md).

## Event cutaways

Events can take over the whole screen with a full-screen art cutaway. See [events.md](events.md).
