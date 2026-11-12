# General Development Plan (`DEVELOPMENT_PLAN.md`)

**Engineering Philosophy**: Klei Entertainment (*Invisible, Inc.* / *Mark of the Ninja*) Tactical Stealth Design — **"Information Is Fun, Ambiguity Is Frustrating, Graybox First, Serious Art Last."**

---

## 1. Viewport, Grid & *Invisible, Inc.* Baseline Numbers (1x1 Logical Tile Scale)

All distances, vision cones, sound ripples, and item areas are standardized on the **1x1 Logical Tile Grid (`1 tile = 32x32px`)** inside a **`1920x1080`** split-screen layout:

### 1.1 Screen & Viewport Geometry (`1920x1080`)
- **Base Viewport**: `1920x1080` (`window/stretch/mode = "canvas_items"`, `aspect = "expand"`).
- **Left 70% Tactical World (`SubViewportContainer`)**: `1344x1080` pixels.
  - At **`2x` integer camera zoom** (`1 logical tile = 64x64 screen pixels`), the tactical viewport cleanly displays **`21 x 16.875` logical tiles** on screen at once—matching standard room dimensions (`18x12` to `24x16` tiles) with almost zero camera scrolling inside a single room.
- **Right 30% Diegetic Status & Portrait Dock (`Control`)**: `576x1080` pixels.
  - **Upper 75% (`576x810`)**: Modular 5-Tier Heroine Portrait Dock (`outfit_integrity_tier` from `TIER_4_INTACT` to `TIER_0_DEPLETED`) driven by `portrait_status.gdshader`.
  - **Lower 25% (`576x270`)**: Resonance Crystal 4-Ring Telemetry Widget + SLG 30-Min Clock + Hands-Free `OBSERVATION_LOOP` controls (`[Auto-Advance]`, `[Hold / Loop]`, `[Advance >> (Space)]`).

### 1.2 *Invisible, Inc.* 1x1 Logical Tile Baseline Tuning Table
*(Note: All numbers are exposed as `@export` or `GameState` constants for rapid playtest balancing.)*

