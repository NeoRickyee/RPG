# Code Structure Checklist

The steps that take the code from where it is to where Phase 4 can be built on it, in the order to do them. Each step says why it is needed, what it buys and what to change. Game rules are not decided here: where a step implements a rule, the rule is in `docs/design/` and its to-do is in [DESIGN_CHECKLIST.md](DESIGN_CHECKLIST.md); this file says how and when it lands in the code.

When a step lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the step. Every step deletes the code it replaces in the same change and ports or deletes that code's tests.

What works and stays: the sim is headless and takes its dependencies through `_init`, views only read it, every unit decides an `Action`, everything that happens is in one `CombatLog`, and the room is shown as it is painted. Also kept as they are: the exact vision polygons and the mask shader, `AStar2D` for paths, JSON saves, the mana math and the energy accumulator.

## The order in short

| Stage | Steps | Why here |
|---|---|---|
| A. Clear the ground | 1–3 | Smaller diffs and a safer net for everything after |
| B. Rule changes that delete or move code | 4–7 | No crouch, one tick per key press and the new tick order change the lines the later steps would otherwise move twice |
| C. Who is in the room | 8–11 | The code assumes two heroes and one kind of enemy; Phase 4 breaks that, and awareness per target already does |
| D. Break up `CombatSim` | 12–15 | Same lines as stage C, so do them back to back |
| E. Units, brains and actions | 16–20 | Easier once systems exist; needed for new enemy kinds, the chase preview and her new rules |
| F. Light | 21–22 | Before the first new light item |
| G. Scene, input and views | 23–28 | Before a second room, the HUD and hold-to-move |
| H. Data and campaign | 29–34 | Independent of each other; before Phase 4 items and Phase 5 |
| I. Folders | 35 | Last, when files have stopped moving |

Stages C and D are the core. A and B are short and make C and D smaller. G and H can be taken in any order once D is done.

## A. Clear the ground

### 1. Delete what nothing uses

**Why.** A full read found code that is dead or kept alive only by its own test. Every later step would otherwise move it, rename it or port its tests.

**Gain.** Smaller files and smaller diffs for very little work.

**Do.**
- [ ] `CombatSim.reset_encounter` (never called; a new combat is a new `CombatSim`), and with it `PinSystem.reset`, `FightSystem.clear`, `FireSystem.clear`, `SquadBlackboard.clear` and `CombatLog.clear`, which nothing else calls.
- [ ] `SquadBlackboard.set_shared`, `get_shared` and `get_posts`: only tests call them. Keep the one post that is written.
- [ ] `Inventory.changed` and `ContentGate.policy_changed`: no listeners.
- [ ] `TickManager.get_auto_play` and `set_auto_play` (a getter and setter for a public variable), and its `observation_state_changed` and `observation_encounter_finished` signals (no listeners; they come back with the encounter view).
- [ ] `HeroineBody.can_ai_self_suppress`, `perform_crystal_call` and `status_effect`, `is_self_suppressing` (nothing sets it), `Heroine.Stance.AUTONOMOUS_PURGE`, and the balance fields `self_unpin_damage` and `crystal_max_charge`: specified but read by nothing. Delete each until its rule is built, or keep it and name it in DESIGN_CHECKLIST.md as waiting. Do not leave it unlisted.

### 2. Lint in CI

**Why.** The tests run on every push, but nothing checks function length, parameter counts or formatting. Several steps below exist because of eight-argument calls and 100-line functions.

**Gain.** New code of that shape is flagged when it is written.

**Do.**
- [ ] Add gdtoolkit (`gdlint`, `gdformat --check`) to `.github/workflows/tests.yml`.
- [ ] Clean up or tune away its first report, so it starts green.

### 3. Tests that draw their whole setup

**Why.** Tests draw the room as text but place units by coordinate and by reaching into the sim (`sim.enemies.clear()`, `sim.protagonist.cell = ...`, `sim._broadcast_alert`, `sim.fires.zones[0]`). Stages C and D move exactly those fields, so every such test would need rewriting twice. One test also changes the shared `default_balance.tres` and restores it only if it passes.

**Gain.** A test shows its room and its units in one picture, survives the rewrites below, and cannot leak a tuned number into the next test.

**Do.**
- [ ] `SimTest.scene([...])`: the text rows also carry the units. `@` him, `&` her, `a` to `z` enemies, `^` a room trap. It returns the sim; `enemy("a")` looks one up. Facing is an optional argument per unit.
- [ ] `SimTest` duplicates the `BalanceConfig` for each test.
- [ ] Port the tests that set unit fields directly. Where a test calls a private function, add the public way in or test through `perform`.
- [ ] Split `test_small_classes.gd` and `test_items_and_fire.gd` by class when those classes are next touched.

