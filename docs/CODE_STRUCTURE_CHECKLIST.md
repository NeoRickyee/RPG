# Code Structure Checklist

How the code could be easier to read, split and extend. Written from a full read of `scripts/`, `scenes/`, `autoload/`, `data/` and `tests/`. Nothing here changes a game rule. When an item lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the item.

What already works and should stay: the sim is headless and takes its dependencies through `_init`, views only read it, pin state has one owner, numbers live in `BalanceConfig`, and the small typed classes (`FogPing`, `VisionResult`) read well.

## Order of work

The three rewrites are in. The remaining items can be done in any order; the tests run headless and in CI, which is the safety net.

Every rewrite deletes the code it replaces in the same change, and ports or deletes that code's tests.

## Do first

- [ ] **Lint in CI.** The tests run on every push (`.github/workflows/tests.yml`). Add `gdlint` once its first report has been cleaned up or its rules tuned; it will flag the long functions and parameter lists that the rewrites remove.

## Rewrite A: units take actions

**Done.** Every unit decides an `Action` and `CombatSim` applies it (`scripts/sim/actions/`). The protagonist pays energy like everyone else (`CombatSim.perform`). `WorldView.blockers_for` is the one occupancy rule and `CombatSim.move_unit` the one way to walk, so enemies no longer overlap. Her priority ladder and the escape dash are in her brain (`CompanionController`), which is stateless and reads a `WorldView`. `CombatSim` only knows `Enemy`, whose `State` is now only what it knows; who is pinned, who is fighting and what is burning each have one owner (`PinSystem`, `FightSystem`, `FireSystem`). An enemy's numbers are an `EnemyType` file (`data/enemies/`). What he carries is an `Inventory` of `Item` resources, used through one `UseItemAction`.

**Small follow-ups.**
- [ ] **Item numbers.** Item tuning (`molotov_*`, `crystal_*`) is still flat in `BalanceConfig`. Move it onto the item files if two items ever need the same field with different values.
- [ ] **Targeting.** Hotkeys aim an item with `Item.default_target`. A real targeting UI replaces it.
- [ ] **Playtest bug 2 is now a one-line decision.** `CombatSim.perform` loops ticks until he can act again, so a crouched step still passes two ticks in one key press. Dropping the loop (one tick per key press, the step lands on the second) is the fix proposed in DESIGN_CHECKLIST.md; it needs the view to show a half-finished step.
- [ ] **Port the sim tests to `SimGridMap.from_rows`** and split them one behaviour per test (see Tests).

## Rewrite B: ticks return events

**Done.** Everything that happens is written to `CombatSim.log` as a typed `CombatEvent` (`scripts/sim/events/`), in order. `advance_tick` returns the events since the last tick and `tick_completed` carries them. `EventDirector` and `TickManager` read the log, so a new trigger is a new branch in `EventDirector._trigger_context`, not a new signal. Her body reports a Peak, standing up and the Game Over into the log of the combat it is bound to (`HeroineBody.bind_combat`), which is why `release()` is gone. `FireSystem` keeps its burning set and `WorldView` keeps the enemies' vision cells until a watcher moves.

**Small follow-ups.**
- [ ] **Views animate the events.** The sandbox still redraws everything on `tick_completed`. A step tween per `UnitMoved` and a flash per `Hit` belong with the pawn scenes (Rewrite C).
- [ ] **Orders are not logged.** Crouch, stance and `[Hold Close]` change state without an event, so the controller still refreshes by hand after every input. Add events for them when the HUD needs to react.
- [ ] **Tests can assert on the log.** New tests should ("she was pinned by enemy_02 on tick 3"); the old ones still probe state.

## Rewrite C: the room is a scene tree

**Done.** The game shows what is painted. `RoomView` keeps the floor `TileMapLayer`s visible under the lit material, shows every `RoomProp` and one `WallPiece` scene per wall cell under a Y-sorted node, and has one `PawnView` per unit that slides on each `UnitMoved` event. The room is in room pixels under a `Camera2D`; the dock is a `CanvasLayer`. `RoomLoader` turns painted nodes into the `SimGridMap`, `WallAutotile` picks wall pieces once with a typed result, `RoomOverlay` draws the floor overlays, and the fog-of-war rules are in `CombatSim`. Per-node light values are instance uniforms on one shared material. `TacticalGrid`, `SandboxRenderer`, `WallRenderer`, `LitSceneLayer` and the code-built copy of the room are deleted; sim tests use `tests/SandboxRoomFixture.gd`.

**Small follow-ups.**
- [ ] **Encounters as data.** Start cells, enemies, waypoints, traps and items are still code in `StealthSandboxController._setup_sandbox`. Make them marker nodes in the room scene or an `EncounterDef` resource; an enemy marker carries its `EnemyType`.
- [ ] **Pawns as scenes.** `EnemyPawn`, `HeroinePawn` and `ProtagonistPawn` draw graybox figures in code. When art arrives each becomes a `.tscn` with sprites and animations; `PawnView` stays.
- [ ] **Animate more than steps.** A flash per `Hit`, a mark per `AwarenessChanged`, a bloom per `Peak`: the events are logged, nothing plays them yet.
- [ ] **Follow the player.** The `Camera2D` is fixed on the sandbox room. Rooms larger than the screen need it to follow him (Phantom Camera).
- [ ] **Palette and strings.** `#00E5FF`, `#D500F9` and `#FF2A3C` are repeated across the overlay and the pawns; `[F] DASH`, `PINNED`, `[HOLD]`, `[HIDDEN]` and `[NEXT: ...]` are player-facing and skip `tr()`.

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
