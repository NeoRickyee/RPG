class_name Order
extends Action
## What the player does that takes no tick: her stance (`StanceOrder`), `[Hold Close]` (`HoldCloseOrder`), her
## Dash-Strike target (`DashStrikeOrder`) and freeing her from a trap he stands next to (`FreeFromTrapOrder`). It is
## given through `CombatSim.perform` like his actions, with him as `actor`, checked with `can_apply` and logged by
## what it changes, but passes no time: the view hears of it through `CombatSim.changed`.
