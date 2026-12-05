# Architecture

Godot 4.x Standard (GDScript, static typing). The game rules live in `docs/design/`; this file covers how the code is organised.

## Engine stack

| Area | Target | Graybox today |
|---|---|---|
| Pathfinding | `AStar2D`, 4 directions | `AStar2D` for her paths; breadth-first distance maps for enemies (`DistanceMap`) |
| Map | `TileMapLayer` painted in the editor, `RoomProp` scenes for furniture | Same (see [room-authoring.md](room-authoring.md)) |
| Vision and fog | Exact visibility shapes from the sim, lit through a mask shader | Same: `Sight.shape`, `VisionMask`, `scene_lit.gdshader` |
| AI | `LimboAI` behaviour trees and state machines | An enemy's decisions are a LimboAI behavior tree (`ai/trees/`), edited in the LimboAI editor; its tasks (`ai/tasks/`) call the rules in code. Senses and her brain are hand-written (`PatrolSenses`, `HeroineSenses`, `CompanionController`) |
| UI | `CanvasLayer` + global `Theme` | Not built (Phase 3) |
| Tests | Headless suites | GUT 9.7 (`addons/gut`): one file per class in `tests/` (`test_pins.gd`, `test_sight.gd`, ...), one behaviour per test, run from the command line or the GUT panel. Tests that need a combat extend `tests/SimTest.gd` |

## Autoloads

- **`GameState`** (`GameStateBus`): campaign state only: the SLG calendar (`DailyPhase`), named story flags, the once-only events that have played, the protagonist's loadout and the rolling saves (JSON with a `version` field, written to a temp file and renamed; an older version is upgraded step by step on load). It keeps the heroine's `HeroineBody` across days in `GameState.heroine` and saves it, but never runs combat rules.
- **`ContentGate`** (`ContentGateBus`): presentation ceilings per build. See [content-gating.md](content-gating.md).
- **`EventDirector`** (`EventDirectorBus`): picks and plays `GameEvent` resources (`data/events/*.tres`) when something is logged in combat. An event's conditions and effects are lists of small resources (`EventCondition`, `EventEffect`, in `scripts/events/`). See [events.md](../design/events.md).

## Combat simulation

Combat rules run headless in `scripts/sim/` (`RefCounted`, no scene tree). Views read the sim and draw; they never decide outcomes.