## B. Rule changes that delete or move code

These four are design to-dos, placed here because each removes or reorders something the refactors after them would otherwise have to carry.

### 4. Low cover without a crouch

**Why.** stealth.md now has no crouch state: low cover hides whoever stands on a tile that shares an edge with it, from an enemy on the far side, and from nobody else. The code has `is_crouching` on every unit, a synchronised crouch action, a crouch speed and vision range, and two crouch booleans on every sight call.

**Gain.** `Sight` builds one shape per viewer instead of two (low cover never cuts a shape), every sight call loses two unnamed booleans, and his sight cache no longer depends on a pose. About 60 mentions go.

**Do.**
- [ ] Delete `Unit.is_crouching`, `ToggleCrouchAction`, `CombatSim.command_toggle_crouch`, the `crouch_toggle` input action, `protagonist_crouch_energy_cost`, `player_vision_crouching_tiles` and the crouch branch of `Heroine.get_vision_range`.
- [ ] `Sight.polygon`, `is_cell_in_cone`, `has_line_of_sight`, `cone_cells` and `SimGridMap.blocks_sight` lose their `low_cover_blocks` and crouch parameters. Low cover blocks movement only.
- [ ] Add the hiding rule as one function, `Sight.is_hidden_behind_low_cover(map, viewer_cell, target_cell)`, called where an enemy looks for him or her (`PatrolEnemy._sees`, `CombatSim._check_release_protagonist_for_heroine`). Their own sight and the player's view of enemies do not call it.
- [ ] To decide before coding: what "the cover lies between" means exactly. Suggested: the line from the viewer's tile centre to the target's tile centre crosses a low cover tile that shares an edge with the target's tile.
- [ ] Views: the crouch pose whenever a pawn stands next to low cover (`map.is_adjacent_to_low_cover`, already used for the Hidden tag). The striped cone tiles and side shields come with step 26.
- [ ] Docs that still mention crouch: architecture.md (the `Unit` row) and DEVELOPMENT_PLAN.md (Phase 2 list).

### 5. One tick per key press, and the 120 tick

**Why.** stealth.md: every key press of his is exactly one tick, a tick adds 120 energy, and speeds are 120, 80 or 60 per tile (1, 1.5 or 2 tiles per tick). Today `CombatSim.perform` loops ticks until his energy is positive, he has an accumulator of his own with a capped grant, and `ActionEnergy.wait_for` ties her next turn to his energy.

**Gain.** `perform` is "apply, then one tick" (or no tick for a free order). His accumulator, `grant_capped` and the loop go. An action's cost for him becomes one yes-or-no (`takes_a_tick`), not a number.

**Do.**
- [ ] `base_tick_energy_threshold` to 120 and every cost rescaled, in `BalanceConfig` and `data/enemies/patrol.tres` (patrol 120, scent drift 240).
- [ ] `EnemyType`: the chase speed is an enum of the three allowed values (120, 80, 60), so a file cannot hold a fourth.
- [ ] Her cost: she walks at 120 and runs at 80 while she is catching up with him (not next to him) or coming to free him. `heroine_move_energy_cost` and `heroine_solo_energy_cost` become `heroine_walk_energy_cost` and `heroine_run_energy_cost`. Her cost then depends on what she is doing, not on her stance; until step 18 gives brains a pace, `Heroine.get_action_energy_cost` asks those two questions.
- [ ] `perform`: replace the loop with one `advance_tick()` when the action takes a tick. Replace `Action.get_energy_cost` with `takes_a_tick`. Delete `ActionEnergy.grant_capped`; `wait_for` becomes `skip_next_turn()`.
- [ ] Her run is 1, 2, 1, 2 tiles on successive ticks, so `Heroine.steps_this_tick`, `1T` and `2T>>` stay. The brake before a second step is replaced by a rule for every step (step 19).
- [ ] To decide when sprint is built: it is two tiles in one tick (60 energy). Suggested: one key press moves him two tiles, so the one-tick rule holds and he still needs no accumulator.
- [ ] The chaser's next-tick preview is step 17; it needs `decide` to be free of side effects first.

### 6. The order inside a tick

**Why.** stealth.md now fixes the order: he acts, then every enemy, then she does, and enemy sight is checked once at the end. An alerted enemy that ends its move next to its target makes contact at once. Today `advance_tick` runs her before the enemies, and contact for every enemy is one loop in the end-of-tick resolution, after sight.

**Gain.** She decides knowing where the enemies ended up, which her new rules need (no step into a cone she sees, the protective Dash-Strike; step 19). Contact has one moment, so "nobody escapes a chaser by moving after it" is true by construction. Done before stage D, the systems are cut along the final order, not the old one.

