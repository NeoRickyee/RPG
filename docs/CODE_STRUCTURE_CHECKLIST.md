# Code Structure Checklist

How the code could be easier to read, split and extend. Written from a full read of `scripts/`, `scenes/`, `autoload/`, `data/` and `tests/`. Nothing here changes a game rule. When an item lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the item.

What already works and should stay: the sim is headless and takes its dependencies through `_init`, views only read it, pin state has one owner, numbers live in `BalanceConfig`, and the small typed classes (`FogPing`, `DrawItem`, `StepResult`) read well.

## Order of work

1. Rewrite B, then the rest of Rewrite A: the sim core. The tests run headless and in CI, which is the safety net.
2. Rewrite C: the room view, which consumes what B produces.
3. The remaining items, in any order.

Every rewrite deletes the code it replaces in the same change, and ports or deletes that code's tests.

## Do first

- [ ] **Lint in CI.** The tests run on every push (`.github/workflows/tests.yml`). Add `gdlint` once its first report has been cleaned up or its rules tuned; it will flag the long functions and parameter lists that the rewrites remove.

## Rewrite A: units take actions

**Done.** Every unit decides an `Action` and `CombatSim` applies it (`scripts/sim/actions/`). The protagonist pays energy like everyone else (`CombatSim.perform`). `WorldView.blockers_for` is the one occupancy rule and `CombatSim.move_unit` the one way to walk, so enemies no longer overlap. Her priority ladder and the escape dash are in her brain (`CompanionController`), which is stateless and reads a `WorldView`; the preview asks the same function that decides. `CombatSim` only knows `Enemy`. The `moved_with_protagonist` flag is gone: when she steps with him she has spent her turn.

**Still to do.**
- [ ] **Engagement out of `Enemy.State`.** `PINNING_*` and `HARD_FIGHT` are stored on the enemy and again in `PinSystem`, and "who is fighting her" is found by scanning for `HARD_FIGHT`. Add a `FightSystem` that owns the fight roster and the exchange (`_resolve_fights`, `start_fight`, `break_off_fights`), keep only awareness (`PATROL`, `SCENT_DRIFT`, `SUSPICIOUS`, `ALERT`) on the enemy, and read engagement from `PinSystem` and `FightSystem`.
- [ ] **A `FireSystem`.** Zones, burning cells, the burn tick and `ignite` are still in `CombatSim` and `WorldView`.
- [ ] **Enemy types as data.** An `EnemyType` resource (HP, hit cost, energy costs, vision range) with one `.tres` per type, replacing `apply_type_stats` and the `patrol_enemy_*` balance fields.
- [ ] **An inventory.** `molotov_count` is a field on the sim and the crystal lives in `HeroineBody`. Give the protagonist an inventory of item resources; `UseCrystalAction` and `ThrowMolotovAction` become one `UseItemAction` that asks the item.
- [ ] **Playtest bug 2 is now a one-line decision.** `CombatSim.perform` loops ticks until he can act again, so a crouched step still passes two ticks in one key press. Dropping the loop (one tick per key press, the step lands on the second) is the fix proposed in DESIGN_CHECKLIST.md; it needs the view to show a half-finished step.
- [ ] **Port the sim tests to `SimGridMap.from_rows`** and split them one behaviour per test (see Tests).

## Rewrite B: ticks return events

**Today.** A tick mutates state and emits `tick_completed`. Views compare nothing; they re-read everything and snap to it, which is why enemies "jump". Crouch, stance and `[Hold Close]` change state with no signal, so the controller refreshes by hand after every input. `EventDirector` is wired to five separate signals, two of them on `HeroineBody`, which outlives the sim (hence `release()`).

**Proposed.** Applying an action appends typed events to the tick's log (`UnitMoved`, `Sighted`, `AlertRaised`, `PinStarted`, `PinEnded`, `Hit`, `Peak`, `StoodUp`, `FireStarted`, `TrapSprung`). `advance_tick` returns the log and emits it once.

**What it buys.**
- Views animate what happened in order: a step tween per `UnitMoved`, a flash per `Hit`. Phase 6 sprites need exactly this.
- `EventDirector` triggers become "an event of this type was logged". A new trigger needs no new signal or wiring.
- Tests assert on the log ("she was pinned by enemy_02 on tick 3") instead of probing state after the fact.
- The log is a free debugging and replay tool.

