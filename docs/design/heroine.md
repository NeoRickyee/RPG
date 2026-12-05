# Heroine AI

She is a capable partner, not an escort mission. The player gives her a stance, and she never wanders into trouble while following him. Detailed targeting and pathfinding beyond these rules are still to be designed.

## Stances

The player switches stance with `[Q]`, and only while her vision cone could reach him from where she stands: he is within her vision range (6 tiles) with clear line of sight, whichever way she faces.

- **`PASSIVE_FOLLOW`** (default). She aims for a free cell next to the protagonist. When he steps away she steps into the cell he left, so she never falls behind. When they overlap they swap, so she never blocks a doorway. When she is not next to him (after a Dash, a pin, a stance change, or holding back from a cone), she runs back at 1.5 tiles per tick. A cyan path shows her intent: `1T` for one step, `2T>>` for two. She never steps into an enemy cone she sees, nor one she remembers on a guard standing still (see What she knows): she moves before the enemies, so she judges each cone she sees where it will be after its enemy's next move, waits at its edge, even when he has walked in, and catches up once it has passed. She never teleports. She fights only when an enemy reaches her (see [combat.md](combat.md)), and she Dashes only when the player presses `[F]`, to protect him, to leave a fight she cannot win, or to escape (see below). She does not turn to face a chaser behind her by herself: she keeps following, and the `[F]` mark on that chaser is the player's answer.
- **`HOLD_COVER`.** She waits behind her current cover and ambushes enemies unaware of her that come within 2 cells. Light does not matter for these ambushes. She holds her tile and turns to face a chaser she sees or hears.
- **`AUTONOMOUS_PURGE`.** She works on her own, navigating and clearing rooms, and Dashes by herself under the same rules as a player-ordered Dash-Strike (detected and in reach).

**Turning in place.** Her AI turns her in place (free, once a tick; see Turning in [stealth.md](stealth.md)) only when she breaks free (see Escape dash), in `HOLD_COVER` toward a chaser she sees or hears, and in `AUTONOMOUS_PURGE`. Never in `PASSIVE_FOLLOW`, so a faster chaser still reaches her back tile while she follows him, and the player's answer is the `[F]` mark.

Her vision cone is never drawn and her sight is not shared with the player, but her AI uses it for every decision (the escape dash, Dash targets). Fight or pin on contact does not ask it: the tile the enemy arrives on does (see [combat.md](combat.md)). She hides in the fog like an enemy (see [stealth.md](stealth.md)). A test mode (`F2`, or `heroine_debug_view` on the sandbox) draws her cone and shows her through the fog for tuning her AI.

**What she knows.** She remembers every enemy she has seen or heard, and her AI decides from that record only. A heard enemy (see Noise in [stealth.md](stealth.md)) is a tile with no known kind: until she sees it she assumes the default enemy numbers times `unknown_enemy_caution_multiplier`, at the fastest chase speed.

**Cones she knows.** How far she trusts an enemy's cone depends on how she knows it, so she is careful without seeing through walls or freezing for nothing:

