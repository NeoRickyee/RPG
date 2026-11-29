# Code Structure Checklist

The steps that take the code from where it is to where Phase 4 can be built on it, in the order to do them. Each step says why it is needed, what it buys and what to change. Game rules are not decided here: where a step implements a rule, the rule is in `docs/design/` and its to-do is in [DESIGN_CHECKLIST.md](DESIGN_CHECKLIST.md); this file says how and when it lands in the code.

When a step lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the step. Every step deletes the code it replaces in the same change and ports or deletes that code's tests.

What works and stays: the sim is headless and takes its dependencies through `_init`, views only read it, every unit decides an `Action`, everything that happens is in one `CombatLog`, and the room is shown as it is painted. Also kept as they are: the exact vision polygons and the mask shader, `AStar2D` for paths, JSON saves, the mana math and the energy accumulator.

## The order in short

| Stage | Steps | Why here |
|---|---|---|
| D. What the player is shown | 17–20 | Small, and every later step builds on what the screen shows |
| E. Units, brains and actions | 21–25 | The rules live in systems now; needed for new enemy kinds, the chase preview, the fight forecast and her new rules |
| F. Light | 26–27 | Before the first new light item |
| G. Scene, input and views | 28–33 | Before a second room, the HUD and hold-to-move |
| H. Data and campaign | 34–39 | Independent of each other; before Phase 4 items and Phase 5 |
| I. Folders | 40 | Last, when files have stopped moving |

Stage D first, then E, which is the core. G and H can be taken in any order.

## D. What the player is shown

stealth.md promises that what the screen shows comes from what he sees, and that there is no free radar. These four steps close the places where the code breaks that promise or shows a danger that is not there.

### 17. Fades open only in front of what he sees

**Why.** `RoomView.get_known_cells` always counts her tile, so a tall prop or a wall lobe opens in front of her while she hides in the fog and shows where she is. The cutaway also opens over her next steps (`RoomOverlay.get_intent_waypoints` returns `heroine_intent_cells` whether or not she is shown), and over fog pings (step 18).

**Gain.** A fade is never information: it opens only where he would see someone anyway.

**Do.**
- [ ] `get_known_cells` is his tile plus every unit `PlayerSight.sees`, her included, by all their tiles (`get_cells`), not only `cell`.
- [ ] `get_intent_waypoints` returns her steps only while she is shown, as `_draw_intent_paths` already does.
- [ ] Tests (`tests/test_room_view.gd`): a prop in front of her opens while he sees her and stays shut while she is in the fog; her intent path opens no lobe while she is hidden.

### 18. No `~` in the fog; the scent ring shows who it pulls

**Why.** stealth.md says the `~` shows only over enemies he can see. `PlayerSight` instead keeps a fog ping for every `ScentPicked`, `RoomOverlay` draws it in the fog, and `is_detected` counts it, so a hidden enemy that smells her is marked, fades the props in front of it and can be Dash-Struck. The ring itself says nothing about the enemies it reaches.

**Gain.** The rule holds, and the ring becomes a tool: the player sees which visible enemies her scent is pulling and where they are going.

**Do.**
- [ ] Delete `FogPing`, `pings`, `SCENT_PING_TTL_TICKS`, `has_ping_at`, `PlayerSight.tick` and the `ScentPicked` listener, the ping drawing in `RoomOverlay` and the ping cells in `get_known_cells`. `is_detected` becomes `sees`; delete it and call `sees` if nothing else is left in it. Delete or port the ping tests.
- [ ] The `~` icon over a drifter is drawn on the pawn, only while he sees it, as `?` and `!` are.
- [ ] The scent ring's look while she is shown (the design is agreed first and written into stealth.md, Mana scent; the choices are in **To decide**).