**Cost.** Small now that Rewrite A is in: `Action.apply`, `move_unit` and the handful of resolution functions in `CombatSim` are the only places that change state.

- [ ] Event types and the per-tick log, written by the apply path.
- [ ] `EventDirector` and `TickManager` listen to the log; remove their connections to `sim.body` and remove `release()`.
- [ ] Cache burning, occupied and watched cells once per tick; today they are rebuilt on every call.

## Rewrite C: the room is a scene tree

**Today.** The floor is painted on a `TileMapLayer`, walls are authored as 27 `WallPiece` scenes and furniture as `RoomProp` scenes. At runtime all of them are hidden. `TacticalGrid` repaints the floor tile by tile every frame, `WallRenderer` extracts each wall scene's sprites into dictionaries and repaints them, and `SandboxRenderer.build_items` rebuilds and re-sorts the whole draw list every frame, with pawns drawn as rectangles in code. The grid is scaled 2x and moved 84 px in the controller, so every draw function carries `g_pos` and `g_scale`, and the same numbers are defaults in the shader.

**Proposed.** Show what was authored. The floor `TileMapLayer` stays visible with the lit material. Wall and prop scenes are instantiated once under a Y-sorted node. Each pawn is a small scene bound to a `Unit` that tweens on `UnitMoved`. The room sits under one world node with a `Camera2D`. Only the overlays (cones, scent ring, intent arrows, pings) stay as custom drawing.

**What it buys.**
- The editor shows what the game shows.
- Godot does sorting, culling and batching; nothing is rebuilt per frame.
- Final art is a sprite swap inside the pawn and prop scenes.
- Most of `TacticalGrid`'s drawing, `SandboxRenderer`, the `LitSceneLayer` pool and the layer extraction in `WallRenderer` and `WallPiece` are deleted (about 1,200 lines).

**Cost and risks.** The lit shader reads each thing's ground line from a per-node uniform and walls carry their row in `COLOR.a`; both need a per-node value. Check first whether canvas instance uniforms in your Godot version can carry them; otherwise each node keeps its own material as today. View tests about fades and wall pieces are rewritten.

- [ ] Spike: one wall piece, one prop and one pawn as real nodes under the lit shader, with the cutaway fade working.
- [ ] Split what is left of `TacticalGrid` into a room loader (painted layers and props in, a `SimGridMap` out) and an overlay node.
- [ ] Classify walls once when the room is built, from the `SimGridMap`, with a typed result. Today `WallRenderer` reaches the grid through `grid.get(...)` and `grid.call(...)`, returns ten-key dictionaries, and classifies every wall cell twice per frame.
- [ ] Wall type from tile data. The loader turns a floor tile into a wall when `atlas.texture == TEX_WALLS and atlas_coords != Vector2i(9, 1)`; set `tile_type` on the tile in `build_room_tileset.gd`.
- [ ] Delete `build_default_sandbox_room`, the second copy of the painted sandbox kept for tests. Sim tests can build their room with `SimGridMap.from_rows`; port them while porting for Rewrite A.
- [ ] Move the fog-of-war rules (`is_cell_visible_to_player`, `is_enemy_visible_to_player`, `is_enemy_detected_by_player`) from `TacticalGrid` into the sim, next to `get_player_seen_cells`. The HUD needs the same answers.
- [ ] Encounters as data: start cells, enemies, waypoints, traps and items as marker nodes in the room scene or an `EncounterDef` resource, not code in `_setup_sandbox`.
- [ ] Palette and strings: `#00E5FF`, `#D500F9` and `#FF2A3C` are repeated across four files; `[F] DASH`, `PINNED`, `[HOLD]`, `[HIDDEN]` and `[NEXT: ...]` are player-facing and skip `tr()`.

## Heroine body

- [ ] **Move presentation out of `HeroineBody`.** Crystal brightness, flicker, tint, ring count and `get_portrait_shader_params` (with opacity numbers written in the code) are HUD concerns. So is `get_grab_escalation_level`, which makes a sim class depend on `ContentGateBus`. Put them in a presenter that reads the body. The crystal tints and flicker rates then leave `BalanceConfig` too.
- [ ] **Position telemetry does not belong to her mana.** `grid_distance_to_heroine` and `is_in_camera_light` are pushed in as a side effect of planning a step. The sim knows both cells; compute them where they are shown.
- [ ] **Read balance, do not copy it.** `mana_max` and `spell_strain_factor` are copied from `BalanceConfig` in three functions, and `SimGridMap.vision_min_coverage` is copied once more.
- [ ] **Emit on change.** `_recalculate_invariant_and_telemetry` emits `mana_state_changed` on every call, several times per tick.
- [ ] **Use the predicates that exist.** `recovery_cooldown > 0` is written out 11 times next to `is_heroine_collapsed()`.

