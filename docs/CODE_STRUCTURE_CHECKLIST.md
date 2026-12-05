# Code Structure Checklist

The steps that take the code from where it is to where Phase 4 can be built on it, in the order to do them. Each step says why it is needed, what it buys and what to change. Game rules are not decided here: where a step implements a rule, the rule is in `docs/design/` and its to-do is in [DESIGN_CHECKLIST.md](DESIGN_CHECKLIST.md); this file says how and when it lands in the code.

When a step lands, update [architecture.md](tech/architecture.md) if it moved something, and delete the step. Every step deletes the code it replaces in the same change and ports or deletes that code's tests.

What works and stays: the sim is headless and takes its dependencies through `_init`, views only read it, every unit decides an `Action`, everything that happens is in one `CombatLog`, and the room is shown as it is painted. Also kept as they are: the exact vision polygons and the mask shader, `AStar2D` for her paths, JSON saves, the mana math and the energy accumulator.

## The order in short

| Stage | Steps | Why here |
|---|---|---|
| H. Items | 34–35 | Before Phase 4 adds the items items.md specifies |
| I. Her body, saves and balance | 36–38 | In this order: each moves fields the next one groups or saves |
| J. Content and story | 39–40 | After the saves, which they write to; before Phase 5 |
| K. Folders | 41 | Last, when files have stopped moving |

## H. Items

### 34. An item's numbers live in its file

**Why.** A new item today is a script, a `.tres`, a line in `Items.ALL` and a group of fields in `BalanceConfig`. items.md specifies five more.

**Gain.** A new item is a script and a file, as `Item.gd` already claims.

**Do.**
- [ ] Move what belongs to one item onto its script as `@export`s: the `molotov_*` fields onto `MolotovItem`, and the crystal's hand-off and throw ranges and `crystal_unpin_damage` and `contaminated_crystal_unpin_damage` onto `CrystalItem`.
- [ ] `BalanceConfig` keeps the rules any source can trigger: `crystal_contamination_instability_spike` is a mana rule, and the Inspector's shard triggers it too (campaign.md). The crystal transfer itself moves in step 36.

### 35. Aiming the Molotov

A feature on top of `CombatInput` and the readout: items.md has him aim the Molotov at any tile in range, with the footprint shown. Today key `2` throws it at whoever holds one of them.

**Gain.** The throw rule in items.md, and the aim mode every later tile-aimed item (stones, traps) uses.

**Do.**
- [ ] An item says where it can go and what it covers: `can_target(sim, cell)` (in range, not a wall, a pillar or a full-height prop, not covering his own tile) and `get_area(sim, cell)`. It can also say what the fire would do to her tile (shielded or injured) without throwing.
- [ ] An aim mode in `CombatInput`: the item's key enters it on the nearest valid tile, direction keys move the aim without passing time, the key or `Enter` throws (one `UseItemAction`), `Esc` leaves. Nothing ticks while aiming, and auto-play stops.
- [ ] The readout carries the aim: the tile, the footprint, whether it is valid, and the mark on her tile. The overlay draws it.
- [ ] Items aimed at her (the crystal) keep their automatic target; `default_target` is only for them.
- [ ] Tests: `can_target` at the edges of the rule, the aim passing no time, the throw landing where aimed, the mark on her tile.

## I. Her body, saves and balance

### 36. `HeroineBody` is what lasts; a fight adds the rest

**Why.** Its 411 lines hold the mana model (kept across days, saved) together with per-combat condition (`recovery_cooldown`, `weakened_ticks`, `heroine_dash_cd`, `is_holding_close`), and it reaches back into the combat through two weak references to ask whether she is pinned and to write to the log.

**Gain.** SLG events can use her body without a combat. A save stores only what lasts. The weak references go.

**Do.**
- [ ] `HeroineBody`: mana, instability, tier and Peak. `CombatCondition`: the rest, created by the sim per encounter and told the pin state each tick: whether she is held, and whether a grab tier 0 holds her down.
- [ ] The end of the collapse and standing up are two moments (mana.md, combat.md): the reset happens when the collapse ends, she stands up once no grab tier 0 holds her, and the weakened ticks start then. Each is logged.
- [ ] The crystal transfer is one function of a charge, whether it is contaminated, and her: the body takes the charge, the condition ends the collapse without the Peak reset and clears the weakened ticks, `PinSystem.free_with_crystal` releases every hold with the burst, then the contamination lands. `CrystalItem` calls it with his charge; the Inspector's shard calls the same function, so it must not read his inventory or assume he is the giver. `try_absorb_crystal` goes.
- [ ] Drop the type name from members (`is_collapsed()`, `damage_multiplier()`), and `spend_mana` returns whether it caused a Peak, replacing the `peak_count` comparison.

### 37. Split `GameState`

**Why.** It is the calendar, the campaign's variables, the balance holder and the save files (paths, versions, upgrades, atomic writes). Phase 5 grows all four.

**Gain.** Each part can be read and tested alone, and `SimTest` no longer builds an autoload to get a balance.

**Do.**
- [ ] `Calendar` and `SaveStore` as plain classes it owns. `SaveStore` saves anything with `to_save_dictionary` and keeps upgrade steps as a list of callables, not `call("_upgrade_save_from_v%d")`.
- [ ] `SimTest` takes a `BalanceConfig` and a `HeroineBody` directly.

### 38. Group `BalanceConfig`