**To decide.**
- [ ] A thread from each seen drifter to the tile it drifts to (`investigate_target_cell`, the tile she pulsed from), so the player learns that drifters go where she was, not where she is.
- [ ] A mark on that scent origin while she is shown. It is her own old tile, so it gives nothing away.
- [ ] The pulse countdown: the ring pulses every 3 ticks, and three pips on it (or the ring's brightness) show the ticks to the next pulse, so the player can step her out of reach in time.
- [ ] A flare on the ring at the pulse that catches a seen enemy, drawn toward it.
- [ ] Whether a pulse that catches only hidden enemies shows anything. Suggested: nothing. Even a flare with no direction is radar: it tells the player that someone is near.
- [ ] Whether the `~` pickup of a seen enemy stops hold-to-move (step 30).

### 19. Only an enemy that looks shows a cone

**Why.** A fighter skips its end-of-tick look (`evaluate_vision`), so it spots no one new, but its cone is drawn and her follow step avoids it. The player is shown a danger that is not there, and he cannot tell that a fighter is blind to him. An enemy holding her already watches nothing; an enemy holding him looks all around.

**Gain.** A cone means "this enemy will see you", always.

**Do.**
- [ ] `Enemy.is_watching` is false while it fights her (`FightSystem`) as well as while it holds her. An enemy holding him, and later the Inspector, still looks.
- [ ] Its cone is not drawn and is not in `get_enemy_vision_cells`. The pawn shows that it is busy with her instead (a mark drawn on the pawn while he sees it).
- [ ] Write the rule into stealth.md, Vision: an enemy that fights her or holds her looks for no one; an enemy holding him or the Inspector does.
- [ ] Tests: a fighter's cone is not drawn; he walks in front of a fighter unseen; the holder of him still sees all around.

### 20. Every turn is logged

**Why.** `TurnAction` logs `Turned`, but most turns set `facing` elsewhere: `face_target` (a fight, a grab, a revive, her strike), `EscapeDashAction` and the facing a Dash lands with. Nothing reads them today, but hold-to-move (step 30), the readout (step 31) and replays will, and a turn that is not in the log is a bug waiting for them.

**Gain.** The log holds every change of facing, from one place, so a new way to turn cannot forget it.

**Do.**
- [ ] `Unit.facing` gets a setter that logs `Turned` while the unit is in a combat, like `Enemy.state`. `bind_log` moves from `Enemy` up to `Unit`, and `add_enemy` and the sim's setup bind all three of them.
- [ ] `TurnAction` stops logging by hand. A step logs its turn too, so `Turned` is any change of facing, and a reader that only wants turns in place checks the `UnitMoved` before it.
- [ ] Tests: a grab, a strike and an escape dash each log a `Turned`; setting the same facing logs nothing.

## E. Units, brains and actions

### 21. Deciding changes nothing

**Why.** `PatrolEnemy.decide_goal` advances the waypoint and drops the scent trail while deciding (there is a second function named `_goal_without_side_effects` so the preview can ask safely), and `CompanionController.decide` increments `heroine.steps_this_tick`. stealth.md now asks for a preview of where a chaser will be after its next tick, and heroine.md has her act on the same answer: she Dash-Strikes a chaser that will reach him on its next move. Both mean running an enemy's decision ahead of time.

**Gain.** A preview, a test or a debugger can call `decide` freely. The drawn preview and her protective Dash read one answer, so what the player is shown is what she reacts to.

**Do.**
- [ ] Move those changes into the action's `apply` or the arrival hook (`step_to`). Delete `_goal_without_side_effects`.
- [ ] `WorldView.cells_reached_next_tick(enemy)`: `energy.actions_after_grant` steps of its real decision. Drawn for chasers he can see (step 31) and read by her brain (step 24), where the forecast also uses it for the tick each enemy arrives. A chaser's move depends on where he and she step first, so the drawn preview assumes they stand still, and her brain asks it once for each step she considers.
- [ ] Her cone check (heroine.md) reads it: she never steps onto a tile that a cone she sees will cover after its enemy's next move, given that step of hers.

### 22. Enemies move by distance maps and one resolver

**Why.** Each enemy decides and steps before the next one decides, so the order of the enemy list leaks into outcomes. In a corridor the rear enemy of a line loses its step when it comes first in the list; a group running out of fire through one door burns an extra tick by list order (open question 3); two patrols meeting head-on in a corridor one tile wide block each other for good. Goals are also sets of tiles: a chaser wants any of the 4 tiles next to its target, an enemy in fire any tile that does not burn.

**Gain.** No outcome depends on list order. Chasers surround her instead of queueing. The fire escape is one more goal. The chase preview (step 21) runs the same code as the real move, so what is shown is what happens.

**Do.**
- [ ] `DistanceMap`: one breadth-first search from a set of goal tiles, shared by every enemy with the same goal and the same blockers. Moving enemies are passable and standing ones (fighting, pinning, waiting) are walls; he is passable to a chaser of her (knock-aside) and the goal of a chaser of him.
- [ ] The enemy pass runs in rounds: round 1 is every enemy's first action, round 2 the second action of those that have one. In a round each enemy ranks its choices from the positions at the start of the round: every neighbouring tile that lowers its distance, best first, and among equals one after which its target is in its cone (stealth.md). The looks between steps (stealth.md, Tracking) run between rounds.
- [ ] Enemies take their turn in a round closest to their goal first, then by id. Each takes its best choice that is empty at that moment; nobody swaps places. Whoever is left gets one more sweep, then waits, and its action is spent.
- [ ] Head-on: a blocked enemy rebuilds its map with the blocker as a wall and takes another route if there is one; a patrol blocked for `patrol_blocked_ticks` turns back to its previous waypoint.
- [ ] The fire escape is the goal set "every tile that does not burn". Write the answer to open question 3 into its doc, and delete the `SquadBlackboard` post if nothing else reads it.
- [ ] `cells_reached_next_tick` (step 21) runs the same resolver. Delete `PatrolEnemy.next_step_toward` and the per-enemy path calls the maps replace.

### 23. Every AI unit has a brain; a kind of enemy is data

**Why.** `Heroine` has a `brain`. `PatrolEnemy` is instead a 220-line subclass mixing behaviour (`decide`), senses (`evaluate_vision`, `receive_mana_scent_pulse`) and its route, and `EnemyType.behaviour` is a `Script` that must accept `(id, cell, facing, waypoints, type)`. The Brute, the Inspector and the bosses each differ from a patrol in one of those three parts, not in all of them.

**Gain.** New kinds mix parts instead of copying the subclass. A brain object is also the slot a LimboAI tree fits into (planned for the Inspector and bosses; check first that its trees can be stepped from a `RefCounted` sim).

**Do.**
- [ ] `Brain` with `decide(unit, world) -> Action` and `pace(unit, world) -> int` (the energy per action; this is where her run at 80 lives).
- [ ] `PatrolEnemy` becomes `PatrolBrain` plus a `Senses` object (sight, scent, hearing); `Enemy` keeps HP, state and memory. She has senses of the same shape: her cone, and hearing for chase steps.
- [ ] `EnemyType` names the brain and the senses. `create` no longer depends on a constructor signature.
- [ ] Two things combat.md leaves to the kind of enemy are data on `EnemyType`, read by the brain: whether a fight holds it in place (every kind but bosses), and whether it paths to her back tile or takes the shortest route (special kinds only). The fight forecast (step 24) reads the same two.

### 24. `CompanionController` is her brain only

**Why.** Half of it is rule checks that actions reach through two hops (`sim.companion.can_hold_close(sim.world)`): `can_toggle_stance`, `can_hold_close`, `joins_protagonist_step`, `can_dash_now`, `can_dash_to`, `pay_for_dash`. The last one spends mana through `WorldView`, which is documented as changing nothing. heroine.md meanwhile gives the brain itself more to decide: no step into a cone she sees, a protective Dash-Strike, what a chaser behind her changes in each stance, and when to Dash out of a fight, which she judges by rolling the fight forward. All three Dashes choose where to land and which way to face, and only the escape dash has that scoring today (`plan_escape_dash`).

**Gain.** A rule is in the action it belongs to, and `WorldView` is read-only in fact. The brain is only decisions, and "is this a better place to stand" is written once.

**Do.**
- [ ] `HoldCloseAction.can_apply` holds the cover rule, `ToggleStanceAction` the sight rule, `MoveAction` the swap-and-follow rule and "a fight holds her", and a `DashAction` holds range, cost and cooldown.
- [ ] The controller keeps `decide`, the follow step and the Dash plans.
- [ ] Her record of enemies is her `Unit.awareness`, as theirs is of her: an entry for every enemy she has seen or heard, saying how she knows. A heard enemy has a tile and no known type, and becomes a seen one when it enters her cone. Her brain, the fight forecast and her own Dashes read only this record, never the enemy list.
- [ ] Chase steps are a noise only she hears (stealth.md, `chase_step_noise_radius_tiles`): `NoiseSystem.emit` takes who hears it, and a chase step reaches her record and no enemy.
- [ ] `StandScore`: one scoring of a tile and a facing. It counts the enemies that can reach her there, whether any of them can step onto her back tile, and whether the enemy she fights is on her front tile (`Unit.side_of`). The escape dash, the Dash out of a fight (only to a tile that scores better than where she stands) and the protective landing all pick by it. The weights are in `BalanceConfig`.
- [ ] `FightForecast`: rolls a fight forward tick by tick from a tile and a facing, with `FightSystem.strike_damage` and `hit_cost`, over the enemies in her awareness record that are after her or inside the fight's noise radius, each joining on the tick it can arrive. It ends in one of three results: every enemy down (with the mana she has left), mana below a reserve in `BalanceConfig`, or an enemy on her back tile. `StandScore` reads it, so the Dash out of a fight is "staying ends badly and a tile in reach ends better". It is run again each tick with what she knows then.
- [ ] An enemy she has only heard enters the forecast with the default enemy numbers times `unknown_enemy_caution_multiplier`, at the fastest chase speed.
- [ ] The forecast never refuses an order: she obeys `[F]` whatever it says. It feeds her own choices and the look of the mark (step 31).
- [ ] What a known chaser behind her changes, by stance: in `PASSIVE_FOLLOW` nothing (she keeps following, and the `[F]` mark on the chaser is the player's answer); in `HOLD_COVER` she holds her tile and turns to it; in `AUTONOMOUS_PURGE` her brain decides. Her ambush from cover is a step and an attack on one tick (step 7).
- [ ] Her turn stops when a spend Peaks her: whatever else she planned for the tick is dropped and costs nothing (mana.md, "Spending to zero"). The loop that runs her actions checks what `spend_mana` returns (step 37).
- [ ] The follow step refuses a tile that a cone she sees will cover after its enemy's next move (step 21), for every step. This replaces the `step_index` brake in `plan_follow_step`.
- [ ] The protective Dash-Strike is the first thing `decide` checks, in every stance: a chaser whose next tick reaches him (step 21) and that she could Dash-Strike (step 25).

### 25. Orders, actions, and one validity rule

**Why.** `DashStrikeAction`, `ToggleStanceAction` and `HoldCloseAction` run with the protagonist as `actor` and act on the heroine. `can_apply` is checked for the player only; a brain's action is applied unchecked. heroine.md now splits the Dash from the attack: she can do one of each on a tick, in either order, and the Dash-Strike is the first order. It has four users of "could she Dash-Strike this enemy": the player's `[F]`, the mark on every enemy she could strike, her protective Dash and later `AUTONOMOUS_PURGE`. The answer is no longer "unaware, lit, in range" but "detected, and within reach of a Dash". Today `DashStrikeAction` is one action that picks the first valid target itself and refuses an aware one.

**Gain.** The player's `[F]` and her own AI use the same Dash and the same attack, and hit-and-run (attack, then Dash) is those two actions in the other order. An action that is not possible is refused the same way for everyone.

**Do.**
- [ ] `Order`: what the player does that takes no tick (her stance, hold, a dash target, freeing her from a trap he stands next to). Free, logged, applied through `perform`. Freeing her from a trap releases that hold (`PinSystem.release`), valid while he is next to her.
- [ ] `DashAction(to_cell, facing)` and `AttackAction(target)` are two `Action`s her unit performs, from an order or from her brain. She lands facing any way she likes, on any tile a straight run allows, lit or not. `heroine_dash_range_tiles` to 4. Delete `DashStrikeAction`.
- [ ] Her turn may hold one move (a step or a Dash) and one attack, and `AttackAction` turns her to its target (`Unit.face_target`). The `[F]` order is Dash, then attack. Attack first is allowed only before a Dash, and only her brain plans it.
- [ ] Every unit's turn is one move, then at most one attack after it (stealth.md, Move, then attack): the loop that runs a brain's actions allows exactly that. Today an attack is not an action: a grab is contact at the end of the tick and a strike is the fight exchange right after it, which already gives move-then-attack inside a fight. `AttackAction` brings it to her strike on an enemy that is not fighting her (an ambush).
- [ ] `can_dash_strike(enemy, for_player)` is one function, asked by all four users: the enemy is detected and a Dash can land next to it. Detected is `PlayerSight.sees(enemy)` (he sees it or it stands in light; chase ripples are added when they are built); for a Dash she chooses herself, her own cone counts too. Awareness is not part of it: it only decides the damage (`FightSystem.strike_damage`).
- [ ] A mana cost never refuses an action while `mana_current` is above 0 (mana.md, "Spending to zero"). `would_peak(cost)` is a question on her body, which the `[F]` mark reads for its warning.
- [ ] `can_apply` is checked for every actor in one place; a refused AI action is a wait.
- [ ] She strikes at most once a tick (`FightSystem.strike`), whether the strike comes from the fight exchange, an ambush or a Dash-Strike. Today a Dash-Strike that starts a fight is followed by that tick's exchange.

## F. Light

### 26. Light is its own system

**Why.** `SimGridMap` holds the wall cameras, their lit cells and a copy of `vision_tile_min_coverage`. `WorldView.is_cell_lit` adds fire. `VisionMask` separately collects his cone, his halo, cameras and fire. Three places know the list of things that give light, and items.md and bosses.md add three more: placed Wall Cameras, the Spinning Camera's ten-tick cone and arena floodlights.

**Gain.** A new light is a `LightSource`. The map goes back to tiles and paths: the copied number and the sight cache kept on the map for the cameras' sake both go.

**Do.**
- [ ] `LightSystem` holding `LightSource`s (a shape, an optional lifetime, an owner), answering `is_lit(cell)` and `get_shapes()`.
- [ ] A fire registers a source one tile wider than its burning cells (items.md), so light is no longer "the cells that burn"; cameras are sources; a thrown light is a source that expires.
- [ ] `VisionMask` draws `get_shapes()` plus `PlayerSight`.
- [ ] `Sight` takes the coverage threshold as an argument, and owns its shape cache per map.

### 27. Wall cameras are placed like everything else

**Why.** Enemies, traps and starts are marker nodes; cameras are an `Array[Vector2i]` typed into the Inspector (`RoomView.wall_camera_cells`), and the two authoring docs disagree about which node it is on.

**Gain.** A camera is seen and dragged in the editor, with its facing and cone.

**Do.**
- [ ] `WallCameraMarker` (facing, radius, cone), read in `RoomLoader`. Fix both authoring docs.

## G. Scene, input and views

### 28. A combat scene that loads a room

**Why.** `StealthSandbox.tscn` is the room, the encounter, the camera and the HUD in one file, and `StealthSandboxController` finds autoloads by name and binds the sim to `TickManager`, `EventDirector`, the room, the camera and the HUD one by one. Chapters need many rooms.

**Gain.** A second room is a new scene file and nothing else. The sandbox is the combat scene opened with a test room.

**Do.**
- [ ] Each room is its own scene under `scenes/rooms/` (tiles, props, encounters, camera markers).
- [ ] `CombatScene` takes a room and an encounter, creates the sim, and owns everything that follows one combat.
- [ ] `TickManager` becomes a child of it instead of an autoload: it holds no state, matters only during a combat, and tests already create their own. `bind_sim` and `reset_tick_manager` go.

### 29. Input in one place

**Why.** Input is an `if` chain in the sandbox controller, and `CombatSim` has seven `command_*` wrappers, six of which are `perform(XAction.new())`. The seventh, `command_move`, hides a rule (a direction key while he is held passes a tick) that is input policy.

**Gain.** One table says which key does what. The sim's public surface is `perform`.

**Do.**
- [ ] `CombatInput` node: a table from input action to `Action` or `Order`, the held-passes-a-tick rule, "moving stops auto-play", and `Alt` + a direction as `TurnAction` (read as a modifier in `StealthSandboxController._handle_action_input` today).
- [ ] The crystal menu (ui.md) feeds the same table: each entry is an `Order` (the call) or an `Action` (hand-off, throw), and the replay entry opens outside combat only.
- [ ] Delete the `command_*` wrappers; tests call `sim.perform(...)`.
- [ ] The scene keeps the debug toggles.

### 30. Hold to move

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
- [ ] The stop list is one function that reads the tick's events and names the kinds that stop him (the log is complete, and `PlayerSight.sees` says what he can see).
- [ ] `move_repeat_delay_sec` and `move_repeat_interval_sec` in `BalanceConfig`, next to the auto-play intervals.
- [ ] Tests (`tests/test_move_repeater.gd`): a tap gives no repeat; a hold repeats after the delay, then at the interval; a long frame gives one step, not a burst; the last key wins and release falls back; `cancel` needs a fresh press. One test at the input level that a visible enemy raising `?` stops the walk and an unseen one does not.
- [ ] Write the rule into the Time section of stealth.md.

**To decide.**
- [ ] The pace. A pawn slides for 0.12 s, so the interval cannot be shorter. Suggested: delay 0.25 s, interval 0.18 s (about 5.5 tiles per second).
- [ ] A blocked step. Keep trying while the key is down, so he walks on when a patrol clears the door, or stop and ask for a fresh press. Suggested: keep trying; a refused step costs no time.
- [ ] Whether the stop list is right, and whether a scent pickup (`~` on a visible enemy) belongs on it.
- [ ] Whether held `Space` should use the same repeater instead of its own timer in `TickManager`.
- [ ] Whether `Alt` + a held direction repeats (suggested: no; a turn is a single decision).

### 31. One snapshot of what the player knows

**Why.** `RoomOverlay.refresh` works out which enemies are visible, their cones, intent paths, her next steps and the dash target. `HeroinePawn` then reads `overlay.heroine_intent_cells`, the wall cutaway reads `overlay.get_intent_waypoints()`, and `RoomView.get_known_cells` works out the visible enemies again. The new rules add more of the same: striped cone tiles and side shields for low cover, a target pip beside `?` and `!`, an `[F]` mark on every enemy she could strike (not one target) in one of three looks, and the circle of an enemy holding him.

**Gain.** Views stop depending on each other, the snapshot is testable without a scene, and the Phase 3 HUD reads the same data as the room.

**Do.**
- [ ] `TacticalReadout`, built once per refresh from `PlayerSight`: visible enemies with their cones (or circles) and who each is after, watched tiles, the tiles in each cone that low cover hides (striped), his covered sides (shields), intent paths, the chase preview and chase ripples, her next steps, the enemies she could Dash-Strike with the look of each mark (a normal hit, surprise damage, or a Dash that would Peak her), known cells, and for the portrait whether she is in his sight and the grab tier and enemy kind of each hold on her.
- [ ] The overlay, pawns, cutaway and HUD take it as their only input.

### 32. `RoomView` in three parts, refreshed on change

**Why.** `RoomView` (347 lines) builds the room from painted nodes, owns the pawns, plays events and computes the cutaway. It is refreshed by hand after every key, and `SandboxHud`, `RoomOverlay`, `FloorMarks` and `WallCameraView` redraw every frame whether or not anything changed.

**Gain.** Each part is readable alone, and a view that did not change does no work.

**Do.**
- [ ] `RoomBuilder` (the one-time build), `Cutaway` (lobes and prop fades), and `RoomView` as the node that holds them and reacts to ticks. `_play_event` becomes a table from event class to method.
- [ ] The view refreshes on `tick_completed` and on `CombatSim.changed` (a free order). Delete the manual `room.refresh()`.
- [ ] Ripples and pulses run from the shader's `TIME` or an `AnimationPlayer`, not `_process`.

### 33. Pixel helpers and the screen layout

**Why.** `const TILE: float = Grid.TILE_PX` is redeclared in five files and `_cell_center` and `_cell_rect` are written out in three. The size of the tactical view is written twice (`RoomCamera.VIEW_SIZE_PX`, `SandboxHud.DOCK_RECT`).

**Gain.** One place for cell-to-pixel maths, and a layout that follows the window.

**Do.**
- [ ] `Grid.cell_center_px(cell)` and `Grid.cell_rect_px(cell)`.
- [ ] With the Phase 3 HUD: the room in a `SubViewportContainer` beside a `Control` dock with a `Theme`, so neither constant exists.

## H. Data and campaign

### 34. An item's numbers live in its file

**Why.** A new item today is a script, a `.tres`, a line in `Items.ALL` and a group of fields in `BalanceConfig`. items.md specifies five more.

**Gain.** A new item is a script and a file, as `Item.gd` already claims.

**Do.**
- [ ] Move `molotov_*` and `crystal_*` onto `MolotovItem` and `CrystalItem` as `@export`s, `crystal_unpin_damage` and `contaminated_crystal_unpin_damage` among them. `BalanceConfig` keeps what is global.
- [ ] The crystal transfer is one function of a charge, whether it is contaminated, and her: refill, end the collapse, release every hold with the burst (`PinSystem.free_with_crystal`), then the contamination. `CrystalItem` calls it with his charge. The Inspector's shard (campaign.md) calls the same function, so it must not read his inventory or assume he is the giver.

### 35. One way to find content

**Why.** Events are found by scanning `data/events/`, items are `static var`s loaded one by one, and enemy types are a `const preload`. Each explains its own load-order workaround.

**Gain.** Adding a file is enough for it to exist in the game and in saves.

**Do.**
- [ ] A `Catalog` that scans a folder and indexes by id, used for all three. Named constants stay only where code needs a specific one.

### 36. Group `BalanceConfig`

**Why.** About 100 flat fields whose names carry the group (`peak_*`, `aura_*`). Every system receives all of them.

**Gain.** A system takes only its own group, and a test swaps one group.

**Do.**
- [ ] After step 34, split what is left into sub-resources: `balance.mana`, `balance.vision`, `balance.noise`, `balance.pace`, `balance.calendar`.

### 37. `HeroineBody` is what lasts; a fight adds the rest

**Why.** Its 413 lines hold the mana model (kept across days, saved) together with per-combat condition (`recovery_cooldown`, `weakened_ticks`, `heroine_dash_cd`, `is_holding_close`), and it reaches back into the combat through two weak references to ask whether she is pinned and to write to the log.

**Gain.** SLG events can use her body without a combat. A save stores only what lasts. The weak references go.

**Do.**
- [ ] `HeroineBody`: mana, instability, tier and Peak. `CombatCondition`: the rest, created by the sim per encounter and told the pin state each tick: whether she is held, and whether a grab tier 0 holds her down.
- [ ] The end of the collapse and standing up are two moments (mana.md, combat.md): the reset happens when the collapse ends, she stands up once no grab tier 0 holds her, and the weakened ticks start then. Each is logged.
- [ ] `try_absorb_crystal` splits along the same line: the body takes the charge, the condition ends the collapse without the Peak reset and clears the weakened ticks, and `PinSystem` releases her.
- [ ] Drop the type name from members (`is_collapsed()`, `damage_multiplier()`), and `spend_mana` returns whether it caused a Peak, replacing the `peak_count` comparison.

### 38. Split `GameState`

**Why.** It is the calendar, the campaign's variables, the balance holder and the save files (paths, versions, upgrades, atomic writes). Phase 5 grows all four.

**Gain.** Each part can be read and tested alone, and `SimTest` no longer builds an autoload to get a balance.

**Do.**
- [ ] `Calendar` and `SaveStore` as plain classes it owns. `SaveStore` saves anything with `to_save_dictionary` and keeps upgrade steps as a list of callables, not `call("_upgrade_save_from_v%d")`.
- [ ] `SimTest` takes a `BalanceConfig` and a `HeroineBody` directly.

### 39. Story events: a new name and separate sources

**Why.** Two things are called events. `CombatEvent` is a log entry; `GameEvent` is a story beat; they meet in `EventDirector._on_event_logged(event)`, which fires an event whose context holds an event. The director also reads the combat log itself, so a trigger outside combat (an SLG phase, entering a room) has no way in.

**Gain.** The two can be told apart on sight, and Phase 5 adds a source without touching the picker.

**Do.**
- [ ] Rename the story side: `StoryEvent`, `StoryCondition`, `StoryEffect`, `StoryDirector`, in `scripts/story/`.
- [ ] The director keeps picking, chance and limits. Small sources call `fire(trigger, context)`: `CombatStorySource` today, a calendar source in Phase 5, and a location source for scenes only he can witness (events.md).
- [ ] Full-screen art in combat (events.md): a `StoryCondition` that she is in his sight (`PlayerSight.sees(heroine)`), and `StoryEffect`s that resolve a hold to the state its art ends in and move the evening clock on without playing the map. Both go through the sim's own functions (`PinSystem`, the calendar), not around them.
- [ ] An event whose only failed condition is her being in his sight is recorded instead of played. The records are saved with the campaign (`SaveStore`, step 38) and become the crystal replay at the next recharge.
- [ ] The cutaway presentation is Dialogue Manager 3's job when it is added; the director only picks.

## I. Folders

### 40. Sort the folders

**Why.** `scripts/sim/` has nineteen files flat beside three subfolders. Resource scripts are in `data/` (`BalanceConfig.gd`, `EnemyType.gd`, `GameEvent.gd`) or under `scripts/` (`Item.gd`, the conditions) with no rule. `scenes/combat/` holds one scene and over twenty scripts.

**Gain.** A file's folder says what it is. Done last because every step above moves or renames files.

**Do.**
- [ ] `scripts/sim/`: `units/`, `systems/`, `map/`, with the existing `actions/`, `events/`, `items/`.
- [ ] `data/` holds `.tres` and `.csv` only; resource scripts go under `scripts/`.
- [ ] `scenes/combat/` (the scene and its nodes), `scenes/rooms/` (rooms, `props/`, `walls/`), `scripts/view/` for classes that are not scenes.

## Waiting for their feature

Not steps: each lands with the feature that needs it.

- **Targeting.** Hotkeys aim an item with `Item.default_target`. items.md now has him aim the Molotov at any tile in range that is not a wall, a pillar or a full-height prop, with a preview of the 3x3 footprint. That is an aim mode in `CombatInput` (after step 29) that asks the item `can_target(sim, cell)` and `get_area(sim, cell)`, and a footprint in the readout (step 31); `default_target` goes. The readout also says what the fire would do to her tile (shielded or injured), which is a question the item answers without throwing.
- **Several pinners at once.** Deferred with the enemy types that do it. `PinSystem`'s list of holds and `can_join` are what they need; the per-tick rate is open question 4.
- **Shouting enemies.** Open question 8. If it lands as suggested, a shout is `_broadcast_alert` over a noise radius to enemies of the caller's kind, and needs no follower state.
- **Sprint.** Two tiles in one tick (60 energy). Suggested: one key press moves him two tiles, so every key press stays one tick and he still needs no accumulator.
- **A camera rig.** `RoomCamera` is a 30-line clamp-and-follow. Look-ahead, shake and room transitions are what Phantom Camera is planned for.
- **Pawns as scenes.** The three pawns draw graybox figures in code. With art each becomes a `.tscn` with sprites and animations; `PawnView` stays.
- **The tutorial beat.** heroine.md wants one scripted fight she holds and loses until he uses the crystal. It is a story event over an ordinary combat (step 39); what it may script (a room, an encounter, or her brain's choice) is decided when the tutorial is built.
- **Fire escape coordination.** The `SquadBlackboard` post is written and not read until open question 3 is answered.
