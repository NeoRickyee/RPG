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
- [ ] **Targeting.** Hotkeys aim an item with `Item.default_target`. A real targeting UI replaces it.
- [ ] **Playtest bug 2 is now a one-line decision.** `CombatSim.perform` loops ticks until he can act again, so a crouched step still passes two ticks in one key press. Dropping the loop (one tick per key press, the step lands on the second) is the fix proposed in DESIGN_CHECKLIST.md; it needs the view to show a half-finished step.

## Rewrite B: ticks return events

**Done.** Everything that happens is written to `CombatSim.log` as a typed `CombatEvent` (`scripts/sim/events/`), in order. `advance_tick` returns the events since the last tick and `tick_completed` carries them. `EventDirector` and `TickManager` read the log, so a new trigger is a new branch in `EventDirector._trigger_context`, not a new signal. Her body reports a Peak, standing up and the Game Over into the log of the combat it is bound to (`HeroineBody.bind_combat`), which is why `release()` is gone. `FireSystem` keeps its burning set and `WorldView` keeps the enemies' vision cells until a watcher moves.

**Small follow-ups.**
- [ ] **Orders are not logged.** Crouch, stance and `[Hold Close]` change state without an event, so the controller still refreshes by hand after every input. Add events for them when the HUD needs to react.

## Rewrite C: the room is a scene tree

**Done.** The game shows what is painted. `RoomView` keeps the floor `TileMapLayer`s visible under the lit material, shows every `RoomProp` and one `WallPiece` scene per wall cell under a Y-sorted node, and has one `PawnView` per unit that slides on each `UnitMoved` event. The room is in room pixels under a `Camera2D`; the dock is a `CanvasLayer`. `RoomLoader` turns painted nodes into the `SimGridMap`, `WallAutotile` picks wall pieces once with a typed result, `RoomOverlay` draws the floor overlays, and the fog-of-war rules are in `CombatSim`. Per-node light values are instance uniforms on one shared material. Who is in the room is an `Encounter` of marker nodes, the camera follows him inside the room, the view plays hits, alerts and Peaks from the event log, and the meaningful colours are in `Palette`. `TacticalGrid`, `SandboxRenderer`, `WallRenderer`, `LitSceneLayer` and the code-built copy of the room are deleted; sim tests use `tests/SandboxRoomFixture.gd`.

**Small follow-ups.**
- [ ] **A real camera rig.** `RoomCamera` is a clamp-and-follow in 30 lines. Look-ahead, shake and room transitions are what Phantom Camera is planned for.
- [ ] **Pawns as scenes.** `EnemyPawn`, `HeroinePawn` and `ProtagonistPawn` draw graybox figures in code. When art arrives each becomes a `.tscn` with sprites and animations; `PawnView` stays.

## Heroine body

**Done.** `HeroineBody` is her rules only: it reads its numbers from `BalanceConfig`, has no signals and no position telemetry. How she looks is in `HeroinePresenter`.

- [ ] **One more copied number.** `SimGridMap.vision_min_coverage` is set from `BalanceConfig` by `CombatSim`, so a map without a combat uses its own default. The map knows no `BalanceConfig`; hand it one, or pass the threshold to `Sight`.
- [ ] **`is_self_suppressing` is never set.** The body applies its rules, but nothing in her AI turns it on yet.

## Map

**Done.** `SimGridMap` is tiles, paths and the camera list; sight is in `Sight` and one camera in `WallCamera`. There is one path graph, one line-of-sight rule (the vision shape) and one breadth-first search for "the nearest of these cells".

- [ ] **Sight caches live on the map.** `SimGridMap.sight_cache` is `Sight`'s, kept on the map so the map can empty it when a tile changes. Fine at this size; a sight object per map would own it if sight grows (moving blockers, doors).

## Campaign, events and data

**Done.** An event's conditions and effects are lists of small resources, story flags have names, the flags and the once-only events that played are saved, an older save is upgraded on load, and `BalanceConfig` holds only fields something reads, grouped by system.

- [ ] **Two balance fields wait for their rule.** `self_unpin_damage` (on DESIGN_CHECKLIST.md) and `crystal_max_charge` (nothing charges a crystal yet) are read by nothing.
- [ ] **Event triggers are an enum.** `EventDirector._trigger_of` maps a logged event to a `GameEvent.Trigger`. Triggers outside combat (an SLG phase starting, entering a room) need a second source; decide the shape when the first one is built.
- [ ] **Item numbers.** `molotov_*` and `crystal_*` are their own groups in `BalanceConfig`. Move them onto the item files once a second item of a kind needs different values.

## Tests

**Done.** The two phase suites are split into one file per class with one behaviour per test (210 tests). `tests/SimTest.gd` is the shared setup, and rooms are drawn as text.

- [ ] **Tests reach into private state in a few places.** `sim._broadcast_alert`, `tm._process` and `sim.fires.zones[0]` are called from tests because nothing public does the same. Add a public way in when one of them next changes.
- [ ] **`test_small_classes.gd` and `test_items_and_fire.gd` each cover several classes.** Split them when any of those classes grows more than a handful of tests.
- [ ] **Balance changes inside a test are not undone on failure.** One test sets `aura_pulse_interval_ticks` on the shared `default_balance.tres` and restores it at the end; give `SimTest` its own copy of the balance if more tests need to tune numbers.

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
