# Code Structure Checklist

How the code could be easier to read, split and extend. Written from a full read of `scripts/`, `scenes/`, `autoload/`, `data/` and `tests/`. Nothing here changes a game rule. When an item lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the item.

What already works and should stay: the sim is headless and takes its dependencies through `_init`, views only read it, pin state has one owner, numbers live in `BalanceConfig`, and the small typed classes (`FogPing`, `DrawItem`, `StepResult`) read well.

## Order of work

1. The Do first items. The tests already run without the editor, which the rewrites need as a safety net.
2. Rewrite A and B together: the sim core.
3. Rewrite C: the room view, which consumes what B produces.
4. The remaining items, in any order.

## Do first

- [ ] **Run the tests in CI.** The suites now run headless with GUT (the command is in AGENTS.md). Add a GitHub Actions workflow that runs them, and `gdlint`, on every push.
- [ ] **Readable test maps.** Sim tests build a `TacticalGrid` only to get its map. Add `SimGridMap.from_rows(["#####", "#..L#", "#####"])` so a test shows the room it is about and needs no view node.
- [ ] **Shared grid constants.** `NO_CELL` is declared in three classes and written as `Vector2i(-1, -1)` in more; the four cardinals are a literal array in 14 places; the tile size is declared five times (`TacticalGrid.TILE_SIZE`, `RoomProp.TILE_PX`, `WallRenderer.TILE_PX`, `VisionMask.PX_PER_TILE`, `BalanceConfig.logical_tile_size_px`, which nothing reads). Put them in one `Grid` script.
- [ ] **One range check.** `distance <= range + 0.01` appears 16 times. Add `SimGridMap.within(a, b, range_tiles)`.
- [ ] **Typed cell sets.** `SimGridMap` already uses `Dictionary[Vector2i, bool]`. Everything else passes untyped `Dictionary` and casts keys with `as Vector2i`.
- [ ] **Fix stale comments.** The doc comment on `CombatSim.get_player_cone_polygon` starts with a line that belongs to `get_enemy_vision_cells`; the `TacticalGrid` header says the controller draws the pawns; Phase 1 in DEVELOPMENT_PLAN.md still puts the mana math in `GameState` and the energy accumulator in `TickManager`.

## Rewrite A: units take actions

**Today.** `CombatSim` (965 lines) moves each kind of unit with its own procedure. The heroine has `_heroine_action`, enemies have `_enemy_action`, and the protagonist is outside the energy system: each `command_*` moves him and then runs ticks by hand. "Which cells are solid for this unit" is rebuilt in seven places with slightly different rules. Her AI is split between `CombatSim` and `CompanionController`, whose functions take up to nine positional arguments. `CombatSim` is typed to `PatrolEnemy`, so a new enemy kind means editing it.

**Proposed.** Every unit, him included, sits in one list with an energy accumulator and a brain. A brain reads a read-only world view and returns an `Action` (`Move`, `Wait`, `Attack`, `Grab`, `Dash`, `UseItem`, `Revive`, `ToggleStance`). The sim validates and applies every action through one path, and that path is the only place that checks occupancy, springs traps and resolves contact. Player input sets his brain's next action. `CombatSim` keeps the tick order and owns small systems (`PinSystem`, a `FightSystem`, a `FireSystem`), the way `PinSystem` works today.

**What it buys.**
- Playtest bugs 2 and 3 go away by construction: he pays energy like everyone else, so a crouched step is two ticks with a decision in between, and no unit can enter an occupied cell because there is one check.
- Sprint, every item in items.md, `AUTONOMOUS_PURGE`, the Inspector and the bosses become new actions or new brains, not edits to `CombatSim`.
- An intent preview is "ask the brain, do not apply". The `update_game_state` flag and the separate `_goal_without_side_effects` disappear.
- The `moved_with_protagonist` flag disappears: her follow step is part of his `Move`.
- LimboAI fits cleanly later, as one kind of brain.

**Cost.** `CombatSim`, `CompanionController`, `PatrolEnemy` and `Enemy` are rewritten (about 1,600 lines) and most Phase 2 sim tests are ported. The rules and `BalanceConfig` do not change. `HeroineBody`, `PinSystem`, `ActionEnergy` and `SimGridMap` survive as they are.

- [ ] Write the `Action` types, the world view and the apply path; port him first (fixes bug 2).
- [ ] Port the heroine: the priority ladder (leave fire, free him, revive him, regroup) and the escape dash become her brain.
- [ ] Port enemies: `Enemy` holds awareness (`PATROL`, `SCENT_DRIFT`, `SUSPICIOUS`, `ALERT`) and a brain; engagement (`PINNING_*`, `HARD_FIGHT`) is read from `PinSystem` and `FightSystem` instead of being stored a second time in `Enemy.State`.
- [ ] Enemy types as data: an `EnemyType` resource (HP, hit cost, energy costs, vision range, brain) with one `.tres` per type, replacing `apply_type_stats` and the `patrol_enemy_*` balance fields.
- [ ] Items: an inventory on the protagonist and one small script per item with `can_use` and `use`, replacing `molotov_count` and the two hand-written commands.

## Rewrite B: ticks return events

**Today.** A tick mutates state and emits `tick_completed`. Views compare nothing; they re-read everything and snap to it, which is why enemies "jump". Crouch, stance and `[Hold Close]` change state with no signal, so the controller refreshes by hand after every input. `EventDirector` is wired to five separate signals, two of them on `HeroineBody`, which outlives the sim (hence `release()`).

**Proposed.** Applying an action appends typed events to the tick's log (`UnitMoved`, `Sighted`, `AlertRaised`, `PinStarted`, `PinEnded`, `Hit`, `Peak`, `StoodUp`, `FireStarted`, `TrapSprung`). `advance_tick` returns the log and emits it once.

**What it buys.**
- Views animate what happened in order: a step tween per `UnitMoved`, a flash per `Hit`. Phase 6 sprites need exactly this.
- `EventDirector` triggers become "an event of this type was logged". A new trigger needs no new signal or wiring.
- Tests assert on the log ("she was pinned by enemy_02 on tick 3") instead of probing state after the fact.
- The log is a free debugging and replay tool.

**Cost.** Small when done with A, since the apply path is the one place that writes events. Retrofitting it onto today's `CombatSim` would touch every procedure, so do not do B alone.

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
- [ ] Delete `build_default_sandbox_room`, the second copy of the painted sandbox kept for tests, once tests use `from_rows`.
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