- A cone she sees now is a hard edge. She judges it where it will be after its enemy's next move, which is what the player reads from an enemy's intent path, and never steps into it.
- A cone she saw on an enemy standing still (on the same tile at two of her looks with the enemies' turn between them) stays a hard edge where she saw it, until she sees that tile empty.
- A cone she saw on an enemy that was moving she remembers for `cone_memory_ticks` (3). She goes around it when she can but never stops for it, so she may walk into an enemy she has lost track of.
- An enemy she has only heard has no cone to her: she keeps off the tiles next to it.

## Dash and attack

Dash and attack are two separate actions. A Dash moves her up to `heroine_dash_range_tiles` (4) for `heroine_dash_mana_cost` (5) and starts the `heroine_dash_cooldown_ticks` (8) cooldown. It is a straight run: no wall or prop, tall or low, may stand on the line between where she is and where she lands. Other units do not stop it. She lands facing any way she likes, on any tile that run allows, lit or not. The range stays shorter than a standard enemy's sight (5 tiles), so a Dash-Strike from straight ahead starts inside the cone, and a surprise has to come from the side, the back or cover. An attack is one strike on an adjacent enemy; it turns her to face it, and it may also follow a step. She can do one of each on the same tick, in either order:

- **Dash, then attack** is the Dash-Strike. The player presses `[F]` on a marked enemy, and she leaps next to it, turns to face it and strikes. She lands on a tile that shares an edge with it, never on a diagonal or on its own tile, and the Dash range limits that tile, so an enemy one tile past the range can still be struck. Of the free tiles a Dash reaches, she takes the one closest to her; with none, the enemy has no `[F]` mark. An enemy unaware of her (see [combat.md](combat.md)) takes `assassination_damage`: most drop at once, strong ones survive and the fight continues. An aware enemy takes a normal hit.

  `[F]` happens on the key press: she Dashes and strikes at once, and no time passes, so she acts on exactly the board the player sees. His own action of the tick stays his. The price is her next turn, which the Dash-Strike uses up whole: on the next tick she neither steps nor strikes, the fight's exchange included, and then catches up with him. One `[F]` per tick.
- **Attack, then Dash** is hit-and-run: she strikes and leaps clear on the same tick. Only her AI does this; the player cannot order it. This is the shape of a boss fight (see [bosses.md](bosses.md)).

**The `[F]` mark** shows on every enemy that is detected and that she can reach with a Dash right now. One of them is the target `[F]` strikes: it carries an `F` beside it, and the others a faint mark. The target starts on the nearest, and `[Tab]` moves it to the next, nearest first, back to the first after the last; it takes no time. The target stays where the player put it while she can still strike it, then moves to the nearest she can. Detected means he sees it, it stands in camera or fire light, or it leaves chase ripples, so an enemy chasing him can be marked. The mark looks different when the strike will deal surprise damage, and turns pink-purple when the Dash would Peak her (see [mana.md](mana.md)). For the Dashes she chooses herself, an enemy inside her own cone also counts as detected. She never Dashes at an enemy nobody has detected. She obeys `[F]` whatever she expects of the fight that follows.

## Protecting him

In every stance, when a chaser will reach him on its next move and she could Dash-Strike it under the rules above, she does it without being asked. She takes the enemy that is about to grab him and lands facing the others, with a wall behind her if one is in reach. The remaining chasers see her and turn on her, which is the point: she does this even when she will lose the fight that follows.

She does not act earlier than that, so the player can still lead chasers where he wants them. If the Dash is on cooldown or the chaser is out of reach, she cannot save him and frees him afterwards (see Freeing the protagonist).

## In a fight

A fight holds her: while an enemy is fighting her she cannot walk away, and the Dash is the only way out. She does not run away: a chaser at 2 tiles per tick catches her run within a tick or two and takes her from behind.

**The forecast.** Her AI judges a fight by rolling it forward tick by tick with the real combat rules, from a tile and a facing. It counts the enemies she knows that are after her or inside the noise of the fight, each joining on the tick it can arrive. It ends in one of three ways: every one of them is down, her mana falls below `fight_mana_reserve`, or one of them reaches her back tile. It does not guess who else may come; she runs it again every tick with what she knows then. The same forecast judges a fight she has not started.

She Dashes out only when staying ends badly and a tile and facing she can reach end better:

- fewer enemies can reach her there, as in a narrow corridor or a wall corner;
- her back tile is covered, so whoever reaches her fights instead of pinning, and the enemy she fights is on her front tile, where its hits cost less.

If no tile within Dash range is better, she stays, keeps the enemies in front of her, and relies on him. The tutorial shows this once as a scripted beat that also teaches the crystal.

## Escape dash

When she breaks free from a pin (by herself or through the crystal), her AI may Dash on the same tick. If she does not Dash, she turns to face the enemy she broke free from, which costs nothing on that tick. The aim is a tile and facing where no enemy engaged with her can step onto her back tile, so she is no longer fighting one way while exposed the other, or simply out of reach so she is not pinned again at once. A tile with a wall at her back is better still.

This is a normal Dash. It costs the normal Dash mana, needs the cooldown to be ready, starts the cooldown, and is limited to the normal Dash range and a clear run. The only special part is that it happens on the same tick as the unpin. The AI decides whether a Dash is needed and how far to go, and the scoring is tuned in playtests. See [combat.md](combat.md).

## Hold Close

When they are hidden together behind cover, the protagonist can hold her from behind. Her scent ring drops to 0 at once, and she gains +2.5 instability per tick. If she reaches 100, she Peaks quietly in his arms, and the bloom covers 2.5 tiles instead of 3.5. Everything else is a normal Peak: the same collapse length, reset and weakened ticks. Only the art differs, with its own collapse animation and portrait. A player can use this to spend her instability on their own terms before a fight, rather than in the middle of one. The cost is a full collapse, during which an enemy that finds her pins her as usual.

## Self-suppression

Below 40 instability she can shrink her own scent ring by 70% at no cost. Above 40 her AI never does it, so she cannot ruin the player's instability plan. The old design allowed a forced command above 40 (+4 instability per tick), but no input exists for it yet.

## Freeing the protagonist

When he is pinned and she is free, she drops everything and runs at 1.5 tiles per tick by the shortest path to a tile next to his attacker or next to him: the two of them count as one target. She strikes, and it lets go of him and fights her as an ordinary enemy (see [combat.md](combat.md)). He stays down, and she holds her ground until it is down. Then she goes to him and spends `protagonist_revive_mana_cost` (15) to bring him back.

## Arriving late

If the player works late and joins at 19:30, her progress from 17:00 to 19:30 is resolved as a summary (rooms cleared, mana spent, encounters). It is shown through breadcrumbs: downed monsters and opened doors. From the moment both of them are on the map, her AI runs live.
