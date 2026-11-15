# Heroine AI

She is a capable partner, not an escort mission. The player gives her a stance, and she never wanders into trouble while following him. Detailed targeting and pathfinding beyond these rules are still to be designed.

## Stances

The player switches stance with `[Q]`, and only while her vision cone could reach him from where she stands: he is within her vision range (6 tiles standing, 3.5 crouching) with clear line of sight, whichever way she faces.

- **`PASSIVE_FOLLOW`** (default). She aims for a free cell next to the protagonist. When he steps away she steps into the cell he left, so she never falls behind. When they overlap they swap, so she never blocks a doorway. When she is separated (after a Dash, a pin, or a stance change), she pathfinds back at 80 energy per tile. A cyan path shows her intent: `1T` for one step, `2T>>` for two. She brakes before a second step that would enter an enemy cone. She never teleports. She fights only when an enemy reaches her (see [combat.md](combat.md)), and she Dashes only when the player presses `[F]`.
- **`HOLD_COVER`.** She waits behind her current cover and ambushes unalerted enemies that come within 2 cells. Light does not matter for these ambushes.
- **`AUTONOMOUS_PURGE`.** She works on her own, navigating and clearing rooms, and Dashes by herself under the same rules as a player-ordered Dash-Strike (unalerted, illuminated, in range).

Her vision cone is never drawn and her sight is not shared with the player, but her AI uses it for every decision (fight or pin on contact, the escape dash, Dash targets). She hides in the fog like an enemy (see [stealth.md](stealth.md)). A test mode (`F2`, or `heroine_debug_view` on the sandbox) draws her cone and shows her through the fog for tuning her AI.

## Dash and attack

Dash and attack are two separate actions. A Dash moves her up to `heroine_dash_range_tiles` (6) for `heroine_dash_mana_cost` (5) and starts the `heroine_dash_cooldown_ticks` (8) cooldown. It is a straight run: no wall or prop, tall or low, may stand on the line between where she is and where she lands. Other units do not stop it. An attack is one strike on an adjacent enemy. She can do one of each on the same tick, in either order:

- **Dash, then attack** is the Dash-Strike. The player presses `[F]` on a marked enemy that is unalerted, illuminated and within range. She leaps next to it and strikes for `assassination_damage`. Most enemies drop at once; strong ones survive and the fight continues.
- **Attack, then Dash** is hit-and-run: she strikes and leaps clear on the same tick. This is the shape of a boss fight (see [bosses.md](bosses.md)).

## Escape dash

When she breaks free from a pin (by herself or through the crystal), her AI may Dash on the same tick. The aim is a tile from which every enemy engaged with her is inside her front cone, so she is no longer fighting one way while exposed the other, or simply out of reach so she is not pinned again at once.

This is a normal Dash. It costs the normal Dash mana, needs the cooldown to be ready, starts the cooldown, and is limited to the normal Dash range and a clear run. The only special part is that it happens on the same tick as the unpin. The AI decides whether a Dash is needed and how far to go, and the scoring is tuned in playtests. See [combat.md](combat.md).

## Hold Close

When they are hidden together behind cover, the protagonist can hold her from behind. Her scent ring drops to 0 at once, and she gains +2.5 instability per tick. If she reaches 100, she Peaks quietly in his arms, and the bloom covers 4 tiles instead of 6. Everything else is a normal Peak: the same collapse length, reset and weakened ticks. Only the art differs, with its own collapse animation and portrait. A player can use this to spend her instability on their own terms before a fight, rather than in the middle of one. The cost is a full collapse, during which an enemy that finds her pins her as usual.

## Self-suppression

Below 40 instability she can shrink her own scent ring by 70% at no cost. Above 40 her AI never does it, so she cannot ruin the player's instability plan. The old design allowed a forced command above 40 (+4 instability per tick), but no input exists for it yet.

## Freeing the protagonist

When he is pinned and she is free, she drops everything and takes the shortest path to his attacker. When she reaches it, it lets go of him and fights her as an ordinary enemy (see [combat.md](combat.md)). He stays down. Once the fight is over she goes to him and spends `protagonist_revive_mana_cost` (15) to bring him back.

## Arriving late

If the player works late and joins at 19:30, her progress from 17:00 to 19:30 is resolved as a summary (rooms cleared, mana spent, encounters). It is shown through breadcrumbs: downed monsters and opened doors. From the moment both of them are on the map, her AI runs live.