**Do.**
- [ ] `advance_tick`: the enemies' turns, then hers.
- [ ] `check_contact(enemy)` runs at the end of that enemy's turn (in `_take_action`), whether or not it stepped. Delete the loop in the resolution.
- [ ] Fights, fire, scent and sight stay in the end-of-tick resolution, in the order they have.
- [ ] Port the tests that assert the old order, and update the tick order in architecture.md.
- [ ] To decide: she moves after the enemies, so she can end her own step next to an alerted enemy. Suggested: contact waits for that enemy's next turn, and her step has already turned her to face where she went.

### 7. Turn in place

**Why.** stealth.md: `Alt` + a direction turns him to look that way and takes one tick. Turning in place takes one tick for everyone; only a Dash lets her choose her facing as she lands.

**Gain.** The first action added under the new one-tick rule, which checks that step 5 left adding an action as cheap as it should be. A facing changes in three named places and nowhere else.

**Do.**
- [ ] `TurnAction` (sets the actor's facing, takes a tick), through `CombatSim.perform`. Her brain and the enemies' return the same action, and it is their whole turn.
- [ ] Find every other write to `facing` outside `Unit.step_to`, `TurnAction` and a Dash landing, and route it through one of the three.
- [ ] Input: four `turn_*` actions, or `Alt` read as a modifier on the move actions. It maps in `StealthSandboxController` for now and moves to `CombatInput` in step 24.

## C. Who is in the room

The largest change in this file. The code is written around `protagonist`, `heroine` and `enemies`. Phase 4 adds the Inspector (a third kind of unit, who can be grabbed himself), 2x2 bosses and traps that hold enemies. Steps 8 to 11 belong together.

### 8. One list of units

**Why.** `WorldView.blockers_for`, `is_occupied`, `RoomView._ensure_pawns` and `CombatEvent.unit_name` each walk the three kinds by hand, and "out of it" is spelled three ways (`Enemy.is_active()`, `Protagonist.is_downed`, `body.is_heroine_collapsed()`).

**Gain.** Occupancy, pawns and log names need no type checks. A new kind of unit is added in one place.

**Do.**
- [ ] `CombatSim.units: Array[Unit]`, the list everything iterates. The two named references stay.
- [ ] `Unit.id` (today only `Enemy.enemy_id`) and `Unit.is_standing()`.
- [ ] Rewrite the four walkers above over `units`.

### 9. A unit occupies cells

**Why.** About ninety places in the sim read a unit's `cell` directly. A 2x2 boss cannot be expressed.

**Gain.** Nothing changes for today's units; a boss overrides one method.

**Do.**
- [ ] `Unit.get_cells()` (one cell by default).
- [ ] Occupancy, contact (adjacency), fire and the pawn's footprint ask it. Paths still start from `cell`, its anchor.

### 10. A pin is a record of who holds whom, and `PinSystem` owns its rules

**Why.** `PinSystem` keeps one set of fields for her and another for him, and every caller picks a set (`MolotovItem.default_target`, `_release_pinners_in_fire`, `EnemyPawn._pose_offset` each have both branches). The rules about pins are not in it at all: starting, resolving and releasing are six functions in `CombatSim`. Bug 2 in DESIGN_CHECKLIST.md is a symptom: her reaction after breaking free is called from two of the ways a pin ends and missing from the others.

**Gain.** One path by which any hold ends, so "she may turn and dash on the tick she is freed, whatever freed her" is one call. A monster grabbing the Inspector, a Restraint Trap holding an enemy and a boss pin need no new fields.

**Do.**
- [ ] `Hold` (`holder: Unit` or null, `held: Unit`, `trap_id`, `ticks`) and a list of them. Questions take a unit: `holder_of(unit)`, `held_by(unit)`, `is_held(unit)`.
- [ ] Move into `PinSystem`: `_pin_heroine`, `_resolve_heroine_pin`, `_release_protagonist`, `_release_pinners_in_fire`, `_tick_heroine_pin`, `try_self_unpin_now`. It takes the sim in `_init` and has a `tick()`.
- [ ] One `release(hold, resolution)`. After it, the freed unit's brain is asked once for a reaction (today `_escape_dash`, after a self-unpin only). This fixes bug 2.
- [ ] `HeroineBody` no longer reads the pin state through a weak reference; see step 32.

### 11. An enemy tracks each target separately

**Why.** `Enemy` has `last_seen_heroine_cell` and `last_seen_protagonist_cell`, `alert_on(cell, target_is_heroine: bool)`, `ChaseTarget { HEROINE, PROTAGONIST }` and `VisionResult.target_is_heroine`. stealth.md already lists the Inspector as a third target. combat.md now also needs awareness per target: an enemy chasing him is unaware of her, she can surprise it for `assassination_damage`, and alerted allies learn about the caller's target only. Today one `state` covers both, and `is_alerted()` decides the surprise damage (`FightSystem`) and the Dash-Strike target (`CompanionController`).

**Gain.** "Aware of her" is one question asked of the enemy, not a reading of its state. Target priority is one ordered rule over what an enemy knows, which is where the Inspector's "goes only for her" and a boss's own priority plug in.

**Do.**
- [ ] `Enemy.awareness: Dictionary[Unit, Awareness]`, where an `Awareness` is a level (`?` or `!`) and the last tile it saw that unit on. `is_aware_of(unit)`, `alert_on(target, cell)`, `select_chase_target() -> Unit`, `VisionResult.target: Unit`. `state` keeps what the enemy is doing; the views read its target for the pip.
- [ ] Surprise damage and the Dash-Strike check ask `is_aware_of(heroine)`. `is_alerted()` stays for "is chasing someone".
- [ ] `_broadcast_alert(source, target)` gives allies that target only. `is_protagonist_spotted` passes a unit.

## D. Break up `CombatSim`

`CombatSim` is 711 lines: the tick order, contact, pins, fights, fire damage, traps, fog pings, the player's sight, the tick mode, seven `command_*` wrappers and two dash helpers. The answer to "where is that rule" is always "in `CombatSim`, somewhere".

### 12. Systems own their rules

**Why.** `FightSystem` and `FireSystem` are called systems but only keep records, as `PinSystem` did before step 10. Noise, Restraint Traps and boss arena switches would each add another block to `CombatSim`.

**Gain.** `CombatSim` is the unit list, `perform`, `move_unit` and `advance_tick` as a list of about ten calls in the documented order. A new mechanic is a new system and one line in that list.

**Do.**
- [ ] `FightSystem`: `start_fight`, `leave_fight`, `break_off_fights`, `_end_fight`, `_resolve_fights`, `_engage_protagonist_holder`.
- [ ] `FireSystem`: `ignite`, `_burn_fires`.
- [ ] `TrapSystem` (new): `RoomTrap`, `add_room_trap`, `_spring_trap_under_heroine`. Restraint Traps will share it.
- [ ] `DetectionSystem` (new): `_emit_scent_pulse`, `_evaluate_enemy_vision`, `_broadcast_alert`, `check_contact`. Noise goes here when it is built.
- [ ] Each takes the sim in `_init` and has a `tick()`. `damage_enemy` and `move_unit` stay on the sim as the one way to do each.

### 13. Move "what the player sees" out

**Why.** `get_player_cone_polygon`, `get_player_halo_polygon`, `get_player_seen_cells`, `is_cell_visible_to_player`, `is_enemy_visible_to_player`, `is_enemy_detected_by_player`, `fog_pings` and `has_fog_ping_at` are one topic, fog of war, with one cache.

**Gain.** One class to read for "why can I see that". It is the home for the Inspector's tracker blip and the camera tag, and the source for step 26.

**Do.**
- [ ] `PlayerSight`, held as `sim.player_sight`. Views and `VisionMask` call it.

### 14. Move the tick mode out

**Why.** `TickMode`, `_update_tick_mode`, `is_protagonist_spotted` and `tick_mode_changed` are presentation ("the encounter fills the screen"); the file says so. `TickManager` re-emits the signal and nothing listens.

**Gain.** The sim holds no presentation state. `PinSystem.changed` loses its only listener and goes too.

**Do.**
- [ ] A question the view asks, `ObservationMode.is_active(sim)`. Delete the stored mode and both signals.

### 15. Everything that changes is logged where it changes

**Why.** Two gaps in the log. Brains change `enemy.state` silently, so `CombatSim` keeps `_logged_states` and calls `_log_awareness_changes()` in three places to find out afterwards. Orders (stance, `[Hold Close]`) change state with no event, so the controller calls `room.refresh()` by hand after every key.

**Gain.** The log is complete, which lets the view follow one signal (step 27) and hold-to-move read its stop conditions from events (step 25).

**Do.**
- [ ] `Enemy.set_state()` reports the change into the log the sim hands it in `add_enemy` (as it already hands over the blackboard). Delete `_logged_states` and the three calls.
- [ ] Events for a stance change, `[Hold Close]` on and off, and a turn. `perform` emits `changed` when it ends no tick.

## E. Units, brains and actions

### 16. Sight calls take a viewer

**Why.** After step 4, `Sight.is_cell_in_cone(map, cell, facing, target, range, angle)` is still six positional arguments in five places, and the range comes from three sources (`type.vision_tiles`, `Heroine.get_vision_range`, `sim.get_player_cone_polygon`).

**Gain.** A sight check reads as one sentence, and a unit's eyes are defined once.

**Do.**
- [ ] `Viewer` (origin, facing, range, angle) and `Unit.get_viewer(balance)`.
- [ ] `Sight.sees(map, viewer, target_cell)`, `Sight.cells(map, viewer)`, `Sight.shape(map, viewer, into_blockers)`.
- [ ] The angle belongs to the viewer, which is how an enemy holding him sees all around (stealth.md): its viewer is 360° while it has a `Hold` on him. Today `WorldView.get_enemy_vision_cells` leaves a holder out altogether; with this it is drawn and checked like any other cone.

### 17. Deciding changes nothing

**Why.** `PatrolEnemy.decide_goal` advances the waypoint and drops the scent trail while deciding (there is a second function named `_goal_without_side_effects` so the preview can ask safely), and `CompanionController.decide` increments `heroine.steps_this_tick`. stealth.md now asks for a preview of where a chaser will be after its next tick, and heroine.md has her act on the same answer: she Dash-Strikes a chaser that will reach him on its next move. Both mean running an enemy's decision ahead of time.

**Gain.** A preview, a test or a debugger can call `decide` freely. The drawn preview and her protective Dash read one answer, so what the player is shown is what she reacts to.

**Do.**
- [ ] Move those changes into the action's `apply` or the arrival hook (`step_to`). Delete `_goal_without_side_effects`.
- [ ] `WorldView.cells_reached_next_tick(enemy)`: `energy.actions_after_grant` steps of its real decision. Drawn for chasers he can see (step 26) and read by her brain (step 19).

### 18. Every AI unit has a brain; a kind of enemy is data

**Why.** `Heroine` has a `brain`. `PatrolEnemy` is instead a 220-line subclass mixing behaviour (`decide`), senses (`evaluate_vision`, `receive_mana_scent_pulse`) and its route, and `EnemyType.behaviour` is a `Script` that must accept `(id, cell, facing, waypoints, type)`. The Brute, the Inspector and the bosses each differ from a patrol in one of those three parts, not in all of them.

**Gain.** New kinds mix parts instead of copying the subclass. A brain object is also the slot a LimboAI tree fits into (planned for the Inspector and bosses; check first that its trees can be stepped from a `RefCounted` sim).

**Do.**
- [ ] `Brain` with `decide(unit, world) -> Action` and `pace(unit, world) -> int` (the energy per action; this is where her run at 80 lives).
- [ ] `PatrolEnemy` becomes `PatrolBrain` plus a `Senses` object; `Enemy` keeps HP, state and memory.
- [ ] `EnemyType` names the brain and the senses. `create` no longer depends on a constructor signature.

### 19. `CompanionController` is her brain only

**Why.** Half of it is rule checks that actions reach through two hops (`sim.companion.can_hold_close(sim.world)`): `can_toggle_stance`, `can_hold_close`, `joins_protagonist_step`, `can_dash_now`, `can_dash_to`, `pay_for_dash`. The last one spends mana through `WorldView`, which is documented as changing nothing. heroine.md meanwhile gives the brain itself more to decide: no step into a cone she sees, a protective Dash-Strike, and when to Dash out of a fight. All three Dashes choose where to land and which way to face, and only the escape dash has that scoring today (`plan_escape_dash`).

**Gain.** A rule is in the action it belongs to, and `WorldView` is read-only in fact. The brain is only decisions, and "is this a better place to stand" is written once.

**Do.**
- [ ] `HoldCloseAction.can_apply` holds the cover rule, `ToggleStanceAction` the sight rule, `MoveAction` the swap-and-follow rule and "a fight holds her", and a `DashAction` holds range, cost and cooldown.
- [ ] The controller keeps `decide`, the follow step and the Dash plans.
- [ ] `StandScore`: one scoring of a tile and a facing. It counts the enemies that can reach her there, whether her back and sides are covered, and whether everyone engaged with her is in front. The escape dash, the Dash out of a fight (only to a tile that scores better than where she stands) and the protective landing all pick by it. The weights are in `BalanceConfig`.
- [ ] The follow step refuses a tile inside a cone she sees, for every step. This replaces the `step_index` brake in `plan_follow_step`.
- [ ] The protective Dash-Strike is the first thing `decide` checks, in every stance: a chaser whose next tick reaches him (step 17) and that she could Dash-Strike (step 20).

### 20. Orders, actions, and one validity rule

**Why.** `DashStrikeAction`, `ToggleStanceAction` and `HoldCloseAction` run with the protagonist as `actor` and act on the heroine. `can_apply` is checked for the player only; a brain's action is applied unchecked. heroine.md now has four users of "could she Dash-Strike this enemy": the player's `[F]`, the mark on every enemy she could strike, her protective Dash and later `AUTONOMOUS_PURGE`. Today `DashStrikeAction` picks the first valid target itself.

**Gain.** The player's `[F]` and her own AI use the same dash, and the Dash and attack split (open question 5) has somewhere to go. An action that is not possible is refused the same way for everyone.

**Do.**
- [ ] `Order`: what the player tells her (her stance, hold, a dash target). Free, logged, applied through `perform`.
- [ ] The dash is an `Action` her unit performs, from an order or from her brain: `DashAction(to_cell, facing)`, since she lands facing any way she likes. `heroine_dash_range_tiles` to 4.
- [ ] `can_dash_strike(enemy)` is one function (unaware of her, lit, in range, a clear run), asked by all four users.
- [ ] `can_apply` is checked for every actor in one place; a refused AI action is a wait.

## F. Light

### 21. Light is its own system

**Why.** `SimGridMap` holds the wall cameras, their lit cells and a copy of `vision_tile_min_coverage`. `WorldView.is_cell_lit` adds fire. `VisionMask` separately collects his cone, his halo, cameras and fire. Three places know the list of things that give light, and items.md and bosses.md add three more: placed Wall Cameras, the Spinning Camera's ten-tick cone and arena floodlights.

**Gain.** A new light is a `LightSource`. The map goes back to tiles and paths: the copied number and the sight cache kept on the map for the cameras' sake both go.

**Do.**
- [ ] `LightSystem` holding `LightSource`s (a shape, an optional lifetime, an owner), answering `is_lit(cell)` and `get_shapes()`.
- [ ] Fire registers its cells; cameras are sources; a thrown light is a source that expires.
- [ ] `VisionMask` draws `get_shapes()` plus `PlayerSight`.
- [ ] `Sight` takes the coverage threshold as an argument, and owns its shape cache per map.

### 22. Wall cameras are placed like everything else

**Why.** Enemies, traps and starts are marker nodes; cameras are an `Array[Vector2i]` typed into the Inspector (`RoomView.wall_camera_cells`), and the two authoring docs disagree about which node it is on.

**Gain.** A camera is seen and dragged in the editor, with its facing and cone.

**Do.**
- [ ] `WallCameraMarker` (facing, radius, cone), read in `RoomLoader`. Fix both authoring docs.

## G. Scene, input and views

### 23. A combat scene that loads a room

**Why.** `StealthSandbox.tscn` is the room, the encounter, the camera and the HUD in one file, and `StealthSandboxController` finds autoloads by name and binds the sim to `TickManager`, `EventDirector`, the room, the camera and the HUD one by one. Chapters need many rooms.

**Gain.** A second room is a new scene file and nothing else. The sandbox is the combat scene opened with a test room.

**Do.**
- [ ] Each room is its own scene under `scenes/rooms/` (tiles, props, encounters, camera markers).
- [ ] `CombatScene` takes a room and an encounter, creates the sim, and owns everything that follows one combat.
- [ ] `TickManager` becomes a child of it instead of an autoload: it holds no state, matters only during a combat, and tests already create their own. `bind_sim` and `reset_tick_manager` go.

### 24. Input in one place

**Why.** Input is an `if` chain in the sandbox controller, and `CombatSim` has seven `command_*` wrappers, six of which are `perform(XAction.new())`. The seventh, `command_move`, hides a rule (a direction key while he is held passes a tick) that is input policy.

**Gain.** One table says which key does what. The sim's public surface is `perform`.

**Do.**
- [ ] `CombatInput` node: a table from input action to `Action` or `Order`, the held-passes-a-tick rule, and "moving stops auto-play".
- [ ] Delete the `command_*` wrappers; tests call `sim.perform(...)`.
- [ ] The scene keeps the debug toggles.

### 25. Hold to move

A feature, not a refactor: holding a direction key keeps him walking. It is a convenience and does not change how long a step takes. The plan is a draft to agree on before any code.

**Why.** Crossing a room is one key press per tile.

**Gain.** Comfortable movement with no change to any rule: each repeat is the same input as a tap, one `MoveAction` through `perform`, and the sim does not know the key is held.

**What the player gets.** The first press steps at once. If the key stays down for `move_repeat_delay_sec` he steps again, then every `move_repeat_interval_sec` until release. The key pressed last wins, and releasing it falls back to an earlier key still down, so rolling from `W` to `D` turns a corner without a pause.

**It stops by itself** when:
- he is held or down (a direction key then passes a tick, and a held key must not fast-forward his own pin);
- the combat is over, or a cutaway has paused the clock;
- something the player should react to happened on the last tick: an enemy he can see went to `?` or `!`, she was pinned, he was grabbed, she Peaked. The key must be pressed again. Only what the player can see or already knows may stop him, or the stop itself becomes free radar.

**Do.**
- [ ] `MoveRepeater`, a small headless class: `press(dir)`, `release(dir)`, `cancel()`, and `advance(delta) -> Vector2i`, the step due now or zero. It knows nothing about the sim.
- [ ] `CombatInput` feeds it from input and calls `advance` each frame.
- [ ] The stop list is one function that reads the tick's events and names the kinds that stop him (it relies on step 15 for a complete log and step 13 for "he can see").
- [ ] `move_repeat_delay_sec` and `move_repeat_interval_sec` in `BalanceConfig`, next to the auto-play intervals.
- [ ] Tests (`tests/test_move_repeater.gd`): a tap gives no repeat; a hold repeats after the delay, then at the interval; a long frame gives one step, not a burst; the last key wins and release falls back; `cancel` needs a fresh press. One test at the input level that a visible enemy raising `?` stops the walk and an unseen one does not.
- [ ] Write the rule into the Time section of stealth.md.

**To decide.**
- [ ] The pace. A pawn slides for 0.12 s, so the interval cannot be shorter. Suggested: delay 0.25 s, interval 0.18 s (about 5.5 tiles per second).
- [ ] A blocked step. Keep trying while the key is down, so he walks on when a patrol clears the door, or stop and ask for a fresh press. Suggested: keep trying; a refused step costs no time.
- [ ] Whether the stop list is right, and whether a scent pickup (`~` on a visible enemy) belongs on it.
- [ ] Whether held `Space` should use the same repeater instead of its own timer in `TickManager`.
- [ ] Whether `Alt` + a held direction repeats (suggested: no; a turn is a single decision).

### 26. One snapshot of what the player knows

**Why.** `RoomOverlay.refresh` works out which enemies are visible, their cones, intent paths, her next steps and the dash target. `HeroinePawn` then reads `overlay.heroine_intent_cells`, the wall cutaway reads `overlay.get_intent_waypoints()`, and `RoomView.get_known_cells` works out the visible enemies again. The new rules add more of the same: striped cone tiles and side shields for low cover, a target pip beside `?` and `!`, a Dash-Strike mark on every enemy she could strike (not one target), and the circle of an enemy holding him.

**Gain.** Views stop depending on each other, the snapshot is testable without a scene, and the Phase 3 HUD reads the same data as the room.

**Do.**
- [ ] `TacticalReadout`, built once per refresh from `PlayerSight`: visible enemies with their cones (or circles) and who each is after, watched tiles, the tiles in each cone that low cover hides (striped), his covered sides (shields), intent paths, the chase preview, her next steps, the enemies she could Dash-Strike, known cells.
- [ ] The overlay, pawns, cutaway and HUD take it as their only input.

### 27. `RoomView` in three parts, refreshed on change

**Why.** `RoomView` (347 lines) builds the room from painted nodes, owns the pawns, plays events and computes the cutaway. It is refreshed by hand after every key, and `SandboxHud`, `RoomOverlay`, `FloorMarks` and `WallCameraView` redraw every frame whether or not anything changed.

**Gain.** Each part is readable alone, and a view that did not change does no work.

**Do.**
- [ ] `RoomBuilder` (the one-time build), `Cutaway` (lobes and prop fades), and `RoomView` as the node that holds them and reacts to ticks. `_play_event` becomes a table from event class to method.
- [ ] The view refreshes on `tick_completed` and on `changed` (step 15). Delete the manual `room.refresh()`.
- [ ] Ripples and pulses run from the shader's `TIME` or an `AnimationPlayer`, not `_process`.

### 28. Pixel helpers and the screen layout

**Why.** `const TILE: float = Grid.TILE_PX` is redeclared in five files and `_cell_center` and `_cell_rect` are written out in three. The size of the tactical view is written twice (`RoomCamera.VIEW_SIZE_PX`, `SandboxHud.DOCK_RECT`).

**Gain.** One place for cell-to-pixel maths, and a layout that follows the window.

**Do.**
- [ ] `Grid.cell_center_px(cell)` and `Grid.cell_rect_px(cell)`.
- [ ] With the Phase 3 HUD: the room in a `SubViewportContainer` beside a `Control` dock with a `Theme`, so neither constant exists.

## H. Data and campaign

### 29. An item's numbers live in its file

**Why.** A new item today is a script, a `.tres`, a line in `Items.ALL` and a group of fields in `BalanceConfig`. items.md specifies five more.

**Gain.** A new item is a script and a file, as `Item.gd` already claims.

**Do.**
- [ ] Move `molotov_*` and `crystal_*` onto `MolotovItem` and `CrystalItem` as `@export`s. `BalanceConfig` keeps what is global.

### 30. One way to find content

**Why.** Events are found by scanning `data/events/`, items are `static var`s loaded one by one, and enemy types are a `const preload`. Each explains its own load-order workaround.

**Gain.** Adding a file is enough for it to exist in the game and in saves.

**Do.**
- [ ] A `Catalog` that scans a folder and indexes by id, used for all three. Named constants stay only where code needs a specific one.

### 31. Group `BalanceConfig`

**Why.** About 100 flat fields whose names carry the group (`peak_*`, `aura_*`). Every system receives all of them.

**Gain.** A system takes only its own group, and a test swaps one group.

**Do.**
- [ ] After step 29, split what is left into sub-resources: `balance.mana`, `balance.vision`, `balance.pace`, `balance.calendar`.

### 32. `HeroineBody` is what lasts; a fight adds the rest

**Why.** Its 413 lines hold the mana model (kept across days, saved) together with per-combat condition (`recovery_cooldown`, `weakened_ticks`, `heroine_dash_cd`, `is_holding_close`), and it reaches back into the combat through two weak references to ask whether she is pinned and to write to the log.

**Gain.** SLG events can use her body without a combat. A save stores only what lasts. The weak references go.

**Do.**
- [ ] `HeroineBody`: mana, instability, tier and Peak. `CombatCondition`: the rest, created by the sim per encounter and told the pin state (`tick(is_pinned)`).
- [ ] Drop the type name from members (`is_collapsed()`, `damage_multiplier()`), and `spend_mana` returns whether it caused a Peak, replacing the `peak_count` comparison.

### 33. Split `GameState`

**Why.** It is the calendar, the campaign's variables, the balance holder and the save files (paths, versions, upgrades, atomic writes). Phase 5 grows all four.

**Gain.** Each part can be read and tested alone, and `SimTest` no longer builds an autoload to get a balance.

**Do.**
- [ ] `Calendar` and `SaveStore` as plain classes it owns. `SaveStore` saves anything with `to_save_dictionary` and keeps upgrade steps as a list of callables, not `call("_upgrade_save_from_v%d")`.
- [ ] `SimTest` takes a `BalanceConfig` and a `HeroineBody` directly.

### 34. Story events: a new name and separate sources

**Why.** Two things are called events. `CombatEvent` is a log entry; `GameEvent` is a story beat; they meet in `EventDirector._on_event_logged(event)`, which fires an event whose context holds an event. The director also reads the combat log itself, so a trigger outside combat (an SLG phase, entering a room) has no way in.

**Gain.** The two can be told apart on sight, and Phase 5 adds a source without touching the picker.

**Do.**
- [ ] Rename the story side: `StoryEvent`, `StoryCondition`, `StoryEffect`, `StoryDirector`, in `scripts/story/`.
- [ ] The director keeps picking, chance and limits. Small sources call `fire(trigger, context)`: `CombatStorySource` today, a calendar source in Phase 5.
- [ ] The cutaway presentation is Dialogue Manager 3's job when it is added; the director only picks.

## I. Folders

### 35. Sort the folders

**Why.** `scripts/sim/` has nineteen files flat beside three subfolders. Resource scripts are in `data/` (`BalanceConfig.gd`, `EnemyType.gd`, `GameEvent.gd`) or under `scripts/` (`Item.gd`, the conditions) with no rule. `scenes/combat/` holds one scene and over twenty scripts.

**Gain.** A file's folder says what it is. Done last because every step above moves or renames files.

**Do.**
- [ ] `scripts/sim/`: `units/`, `systems/`, `map/`, with the existing `actions/`, `events/`, `items/`.
- [ ] `data/` holds `.tres` and `.csv` only; resource scripts go under `scripts/`.
- [ ] `scenes/combat/` (the scene and its nodes), `scenes/rooms/` (rooms, `props/`, `walls/`), `scripts/view/` for classes that are not scenes.

## Waiting for their feature

Not steps: each lands with the feature that needs it.

- **Targeting.** Hotkeys aim an item with `Item.default_target`. A targeting UI replaces it (and settles open question 2 on the Molotov).
- **A camera rig.** `RoomCamera` is a 30-line clamp-and-follow. Look-ahead, shake and room transitions are what Phantom Camera is planned for.
- **Pawns as scenes.** The three pawns draw graybox figures in code. With art each becomes a `.tscn` with sprites and animations; `PawnView` stays.
- **The tutorial beat.** heroine.md wants one scripted fight she holds and loses until he uses the crystal. It is a story event over an ordinary combat (step 34); what it may script (a room, an encounter, or her brain's choice) is decided when the tutorial is built.
- **Fire escape coordination.** The `SquadBlackboard` post is written and not read until open question 7 is answered.