**Why.** About 90 flat fields whose names carry the group (`peak_*`, `aura_*`). Every system receives all of them.

**Gain.** A system takes only its own group, and a test swaps one group.

**To decide first.**
- [ ] The full list of groups, by the system that reads each field. Suggested: `mana`, `vision`, `noise`, `pace` (tick energy and speeds), `combat` (damage, fights, holds), `heroine` (dash, leash, stances), `fire_and_traps`, `calendar`.
- [ ] The input timings (`auto_tick_*`, `move_repeat_*`) are how the controls feel, not the balance of the game. Suggested: they leave `BalanceConfig` for a small settings resource of the combat scene, which a player options menu can later change.

**Do.**
- [ ] Split what is left after steps 34 and 36 into sub-resources, and give each system its group.

## J. Content and story

### 39. One way to find content

**Why.** Events are found by scanning `data/events/`, items are `static var`s loaded one by one, and enemy types are a `const preload`. Each explains its own load-order workaround.

**Gain.** Adding a file is enough for it to exist in the game and in saves (`SaveStore`, step 37).

**Do.**
- [ ] A `Catalog` that scans a folder and indexes by id, used for all three. Named constants stay only where code needs a specific one.

### 40. Story events: a new name and separate sources

**Why.** Two things are called events. `CombatEvent` is a log entry; `GameEvent` is a story beat; they meet in `EventDirector._on_event_logged(event)`, which fires an event whose context holds an event. The director also reads the combat log itself, so a trigger outside combat (an SLG phase, entering a room) has no way in.

**Gain.** The two can be told apart on sight, and Phase 5 adds a source without touching the picker.

**Do.**
- [ ] Rename the story side: `StoryEvent`, `StoryCondition`, `StoryEffect`, `StoryDirector`, in `scripts/story/`, found through the `Catalog` (step 39).
- [ ] The director keeps picking, chance and limits. Small sources call `fire(trigger, context)`: `CombatStorySource` today; a calendar source and a location source (scenes only he can witness, events.md) come with Phase 5.
- [ ] A `StoryCondition` that she is in his sight (`PlayerSight.sees(heroine)`), for full-screen art in combat (events.md).
- [ ] An event whose only failed condition is her being in his sight is recorded instead of played. The records are saved with the campaign (`SaveStore`) and become the crystal replay at the next recharge.
- [ ] The cutaway presentation is Dialogue Manager 3's job when it is added; the director only picks.

## K. Folders

### 41. Sort the folders

**Why.** `scripts/sim/` has over thirty files flat beside its subfolders. Resource scripts are in `data/` (`BalanceConfig.gd`, `EnemyType.gd`, `GameEvent.gd`) or under `scripts/` (`Item.gd`, the conditions) with no rule. `scenes/combat/` holds one scene and over twenty scripts.

**Gain.** A file's folder says what it is. Done last because every step above moves or renames files.

**Do.**
- [ ] `scripts/sim/`: `units/`, `systems/`, `map/`, with the existing `actions/`, `events/`, `items/`, `light/`, `orders/`.
- [ ] `data/` holds `.tres` and `.csv` only; resource scripts go under `scripts/`.
- [ ] `scenes/combat/` (the scene and its nodes), `scenes/rooms/` (rooms, `props/`, `walls/`), `scripts/view/` for classes that are not scenes. `TacticalReadout` is built only from the sim but exists for the views: decide here whether it stays beside `PlayerSight` or moves to `scripts/view/`.

## Waiting for their feature

Not steps: each lands with the feature that needs it.

- **The crystal menu.** ui.md's menu feeds `CombatInput`'s table: each entry is an `Order` (the call) or an `Action` (hand-off, throw), and the replay entry opens outside combat only.
- **Story effects that need the calendar.** Full-screen art in combat (events.md) ends with `StoryEffect`s that resolve a hold to the state its art ends in and move the evening clock on without playing the map. Both go through the sim's own functions (`PinSystem`, the calendar), not around them, and land with the Phase 5 calendar.
- **Several pinners at once.** Deferred with the enemy types that do it. `PinSystem`'s list of holds and `can_join` are what they need; the per-tick rate is open question 3.
- **Shouting enemies.** Open question 7. If it lands as suggested, a shout is `DetectionSystem.broadcast_alert` over a noise radius to enemies of the caller's kind, and needs no follower state.
- **Sprint.** Two tiles in one tick (60 energy). Suggested: one key press moves him two tiles, so every key press stays one tick and he still needs no accumulator.
- **A camera rig.** `RoomCamera` is a 30-line clamp-and-follow. Look-ahead, shake and room transitions are what Phantom Camera is planned for.
- **Pawns as scenes.** The three pawns draw graybox figures in code. With art each becomes a `.tscn` with sprites and animations; `PawnView` stays.
- **`AUTONOMOUS_PURGE`.** heroine.md's third stance has no input or code yet. When it lands it is a branch of her brain's `decide`: what a chaser behind her changes, her own Dashes (by `StandScore`), and clearing rooms.
- **Her ambush from `HOLD_COVER`.** Enemies unaware of her within 2 cells: a step and an `AttackAction` on one tick.
- **The tutorial beat.** heroine.md wants one scripted fight she holds and loses until he uses the crystal. It is a story event over an ordinary combat (step 39); what it may script (a room, an encounter, or her brain's choice) is decided when the tutorial is built.