## Map

- [ ] **Split `SimGridMap` (665 lines)** into tiles and pathfinding, sight geometry, and wall cameras. The sight code is the most valuable and best tested part; it deserves its own file.
- [ ] **One pathfinder.** `AStarGrid2D` is used until a chair row exists, then `AStar2D`, each with its own copy of the "temporarily block these cells" code. `AStar2D` covers both cases and the rooms are small.
- [ ] **One line-of-sight test.** `has_line_of_sight` samples four points per tile; vision uses an exact grid walk (`_cast_sight_ray`). A crystal throw and a vision cone can disagree at a corner.
- [ ] **Nearest reachable cell in one search.** `find_exit_path` runs a full A* for every cell in a growing square (up to 81 per burning unit per tick); `choose_regroup_cell`, `step_toward_contact` and `_landing_next_to` each do their own version. One breadth-first search to a set of goal cells replaces all four.

## Campaign, events and data

- [ ] **`once_per_save` is not saved.** `EventDirector._fired_once` is not part of the save dictionary, so a reload replays those events.
- [ ] **Named event flags.** `event_flags` is an `int` bitmask, and `set_event_flags = 4` in a `.tres` tells the reader nothing.
- [ ] **Event conditions will not scale as fields.** Each new condition is a new export on `GameEvent` and a new line in `conditions_pass`. Switch to a list of small condition and effect resources; with Rewrite B a condition can also match on the event that fired.
- [ ] **Save migration.** `load_save_slot` rejects every version except the current one. Add a step-by-step upgrade before the first format change. `current_daily_phase` is saved but derived from the tick.
- [ ] **Unused balance fields.** `camera_light_aura_reduction`, `crouch_aura_reduction`, `spinning_camera_*`, `restraint_trap_pin_ticks`, `doorbell_*`, `stone_*`, `crystal_max_charge`, `protagonist_walk_energy_cost` and `protagonist_sprint_energy_cost` appear to be read by nothing outside tests. Delete them or mark them as planned.
- [ ] **Group `BalanceConfig`.** About a hundred flat fields. Sub-resources per system (mana, stealth, items, schedule) keep the inspector and the diffs readable once enemy types and item stats move out.

## Tests

- [ ] **One behaviour per test.** Names like `test_illuminated_dash_assassination_and_zero_knockback_double_enemy_chain` cover several rules in 50 to 100 lines; a failure does not say which rule broke. Split them while porting for Rewrite A.
- [ ] **One file per class,** mirroring `scripts/sim/`. The Phase 2 suite is 1,447 lines.

## Libraries

| Area | Today | Suggestion |
|---|---|---|
| Lint and format | None | **gdtoolkit** (`gdlint`, `gdformat`) in CI. It flags long functions and parameter lists. |
| Wall autotiling | 110-line `classify_wall_cell` plus 27 piece scenes | **TileMapLayer terrains** (built in). Spike it inside Rewrite C: walls would be resolved while painting, and `_tile_data_runtime_update` can still set the per-tile fade. The risk is the three-tile-tall pieces and half-tile joins; if terrains cannot express them, keep the piece scenes as nodes. |
| Camera | Manual scale and offset | **Camera2D** in Rewrite C, **Phantom Camera** (already planned) for follow and the observation zoom. |
| Enemy and companion AI | Hand-written state machines | **LimboAI** (already planned) for the Inspector and bosses, as a brain under Rewrite A. Check that its trees can be stepped from a `RefCounted` sim, since its players are nodes. `PatrolEnemy` does not need it. |
| Event cutaways | `EventDirector` auto-finishes | **Dialogue Manager 3** (already planned) for the presentation. Keep `EventDirector` for picking the event. |
| HUD and telemetry | `draw_string` at fixed pixels | **Control nodes and a Theme** (built in), which is the Phase 3 plan. |

Keep as they are: the exact vision polygons and the mask shader (built-in 2D lights cannot grey out unlit areas or light a prop by its footprint), `AStar2D` for paths, JSON saves, `HeroineBody`'s mana math, `PinSystem` and the energy accumulator. They are small, tested and specific to this game.
