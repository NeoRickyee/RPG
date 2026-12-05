# Agent Guide

A Godot 4 tactical stealth RPG with a light life-sim layer. The current milestone is a playable combat demo in graybox (Phase 2). To build a feature, start with [DEVELOPMENT_PLAN.md](docs/DEVELOPMENT_PLAN.md) and the system doc below; the docs in `docs/design/` are the spec. Read [overview.md](docs/design/overview.md) for the design goal, and when a spec is silent or two rules conflict.

## Where things are

Each rule is written in one place. Change it there, not in a summary.

| Read this | When you work on |
|---|---|
| [design/overview.md](docs/design/overview.md) | Design goal, premise, pillars, and how to decide when a spec is silent |
| [design/mana.md](docs/design/mana.md) | Mana and instability formulas, outfit tiers, Peak, the crystal |
| [design/stealth.md](docs/design/stealth.md) | Grid, ticks and energy, vision, low cover, scent, detection, noise |
| [design/combat.md](docs/design/combat.md) | Damage, fight or pin, target priority, pins, rescue, fail-forward |
| [design/heroine.md](docs/design/heroine.md) | Heroine stances, follow leash, Dash-Strike, `[Hold Close]` |
| [design/items.md](docs/design/items.md) | Carry slots and every item |
| [design/inspector.md](docs/design/inspector.md) | Bureau Inspector AI (Phase 4 draft) |
| [design/bosses.md](docs/design/bosses.md) | Boss arenas and the Shortcut Brute |
| [design/events.md](docs/design/events.md) | Data-driven events and full-screen cutaways (traps, story beats) |
| [design/campaign.md](docs/design/campaign.md) | Chapters, the SLG day, saves, story and side stories |
| [design/ui.md](docs/design/ui.md) | Split-screen layout, portrait, crystal widget |
| [tech/architecture.md](docs/tech/architecture.md) | Engine stack, autoloads, canonical names and game terms |
| [tech/content-gating.md](docs/tech/content-gating.md) | Full vs. storefront builds, `ContentGate` |
| [tech/room-authoring.md](docs/tech/room-authoring.md), [tech/wall-authoring.md](docs/tech/wall-authoring.md) | Painting rooms, props, walls, wall cameras |
| [DEVELOPMENT_PLAN.md](docs/DEVELOPMENT_PLAN.md) | Phases and what is in scope now |
| [CODE_STRUCTURE_CHECKLIST.md](docs/CODE_STRUCTURE_CHECKLIST.md) | Refactors that make the code easier to read and extend. Delete an item when it lands. |
| [DESIGN_CHECKLIST.md](docs/DESIGN_CHECKLIST.md) | Open questions and the code to-do list. When an item lands, write the rule into its doc and delete the item. |

All numbers are playtest placeholders. `BalanceConfig` holds the rules' defaults, one group per system in `scripts/balance/`; what differs per kind of enemy is in its file in `data/enemies/`, and an item's own numbers are in its file in `data/items/`.

## Design rules

The pillars in [overview.md](docs/design/overview.md) apply to every change, especially: outcomes come from game state with thresholds in `BalanceConfig`, hard escalation stays avoidable, and builds gate presentation, never mechanics ([content-gating.md](docs/tech/content-gating.md)).

## Code rules

- **English only** in code, node names, comments, docs and default text. User-facing strings go through `tr("KEY")` with keys in `data/translations.csv`, so `zh_CN`, `zh_TW` and `ja` can be added later without code changes.
- **Data `Resource` scripts are `@tool`** (`BalanceConfig` and its groups, `ControlSettings`, `ContentPolicy`, `StoryEvent`, `StoryCondition`, `StoryEffect`, `EnemyType`, `Item`). Inside the editor, a `.tres` whose script is not `@tool` gets a placeholder script: calling its methods fails, and reading a property the file does not store can crash Godot.
- **Statically typed GDScript** for Godot 4: `TileMapLayer`, `CharacterBody2D`, `PointLight2D`, `@export`, `await`. Never use the Godot 3 equivalents.
- **Clean mechanical terms** in code and chat (`instability_gauge`, `outfit_integrity_tier`, `GrabState`, `EscalationLevel`, "surface contact", "hard escalation"). Explicit scenario prose belongs only in the gated localization files. This keeps LLM safety filters (Gemini, Antigravity) from blocking whole responses.
- Edit `.gd` and `.tscn` files directly on disk. Use the Godot AI MCP bridge (`hi-godot/godot-ai`) to run scenes, read logs, and inspect the live scene tree.
- Tests are GUT suites in `tests/`, one file per class and one behaviour per test, named as a sentence (`test_a_blocked_step_costs_no_time`). A test that needs a combat extends `tests/SimTest.gd` and draws its room and units with `scene([...])`; arrange a combat through the helpers there, not through the sim's fields or by coordinate. Run them all headless from the project folder with `<godot> --headless --path . -s addons/gut/gut_cmdln.gd -gexit` (settings in `.gutconfig.json`), or from the GUT panel in the editor; `.github/workflows/tests.yml` runs them on every push. After adding a script with a new `class_name`, register it before running tests: open the editor once, or run `<godot> --headless --path . --import` under a timeout (it finishes the import but does not exit while the Godot AI plugin is enabled).
- **Delete what a change makes unused** in the same change: old helpers, flags, constants, tests of removed code and the docs that describe them. Git keeps the history.

## Tooling

- **Workstation**: Windows 11 with an NVIDIA GPU. Godot 4.7.2 Standard (not .NET).
- **Godot binary** (`<godot>` above): `D:\RPG\Godot_v4.7.2-stable_win64_console.exe` for the command line (it prints to the terminal), `D:\RPG\Godot_v4.7.2-stable_win64.exe` for the editor.
- **IDE and MCP**: Google Antigravity or Claude Code, with the Godot AI plugin (enable it under Project Settings > Plugins and click Configure for your client in its dock).
- **Addons**: GUT, the Godot AI plugin and LimboAI 1.8.1 (GDExtension from the Asset Library, in `addons/limboai/`; it loads by itself and is not listed under Plugins). Enemy AI is a LimboAI behavior tree per kind in `ai/trees/`, built from the tasks in `ai/tasks/`; use LimboAI only as its documentation describes. Planned: Aseprite Wizard, Dialogue Manager 3, Phantom Camera.
- **Art (Phase 6)**: Aseprite with PixelLab or Retro Diffusion for 32x48 walk and 64x64 encounter sprites; ComfyUI for event art; Krita, Photoshop or Clip Studio for layered portraits.
