<!-- Exported from Google Docs: https://docs.google.com/document/d/1NvEbeeFkmrA3eHCS3qZm_J4Jwcd7-PAOZaODN_Xx7Io/edit -->
<!-- Working copy in the repo; edit this file. -->

# System Architecture and State Specification

**Source Reference:** [Original Game Design Document](https://docs.google.com/document/d/1xCKEANgB-mbMc3bA9VXpOSgthzuMfqmO_qPDxkTl1Vk/edit?usp=drivesdk&ouid=115039053820869511828)  
**Target Engine and Build:** Godot 4.x Standard Edition (Statically Typed GDScript + C++ GDExtensions).

### 1. Engine Stack and Core Dependencies

| Subsystem | Technology / Node | Architectural Role |
|---|---|---|
| **Core Scripting** | **GDScript (Standard Build)** | Primary gameplay, UI, and state machine scripting with instant hot-reloading and native plugin compatibility. |
| **Grid Pathfinding** | [**`AStarGrid2D`**](https://docs.godotengine.org/en/stable/classes/class_astargrid2d.html) **(C++ Core)** | 1x1 Logical Tile Grid (`32x32px` tiles, `1x1` character footprints) locked to 4 cardinal directions (`diagonal_mode = DIAGONAL_MODE_NEVER`) paired with visual sub-tile offset tweens. |
| **Map & Elevation** | [**`TileMapLayer`**](https://docs.godotengine.org/en/stable/classes/class_tilemaplayer.html) **+** [**`NavigationServer2D`**](https://docs.godotengine.org/en/stable/classes/class_navigationserver2d.html) | Orthogonal 3/4 top-down tile layers storing per-tile custom metadata (`elevation_level: int`, `is_trap: bool`, `surface_type: int`) and `LightOccluder2D` polygons on walls/pillars. |
| **Vision & Fog of War** | [**`PointLight2D`**](https://docs.godotengine.org/en/stable/classes/class_pointlight2d.html) **+** [**`CanvasModulate`**](https://docs.godotengine.org/en/stable/classes/class_canvasmodulate.html) | GPU-accelerated 2D darkness modulation and shadow-casting `145°` vision cones and camera lights blocked by pillars/walls ([2D Lights and Shadows in Godot](https://docs.godotengine.org/en/stable/tutorials/2d/2d_lights_and_shadows.html)). |
| **Companion & Enemy AI** | [**`LimboAI`**](https://www.reddit.com/r/godot/comments/18gm4os/limboai_behavior_trees_state_machines_for_godot_4/) **(C++ GDExtension)** | Hierarchical State Machines and Behavior Trees paired with a 2D `PackedFloat32Array` Influence Map. |
| **UI & Portrait Layering** | [**`CanvasLayer`**](https://docs.godotengine.org/en/4.4/classes/class_canvaslayer.html) **+ Global** **`Theme`** | Independent screen-space UI rendering unaffected by world fog lighting, styled globally via 9-slice (`NinePatchRect`) textures. |
| **Editor AI Bridge** | [**Godot AI (hi-godot/godot-ai)**](https://github.com/hi-godot/godot-ai) | Live-editor MCP bridge over `stdio` for scene inspection, running `project_run`, and reading debugger logs (`logs_read`). |

### 2. Core Variable Glossary and Data Schema

All scripts, scenes, UI labels, and behavior trees are built strictly in English using standardized identifiers (with user-facing text routed through external CSV translation keys via [`ResourceImporterCSVTranslation`](https://docs.godotengine.org/en/stable/classes/class_resourceimportercsvtranslation.html) for English, Chinese, and Japanese distribution):

| English Identifier | Type and Range | Architectural Definition |
|---|---|---|
| `mana_max` | `float (100.0)` | Base maximum capacity of the heroine's mana pool. |
| `instability_gauge` | `float (0.0 to 100.0)` | Locks away `instability_gauge %` of `mana_total`; drives `aura_scent_radius`, portrait blush/version thresholds, and Resonance Crystal heartbeat flicker frequency (which shifts to a continuous flatline hum whenever the heroine is actively being harassed). |
| `mana_total` | `float (0.0 to mana_max)` | Total daily mana reserve stored in the heroine's body; restored by overnight sleep or Resonance Crystal contact. Displayed diegetically via Resonance Crystal brightness (4 internal facet rings) with zero UI bars. |
| `mana_current` | `float (0.0 to mana_total)` | Strictly calculated as `mana_total * (1.0 - instability_gauge / 100.0)` at all times so gaining instability always reduces usable mana with zero dead zones. Displayed diegetically via the heroine's portrait (`outfit_integrity_tier` and `fabric_opacity`) with zero UI bars. |
| `spell_strain_factor` | `float (0.0 to 1.0, default 0.35)` | Tuning slider controlling how much spending mana while unstable nudges `instability_gauge` upward. |
| `outfit_integrity_tier` | `enum (TIER_4_INTACT to TIER_0_DEPLETED)` | Diegetic HUD state replacing a traditional mana bar; drives portrait layer visibility, portrait version, and shader opacity. |
| `aura_scent_radius` | `float (3.5 to 8.0 tiles)` | Circular mana-scent detection ring around the heroine that scales linearly with `instability_gauge`. |
| `intimacy_level` | `float (0.0 to 100.0)` | Gates home SLG interactions and unlocks higher-efficiency couple crystal-charging tiers. |
| `crystal_charge` | `float (0.0 to 150.0)` | Insulated mana reserve carried by the crystal object (which is usually carried by the protagonist) |
| `crystal_is_contaminated` | `bool` | Crystal object state. Set to `true` when exposed to contaminated water (mostly through the protagonist); triggers `STATUS_AGITATED` upon crystal contact to the heroine, who absorbs `crystal_charge` into `mana_total` and `mana_current` (see Contact Absorption Rule). |
| `recovery_cooldown` | `float (ticks)` | Collapse after any Peak: `instability_gauge` stays at `100.0` so she is `TIER_0_DEPLETED` and cannot move or act; the Peak reset (`mana_total` formula, instability 40) applies when it ends. She then stands up weakened for peak_weakened_ticks (movement cost x weakened_move_cost_multiplier, damage x weakened_damage_multiplier). A clean Crystal charge ends the collapse early. |
| `heavy_slots_max` | `int (2)` | Maximum number of heavy items (Wall Camera, Molotov, Resonance Crystal) the protagonist can carry per run. Needs balancing. Potentially modifiable in-game through player upgrades. |
| `player_stamina` | `int (0 to 4)` | Consumed (`1` per step) to sprint about `2 tiles/tick` (tuning); regenerates when waiting or walking unalerted. Needs balancing. Potentially modifiable in-game through player upgrades. |
| `heroine_dash_cd` | `int (0 to 8 ticks)` | Cooldown timer after executing an `6-tile Dash-Assassination` on an illuminated enemy. Needs balancing. Potentially variable depending on `instability_gauge` |
| `chapter_day_index` | `int (1 to 15)` | Tracks daily progression within a chapter. |
| `enemy_adaptation_tier` | `int (0 to 3)` | Increments when the heroine outer patrols the same combat area. Reducible through certain player interactions. Exact mechanism needs balancing. |
| `rival_interference_level` | `int (0 to 5)` | Tracks rival harassment escalation on the heroine. Affected by in-game events. |
| `event_flags` | `int (Bitmask)` | Bitmask tracking events. Used for triggering other in-game events. |

### 3. Global State Bus (`GameState.gd` Specification)

#### 3.1 Core Formulas and Aura Suppression Math

- **Strict Usable Mana Invariant (Zero Slack Gap)**:  
  `mana_current = mana_total * (1.0 - instability_gauge / 100.0)`
- **Gaining or Losing Instability (`add_instability(delta)`)**:  
  `instability_gauge = clampf(instability_gauge + delta, 0.0, 100.0)`  
  `mana_current = mana_total * (1.0 - instability_gauge / 100.0)`  
  (If `instability_gauge` reaches `100.0` or `mana_current` reaches `0.0`, trigger Peak immediately.)
- **Spending Mana in Combat (`spend_mana(M)`** **with Tuning Slider** **`k = spell_strain_factor = 0.35`)**:
  - 1. `mana_total = maxf(0.0, mana_total - M)`
  - 2. `delta_current = M * ((1.0 - k) * (1.0 - instability_gauge / 100.0) + k)`
  - 3. `mana_current = maxf(0.0, mana_current - delta_current)`
  - 4. If `mana_total` is `0.0` or `mana_current` is `0.0`, set `instability_gauge = 100.0` and trigger Peak; otherwise sync `instability_gauge = 100.0 * (1.0 - mana_current / mana_total)`.
- **Daily & Overnight Instability Persistence**:
  - Daytime passive decay (`09:00–17:00`): `-0.5` instability per 30-min SLG tick (`-8.0` total across daytime), ensuring Morning SLG and Subway harassment directly impact Evening Combat.
  - Overnight sleep (`24:00–07:00`): Restores `mana_total = mana_max (100.0)` and decays `instability_gauge` by `85%` (`instability_gauge = instability_gauge * 0.15`), leaving a small residual morning blush after high-instability days.
- **Dynamic Mana Scent Radius (`aura_scent_radius`)**:
  - Base formula: `aura_scent_radius = lerpf(3.5, 8.0, instability_gauge / 100.0)` (identical inside and outside camera light).
  - **Protagonist Close-Contact Aura Hold** (when adjacent behind cover): Sets `aura_scent_radius = 0.0` immediately while incrementing `instability_gauge += 2.5` per tick.
  - **Heroine Self-Suppression**:
    - If `instability_gauge < 40.0` (Safe Threshold): Reduces `aura_scent_radius` by `70%` with `0.0` instability cost.
    - If `instability_gauge >= 40.0` (Sensitized Threshold): Autonomous AI **never** triggers self-suppression. If forced manually by player command, reduces `aura_scent_radius` by `70%` while incrementing `instability_gauge += 4.0` per tick.
  - **Peak Instability Bloom (`mana_current == 0.0`** **or** **`instability_gauge >= 100.0`) & Intentional** **`[Hold Close]`** **Reset**:
    - **Peak State Transition & Formula (Zero Knockback)**: Peaking (`TIER_0_DEPLETED`) produces **zero knockback** ([Meaningful Choices in Combat Systems](https://reposit.haw-hamburg.de/bitstream/20.500.12738/15849/1/MA_Meaningful_choices_combat_systems.pdf?ref=blog.woojinkim.org)). Her point-blank mana discharge incapacitates **only the 1 enemy currently pinning her**, while she collapses in place into `recovery_cooldown` (`TIER_0_DEPLETED`, 0 clothing). If a 2nd enemy is adjacent, it immediately initiates a continuous chain encounter on her during `recovery_cooldown` (and is incapacitated when she Peaks a second time). State formula: `mana_total = clampf(mana_total * (1.0 - x) + (y * mana_max), 0.0, mana_max)` (default `x = 0.25`, `y = 0.15`), and the collapse (`recovery_cooldown`) starts with `instability_gauge` held at `100.0`; only when the collapse ends does `instability_gauge` reset to `40.0` (`mana_current = mana_total * 0.60`), after which she stands up weakened for peak_weakened_ticks (see 5.7). Every Peak follows this, including a Peak with no attacker (for example mana spent to zero), which costs no SLG time.
    - **Intentional In-Combat Peak via** **`[Hold Close / Suppress Aura]`**: When `instability_gauge` is high in combat, the player can hold `[Hold Close]` behind safe cover (`+2.5` instability/tick) to intentionally trigger a muffled Peak in the protagonist's arms (`4-tile muffled bloom ring instead of 6 tiles`), followed by a short collapse (`peak_bloom_freeze_ticks`), after which instability_gauge resets to 40.0 (mana_total = mana_total * (1.0 - x) + y * mana_max), unlocking 60% of mana_total back into `mana_current`.
- **100% Barless Diegetic Telemetry Output (Zero UI Bars)**:
  - **Crystal Brightness (`mana_total`)**: `crystal_brightness = clampf((mana_total / 100.0) * (1.0 / maxf(grid_distance_to_heroine, 1.0)), 0.05, 1.0)`, rendered across **4 internal crystal facet rings** (`75–100%` Full Halo, `50–74%` Steady Core, `25–49%` Half-Lit Heart, `1–24%` Pinpoint Ember).
  - **Crystal Flicker vs. Flatline Hum (`instability_gauge`** **& Harassment)**: When unharassed, pulses like a heartbeat at `crystal_flicker_hz = lerpf(0.5, 12.0, instability_gauge / 100.0)`. When the heroine is actively being harassed or pinned (`is_being_harassed == true`), locks into a **continuous flat-frequency magenta resonance hum** ([r/ItsAllAboutGames diegetic UI analysis](https://www.reddit.com/r/ItsAllAboutGames/comments/1wle3xx/dead_space_solved_ui_clutter_sixteen_years_ago_so/)).
  - **Heroine Portrait (`mana_current`)**: Driven by `effective_mana_ratio = mana_current / mana_max` across the 5 `outfit_integrity_tier` states.
  - `crystal_tint = Color("#D500F9") if crystal_is_contaminated else Color("#00E5FF")`
  - **Crystal Visual Telemetry (Deferred for Playtest Iteration) & Sensory Voice Calls (10% Mana Cost, 0 Noise)**: Note that the exact visual telemetry mapping on the Resonance Crystal (such as mapping crystal luminance to `mana_current`, pulse speed to `instability_gauge`, and a strong purplish-violet overlay `#8A2BE2` to `crystal_is_contaminated`) is deferred for live playtest iteration. Starting on Night 2 at `17:00`, incoming calls rock the right-dock Crystal widget back and forth by `12 degrees` with a chime. In evening combat, whenever the heroine is outside the protagonist's direct line-of-sight (distance greater than `6 tiles` or occluded by walls), her right-dock portrait dims into a dark Unknown Silhouette (`#1A1A24`). Left-clicking the Crystal widget triggers a Sensory Resonance Call that reveals her live portrait in full color for `3 ticks` with zero enemy noise attraction, running `spend_mana(0.10 * mana_total)` (usable mana drops, mana_total and instability_gauge update with it, mana_max never changes) plus providing a 1-line room clue.  
    **Crystal Rim Spark (Silent Resonance Compass)**: When the heroine is outside the protagonist's vision cone (and outside active Wall Camera cones), her sprite and vision cone are hidden in the fog of war and her right-dock portrait dims into an Unknown Silhouette (`#1A1A24`). To guide the player without sound ripples, a bright directional spark along the outer rim/bezel of the right-dock Crystal widget points toward the direction of her twin shard (N, NE, E, etc.), narrowing into a sharp point within 12 tiles.
- **Contact Absorption Rule**:
  - While carried by the non-magical protagonist, `crystal_charge` is 100% insulated from the heroine's state fluctuations.
  - The `ITEM_RESONANCE_CRYSTAL` can be either handed over when adjacent (`distance <= 1 tile`) or thrown up to `4 tiles` with unobstructed line-of-sight onto the heroine's tile. When any crystal or shard makes physical contact with the heroine (and `interact_triggered == true`), its stored energy transfers immediately:
    - If `crystal_is_contaminated == false`: Stored `crystal_charge` refills `mana_total = minf(mana_total + crystal_charge, mana_max)` and restores `mana_current = minf(mana_current + crystal_charge, mana_total)`; `instability_gauge` is then re-derived from the zero-gap invariant, so it drops. If that lifts her to `TIER_3` or better she self-unpins (no separate pin-break rule).
    - If `crystal_is_contaminated == true`: `instability_gauge = minf(instability_gauge + 35.0, 100.0)` and `status_effect = STATUS_AGITATED`.
    - In both cases, `crystal_charge` resets to `0.0` upon transfer.

#### 3.2 Diegetic Mana HUD Mapping (`outfit_integrity_tier`)

| Tier Enum | `effective_mana_ratio` Range | Portrait Layer and Shader Parameters | Mechanical Triggers Enabled |
|---|---|---|---|
| `TIER_4_INTACT` | `0.75` to `1.00` | All uniform layers visible; `fabric_opacity = 1.0`; `flush_intensity = 0.0`. | Full combat stats; immune to passive commute escalation. |
| `TIER_3_COMPROMISED` | `0.50` to `0.74` | Inner layer hidden; skirt switched to short variant; stocking `fabric_opacity = 0.75`. | Minor stats penalty; visual warning on portrait dock. |
| `TIER_2_EXPOSED` | `0.25` to `0.49` | Top switch to short version fabric_opacity = 0.8, stockings `fabric_opacity = 0.35`; blush overlay active. | Unlocks **Morning Escort** option; exposes heroine to 20:30 Return Train encounters if unescorted. |
| `TIER_1_CRITICAL` | `0.01` to `0.24` | Top fabric_opacity = 0.5; skirt switch to shortest variant; `tremor_amplitude = 3.0`. | Loses unlit 1v1 fights; triggers `rival_suspicion_flags` if commuting alone. |
| `TIER_0_DEPLETED` | `0.00` | Temporary dissolve of magical uniform layers; enters `recovery_cooldown`. | Immobilized during recovery_cooldown (collapse), then weakened (slow movement, low damage) for peak_weakened_ticks. Mana and instability_gauge reset when the collapse ends (loses x% of mana_total, gains y% of mana_max, instability_gauge = 40.0%). |

### 4. SLG Time-Management and Anti-Deadlock Save System

#### 4.1 Discrete SLG Tick Scheduler

- **Tick Resolution**: `1 SLG tick = 30 in-game minutes`.
- **Open-Ended Self-Paced Calendar (No Hard Chapter Boss Deadline)**: `chapter_day_index` ticks forward open-endedly (`Day 1, Day 2 ... Day N`) with no Game Over deadline ([r/rpg_gamers time limit discussion](https://www.reddit.com/r/rpg_gamers/comments/1oxsg77/how_do_you_feel_about_time_limits_in_rpgs/)); 15 days in Chapter 3 is the natural content pacing benchmark, and a chapter ends only when the player defeats the Chapter Boss.
- **Daily Phases**:
  - `PHASE_MORNING_COMMUTE` (`07:00–09:00` / 4 ticks)
  - `PHASE_DAYTIME` (`09:00–17:00` / 16 ticks)
  - `PHASE_EVENING_OPERATIONS` (`17:00–21:00` / 8 ticks — interruptible on any tick boundary)
  - `PHASE_NIGHT_HOME` (`21:00–24:00` / 6 ticks)

#### 4.2 Anti-Deadlock Combat Resolution & Rolling Auto-Save Architecture

- **1. In-Combat Double-Defeat Resolution & Fail-Forward Architecture (Zero Hard Deadlock)**:
  - If the protagonist is restrained by an enemy (see target priority in 5.7) while the heroine is still active, `TickManager` switches to `RESCUE_AUTO_TICK` (`0.35s/tick`) and the heroine overrides all priorities to sprint along the shortest [`AStarGrid2D`](https://docs.godotengine.org/en/stable/classes/class_astargrid2d.html) path to free him (granting a 3-tick smoke/adrenaline immunity window upon rescue so they cannot be instantly re-pinned).
  - **Fail-Forward Combat Resolution (Zero Game Over, Zero Knockback, & Enemy Incapacitation on Peak)**: Because reaching Peak (`instability_gauge hits 100.0 while pinned`) produces **zero knockback** ([Meaningful Choices in Combat Systems](https://reposit.haw-hamburg.de/bitstream/20.500.12738/15849/1/MA_Meaningful_choices_combat_systems.pdf?ref=blog.woojinkim.org)), incapacitating only the single enemy pinning her while collapsing her in place into `recovery_cooldown` (with adjacent enemies immediately chaining encounters until subsequent Peaks), and converges `mana_total` toward a steady floor (`(y / x) * mana_max`) at the cost of **1 SLG tick (30 minutes)** per attacker-driven Peak (a Peak with no attacker costs no time), even a Double-Pin (Protagonist pinned + Heroine pinned) resolves automatically without a Game Over screen: the heroine Peaks, incapacitates her attacker, finishes `recovery_cooldown`, and charges over (`RESCUE_AUTO_TICK`) to free the protagonist ([r/rpg fail-forward design](https://www.reddit.com/r/rpg/comments/15gf31n/is_there_any_reason_not_to_use_a_failforward/)). If the evening clock reaches `21:00` curfew, the couple automatically extracts home for the night while keeping all placed cameras and unlocked shortcuts.
  - **Unified Ambush Rescue Window (`instability_gauge`) & Clothing-Driven Grab States (`outfit_integrity_tier`)**: When the heroine is ambushed and pinned by an enemy (`STATE_PINNED`), she progresses all the way to 100.0 Peak unless the player intervenes (a thrown or handed Crystal, or a Molotov while she is `TIER_1` or better; the only rescue tools outside boss arenas). Instead of separate mid-grab stage timers, the rescue window depends directly on her current `instability_gauge`, which naturally increments by `+x%` per tick while pinned until reaching 100.0 Peak. The grab state (GameStateBus.GrabState) is derived live from outfit_integrity_tier on every pinned tick, with no stage timers, and maps to a content EscalationLevel:  
    • **Step 1 — Healthy Condition (`TIER_4_INTACT`** **or** **`TIER_3_COMPROMISED`,** **`effective_mana_ratio`** **at least 0.50)**: Presents GRAB_OVER_CLOTHES (EscalationLevel L1) for self_unpin_delay_ticks (default 1), after which the heroine automatically executes spend_mana(self_unpin_mana_cost = 20.0) to break the pin herself (TickManager PinResolution.SELF_UNPIN) and lock the attacker into a hard_fight_ticks (default 3) Hard Fight (enemy state HARD_FIGHT), defeating the enemy on her own unless another alerted enemy pins her first, which interrupts the fight while producing a clear 20%+ Crystal drop warning for the player.  
    • **Step 2 — Compromised Condition (`TIER_2_EXPOSED or TIER_1_CRITICAL`,** **`effective_mana_ratio`** **0.01 to 0.49)**: Presents GRAB_EXPOSED_CONTACT (EscalationLevel L2). She can no longer self-unpin and progresses at `+x%` `instability_gauge` per tick to Peak #1 (which incapacitates the attacker and drops her to TIER_0_DEPLETED / recovery_cooldown) unless the player rescues her with a thrown or handed Crystal or a Molotov.  
    • **Step 3 — Depleted Condition (`TIER_0_DEPLETED`,** **`only`** **during recovery_cooldown)**: Presents GRAB_HARD_ESCALATION (EscalationLevel L3). A first pin always Peaks before TIER_0, so this is reachable only through a re-pin during recovery_cooldown, keeping hard escalation 100% avoidable.
  - **Low-Mana Sector Mastery & Fast-Travel Unlock (Less Than 15.0 Mana Room Clear)**: Crossing an evening combat room from entrance to exit while spending less than `15.0` mana keeps the Exit Doorway's Cyan Resonance Seal intact (spending `15.0` or more mana shatters the seal to grey) and permanently unlocks `"[F: Fast-Traverse Secured Sector (0 Mana)]"` on future nights.
- **2. Rolling Multi-Slot Auto-Save (Preventing Economic/Schedule Deadlocks)**:
  - Never overwrite a single auto-save file mid-dungeon. The save manager writes three isolated automatic tiers (`< 15 KB` JSON/Resource each):
    - `autosave_pre_combat.sav`: Written right before entering an evening RPG map (`17:00` or `19:30`).
    - `autosave_day_start.sav`: Written at `07:00` of the current day.
    - `history_day_01.sav` through `history_day_15.sav`: Rolling daily morning snapshots for every day of the chapter, allowing the player to rewind to any previous morning if they ever mismanage money or gear.

### 5. RPG Fine Sub-Grid, Step-Tick Engine, and AI Specification

#### 5.1 1x1 Logical Tile Grid and Step-Tick Energy Accumulator (`TickManager.gd`)

- **1x1 Logical Tile Grid & Character Collision Scale**:
  - 1 Logical Tile = `32x32 pixels` (locked to 4-direction cardinal movement with `DIAGONAL_MODE_NEVER` in [`AStarGrid2D`](https://docs.godotengine.org/en/stable/classes/class_astargrid2d.html)).
  - **Character Collision Footprint**: All human-sized characters (Protagonist, Heroine, Rival, standard enemies, and Boss 1) occupy a **1x1 logical tile** (`32x32px` base collider, `32x48px` locomotion sprite, `64x64px` flat-baseline encounter sprite).
  - **Visual Sub-Tile Offset Tween Rule**: Logical coordinates remain strictly on 1x1 tiles, while a `0.15s to 0.25s` Godot Tween shifts `Sprite2D.position` by `10 to 14 pixels` across the tile boundary during close-contact interactions (such as lunging forward to strike a Boss's rear weak point or stepping `12px` into the heroine's tile during [Hold Close / Suppress Aura]) before springing back to `(0, 0)`.
  - **Standard Room Dimensions**: `18x12` to `24x16` logical tiles.
- **Three** **`TickManager`** **Execution Modes**:
  - 1. `STEP_DRIVEN`: Advances `1 combat tick` (`100 Energy Units`) when the player moves (`WASD`), uses an item (`1–6`), or waits (`Space`).
  - 2. `RESCUE_AUTO_TICK`: Advances `1 combat tick` automatically every `0.35s` while the protagonist is restrained, until the heroine reaches his cell.
  - 3. `OBSERVATION_LOOP`: Activates when the heroine is in a trap/encounter state while the protagonist is unspotted (if he is spotted or chased, play stays STEP_DRIVEN with the pin still running). Plays portrait and pixel animations continuously in real time with hands-free UI controls (`[Auto-Advance] advances 1 combat tick every observation_tick_interval_sec, [Hold / Loop] freezes time so the current grab state loops, [Advance >> (Space)] advances 1 tick). Moving or using an item exits the presentation; the pin itself continues and each step still advances combat ticks.`
- **Action Energy Accumulator (1x1 Tile Scale)**:
  - Each combat tick adds an entity's speed to its energy accumulator; actions execute when threshold energy is reached (1 tile = 32x32px):
    - `Protagonist Walk = 100 Energy/tile` (`1 tile/tick`); `Protagonist Crouch Walk = 200 Energy/tile (0.5 tiles/tick, playtest tuning value, 0 step noise)`; `Protagonist Sprint = 50 Energy/tile` (`2 tiles/tick`, costs `1 player_stamina`, emits `4-tile` sound ripple).
    - `Heroine Escort Follow (PASSIVE_FOLLOW) = 80 Energy/tile` (`1.25 tiles/tick` to stay tightly leashed with the player); `Heroine Solo Advance (AUTONOMOUS_PURGE) = 100 Energy/tile` (`1.0 tile/tick`, matching standard walk speed so she is never artificially slowed below patrolling enemies).
    - `Enemy Patrol (STATE_PATROL) = 100 Energy/tile` (`1.0 tile/tick`); `Enemy Scent Drift (STATE_SCENT_DRIFT) = 200 Energy/tile` (`0.5 tiles/tick`); `Enemy Alert Chase (STATE_CHASE) = 80 Energy/tile` (`1.25 tiles/tick`, gaining 1 tile every 4 ticks to prevent infinite pillar kiting, paired with a 6-tick frenzy burst followed by a 1-tick snarl pause and strict `last_seen_tile` pathfinding that freezes target coordinates the instant line-of-sight is broken).
  - **Floor Intent Arrows**: Enemies render dotted directional arrows on the logical floor tiles they will step onto on upcoming ticks.

#### 5.2 Detection, Sight Cones, and Pillar Occlusion

- **Dual-Layer Vision Rendering (**[**Invisible, Inc.**](https://www.rockpapershotgun.com/the-secret-behind-invisible-inc-is-giving-you-loads-of-information) **Pattern)**:
  - 1. **Layer 1 (Analog Atmosphere)**: Renders a smooth analog 145-degree [`PointLight2D`](https://docs.godotengine.org/en/stable/classes/class_pointlight2d.html) cone with `shadow_enabled = true` blocked by walls and pillars. Friendly PointLight2D vision masks include a 1-tile adjacent "Neck-Sense" proximity halo around the character's own sprite in addition to the 6-tile 145-degree forward cone, ensuring an enemy 1 tile behind the player's spine is visible.
  - 2. **Layer 2 (Discrete Grid Precision)**: Checks tile center points via physics raycast (`intersect_ray()`) and renders a crisp, single-color Red 1px inner border on every watched floor tile, eliminating edge-of-cone ambiguity.
- **Strict Unlit Fog vs. Camera Patrol-Arrow Foresight**:
  - In unlit fog (no camera coverage), enemies and their vision cones remain completely hidden until the enemy body enters the player's short 145-degree vision cone (and there is no free corner/doorway peeking, preserving multi-day stage difficulty).
  - Inside an active Wall Camera (7-tile radius) or Spinning Camera (5-tile cone), enemies automatically reveal their Red vision borders AND **3-tick dotted patrol intention arrows** on the floor.
- **Synchronized Crouch, Low Cover, and 3/4 Top-Down Occlusion Rules**:
  - Pressing `[Ctrl / C]` toggles `is_crouching` for both the protagonist and heroine simultaneously when in `PASSIVE_FOLLOW`.
  - Open-floor enemy vision (5 tiles) detects standing and crouching units equally, keeping enemy vision cones a single Red shade.
  - **Standing Mode**: Friendly vision cone is `6 tiles` (1 tile longer than enemies) and looks over waist-high Low_Cover props (desks, crates, half-walls) at `100 Energy/tile` (1.5-tile step sound).
  - **Crouching Mode**: Friendly vision drops to `3.5 tiles` (blocked by Low_Cover), Low_Cover blocks enemy line-of-sight (displaying a blue Hidden shield icon on the tile), movement costs 200 Energy/tile (playtest tuning value) with 0 step noise, and the heroine's aura_scent_radius is unchanged (crouching never reduces scent).
  - **3/4 Top-Down Readability**: Interior South walls use thin cutaway cross-sections; tall pillars automatically fade to 45% opacity (`modulate.a = 0.45`) when a unit or red danger tile border is directly behind them; `Camera2D` applies a 2.5-tile vertical look-ahead offset when moving North or South.
- **Two-Step Enemy Detection Sequence**:
  - 1. **Mana Scent Drift (`~`** **Icon)**: Every `3 ticks`, the heroine's cyan pulse checks enemies within `aura_scent_radius (3.5–8.0 tiles)`. Unseen enemies in unlit fog do not render a free radar echo ping to the player or heroine. The `~` icon only renders over an enemy's head when that enemy is inside a friendly vision cone or Wall Camera cone. Because `STATE_SCENT_DRIFT` moves at `0.5 tiles/tick` while the heroine walks at `1.0 tile/tick`, scent-drifting enemies trail behind her and only catch up when she stops for a multi-tick fight.
  - 2. **Visual Sight Lock (`?`** **to** **`!`)**: Entering an enemy's unobstructed `145°` sight cone (5 tiles on 1x1 logical grid) triggers a **1-tick freeze (`?`)**. Stepping behind a pillar within that 1 tick downgrades the enemy to a quiet single-cell check; remaining in sight triggers **`!`**, alerting allies within 8 tiles and starting a full chase toward the last known position. Unalerted enemies (`STATE_PATROL`, `STATE_SCENT_DRIFT`, and `?`) move silently with zero floor ripples, preserving blind-corner stealth tension. Only enemies actively chasing in `STATE_CHASE (!)` emit a red Footstep Ripple on their tile each step, which stops the instant the enemy reaches `last_seen_tile` and drops back to `?`.

#### 5.3 Protagonist Carry Slots and Indirect Item System

The protagonist has **2 Heavy Gear Slots** (`heavy_slots_max = 2`) plus a small-item pocket, requiring multiple setup expeditions across a chapter to wire dark zones with persistent cameras before carrying Molotovs and the Crystal on the Boss run:

| Item ID | Slot Cost | Sub-Grid & AI Effect |
|---|---|---|
| `ITEM_WALL_CAMERA` | `1 Heavy Slot` | Persistent wall-mounted [`PointLight2D`](https://docs.godotengine.org/en/stable/classes/class_pointlight2d.html) (`7-tile radius, blocked by pillars`). Unlocks Heroine **Dash-Strike** (`5.0` mana) and deters the Rival. It does not change `aura_scent_radius`. |
| `ITEM_MOLOTOV` | `1 Heavy Slot` | `3x3 tile fire zone` + circular [`PointLight2D`](https://docs.godotengine.org/en/stable/classes/class_pointlight2d.html) for `8 ticks`; sets `AStarGrid2D` cells to solid.<br>**Heroine Fire Interaction & Friendly-Fire Game Over:**<br>• While heroine has active `mana_current` (`TIER_4_INTACT` to `TIER_1_CRITICAL`): Her Mana-Mimic Uniform shields her skin by calling `spend_mana(15.0)` (draining `mana_current` and `mana_total` with zero extra hardcoded instability bonus beyond standard `spell_strain_factor` `k`), while terrifying the non-magical Bureau Inspector into immediately releasing her and fleeing the building for the night.<br>• **Rescue**: fire on a monster pinning her breaks the pin (outside boss arenas).<br>• While in `recovery_cooldown` (`TIER_0_DEPLETED`, `mana_current == 0.0`, no clothing): Her bare skin has zero magical barrier—triggering **the game's ONLY direct Combat Game Over ("Critical Friendly-Fire Injury — Load Pre-Combat Save")**. |
| `ITEM_RESONANCE_CRYSTAL` | `1 Heavy Slot` | Provides passive telemetry; left-clicking triggers a Sensory Voice Call (costs `spend_mana(0.10 * mana_total)` with 0 noise, revealing her dimmed portrait for 3 ticks). Throwable up to 4 tiles (with line-of-sight) or handed over adjacent to discharge `crystal_charge`, restoring `mana_current`; if that lifts her to `TIER_3`+ she breaks the pin herself. |
| `ITEM_RESTRAINT_TRAP` | `Pocket (Max 2)` | Floor trigger (`1x1 tile); immobilizes` stepping enemy or Rival for `5 ticks`. |
| `ITEM_SPINNING_CAMERA` | `Pocket (Max 2)` | Thrown temporary camera (`5-tile cone for 10 ticks`); forces Rival to disengage immediately if aimed at him. |
| `ITEM_MOTION_DOORBELL` | `Pocket (Max 3)` | Wall laser tripwire; emits `6-tile noise lure` when crossed. |
| `ITEM_STONE` | `Pocket (Unlimited)` | Thrown projectile (`6-tile arc); emits 4-tile noise lure` for `2 ticks`. |

#### 5.4 Heroine Stances, Leash Rules, and Dash-Assassination (`LimboAI`)

- *Design Note: Detailed Heroine AI combat targeting and autonomous pathfinding refinement is deferred to a dedicated future design phase.*
- **Dash-Strike (`heroine_dash_cd = 8 ticks`)**: Instantly leaps up to 6 tiles onto an unalerted, illuminated enemy and deals `assassination_damage` for `5.0` mana; most enemies drop in 1 tick, strong types survive and the fight continues (see 5.7).
- **Three Player-Signaled Stances**:
  - 1. `PASSIVE_FOLLOW` (Default Together): Her goal is a free cell **adjacent to the protagonist (1 tile)**; she pathfinds toward one when none is free and never teleports; auto-swaps cells on player overlap (`0` doorway blocking). Enemies see both characters and use the target priority in 5.7. **Never** chases or Dashes automatically—only counter-attacks enemies within 1.5 tiles (melee self-defense) or executes an `6-tile Dash-Strike` when the **player explicitly presses** **`[F]`** on a marked target.
  - 2. `HOLD_COVER`: Waits behind current pillar; auto-ambushes unalerted enemies lured within `2 cells`; only self-suppresses aura if `instability_gauge < 40.0`.
  - 3. `AUTONOMOUS_PURGE`: Used when operating separately or clearing a pre-lit room; proactively navigates via `AStarGrid2D` and auto-Dashes illuminated targets.  
    **1-Tick Unalerted Kill vs. Alerted (!) Hard Fight**: The heroine defeats any enemy that has NOT achieved full ! Visual Sight Lock on her (including `STATE_PATROL`, `STATE_SCENT_DRIFT ~`, or the 1-tick `?` freeze) with full-damage attacks (usually 1 tick). Enemies that achieve ! Visual Sight Lock on her take reduced damage, so the fight becomes a multi-tick Hard Fight in which every exchanged attack costs her mana (see 5.7). While locked in a Hard Fight (or if ambushed from her 215-degree rear/flank blind spot), trailing 0.5x scent-drifters or flanking enemies can close the gap and initiate `STATE_PINNED`.

#### 5.5 Boss & Elite Brute 3-Beat Stealth Arena & Rescue Architecture

- **Footprint & Rear Weak-Point Tile**:
  - Only 1 Shortcut Brute and Bosses 2 and 3 are large. The Shortcut Brute occupies a **1x1 logical tile** blocking a doorway with a `48x48px` overhanging sprite (invulnerable in its front 145-degree grab cone, vulnerable on the **1 highlighted Rear Weak-Point tile** behind its back).
  - Arena Bosses 2 and 3 stamp a **2x2 (4-tile) footprint** in open arenas and highlight the **2 tiles** behind their back as Rear Weak-Point tiles.
- **3-Beat Hit-and-Run Boss Loop**:
  - 1. **Beat 1 (Flank & Illuminated Dash-Strike)**: Heroine initiates an illuminated Dash-Strike (`5.0 mana`) from outside the Boss's front vision cone.
  - 2. **Beat 2 (Boss Stagger Animation & 8-Tick Dash Cooldown)**: Upon hit, produces **zero knockback wave**; Boss triggers a defensive roar and a **1–2 tick Boss flinch/stagger animation** that lets the heroine utilize her faster movement speed (`80 Energy/tile`) to disengage behind a pillar, while triggering `heroine_dash_cd = 8 ticks`.
  - 3. **Beat 3 (Hide & Player Baiting)**: Heroine disengages to cover while the player utilizes Stones, Doorbells, Spinning Cameras, and Aura Holds to bait and distract the Boss until the 8-tick Dash cooldown resets.
- **4 Player Rescue Vectors During Boss Restraint (OBSERVATION_LOOP)**:
  - When a Boss pins the heroine, the protagonist can break the pin via four tactical rescue vectors:
    - 1. Throwing an `ITEM_MOLOTOV` or `ITEM_SPINNING_CAMERA` flash directly at the Boss.
    - 2. Triggering an environmental arena switch (such as arena floodlights or water sprinklers).
    - 3. Stepping onto the Boss's highlighted Rear Weak-Point tile to execute a Sub-Tile Lunge Sabotage Strike.
    - 4. Delivering a charged Resonance Crystal on direct physical contact.

#### 5.6 Bureau Inspector (Rival) Stalker AI, Fog Telemetry, and Vulture Lurk State Machine (`LimboAI`)

- *Design Note: Exact Inspector AI parameters (vision cone range, hearing radius, and safe-tile scoring weights) require iterative playtest tuning.*
- **1. Fog Telemetry & Non-Destructive Camera Recon**:
  - Every `6 combat ticks`, his Bureau Resonance Tracker emits a brief **Amber Diamond Ping** on his floor tile in the fog of war.
  - He **never** disables or destroys player Wall Cameras. Instead, walking through a Wall Camera's cone triggers a **1-tick static glitch cue** and tags him with a **10-tick Amber Recon Silhouette & 3-tick movement arrow** that persists into the fog.
- **2. Zero-Cone Inspector Facing, 2-Tick Danger Update & 4-Tile Sound Rotation (Clean Floor UI)**:
  - To prevent UI clutter, the Inspector renders zero floor vision cone UI. His AI uses **Deterministic STATE_PATROL Avoidance vs. 1-Tick Frontal Lure Check**: In the fog of war, the Inspector's `AStarGrid2D` pathfinder applies avoidance weights (weight = 15.0) ONLY to unalerted enemies in STATE_PATROL, using full knowledge of every normal patrol route (a deliberate AI cheat). Once an enemy is lured by the player (`STATE_INVESTIGATE_NOISE` or `STATE_CHASE`), the Inspector ignores it in the fog and checks strictly his 3 frontal tiles (1x3 line ahead of his 4-way sprite) every 1 tick: if a lured enemy enters his 3 frontal tiles, he spots it immediately on that tick and flees to a safe tile; if it approaches from his 270-degree Left/Right/Back blind spot, he never updates his danger weights for it on any tick, guaranteeing blind-spot traps succeed deterministically.
  - When stationary or lurking, he only detects monsters entering the **3 frontal tiles (1x3 line)** directly ahead of his 4-way sprite orientation, leaving a **270-degree flank and rear blind spot** (Left, Right, and Back).
  - When a Stone (`ITEM_STONE`) or Motion Doorbell (`ITEM_MOTION_DOORBELL`) triggers within `4 tiles`, the Inspector rotates his 4-way sprite to face that sound for `2 ticks`, allowing the player to deliberately rotate his 270-degree blind spot before luring a monster onto him.
- **3. Inspector Combat State Machine & "Vulture Lurk" Run-Off (`RIVAL_LURK_WATCH`)**:
  - **Permanent Departure Conditions (Only 2 Ways He Leaves the Map)**: He only leaves the building for the night if **(a) hit by a Molotov flame** or **(b) pinned by an enemy for** **`4 ticks`** **without rescue** (forcing him to pop his emergency smoke capsule and limp home).
  - **Monster Grab & Heroine Rescue Priority**: If a monster grabs the Inspector out of the heroine's earshot (`distance > 10 tiles`, such as at an entrance trap), the heroine ignores him completely (`0` backtracking) and he flees home after `4 ticks`. Within `10 tiles`, if the heroine is in `PASSIVE_FOLLOW` with the player, the player's leash overrides his orders (letting the player hold her behind cover for `4 ticks` so he is forced out); only if she is un-leashed (`AUTONOMOUS_PURGE`) within `10 tiles` does she spend `10.0` mana to save him (after which he ungratefully latches onto her).
  - **Latched Shield (1 Active Enemy)**: Uses the heroine as a magical shield while harassing her from behind (`2.5x` mana drain and `+instability_gauge` per tick).
  - **Escort-Follow Harassment (Draft, Impact to Be Designed)**: Once he finds her, the Inspector follows her like the `PASSIVE_FOLLOW` escort leash. Each light harassment freezes her movement for 1 tick. He hard-pins her only at `TIER_1_CRITICAL` or `TIER_0_DEPLETED`.
  - **Temporary Run-Off & Smart Safe-Spot Selection (2 or more Active Enemies ->** **`RIVAL_LURK_WATCH`)**: When `2 or more` enemies engage the heroine, he does **not** leave the map (preventing players from accidentally losing his content). Instead, his AI selects a smart cover tile close to the fight (lurk distance is a tuning value; behind a pillar/wall outside current monster cones, facing the heroine) and crouches there peeking out as a vulture. His tracker tells him her state at all times (deliberate cheat), so he starts moving the instant she is no longer pinned.
  - **recovery_cooldown Priority & Vulture Return (`RIVAL_RECOVERY_EXPLOIT`)**: If the heroine drops to `recovery_cooldown` (`TIER_0_DEPLETED`) with `1` active enemy present, **Enemy #1 (Priority 1)** latches onto the heroine while the Inspector retreats to `RIVAL_LURK_WATCH` (only getting grabbed himself if a rare 2nd enemy is on his retreat tile). The instant the final active monster is incapacitated by her Peak—leaving `0` active enemies while she is helpless in `recovery_cooldown` (`TIER_0_DEPLETED`)—the Inspector steps out from his hiding pillar, walks back to her tile, and initiates his **exclusive recovery_cooldown L4_HARD_ESCALATION_EXTENDED encounter**.

#### 5.7 Combat Resolution Model (Decided 2026-11-12)

*All numbers are `BalanceConfig` placeholders to be tuned in the playable demo. Outcomes come from these mechanics, not from special-case rules.*

- **Enemy HP and Heroine Damage**:
  - Every enemy type has `enemy_hp`. Every heroine attack deals `heroine_attack_damage`, multiplied by `alerted_damage_multiplier` (< 1.0) when the target is alerted (`!`) and by `weakened_damage_multiplier` while she is weakened after a Peak.
  - Assassinations (`[F]` Dash-Strike, unalerted kills) deal `assassination_damage`. Strong enemy types have more HP than that, so they survive an assassination and the fight continues.
  - Fight length is not a fixed tick count: it is however many attacks it takes to bring `enemy_hp` to 0. "Easy fight" (unalerted target, full damage) and "Hard Fight" (alerted target, reduced damage) are the same system with different multipliers.
- **Every Attack Costs Her Mana**:
  - Each heroine attack calls `spend_mana(heroine_attack_mana_cost)` (small).
  - Each enemy attack that lands on her calls `spend_mana(enemy_attack_mana_cost)` (larger, set per enemy type).
  - Because spending raises `instability_gauge` through `spell_strain_factor`, a long fight pushes her toward Peak in any stance, including `PASSIVE_FOLLOW`. When `mana_current` reaches `0.0` she Peaks.
- **Peak Sequence** (every Peak):
  1. At the moment of Peak the enemy pinning her (if any) is incapacitated (zero knockback).
  2. **Collapse** (`recovery_cooldown = peak_recovery_cooldown_ticks`; `peak_bloom_freeze_ticks` for a muffled `[Hold Close]` Peak): `instability_gauge` stays at `100.0`, so `mana_current = 0.0` and her outfit is `TIER_0_DEPLETED` by the normal formula, with no override.
  3. **When the collapse ends**: `mana_total = clampf(mana_total * (1.0 - x) + y * mana_max, 0.0, mana_max)`, `instability_gauge = 40.0`, so `mana_current = mana_total * 0.60`.
  4. **Weakened** for `peak_weakened_ticks`: movement cost x `weakened_move_cost_multiplier`, damage x `weakened_damage_multiplier`.
  - An attacker-driven Peak costs `peak_slg_tick_cost` SLG ticks; a Peak with no attacker costs no time.
- **Target Priority and Contact Pins** (standard enemies and the Bureau Inspector alike):
  1. If the heroine is in the enemy's vision and not already pinned, the enemy goes for her and pins her on contact.
  2. If the protagonist stands on the enemy's path to her, he is knocked aside `protagonist_knockaside_tiles` (1–2, tuning) and the enemy continues.
  3. If the heroine is already pinned, or not in the enemy's vision, the enemy goes for the protagonist and pins him on contact (`RESCUE_AUTO_TICK`).
  4. If an enemy pinning the protagonist sees the heroine at `TIER_0_DEPLETED`, it releases him and goes for her.
- **Tracking**: Enemies head for the last place they saw the heroine, the protagonist or the Inspector, with the heroine as the priority. The AI may read exact positions internally, as long as its visible behaviour matches this spec (it only reacts to what it could see, smell or hear, and goes to the last-seen tile once it loses track).
- **Rescue Tools in Normal Combat Areas**: the Resonance Crystal (refilled mana lets her self-unpin) and the Molotov (fire on the pinning enemy breaks the pin; her uniform absorbs the fire via `spend_mana(15.0)` while she is `TIER_1` or better, and a Molotov on her at `TIER_0` is the only Combat Game Over). Boss arenas keep their own rescue vectors (5.5).
- **Follow Leash**: In `PASSIVE_FOLLOW` the heroine's goal is a free cell adjacent to the protagonist (1 tile). When none is reachable she pathfinds toward one; she never teleports.
- **Scent and Sprint**: `aura_scent_radius` is identical inside and outside camera light. Sprint is about `2 tiles/tick` (tuning).
- **Inspector Lurk**: He waits behind cover close to the fight (lurk distance is a tuning value), knows her state through his tracker (deliberate cheat), and starts moving the instant she is no longer pinned.

### 6. Split-Screen UI and Shader Pipeline

#### 6.1 Screen-Space Layout (`CanvasLayer` Layer 10) — 100% Barless HUD

- **100% Barless HUD Philosophy**: The interface features **zero HP/MP/Instability progress bars**, relying exclusively on the right-side 30% layered portrait (`mana_current` outfit wear & shader blush) and the Resonance Crystal telemetry widget (`mana_total` 4-ring facet brightness & `instability_gauge` heartbeat flicker / flatline hum).
- **Left 70% (`SubViewportContainer`)**: Renders the fine sub-grid world, [`CanvasModulate`](https://docs.godotengine.org/en/stable/classes/class_canvasmodulate.html) darkness, [`PointLight2D`](https://docs.godotengine.org/en/stable/classes/class_pointlight2d.html) cones, cyan aura rings, purple fog echo pings, and floor intent arrows.
- **Right 30% (`Control`** **Panel Dock)**: Upper 75% modular layered portrait; Lower 25% Resonance Crystal telemetry widget + SLG clock + Observation Mode pacing controls.
- **Bottom Strip (`HBoxContainer`)**: 2 Heavy Slot icons + Pocket hotkeys + Heroine Stance toggle (`[Passive Follow]`, `[Hold Cover]`, `[Autonomous Purge]`, `[F: Dash Target]`, `[Hold Close: Suppress Aura]`).
- **Global Theme Palette**: Base neutrals (`#181824` background, `#4A4E69` 9-slice border, `#F2E9E4` text) paired with **Cyan (`#00E5FF`)** for Mana/Vision and **Magenta (`#D500F9`)** for Instability/Danger.

#### 6.2 Portrait Fragment Shader Uniforms (`portrait_status.gdshader`)

- `uniform sampler2D wear_mask_tex`: Grayscale mask controlling which fabric regions thin out first.
- `uniform float fabric_opacity : hint_range(0.0, 1.0)`: Driven by `effective_mana_ratio` and tier thresholds (`0.8`, `0.75`, `0.35`).
- `uniform float flush_intensity : hint_range(0.0, 1.0)`: Driven by `instability_gauge / 100.0`.
- `uniform float tremor_px : hint_range(0.0, 4.0)`: Driven by active encounter states or `recovery_cooldown`.

### 7. Content Gating and Encounter Terminology

- **Encounter Terminology**: "Stage" is retired. `outfit_integrity_tier` (`TIER_4_INTACT` to `TIER_0_DEPLETED`) presents `mana_current`. `GameStateBus.GrabState` (`GRAB_OVER_CLOTHES`, `GRAB_EXPOSED_CONTACT`, `GRAB_HARD_ESCALATION`) is what an active pin depicts, derived live from the outfit tier. `ContentGateBus.EscalationLevel` (`L0_NONE` to `L5_HARD_ESCALATION_MAX`) is the content level any encounter (monster pin, train, Inspector) requests: L1 to L2 is Surface Contact, L3+ is Hard Escalation. Peak is an event (`trigger_peak`), not a stage.
- **Pin Resolution**: `TickManagerBus.PinResolution` is `PEAK` (instability reaches 100.0) or `SELF_UNPIN` (TIER_3 or better, attacker enters `HARD_FIGHT`), plus a Molotov rescue outside boss arenas. The protagonist cannot shove the attacker off; his tools are the Resonance Crystal (its mana can lift her back to TIER_3 so she self-unpins) and the Molotov (while she is `TIER_1` or better). There are no stage timers; the rescue window is `ceil((100 - instability_gauge) / pin_instability_per_tick)` ticks.
- **ContentGate Autoload and ContentPolicy Resources**: Mechanics are identical in every build. Presenters (portrait dock, encounter animations, dialogue, SLG events) ask `ContentGate` for the presented level through `get_presented_level()`, `is_abstracted()` and `resolve_text_key()` with a `ConsentContext` (`CONSENSUAL_COUPLE` or `NON_CONSENSUAL`), each with its own ceiling. `content_policy_full.tres` (feature tag `content_full`) allows every level; `content_policy_storefront.tres` (feature tag `content_storefront_safe`, for example Steam) presents non-consensual encounters at L0 only and draws the portrait no lower than TIER_2 (min_presented_outfit_tier). A missing policy fails closed to L0.
- **Physical Exclusion**: Every encounter ships an abstracted `_L0` localization key in `translations.csv`. Gated text and art live under `res://content/gated/`, which the storefront export preset excludes, so gated content never ships in that build. Re-check the storefront ceilings against the store's current content rules before each submission.
- **Player Intent**: Protector, watcher, and saboteur are all valid play styles. Fail-forward keeps every choice playable, and default tuning targets the protector's emotional arc.
