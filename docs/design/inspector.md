# Bureau Inspector

The rival is a single, human, non-magical antagonist who shows up in evening zones (Phase 4). He is still a draft: his vision, hearing and cover-scoring weights need playtests, and several rules below are open (see `docs/DESIGN_CHECKLIST.md`).

## How the player tracks him

- In the fog, his tracker flashes an amber diamond on his tile every 6 ticks.
- He never disables a Wall Camera. When he walks through its light, the camera glitches for one tick and tags him with an amber silhouette that lasts 10 ticks, plus a 3-tick movement arrow.

## His senses and his cheat

- He draws no vision cone. He notices monsters only on the three tiles directly in front of him, which leaves a 270° blind spot to his sides and back.
- A stone or doorbell within 4 tiles turns him toward the noise for 2 ticks. That lets the player rotate his blind spot before a lure.
- **Deliberate cheat:** he knows every normal patrol route and avoids unalerted patrols. A monster the player has lured (investigating, drifting or chasing) is invisible to that cheat; he only sees it with his frontal check. Luring a monster into his blind spot, or onto a Restraint Trap in his path, therefore always works.

## With the heroine

- He goes only for her. He never pins the protagonist, so the monster target priority in [combat.md](combat.md) does not apply to him.
- **Following her (draft).** Once he finds her, he follows her the way she follows the protagonist. Each light harassment freezes her movement for 1 tick. He hard-pins her only at `TIER_1` or `TIER_0`. The details are still open.
- **Where he pins her (draft).** For a hard pin he uses his route cheat to pick a spot no patrol will see. A monster the player has lured still walks in. Turning patrols back is a last resort, only if this cannot be balanced.
- **Latched shield.** Against a single monster, he hides behind her while harassing her, which drains her faster.
- **Lurking.** When 2 or more monsters engage her, he does not leave the map. He waits behind cover close to the fight. He knows her state (a deliberate cheat), so he moves the instant she is no longer pinned.
- **Exploiting the collapse.** When her Peak takes out the last monster and she is collapsed at `TIER_0` with nobody else around, he walks over and starts his own encounter, which requests L4.

## When a monster grabs him

- More than 10 tiles from the heroine, she ignores him. After 4 ticks pinned, he pops a smoke capsule and leaves for the night.
- Within 10 tiles, the player's leash wins: in `PASSIVE_FOLLOW`, the player can keep her behind cover until he is forced out. Only in `AUTONOMOUS_PURGE` does she spend 10 mana to save him, after which he latches onto her.

## How he leaves

He leaves the map for the night in only two ways: hit by a Molotov, or pinned by a monster for 4 ticks without rescue.

## Story arc

See [campaign.md](campaign.md).