| Category | Parameter / Mechanic | 1x1 Tile Baseline Value | *Invisible, Inc.* Tactical Rationale |
| :--- | :--- | :--- | :--- |
| **Room Scale** | Standard Room Size | `18x12` to `24x16` tiles | Fits comfortably in the `21x16` 2x-zoomed viewport so the player can read an entire room's patrol puzzle at a glance. |
| **Action Energy** | Base Tick Threshold | `100 Energy / tick` | `STEP_DRIVEN` advances 1 tick per standing player step (`2 ticks` per crouched step). |
| **Speeds** | Protagonist Walk / Crouch / Sprint | `100` (`1.0x`) / `200` (`0.5x`, to be tuned) / `50` (`2.0x`) | Standing walk = `1 tick/step`; Crouch = `2 ticks/step` (`0.5 tiles/tick`, `0` noise); Sprint moves 2 tiles per tick (costs `1 player_stamina` out of `4`, emits `4-tile` sound ripple). |
| **Speeds** | Heroine Regroup / Solo / Dash Range | `80 Energy/tile` (`1.25x`) / `100 Energy/tile` (`1.0x`) / `6 tiles` | Regroups slightly faster than enemies so she can disengage after a Boss flank strike or rescue the player; operating alone (`HOLD_COVER` / `AUTONOMOUS_PURGE`) she walks at normal speed so trailing `0.5x` scent-drifters never catch her while she moves. |
| **Speeds** | Enemy Patrol / Scent Drift / Alert Chase | `100` (`1.0x`) / `200` (`0.5x`) / `80` (`1.25x`) | Scent drift (`~`) is half-speed so players have time to hide behind a pillar and hold `[Hold Close]`. |
| **Sight Cones** | Player Standing vs. Crouching (`145°`) | `6 tiles` (Stand) / `3.5 tiles` (Crouch) | Standing gives `+1 tile` foresight over enemies and looks over `Low_Cover`; crouching hides behind `Low_Cover` (`[Hidden]` shield). |
| **Sight Cones** | Enemy & Rival Sight Cone (`145°`) | `5 tiles` (`1-tick ?` grace window) | Stepping into a Red watched tile triggers `?` for 1 tick; stepping out of sight on the next tick downgrades to a single-tile check instead of instant `!` alarm. |
| **Mana Scent** | `aura_scent_radius` (`0%` to `100%` Instability) | `3.5 to 8.0 tiles` (`lerpf`) | Pulses every `3 ticks`. Rendered as a simple static pinkish circle paired with soft pinkish tile highlights on every affected walkable tile. Standing, crouching, and camera-lit areas use identical `aura_scent_radius` values (`0.0` during `[Hold Close]`). |
| **Peak Bloom** | Open Peak vs. `[Hold Close]` Muffled Peak | `6-tile` vs. `4-tile` noise/scent bloom | Intentional `[Hold Close]` Peak behind cover shrinks the bloom to `4 tiles` so only nearby enemies notice. |
| **Companion** | `PASSIVE_FOLLOW` / `HOLD_COVER` & LoS Mode Switch (`[Q]`) | `1-tile` smooth follow / `1.25x AStar` regroup + intent preview + cone brake / `3-tick` LoS glance | Steps `1 tile` into protagonist's vacated cell when adjacent (`0` lag, `0` teleport, `0` doorway blocking); regroups at `80 Energy/tile` (`1.25 tiles/tick`, `5 tiles per 4 ticks`) via `AStarGrid2D` when separated in `PASSIVE_FOLLOW`, displaying a `1T` / `2T>>` Cyan floor intent preview and braking before her 2nd bonus step if it would cross into an enemy vision cone; shifts vision cone toward protagonist in LoS every `3 ticks` when separated; only allows `[Q]` mode switch when heroine can see protagonist. |
| **Heavy Gear** | `heavy_slots_max` | `2 Heavy Slots` | Forces multi-night persistent infrastructure setup before the Boss run. |
| **Gadgets** | `ITEM_WALL_CAMERA` (1 Heavy Slot) | `7-tile` radius (`145°` or `360°` mount) | Permanently lights a room sector, reveals enemy Red cones + **3-tick floor intent arrows**, unlocks `5.0`-mana `6-tile` Dash-Strike, and tags the Rival with a 10-tick Amber Recon Silhouette. |
| **Gadgets** | `ITEM_MOLOTOV` (1 Heavy Slot) | `3x3 tiles` fire + light (`8 ticks`) | Blocks a choke point (`AStarGrid2D` solid); triggers `spend_mana(15.0)` uniform shield on clothed heroine (`TIER_4..1`) while forcing latched Rival to flee; causes **Combat Game Over** if thrown on `TIER_0_DEPLETED` heroine. |
| **Gadgets** | `ITEM_RESONANCE_CRYSTAL` (1 Heavy Slot) | `1.5-tile` (adjacent) hand-off | Transfers `crystal_charge` (`0..150`) on contact; if contaminated, adds `+35.0` instability and `STATUS_AGITATED`. |
| **Pocket Items** | `ITEM_SPINNING_CAMERA` (Max 2) | `5-tile` cone for `10 ticks` | Thrown temporary light; forces Rival to disengage. |
| **Pocket Items** | `ITEM_RESTRAINT_TRAP` (Max 2) | `1x1 tile` floor trap (`5 ticks` pin) | 
Invisible to enemies and Rival; immobilizes for `5 ticks` (if Rival is pinned by a monster for `4 ticks` without rescue, he pops smoke and leaves the map). |
| **Pocket Items** | `ITEM_MOTION_DOORBELL` (Max 3) | `6-tile` noise lure when crossed | Wall tripwire to pull patrols into blind spots or traps. |
| **Pocket Items** | `ITEM_STONE` (Unlimited) | `6-tile` throw range, `4-tile` noise (`2 ticks`) | Basic directional distraction to rotate enemy facing angles. |

### 1.3 Mana, Instability & Complex Peak Recovery Math (`GameState.gd`)
- **Zero-Gap Invariant**:
  `mana_current = mana_total * (1.0 - instability_gauge / 100.0)`
- **Spending Mana (`spend_mana(M)`, `k = spell_strain_factor = 0.35`)**:
  1. `mana_total = maxf(0.0, mana_total - M)`
  2. `delta_current = M * ((1.0 - k) * (1.0 - instability_gauge / 100.0) + k)`
  3. `mana_current = maxf(0.0, mana_current - delta_current)`
  4. Sync `instability_gauge = 100.0 * (1.0 - mana_current / mana_total)` (or `100.0` if `mana_total == 0.0`).
