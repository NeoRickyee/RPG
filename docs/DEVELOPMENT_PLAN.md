# Development Plan

**Graybox first, serious art last.** Every system is proven with coloured shapes, debug overlays and headless tests before any final art is made. Rules are in `docs/design/`, numbers in `BalanceConfig` (`scripts/balance/`).

## Phase 1: Core state and ticks (done)

`project.godot` (1920x1080, input map, translation CSV), `HeroineBody` (mana math, Peak, tiers), `GameState` (SLG clock, saves), `ActionEnergy` and `CombatSim` (the energy accumulator and the tick order), `TickManager` (auto-play clock), and headless tests for the math and the fail-forward cases.

## Phase 2: Stealth sandbox (in progress, current focus)

The playable combat demo.

- Painted rooms on a 32 px `TileMapLayer` grid with cardinal pathfinding, walls, low cover and tall props.
- Vision: cones, red tile borders, camera light with patrol arrows, the covered-side bars, prop fading.
- Protagonist and heroine: hiding behind low cover, the follow leash, `[Hold Close]`, `[F]` Dash-Strike.
- Patrol enemies: patrol, scent drift, `?`, `!`, pins and fights, incapacitation at Peak.
- `ContentGate` with full and storefront policies.

The open items for this phase are tracked in [DESIGN_CHECKLIST.md](DESIGN_CHECKLIST.md).

## Phase 3: HUD without art

The 70/30 split screen (`scenes/ui/MainHUD.tscn`), a procedural mannequin portrait driven by `portrait_status.gdshader`, a procedural crystal widget, and an `F1` developer overlay with live numbers.

## Phase 4: Gadgets, Inspector and bosses

The full item set, the Bureau Inspector, the Shortcut Brute and the boss arenas with their rescue vectors.

## Phase 5: SLG and graybox campaign

The daily loop (commute, work, evening, home), events, and all three chapters in graybox.

## Phase 6: Art, audio and localisation

Final tiles, 32x48 walk sprites and 64x64 encounter sprites (Aseprite, PixelLab, Retro Diffusion, ComfyUI). Layered portrait illustrations with wear masks. Audio. Then the `zh_CN`, `zh_TW` and `ja` translations.
