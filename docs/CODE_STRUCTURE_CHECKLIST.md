# Code Structure Checklist

How the code could be easier to read, split and extend. Written from a full read of `scripts/`, `scenes/`, `autoload/`, `data/` and `tests/`. Nothing here changes a game rule. When an item lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the item.

What already works and should stay: the sim is headless and takes its dependencies through `_init`, views only read it, pin state has one owner, numbers live in `BalanceConfig`, and the small typed classes (`FogPing`, `DrawItem`, `StepResult`) read well. Most items below ask for more of the same.

## Do first

These are small, and each one removes a cause of bugs or makes the later splits easier.

- [ ] **One occupancy query.** "Which cells are solid for this unit" is rebuilt by hand in seven places with slightly different rules (`_solid_for_heroine`, `_blocked_for_protagonist`, `_enemy_action`, `_knock_aside_protagonist`, `_flee_fire`, the heroine's fire exit, `choose_regroup_cell`). Playtest bug 3 (enemies overlap) is one of those copies missing a line. Write one `blockers_for(unit, goal)` and call it everywhere.
- [ ] **Run the tests from the command line.** `McpTestSuite` only runs inside the editor through the MCP plugin, so there is no CI and `setup()` has to reload scripts from source. Move the suites to GUT (see Libraries). The sim is `RefCounted`, so it needs no scene.
- [ ] **Shared grid constants.** `NO_CELL` is declared in three classes and written as `Vector2i(-1, -1)` in more; the four cardinals are a literal array in 14 places; the tile size is declared five times (`TacticalGrid.TILE_SIZE`, `RoomProp.TILE_PX`, `WallRenderer.TILE_PX`, `VisionMask.PX_PER_TILE`, `BalanceConfig.logical_tile_size_px`, which nothing reads). Put them in one `Grid` script.
- [ ] **One range check.** `distance <= range + 0.01` appears 16 times. Add `SimGridMap.within(a, b, range_tiles)`.
- [ ] **Use the predicates that exist.** `recovery_cooldown > 0` is written out 11 times next to `is_heroine_collapsed()`.
- [ ] **Typed cell sets.** `SimGridMap` already uses `Dictionary[Vector2i, bool]`. Everything else passes untyped `Dictionary` and casts keys with `as Vector2i`. Type them all, so the signature says what the set holds.
- [ ] **Fix stale comments.** The doc comment on `CombatSim.get_player_cone_polygon` starts with a line that belongs to `get_enemy_vision_cells`; the `TacticalGrid` header says the controller draws the pawns; Phase 1 in DEVELOPMENT_PLAN.md still puts the mana math in `GameState` and the energy accumulator in `TickManager`.

## Combat sim

- [ ] **Split `CombatSim` (965 lines).** It holds the tick order, her AI decisions, enemy movement, contact and fights, fire, traps, items, player commands and view queries. Keep the tick order and the unit list there, and move the rest into classes it owns, the way `PinSystem` already works:
  - `FireSystem`: zones, burning cells, the burn tick, Molotov area.
  - `FightSystem`: who is fighting her (today it is found by scanning for `HARD_FIGHT`), contact, the exchange, disengage.
  - `PlayerCommands`: the `command_*` functions.
  - `PlayerKnowledge`: what he sees, fog pings, lit cells (see Views).
- [ ] **Her AI is in two places.** The priority ladder (leave fire, free him, revive him, regroup) and the escape dash are in `CombatSim`; follow, stance and dash checks are in `CompanionController`. Move the ladder into `CompanionController` so `CombatSim` only asks "what does she do this action" and applies it.
- [ ] **Pass a world view, not nine arguments.** `step_heroine_follow_ai` takes nine positional parameters, three of them booleans, and `can_execute_dash_strike` takes seven that are unpacked from an `Enemy` it could have been given. Hand the AI one read-only object (map, units, occupancy, danger cells). Call sites become readable and adding an input stops touching every signature.
- [ ] **Queries must not write.** `step_heroine_follow_ai(..., update_game_state)` plans a step and, unless told otherwise, also writes telemetry into `HeroineBody`. The preview has to pass `false` to stay safe. Return the step; let the caller that applies it update state.
- [ ] **`Enemy` is not yet a usable base class.** `CombatSim.enemies` is `Array[PatrolEnemy]`, and `add_enemy`, `find_dash_target` and the tick loop all need `PatrolEnemy` methods. The Inspector and the Brute cannot be added without editing `CombatSim`. Move the interface (`decide_goal`, `evaluate_vision`, `receive_mana_scent_pulse`, `plan_fire_escape`, `next_step_toward`, `move_to`, `after_move`) up to `Enemy`.
- [ ] **Enemy types as data.** `apply_type_stats` copies `patrol_enemy_hp` and friends out of `BalanceConfig`. Make an `EnemyType` resource (HP, hit cost, energy costs, vision range) with one `.tres` per type, so a new enemy is a file and not a subclass plus new balance fields.
- [ ] **Split awareness from engagement.** `Enemy.State` mixes what it knows (`PATROL`, `SCENT_DRIFT`, `SUSPICIOUS`, `ALERT`) with what it is doing to someone (`PINNING_*`, `HARD_FIGHT`, `INCAPACITATED`). `CombatSim` sets `enemy.state` directly, and a pin is recorded twice: in `PinSystem` and in the pinner's state. Keep awareness in the enemy and read engagement from `PinSystem` and `FightSystem`.
- [ ] **Items need a shape.** `molotov_count` is a field on the sim, and the crystal and the Molotov are two hand-written commands. items.md lists many more. Give the protagonist an inventory and each item a small script with `can_use(sim, target)` and `use(sim, target)`, before the third item is written.
- [ ] **`moved_with_protagonist`.** Three commands set this flag, run ticks, then clear it. It works only if nobody forgets a line. Pass it into the tick as part of the player's action instead. The fix for playtest bug 2 touches the same code.
- [ ] **One signal for "the view is stale".** Ticks emit `tick_completed`, but crouch, stance and `[Hold Close]` change state silently, so the controller calls `refresh_tactical_overlays()` by hand after every input and again from three signals. Emit `state_changed` from the sim and refresh once.
- [ ] **Listeners should bind to the sim only.** `EventDirector` and the sandbox connect to `sim.body` signals, and the body outlives the sim, which is why `release()` exists. Re-emit Peak and stand-up from `CombatSim`.
- [ ] **Cache per tick.** `get_burning_cells`, `get_active_enemy_cells` and `get_enemy_vision_cells` are rebuilt on every call, several times per tick and again per frame for drawing.

## Heroine body

- [ ] **Move presentation out of `HeroineBody`.** Crystal brightness, flicker, tint, ring count and `get_portrait_shader_params` (with opacity numbers written in the code) are HUD concerns. So is `get_grab_escalation_level`, which makes a sim class depend on `ContentGateBus`. Put them in a presenter that reads the body. The crystal tints and flicker rates then leave `BalanceConfig` too.
- [ ] **Position telemetry does not belong to her mana.** `grid_distance_to_heroine` and `is_in_camera_light` are pushed in by `CompanionController` as a side effect of planning a step. The sim knows both cells; compute them where they are shown.
- [ ] **Read balance, do not copy it.** `mana_max` and `spell_strain_factor` are copied from `BalanceConfig` in three functions, and `SimGridMap.vision_min_coverage` is copied once more.
- [ ] **Emit on change.** `_recalculate_invariant_and_telemetry` emits `mana_state_changed` on every call, several times per tick.

## Map

- [ ] **Split `SimGridMap` (665 lines)** into tiles and pathfinding, sight geometry, and wall cameras. The sight code is the most valuable and best tested part; it deserves its own file.
- [ ] **One pathfinder.** `AStarGrid2D` is used until a chair row exists, then `AStar2D`, each with its own copy of the "temporarily block these cells" code. `AStar2D` covers both cases and the rooms are small. Keep one.
- [ ] **One line-of-sight test.** `has_line_of_sight` samples four points per tile; vision uses an exact grid walk (`_cast_sight_ray`). A crystal throw and a vision cone can disagree at a corner. Use the exact one for both.
- [ ] **Nearest reachable cell in one search.** `find_exit_path` runs a full A* for every cell in a growing square (up to 81 per burning unit per tick); `choose_regroup_cell`, `step_toward_contact` and `_landing_next_to` each do their own version. One breadth-first search from the unit to a set of goal cells replaces all four.
- [ ] **Readable test maps.** Sim tests build a `TacticalGrid` only to get its map. Add `SimGridMap.from_rows(["#####", "#..L#", "#####"])` so a test shows the room it is about.

## Views

- [ ] **Stop redrawing authored scenes by hand.** This is the largest change in approach. Walls and props are authored as `.tscn` scenes, then hidden; `WallRenderer` and `TacticalGrid` extract their sprites into dictionaries and repaint them every frame with `draw_texture_rect_region`, and `SandboxRenderer.build_items` rebuilds the whole sorted list every frame. Instantiate the `RoomProp` and `WallPiece` scenes once under the Y-sorted layer, give each the lit material, and only move the pawns. Godot then does the sorting, culling and batching, and the editor shows what the game shows.
- [ ] **Typed wall code.** `WallRenderer` takes the grid as `Node2D` and reaches it with `grid.get("tile_size")`, `grid.call("is_walkable", ...)`, even `grid.get("_wall_piece_overrides")`. That breaks the static-typing rule and hides renames from the editor. Classification only needs the `SimGridMap` and the overrides; pass those.
- [ ] **Classes instead of dictionaries.** `classify_wall_cell` returns a ten-key `Dictionary`; wall piece definitions, their layers (`"type": "rect"`) and `wall_fade_lobes` are dictionaries too. Make them small classes like `DrawItem`.
- [ ] **Classify walls once.** Every wall cell is classified twice per frame (floor pass and wall pass). The room is static; classify when it is built.
- [ ] **Split `TacticalGrid` (793 lines)** into a room loader (painted layers and props in, a `SimGridMap` and art list out), the overlay state, and the drawing.
- [ ] **Fog-of-war rules live in a view.** `is_cell_visible_to_player`, `is_enemy_visible_to_player` and `is_enemy_detected_by_player` are on `TacticalGrid`, and `SandboxRenderer` asks the grid node what he can see. The HUD will need the same answers. Move them next to `get_player_seen_cells` in the sim.
- [ ] **Wall type from tile data.** The loader turns a floor tile into a wall when `atlas.texture == TEX_WALLS and atlas_coords != Vector2i(9, 1)`. Set `tile_type` on the tile in `build_room_tileset.gd`.
- [ ] **One room source.** `build_default_sandbox_room` is a second copy of the painted sandbox, kept for the tests. Once tests have `from_rows`, delete it.
- [ ] **A camera instead of scale and offset.** The grid is scaled 2x and moved 84 px in the controller, the same numbers are defaults in the shader, and every draw function carries `g_pos` and `g_scale`. Put the room under one world node with a `Camera2D` and draw in room pixels.
- [ ] **Pawns as scenes.** The three `_draw_*_pawn` functions are fine for graybox, but Phase 6 needs sprites. A `Pawn` scene bound to a `Unit` lets the art swap in without touching the renderer, and gives step tweens a node to move.
- [ ] **The row-in-alpha trick.** Walls encode their row in `COLOR.a` (190 to 253) for the cutaway shader, so wall art can never use real transparency. Check whether canvas instance uniforms in your Godot version can carry it; if not, write the constraint into wall-authoring.md.
- [ ] **Palette and strings.** `#00E5FF`, `#D500F9` and `#FF2A3C` are repeated across four files. `[F] DASH`, `PINNED`, `[HOLD]`, `[HIDDEN]` and `[NEXT: ...]` are player-facing and skip `tr()`.

## Campaign, events and data

- [ ] **Encounters as data.** Start cells, enemies, waypoints, traps and items are constants and code in `StealthSandboxController._setup_sandbox`. An `EncounterDef` resource, or marker nodes in the room scene, makes a second room a file. (Enemy spawns are already on the design checklist.)
- [ ] **`once_per_save` is not saved.** `EventDirector._fired_once` is not part of the save dictionary, so a reload replays those events.
- [ ] **Named event flags.** `event_flags` is an `int` bitmask, and `set_event_flags = 4` in a `.tres` tells the reader nothing. Use named flags.
- [ ] **Event conditions will not scale as fields.** Each new condition is a new export on `GameEvent` and a new line in `conditions_pass`. When the next few arrive, switch to a list of small condition and effect resources.
- [ ] **Save migration.** `load_save_slot` rejects every version except the current one. Add a step-by-step upgrade before the first format change. `current_daily_phase` is saved but derived from the tick.
- [ ] **Unused balance fields.** `camera_light_aura_reduction`, `crouch_aura_reduction`, `spinning_camera_*`, `restraint_trap_pin_ticks`, `doorbell_*`, `stone_*`, `crystal_max_charge`, `protagonist_walk_energy_cost` and `protagonist_sprint_energy_cost` appear to be read by nothing outside tests. Delete them or mark them as planned, so a reader can trust that a field does something.
- [ ] **Group `BalanceConfig`.** About a hundred flat fields. Sub-resources per system (mana, stealth, items, schedule) keep the inspector and the diffs readable once enemy types and item stats move out.

## Tests

- [ ] **One behaviour per test.** Names like `test_illuminated_dash_assassination_and_zero_knockback_double_enemy_chain` cover several rules in 50 to 100 lines; a failure does not say which rule broke.
- [ ] **One file per class,** mirroring `scripts/sim/`. The Phase 2 suite is 1,447 lines.
- [ ] **Sim tests without view nodes.** Only the tests about fades, overlays and wall pieces need `TacticalGrid`.

## Libraries

| Area | Today | Suggestion |
|---|---|---|
| Tests | `McpTestSuite`, editor only | **GUT**: plain GDScript, runs headless from the command line and in CI. GdUnit4 is the alternative if you want scene runners and mocks. Keep the MCP runner as a thin way to trigger it. |
| Lint and format | None | **gdtoolkit** (`gdlint`, `gdformat`) in CI. It would have flagged the long functions and parameter lists above. |
| Wall autotiling | 110-line `classify_wall_cell` plus 27 piece scenes | **TileMapLayer terrains** (built in). Worth a spike: walls would be resolved while painting, and `_tile_data_runtime_update` can still set the per-tile fade. The risk is the three-tile-tall pieces and half-tile joins; if terrains cannot express them, keep the pieces and take the Views items instead. |
| Camera | Manual scale and offset | **Camera2D** now, **Phantom Camera** (already planned) for follow and the observation zoom. |
| Enemy and companion AI | Hand-written state machines | **LimboAI** (already planned) for the Inspector and bosses. Do the `Enemy` interface item first so a brain can be swapped per type, and check that its trees can be stepped from a `RefCounted` sim, since its players are nodes. `PatrolEnemy` is 200 lines and does not need it. |
| Event cutaways | `EventDirector` auto-finishes | **Dialogue Manager 3** (already planned) for the presentation. Keep `EventDirector` for picking the event. |
| HUD and telemetry | `draw_string` at fixed pixels | **Control nodes and a Theme** (built in), which is the Phase 3 plan. |

Keep as they are: the exact vision polygons and the mask shader (built-in 2D lights cannot grey out unlit areas or light a prop by its footprint), `AStar2D` for paths, JSON saves, and the energy accumulator. They are small, tested and specific to this game.