- **Complex Peak Mana Recovery & `40.0%` Instability Reset**:
  When `instability_gauge >= 100.0` or `mana_current <= 0.0`:
  1. **Lose `x%` of current `mana_total`, gain `y%` of `mana_max`** (default `x = 0.25`, `y = 0.15`):
     `mana_total = clampf(mana_total * (1.0 - x) + (y * mana_max), 0.0, mana_max)`
  2. **Reset Instability to `40.0%`**:
     `instability_gauge = 40.0`
  3. **Recalculate Usable Mana (`60%` of new `mana_total`)**:
     `mana_current = mana_total * (1.0 - instability_gauge / 100.0)` (`= mana_total * 0.60`)
  4. **Pin Rescue Window (Instability Only)**:
     Each pinned tick adds `pin_instability_per_tick`, so the window is `ceil((100 - instability_gauge) / pin_instability_per_tick)` ticks. While `TIER_3` or better she self-unpins after `self_unpin_delay_ticks` by spending `self_unpin_mana_cost`, turning the pin into a `hard_fight_ticks` Hard Fight. `GrabState` follows `outfit_integrity_tier` live; `GRAB_HARD_ESCALATION` exists only at `TIER_0` (re-pinned during `recovery_cooldown`).
  5. **Zero Knockback, Collapse & Weakened State**:
     Incapacitates only the `1` enemy currently pinning the heroine (0 knockback). Every Peak starts a collapse (`recovery_cooldown`) with instability held at `100%` (`TIER_0_DEPLETED` by formula); the reset above applies when the collapse ends, then `peak_weakened_ticks` of low speed and low damage. Only an attacker-driven Peak costs `1 SLG tick` (`30 min`).
  6. **Rescue tools (outside boss arenas)**: the Crystal (hand-off or 4-tile throw with line of sight; its charge refills `mana_total` and `mana_current`, lowering instability, so she can self-unpin) and the Molotov (breaks the pin while she is `TIER_1`+). The Sensory Call costs `spend_mana(0.10 * mana_total)` and never lowers `mana_max`.
  7. **Combat model**: enemy HP, heroine damage (reduced vs alerted enemies), per-attack mana costs; see `docs/design/ARCHITECTURE_SPEC.md` 5.7.

---

## 2. Six-Phase Development Roadmap (Serious Art & Portraits Delayed to Phase 6)

### Phase 1: Pure Math, State Bus & Step-Tick Simulation ("The Clockwork Core")
- **Deliverables**:
  - `project.godot`: Configured to `1920x1080`, input map (`WASD`, `Space`, `Ctrl/C`, `F`, `E`, `1–6`, `F1`), and CSV translation hook (`res://data/translations.csv`).
  - `autoload/GameState.gd`: Implements the Zero-Gap Mana/Instability math, Complex Peak Recovery (`-x% mana_total + y% mana_max`, `40.0%` instability reset), `outfit_integrity_tier` state machine, SLG 30-min clock, and 3-Tier Rolling Auto-Save (`autosave_pre_combat.sav`, `autosave_day_start.sav`, `history_day_01..15.sav`).
  - `autoload/TickManager.gd`: Implements the 100-Point Action Energy Accumulator and `STEP_DRIVEN`, `RESCUE_AUTO_TICK` (`0.35s/tick`), and `OBSERVATION_LOOP` modes.
  - Headless verification script testing 100% of mana/instability edge cases and Double-Pin fail-forward resolution.

### Phase 2: Klei Tactical Grid, Sight Cones & Companion Leash ("The Graybox Stealth Sandbox")
- **Deliverables**:
  - `scenes/combat/TacticalGrid.tscn` + `.gd`: `32x32px` 1x1 `TileMapLayer` + `AStarGrid2D` (`DIAGONAL_MODE_NEVER`) with custom tile flags (`is_wall`, `is_low_cover`, `is_water_contaminated`).
  - **Dual-Layer Vision Renderer**: Smooth `145°` `PointLight2D` cones + crisp **1px Red tile-border overlay**, **3-tick dotted floor intent arrows** inside Camera light, **blue `[Hidden]` Low-Cover shield icons**, and **45% pillar opacity fade**.
  - **Protagonist & Heroine Entities (Colored Graybox Shapes + Direction Labels)**:
    - Synchronized crouch (`[Ctrl / C]`), `2-tile` `PASSIVE_FOLLOW` leash with automatic doorway cell-swapping, `[Hold Close / Suppress Aura]` (`12px` sub-tile tween, `aura_scent_radius = 0`, `+2.5` instability/tick), and `[F]` `6-tile` Illuminated Dash-Strike (`5.0` mana, `8-tick` cooldown).
  - **Standard Patrol Enemy AI**: `PATROL` -> `SCENT_DRIFT (~)` -> `SUSPICIOUS (?, 1-tick grace)` -> `ALERT (!)` -> `PINNING` -> (`HARD_FIGHT` after self-unpin) -> incapacitated at Peak with zero knockback.
  - **Content Gate**: `ContentGate` autoload + `ContentPolicy` resources (full vs. storefront). See `docs/CONTENT_GATING.md`.