| Class | Owns |
|---|---|
| `CombatSim` | The units (`units`, him and her first, then the enemies; `enemies` is the same enemies typed), the tick order (documented at the top of the file) and the order of a tick: it applies each `Action`, moves units through one path (`move_unit`), applies damage through one path (`damage_enemy`), shoves him aside, and calls each system's `tick()` in order. The rules live in the systems below. It also keeps the `[F]` target the player aimed (`get_dash_target`, `cycle_dash_target`, `dash_targets` nearest first). |
| `Action` (`scripts/sim/actions/`) | One thing a unit does: `MoveAction`, `StepAction`, `TurnAction`, `WaitAction`, `DashAction`, `AttackAction`, `UseItemAction` and so on. Each says whether it is possible (`can_apply`), what it costs him, and what it does (`apply`), and holds the rule behind that: `MoveAction` when she joins his step, `DashAction` the Dash's range, cost and cooldown, `AttackAction` her one strike on an enemy next to her. `can_apply` is asked for every actor in one place (`CombatSim.checked`): a refused action of a brain is a wait. A `free` action (a turn, an attack) costs no energy and the unit decides again after it; a unit's turn is one move, then at most one attack. Something new a unit can do is a new script here. |
| `Order` (`scripts/sim/orders/`) | What the player does that takes no tick: `StanceOrder` (with the sight rule of `[Q]`), `HoldCloseOrder` (the cover rule), `AimDashOrder` (`[Tab]`, the next `[F]` target), `DashStrikeOrder` (`[F]`: her Dash and attack at once, which use up her next turn, `Heroine.turn_spent`) and `FreeFromTrapOrder` (from next to her). An `Order` is an `Action` that `perform` applies without advancing the tick; it emits `changed` for the view. |
| `CombatLog`, `CombatEvent` (`scripts/sim/events/`) | Everything that happened, in order, as typed events (`CombatEvents.UnitMoved`, `PinStarted`, `Hit`, `Peak` and so on). The sim adds an event wherever it changes state, including an enemy's `State` and every unit's facing (their setters report into the log the sim binds, `Unit.bind_log`; `Unit.place` sets a unit down without a turn), her stance and `[Hold Close]`. `Turned` is any change of facing, a step's own turn included. Listen to `log.logged` to react at once, take a tick's events from `tick_completed` (or a free order's from `changed`), or read `log.history`; `print(sim.log)` is the story of the fight. |
| `WorldView` | What a brain reads to decide: the map, the units, and shared questions such as `blockers_for(unit)` (the one occupancy rule, over every unit that `blocks_its_tile`), `is_in_fire(unit)` (any of its tiles burns), `footprint_of(unit)` (the tiles that count as a target: an enemy holding someone covers them too; her rescue and her strike aim next to it, and anything a view draws toward a target must read it), `is_engaged(enemy)`, burning cells, enemy vision cells and whether she is fighting. It changes nothing. |
| `HeroineBody` | Her mana, instability, outfit tier, Peak, collapse, weakened ticks, dash cooldown and the aura. `spend_mana` says whether it Peaked her, and `mana_after_spend` is the spend formula without the spend, for the fight forecast. Enums: `OutfitIntegrityTier`, `GrabState`, `StatusEffect`. Reads pin state from the `PinSystem` of the combat it is bound to (`bind_combat`) and reports a Peak, standing up and the Game Over into that combat's log. Its numbers are read from `BalanceConfig` each time, never copied. It has no signals: views read it after a tick. |
| `PinSystem` | Who holds whom, and the pin rules: a list of `Hold`s (an enemy's grab, a room trap of a `TrapType`, or a scripted hold), several of which can be on one unit. Questions take a unit (`is_held`, `holds_on`, `held_by`, `holders_of`, `can_join`, `instability_per_tick`). It starts holds, runs their clock each tick (instability, a trap's duration, the self-unpin), and ends them by one path (`release`, with a `Resolution`): the Peak discharge, the crystal (clean or contaminated, each with its own burst), fire, a self-unpin, a trap running out, her strike on his holder. Once nothing holds her she reacts once (`CombatSim.on_heroine_freed`). |
| `FightSystem` | Who is fighting her and the fight rules: starting and ending a fight, her rescue strike on the enemy holding him, one exchange of blows a tick, and her one attack (`strike`, at most once a tick, whether from the exchange, an ambush or a Dash-Strike). `strike_damage` and `hit_cost` give the numbers without side effects, for the forecast. |
| `FireSystem` | What is burning and for how long, and what fire does: `ignite`, and each tick holders in it let go, enemies in it take damage, she pays for standing in it. |
| `TrapSystem` | The room traps (`RoomTrap`: id, tile, `TrapType`, armed) and springing one when she steps on it. |
| `NoiseSystem` | Noise (stealth.md): `emit(cell, radius, ticks, source, hearers)` is the one way to make one (his and her steps, a chasing enemy's step, an enemy's hit, the Molotov, a trap springing, her Peak bloom), and each tick the noises still going reach their hearers in their radius (`Senses.hear`): every enemy, which investigate the newest, unless the noise names its hearers. A chase step names her only. |
| `PlayerSight` | Fog of war (`sim.player_sight`): his cone and halo shapes, the tiles he sees (cached until he moves or turns), `sees_cell`, and `sees(unit)`, the one question for a unit, true when any of its tiles is seen or lit; a hold does not show through the fog. Nothing out of sight is marked. |
| `DetectionSystem` | Her scent, every tick (`Enemy.smell`), the enemies' look at the end of each tick and the alerts it spreads, an enemy holding him watching all round, and contact (`check_contact`: fight or hold by the tile an enemy stands on). |
| `EnemyMoves`, `DistanceMap`, `WalkAction` | The enemies' part of a tick (`sim.enemy_moves`), in rounds: every enemy looks, decides from the positions at the start of the round, and the walkers' steps are resolved together, closest to its goal first, on a `DistanceMap` (one breadth-first search from a set of goal tiles, shared by enemies with the same goals and walls). An enemy decides a `WalkAction` (where it wants to go), never the tile it steps onto. The same rounds run on paper for `WorldView.cells_reached_next_tick` (the chase preview) and `planned_path` (an enemy's intent arrow and its own plan), which change nothing. |
| `Inventory` | What the protagonist carries: a count per `Item`, the heavy-slot limit, and the crystal's charge. `GameState` keeps it across days and saves it. |
| `Item` (`scripts/sim/items/`, files in `data/items/`) | One kind of carried thing. The file says how it is carried (slot, cap, whether using it uses it up); the script says when it can be used and what it does (`MolotovItem`, `CrystalItem`). `UseItemAction` asks the item, so a new item is a new script and file, listed in `Items`. |
| `EnemyType` (`data/EnemyType.gd`, files in `data/enemies/`) | One kind of enemy: its numbers (HP, hit cost, vision range, speed in each state), its `brain` and `senses` scripts, and what the brain reads of the kind (`fight_holds_in_place`, `paths_to_her_back`). `create` builds an `Enemy` of it; `EnemyTypes` lists them by name. |
| `SimGridMap` | Works in tile units, never pixels. `from_rows` builds one from text for tests. Tiles, walkability and chair-row pass axes. Paths: `get_grid_path` from one cell to another (one `AStar2D` graph, with cells blocked or avoided per search), and `find_path_to_nearest` and `find_path_out_of` for the nearest of several cells (one breadth-first search). `has_clear_run` is the straight line a Dash needs. `revision` goes up whenever a tile changes, so what is worked out from the tiles (sight shapes, camera light) knows to redo it. |
| `Sight`, `Viewer` | What can be seen from where on a map. A `Viewer` is a pair of eyes (cell, facing, range, angle); a unit's own are `Unit.get_viewer(world)`, and `at` moves them for a planned step. `Sight.sees(map, viewer, cell, min_coverage)`, `cells` and `shape` take one; `polygon` is the exact shape underneath, which camera light also uses, kept per map until a tile changes. Every function that says which tiles count takes the quarter-tile rule (`vision_tile_min_coverage`) as an argument. Low cover never cuts a shape; whether it hides a body from an enemy is `is_hidden_behind_low_cover`. Vision cones, camera light and the clear line a throw needs (`has_line_of_sight`) all use the same shape, so they agree at every corner. |
| `WallCamera` | One camera: where it hangs (`mount`) and the shape it lights. |
| `LightSystem`, `LightSource` (`light/`) | Every light in the combat (`sim.light`): `is_lit(cell)` for the rules (`WorldView.is_cell_lit`, so `PlayerSight.sees_cell`) and `get_shapes()` for `VisionMask`. A source says what it lights and how it is drawn, and may go out after its `last_tick`: `CameraLight` (a `WallCamera`), `FireLight` (every burning tile and one tile around it). A room adds its own cameras to a combat in it (`RoomView.add_lights_to`). A new kind of light is a new `LightSource`. |
| `Unit`, `Protagonist`, `Heroine`, `Enemy` | Cell, facing, `ActionEnergy`, and `decide(world)`, which returns the unit's next `Action` from its `brain` (null for him: the player decides). `awareness` is who it knows about (`Awareness`: `?` or `!`, and the last tile it saw them on); `is_aware_of` is the only reading of "aware" (`!` only), which her surprise damage asks. `cell` is the anchor paths start from; `get_cells` is every tile the unit covers (one today, four for a 2x2 boss), and "next to" between units goes by whichever tiles touch (`is_next_to`, `cell_next_to`, `side_of_unit`). Contact, fights, fire, occupancy and pawns read those, never the anchor. `CombatSim` only knows `Enemy`. Every enemy is an `Enemy`; its kind is its `EnemyType`, which names its brain and senses, so kinds mix parts. An enemy's eyes are its type's range, all around while it holds him; one fighting or holding her watches nothing (`is_watching`), so its cone is not drawn and is nobody's danger. `Enemy.State` is what it knows (`PATROL`, `SCENT_DRIFT`, `SUSPICIOUS`, `INVESTIGATE`, `ALERT`); whether it is holding someone or fighting is asked from `PinSystem` and `FightSystem`. |
| `Brain`, `EnemyBrain`; `Senses`, `PatrolSenses` | One of each per unit. A brain decides (`decide`, changes nothing), sets the pace (`pace`, energy per action) and is told what happened (`stepped`, `note_blocked`). `EnemyBrain` runs its kind's behavior tree for the order of its decisions and holds the rules the tree's tasks call (`goal`, `walk_to_goal`, `is_held_in_place`, `idle_action`), its route and its pace; her brain is `CompanionController`. Senses notice and move the alert state: `look` at the end of the tick, `look_before_turn` and `look_mid_turn` during it, `smell` and `hear`. `Enemy` passes each call to its brain or senses. Her senses are `HeroineSenses`: her cone and the chase steps she hears. |
| `KnownEnemy` | One entry of her record of enemies (`Heroine.awareness`, read through `known_enemies`): an enemy she has seen (its kind, whether it was after her, whether it stood still, the cone she saw it look through) or only heard (a tile). `cone_on` is the cone she goes by (heroine.md, Cones she knows): one she sees or a still enemy's is a hard edge her follow step never crosses; a moving enemy's she only paths around, for `cone_memory_ticks`. She looks at the start and the end of every tick and when an enemy is added; an enemy she sees down or strikes down leaves it. Her brain and the fight forecast read only this record. |
| `FightForecast`, `StandScore` | Her judgement of a fight. `FightForecast` rolls one forward from a tile and a facing over the enemies in her record that are after her or within the fight's noise, with the real numbers, and ends `ALL_DOWN`, `RESERVE` or `BACK`. `StandScore` scores a tile and a facing from it and the tile itself (enemies that reach her there, her back tile, the enemy she fights in front of her); every Dash she chooses herself, the escape dash and the Dash out of a fight, takes the best one in reach, and only when its fight ends better than staying. |
| `SimAgent`, `ai/tasks/`, `ai/trees/` | LimboAI, used as its class reference describes: an enemy's `SimAgent` (a `Node`) is the agent and the custom player node of its tree, instantiated with itself as the scene root (`BehaviorTree.instantiate`) and ticked once per decision (`BTInstance.update`). It is its own scene root, so the tree runs headless, and it is freed with its brain. LimboAI's debugger shows only trees whose node is in the scene tree, so `RoomView` adopts the nodes of the enemies it shows, and a node registers its tree while it is in the tree. Tasks read `agent.unit` and `agent.world`, answer only SUCCESS or FAILURE so a tree holds no state between decisions, and a task that picks an action writes it to the blackboard variable `action`. The folders are LimboAI's defaults (`res://ai/tasks` is where its editor finds user tasks; each subfolder is a category). A new kind is a tree and an `EnemyType` file that names it (`behavior_tree`). |
| `CompanionController` | The heroine's brain, stateless, reading her record of enemies: her action priorities (leave fire, a fight, free him, revive him, then her stance: in `HOLD_COVER` a turn to a chaser she knows, in `PASSIVE_FOLLOW` the regroup), her pace, the follow step and its preview (no step onto a tile a cone she knows of will cover after its enemy's next move), and the Dashes she plans (the Dash-Strike landing, the escape dash, the Dash out of a fight). First of all it checks whether `[F]` used her turn up, then the protective Dash-Strike on a chaser whose next tick reaches him. `can_dash_strike(world, enemy, for_player)` is the one answer to "could she Dash-Strike it" (detected by `PlayerSight.sees`, or her own cone for a Dash she chooses, and a landing a Dash reaches). |
| `Grid` | Constants every layer shares: `TILE_PX`, `NO_CELL`, `CARDINALS`, and the range check `Grid.within`. |

`CombatSim` takes a `SimGridMap`, a `HeroineBody`, a `BalanceConfig` and the protagonist's `Inventory`; it depends on no autoload. Every unit acts the same way: it decides an `Action` and the sim applies it. Deciding changes nothing, so a preview or a test may ask a unit what it would do; what an action changes happens when it is applied (`Action.apply`, the arrival hook `Unit.step_to`). The AI units do so inside the tick while they have energy; the protagonist does so on input (`CombatSim.perform`), and his action passes one tick unless it is an `Order`. He has no energy of his own. The sandbox hands the sim `GameState.heroine`, so mana carries over between encounters and days. Tests build it directly.

## Room view

The room is shown as it is painted (`scenes/combat/`). Views read the sim and decide nothing; coordinates are room pixels (cell `(x, y)` is at `(x, y) * 32`) and a `Camera2D` frames the room.

| Class | Does |
|---|---|
| `RoomView` (`room/`) | The room node. `build` reads its painted children into a `SimGridMap` and sets the room up once: floor layers with the lit material, each `RoomProp` and one `WallPiece` scene per wall cell under a Y-sorted node, and its wall cameras (`cameras`, from its `WallCameraMarker`s), which `add_lights_to` hands to a combat. `bind_sim` gives it a combat: one pawn per unit. Each tick, and after a free order, it plays the events (`_play_event`): a slide per `UnitMoved`, a flash per `Hit`, a start per `AwarenessChanged`, a bloom per `Peak`. It also fades tall props and opens walls in front of him and of every unit `PlayerSight` sees, never over someone hidden. |
| `RoomLoader` | Painted `TileMapLayer`s, `RoomProp`s and `WallCameraMarker`s in, a `SimGridMap` and its `WallCamera`s out. The only place authoring nodes become game data. |
| `WallAutotile` | Picks the wall piece scene for a wall cell from its neighbours. |
| `RoomOverlay` | The drawing on the floor: enemy vision fans and watched tiles, scent ring, fire, traps, intent paths, and the `[F]` target with an `F` badge and the other enemies it could be aimed at. |
| `PawnView` (`pawns/`) | One unit on the floor: slides on a step, snaps otherwise, hides in the fog. A unit lying down (`Unit.is_standing` false) sorts at its feet, so anyone on its tile is drawn over it. `EnemyPawn`, `HeroinePawn` and `ProtagonistPawn` draw the graybox figures; final art replaces their drawing. |
| `Encounter` (`encounter/`) | Who and what is in the room, as marker nodes placed in the room scene: `UnitStart`, `EnemySpawn` (its `EnemyType` and patrol route), `RoomTrapMarker`. `populate` puts them into a `CombatSim`. |
| `RoomCamera` | Frames the room in the tactical view and follows the protagonist without leaving the room. |
| `Palette` | The colours of the tactical view that mean something (ally, threat, scent, intent). |
| `VisionMask` | The player's light as a texture (below). |
| `HeroinePresenter` | How her state looks: crystal glow, heartbeat and tint, the portrait shader parameters, and the escalation level a pin asks `ContentGate` for. Reads `HeroineBody` and `Inventory`; holds the look constants. |
| `CombatScene` | One combat: instances its `room_scene` (a room scene under `scenes/rooms/`), creates the sim, fills it from the `Encounter` named `encounter_name`, and owns what follows that combat: the room view, the `TickManager`, the `CombatInput`, the `Camera` and the `Hud`. It keeps only the debug keys (`F1`, `F2`). `StealthSandbox` is the combat scene with the sandbox room and its own loadout. |
| `CombatInput` | The player's keys in one place: a table from input action to the `Action` or `Order` it gives, applied through `CombatSim.perform`, which is the sim's only way in for the player. It holds the input rules: a direction key while he is held or down passes a tick (`direction_action`), `Alt` and a direction turns him, moving, turning or using an item stops auto-play, and `Space`, `P` and `O` drive the clock. A held direction key walks him through `MoveRepeater` (a headless timer: last key wins, a long frame gives one step), and `stops_walk` reads each tick's events for what ends the walk. Tests press keys through `SimTest`'s helpers (`pass_tick`, `walk`, `dash_strike`, ...), which call `perform` the same way. |
| `TickManager` | The real-time clock of one combat, a child of its `CombatScene`: hold `Space`, Play and Fast, and the pause during event cutaways (`EventDirector`). It holds no game state; tests create their own. |
| `SandboxHud` | The dock: the `[F]` key and the `F1` telemetry. |

Fog of war is a sim rule (`PlayerSight`); the pawns, the overlay, the light mask and the HUD ask it.

Lighting: `VisionMask` (a `SubViewport`) draws the player's light (his vision shape and his own tile, and every shape of `LightSystem.get_shapes`) as a white mask. His shape and the cameras' are drawn `into_blockers`, so the near side of walls and furniture is lit. `scene_lit.gdshader` keeps lit pixels in colour and greys out the rest. The floor reads the mask where each pixel is; walls, props and pawns read it on their ground footprint, so tall things are lit by where they stand, not by where they are drawn. Every upright thing shares one material; where it stands is an instance uniform set per node (`RoomView.light_upright`). The shader also carries the wall cutaway fade. Tune the look with its `lit_*` and `shadow_*` uniforms.

## Tuning values

Every number in the design docs is a field on `data/BalanceConfig.gd`, with defaults in `data/default_balance.tres`. Add new thresholds there instead of hard-coding them. The one exception is what differs per kind of enemy, which is in that kind's `EnemyType` file.

## State glossary

These are the canonical names; use them in code, scenes and docs.

| Name | Type | Meaning |
|---|---|---|
| `mana_max` | float, 100 | Ceiling of her mana pool. |
| `mana_total` | float, 0..`mana_max` | Today's reserve. |
| `instability_gauge` | float, 0..100 | Share of `mana_total` locked away. Drives scent radius, blush and crystal pulse. |
| `mana_current` | float | Always `mana_total * (1 - instability_gauge / 100)`. |
| `spell_strain_factor` | float, 0.35 | How much spending while unstable raises instability. |
| `outfit_integrity_tier` | enum, `TIER_4_INTACT`..`TIER_0_DEPLETED` | Presentation of `mana_current`. |
| `recovery_cooldown` | ticks | The collapse after a Peak. |
| `aura_scent_radius` | float, 3.5..8 tiles | Her scent ring. |
| `crystal_charge` | float, 0..150 | Mana stored in the crystal (on `Inventory`). |
| `crystal_is_contaminated` | bool | Contaminated crystals raise instability instead of restoring mana. |
| `heavy_slots_max` | int, 2 | Protagonist's heavy carry slots (on `Inventory`). |
| `player_stamina` | int, 0..4 | Spent on sprinting; regenerates while walking or waiting unalerted. |
| `heroine_dash_cd` | ticks, 0..8 | Dash-Strike cooldown. |
| `intimacy_level` | float, 0..100 | Gates home interactions (deferred). |
| `chapter_day_index` | int | Day within the chapter, open-ended. |
| `enemy_adaptation_tier` | int, 0..3 | Rises when she repeatedly sweeps the same area (to be designed). |
| `rival_interference_level` | int, 0..5 | Inspector escalation, set by events. |
| `event_flags` | set of names | Story flags that are set (`set_flag`, `has_flag`). |

## Game terms

| Term | Meaning |
|---|---|
| `GrabState` | What an active pin depicts: `GRAB_OVER_CLOTHES`, `GRAB_EXPOSED_CONTACT`, `GRAB_HARD_ESCALATION`. Derived live from the outfit tier. |
| `EscalationLevel` | The content level an encounter requests from `ContentGate`, `L0_NONE` to `L5_HARD_ESCALATION_MAX`. L1–L2 is surface contact, L3+ is hard escalation. |
| Peak | An event (`trigger_peak`), not a stage. See [mana.md](../design/mana.md). |
| Collapse | The `recovery_cooldown` after every Peak. |
| Weakened | The few ticks after a collapse when she moves and hits at reduced strength. |
| Hard Fight | Any fight against an alerted (`!`) enemy. It is the normal fight system with a damage penalty, not a separate mode. |

## Localisation

User-facing text goes through `tr("KEY")` with keys in `data/translations.csv` (English base column; `zh_CN`, `zh_TW` and `ja` later). Gated text lives in separate files that the storefront build excludes.
