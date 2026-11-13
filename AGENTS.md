# Agent Guide

A Godot 4 tactical stealth RPG with a light life-sim layer. The current milestone is a playable combat demo in graybox (Phase 2). Start with [docs/design/overview.md](docs/design/overview.md).

## Where things are

Each rule is written in one place. Change it there, not in a summary.

| Read this | When you work on |
|---|---|
| [design/overview.md](docs/design/overview.md) | Premise, design pillars, terminology |
| [design/mana.md](docs/design/mana.md) | Mana and instability formulas, outfit tiers, Peak, the crystal |
| [design/stealth.md](docs/design/stealth.md) | Grid, ticks and energy, vision, crouch, scent, detection, noise |
| [design/combat.md](docs/design/combat.md) | Damage, fight or pin, target priority, pins, rescue, fail-forward |
| [design/heroine.md](docs/design/heroine.md) | Heroine stances, follow leash, Dash-Strike, `[Hold Close]` |
| [design/items.md](docs/design/items.md) | Carry slots and every item |
| [design/inspector.md](docs/design/inspector.md) | Bureau Inspector AI (Phase 4 draft) |
| [design/bosses.md](docs/design/bosses.md) | Boss arenas and the Shortcut Brute |
| [design/events.md](docs/design/events.md) | Data-driven events and full-screen cutaways (traps, story beats) |
| [design/campaign.md](docs/design/campaign.md) | Chapters, the SLG day, saves, story and side stories |
| [design/ui.md](docs/design/ui.md) | Split-screen layout, portrait, crystal widget |
| [tech/architecture.md](docs/tech/architecture.md) | Engine stack, autoloads, canonical variable names |
| [tech/content-gating.md](docs/tech/content-gating.md) | Full vs. storefront builds, `ContentGate` |
| [tech/room-authoring.md](docs/tech/room-authoring.md), [tech/wall-authoring.md](docs/tech/wall-authoring.md) | Painting rooms, props, walls, wall cameras |
| [DEVELOPMENT_PLAN.md](docs/DEVELOPMENT_PLAN.md) | Phases and what is in scope now |
| [DESIGN_CHECKLIST.md](docs/DESIGN_CHECKLIST.md) | Open questions and the code to-do list. When an item lands, write the rule into its doc and delete the item. |

All numbers are playtest placeholders. `data/BalanceConfig.gd` holds the defaults.

## Design rules

- **Mechanism over rules.** Outcomes come from game state (instability, outfit tier, mana, HP, energy, line of sight). Put thresholds in `BalanceConfig`. Before adding a bespoke timer or special case, ask.
- **Gate presentation, never mechanics.** Every build plays the same. Presenters ask `ContentGate` what to show.
- **Hard escalation (L3+) must stay avoidable** through gameplay.

## Code rules

- **English only** in code, node names, comments, docs and default text. User-facing strings go through `tr("KEY")` with keys in `data/translations.csv`, so `zh_CN`, `zh_TW` and `ja` can be added later without code changes.
- **Data `Resource` scripts are `@tool`** (`BalanceConfig`, `ContentPolicy`, `GameEvent`). Inside the editor, a `.tres` whose script is not `@tool` gets a placeholder script: calling its methods fails, and reading a property the file does not store can crash Godot. The MCP test runner runs inside the editor, so this matters for tests.
- **Statically typed GDScript** for Godot 4: `TileMapLayer`, `CharacterBody2D`, `PointLight2D`, `@export`, `await`. Never use the Godot 3 equivalents.
- **Clean mechanical terms** in code and chat (`instability_gauge`, `outfit_integrity_tier`, `GrabState`, `EscalationLevel`, "surface contact", "hard escalation"). Explicit scenario prose belongs only in the gated localization files. This keeps LLM safety filters (Gemini, Antigravity) from blocking whole responses.
- Edit `.gd` and `.tscn` files directly on disk. Use the Godot AI MCP bridge (`hi-godot/godot-ai`) to run scenes, read logs, inspect the live scene tree and run the test suites in `tests/`.

## Tooling

- **Workstation**: Windows 11 with an NVIDIA GPU. Godot 4.x Standard (not .NET).
- **IDE and MCP**: Google Antigravity or Claude Code, with the Godot AI plugin (enable it under Project Settings > Plugins and click Configure for your client in its dock).
- **Planned addons**: LimboAI, Aseprite Wizard, Dialogue Manager 3, Phantom Camera.
- **Art (Phase 6)**: Aseprite with PixelLab or Retro Diffusion for 32x48 walk and 64x64 encounter sprites; ComfyUI for event art; Krita, Photoshop or Clip Studio for layered portraits.