### Phase 3: Procedural Diegetic 70/30 HUD & Developer Telemetry ("Barless Feedback Without Art")
- **Deliverables**:
  - **70/30 Split-Screen Master Scene (`scenes/ui/MainHUD.tscn`)**: `1344x1080` Left `SubViewportContainer` + `576x1080` Right Control Dock + Bottom Tactical Strip.
  - **Procedural Mannequin Portrait + `shaders/portrait_status.gdshader`**:
    - 5 geometric clothing layers (`Blouse`, `Skirt`, `Stockings`, `Inner`, `Base`) that visibly shorten, thin (`fabric_opacity`), blush (`flush_intensity`), and tremble (`tremor_px`) across `TIER_4_INTACT` to `TIER_0_DEPLETED` without needing final illustrations.
  - **Procedural 4-Ring Resonance Crystal Widget**:
    - Concentric polygon rings displaying `mana_total` brightness, `0.5–12 Hz` heartbeat flicker (`instability_gauge`), continuous magenta flatline hum when harassed/pinned, and Cyan/Magenta contamination tint.
  - **`F1` Klei Developer Telemetry Overlay**: Toggleable debug numbers over the graybox for rapid tuning.

### Phase 4: Tactical Gadgets, Bureau Inspector Stalker AI & 3-Beat Boss Arena
- **Deliverables**:
  - **2-Heavy-Slot + Pocket Gadget System**: `ITEM_WALL_CAMERA` (persistent across nights), `ITEM_MOLOTOV` (`3x3` fire + uniform shield vs. `TIER_0_DEPLETED` friendly-fire Game Over), `ITEM_RESONANCE_CRYSTAL` (clean vs. contaminated transfer), `ITEM_SPINNING_CAMERA`, `ITEM_RESTRAINT_TRAP`, `ITEM_MOTION_DOORBELL`, and `ITEM_STONE`.
  - **Bureau Inspector (`LimboAI` / Hierarchical State Machine)**:
    - 6-tick Amber Diamond fog ping, non-destructive Wall Camera 10-tick Recon Silhouette tag, zero-cone `1x3` frontal check vs. `270°` blind-spot trap vulnerability, patrol-route omniscience (avoids unalerted patrols only), 4-tile noise rotation, `10-tile` earshot rescue override, `RIVAL_LURK_WATCH` (`2+` enemies vulture cover retreat), and `RIVAL_RECOVERY_EXPLOIT` (vulture return during `recovery_cooldown`).
  - **Shortcut Brute (`1x1`) & Arena Bosses (`2x2`)**:
    - Highlighted Rear Weak-Point tiles, 3-Beat Hit-and-Run loop (`1–2 tick` stagger, 0 knockback), and all 4 Player Rescue Vectors.

### Phase 5: SLG Daily Schedule & Full 3-Chapter Greybox Campaign
- **Deliverables**:
  - **SLG Daily Loop UI & Event Runner**: Morning Commute (Yamanote vs. Keihin-Tohoku window sightline, escalation capped at `L3_HARD_ESCALATION`, Escort option), Daytime (Work Shift vs. Recon, `-0.5%` instability/tick), Evening Dungeon (`21:00` curfew auto-extraction), and Night Apartment (`intimacy_level` progression, Crystal charging, Aftermath telemetry log deduction, `85%` overnight instability decay).
  - **Playable Greybox Campaign**:
    - Chapter 1 (`2–3` flat rooms), Chapter 2 (`5–6` elevation/contaminated water rooms + Forgotten Wall Camera check), and Chapter 3 (Multi-sector quarantine complex + Chipped Contaminated Crystal side-quest).

### Phase 6: Final Pixel Art, Layered Portraits, Audio & Localization (Strictly Last)
- **Deliverables**:
  - Replace `32x32px` graybox tiles, `32x48px` walk sprites, and `64x64px` flat-baseline encounter animations using the Aseprite / PixelLab / Retro Diffusion / ComfyUI Grimoire pipeline.
  - Replace the Right 30% procedural mannequin layers with final high-resolution layered portrait illustrations and `wear_mask_tex` masks.
  - Populate `zh_CN`, `zh_TW`, and `ja` translations in `res://data/translations.csv` and integrate final audio/SFX.

