# autohotkey-tools

**AutoHotkey v2 scriptlet depot** — 68 `.ahk` utilities, widgets, games and pranks, served through a local HTTP bridge with a live web dashboard. Sibling to [autohotkey-linter](../autohotkey-linter) (AST-based v2 linter with auto-fix) and consumed by [autohotkey-mcp](../autohotkey-mcp).

> 📖 **[Installation Guide](INSTALL.md)** — quick start, manual setup, and troubleshooting

## This is not just a script library — ask Claude to build you something

The point of this depot isn't only "browse and run 68 existing scripts." Through [autohotkey-mcp](../autohotkey-mcp)'s `generate_scriptlet` tool, you can ask an AI assistant to **write a new one for you**, and it becomes a real, launchable entry in this dashboard. For example:

> "Make me an AHK shogi game and wire it into the AHK starter dashboard."

> "Make a useful little helper popup for working in Blender."

What actually happens:
1. `generate_scriptlet(prompt)` writes the new script to `scriptlets/ai_generated/` (sandboxed — never touches the live catalog directly).
2. You (or Claude, if asked) review it — run `just lint-ahk` against it, try it standalone.
3. **"Wiring it in"** means moving it from `ai_generated/` into `scriptlets/` and registering it in `metadata.json` (name, category, hotkeys, description). Call `scriptlet_ops(operation="promote", script_id=...)` in `autohotkey-mcp` — it auto-fixes the silent-exit persistence bug, blocks on hotkey collisions and real lint errors (both overridable with `force=True`), and does the registration for you.
4. Once registered, it shows up in the dashboard like any other scriptlet — searchable, launchable, stoppable, no restart needed (the bridge live-scans `scriptlets/`).

This is the actual value proposition: a standing target you can keep pointing an AI assistant at to grow, not a fixed collection you're stuck with.

## Quick Start

```powershell
git clone https://github.com/sandraschi/autohotkey-tools
cd autohotkey-tools
just dash
```

`just dash` starts the bridge if it isn't running and opens the dashboard at **`http://127.0.0.1:10764/dashboard`** — browse by category, search, launch and stop scriptlets from the browser.

Manual alternative:
```powershell
.\start.bat
# or:
.\start_dashboard.ps1
```

## OpenCode helpers

Two scripts for driving OpenCode from Windows over RustDesk + iPad touch, where the scrollbar is a few px wide and unhittable. The scroll strip also follows the focused Cursor or Antigravity window:

* `scriptlets/ipad_scroll_widget.ahk` (v1.7.14) - 48px always-on-top touch strip. On OpenCode, Cursor, and Antigravity the arrows, Top, and End scroll with a real mouse wheel aimed at the middle of that window, then the cursor is put back. A terminal still uses key mode (`^!k`): PgUp/Up/Down/PgDn via `SendKey`, Top/End via the configured key burst. Copy/Paste go through the target-activate channel. Cfg opens the rail config window. Menu toggles the wide labeled quick-launch rail, bottom-aligned: AHK dashboard, files, fleet launcher (starts it when the page is down), sandraschi.com, Claude, Antigravity, export current chat to MD and open it in Notepad++ (starts the API when it is down), OC webapp with auto-start, OC stack start, DevCraft (brings the open window forward, or starts it and maximizes the new one). The rail is edited in a built-in AHK config window and persisted to `scroll_widget.ini`. Hotkeys: `^!s` toggle, `^!w` pick target, `^!m` snap to the focused OpenCode, Cursor, or Antigravity window, `^!k` wheel/key mode, `^!a` auto-hide, `^!q` quick rail, `^!e` export chat MD, `^!o` rail config. Position/mode/alpha persist in `scriptlets/scroll_widget.ini`. The rail is sized from the window DPI so all ten buttons fit. Frame is transparency-keyed out, buttons stay opaque.
* `scriptlets/opencode_typo_watcher.ahk` - keystroke autocorrect scoped to the OpenCode desktop (`opencode-desktop.exe`, older installs `OpenCode.exe`). `teh` -> `the`, plus a personal typo list.

Run (AutoHotkey v2 required):

```powershell
# single script, no dashboard needed:
.\RunScriptlet.bat ipad_scroll_widget.ahk
.\RunScriptlet.bat opencode_typo_watcher.ahk
# stop:
.\StopScriptlet.bat ipad_scroll_widget.ahk
```

or `just dash` and launch/stop them from the dashboard.

## What's here

| Path | Description |
|------|-------------|
| `ScriptletCOMBridge.ahk` | HTTP bridge on **:10764** — `/scriptlets` (live directory scan), `/run/:name`, `/stop/:name`, `/status`, `/dashboard` |
| `dashboard.html` | Web UI, talks to the bridge live — no build step |
| `scriptlets/` | 68 AHK v2 scripts (one `metadata.json` entry per scriptlet: hotkeys, category, priority) |
| `scriptlets/_archive/` | Superseded drafts and test scratch files, kept for history, excluded from the dashboard |
| `scriptlets/v1/` | Unmigrated AHK v1 scripts, excluded from the dashboard and depot scans |
| `scriptlets/ai_generated/` | Sandbox for MCP-generated scripts — review before promoting |
| `utils/linter_headless.ahk` | Headless static analyzer with `--fix` mode (see also the standalone [autohotkey-linter](../autohotkey-linter) CLI) |
| `docs/` | Syntax references, v1→v2 migration guides, bugbash reports (20+ files, not yet indexed) |
| `justfile` | `just dash` / `lint-ahk` / `lint-fix` / `scan-compat` / `kill-ahk` / `start` |

### Three launchers, one recommended path

There are three separate launcher UIs in this repo, from different points in its history:

- **`dashboard.html` (via the bridge, port 10764)** — current, recommended. Live-scans `scriptlets/`, reads `metadata.json` for descriptions, category filtering, search, run/stop from the browser. Cards/list view toggle, A–Z sort (both persist across reloads), command palette (Ctrl+K), and a searchable Help center (F1) documenting AHK v2, both repos, and every fixed gotcha.
- **`scriptlets/ScriptletLauncher.ahk`** — tray-resident AHK GUI, auto-starts, tabbed categories. Registered in the catalog.
- **`scriptlets/ahk_launcher.ahk`** — lightweight searchable popup (`Ctrl+Alt+A`). Registered in the catalog.
- **`scriptlet_launcher_v2.ahk`** (repo root, ~2965 lines, Sept 2025) — the original monolithic launcher with a hardcoded item list, predates the bridge/dashboard/catalog system entirely. Legacy; not wired into `metadata.json`.
- **`launcher_enhanced.html`** — older enhanced variant with hardcoded description/category maps; misses scriptlets added since. Legacy; use the dashboard.

If you're picking one, use the dashboard. The two in-AHK launchers overlap and haven't been consolidated yet.

## Scriptlet categories (registered in `metadata.json`)

- **games** — Chess, Pong, Tetris, Frogger, Pac-Man, Q\*bert, Sudoku, Puzzle (15-tile), Wordle/Anagrams/Hangman, Snake, Mini arcade, Game popup
- **productivity** — Clipboard managers, window snapping/management, quick notes, quick launch, text/macro expansion, prompt snippets
- **system** — System monitor(s), cleanup robot, security warnings, system shortcuts
- **development** — Git repo manager, code formatter, MCP scaffolding/dev-cycle tools, AHK debug helper
- **automation** — Macro recorder/editor, visual workflow builder
- **fun** — Classic and corporate pranks, ambient sounds
- **widgets** — iPad scroll widget
- **ai** — Ollama chatbot, AI code assistant

Run `just lint-ahk` to check the whole depot against the fleet AHK v2 standard (see `mcp-central-docs/standards/rules/autohotkey_v2_standard.md`).

## Games in AHK (yes, really)

A dozen real-time games run as dependency-free `.ahk` scripts — no engine,
no runtime beyond AutoHotkey v2 itself. Arcade originals render through a
GDI+ backbuffer (`scriptlets/lib/GdipHelper.ahk`: offscreen bitmap +
BitBlt at 60fps-style timer ticks), board games are native Gui controls.
All of them launch from the Scriptlet Launcher's **Games** tab.

| Game | File | How it plays |
|---|---|---|
| Chess vs Stockfish | `chess_stockfish.ahk` | You play White. Strength list under the board: 0 Beginner (Elo 1320) to 20 Full (Elo 3190). Default 10 Club, Elo 2255, strength cap on. Full turns the cap off and thinks for one second. Help (also `F1`) opens a note in Gabriola and Segoe Script: the engine, the strength list, and the genealogy. `^#c` opens, `n` new game. Needs `stockfish.exe` beside the script. |
| Pong | `classic_pong.ahk` | Mouse or arrow keys |
| Tetris | `tetris_classic.ahk` | Arrow keys, P pause, R restart |
| Frogger | `classic_frogger.ahk` | Arrow keys, animated road |
| Pac-Man | `pacman_classic.ahk` | Arrow keys, Space start |
| Q\*bert | `qbert_game.ahk` | Arrow keys / hop to change tiles |
| Sudoku | `sudoku.ahk` | Click a cell, type a digit |
| 15-Puzzle | `PuzzleGame.ahk` | Click tiles next to the gap |
| Wordle / Anagrams / Hangman | `word_games.ahk` | Type on your keyboard (`^#w` toggles) |
| Mini arcade | `mini_games_collection.ahk` | Reaction timer, number guess |
| Game popup | `game_starter_popup.ahk` | Compact two-column launcher (`Ctrl+Win+P`) |

New games are welcome and cheap to add: copy `classic_frogger.ahk` as a
template (game logic + `GdipHelper` blit loop are cleanly separated), register
the file in `scriptlets/metadata.json`, add one button to the launcher's
Games tab. See `scriptlets/BUGS_FIXED.md` for the AHK v2 pitfalls this
depot has already paid for (dead `#Include`, v1 `Add*` methods, silent
`OnEvent` failures) so you don't pay them again.

## Integration with autohotkey-mcp

`autohotkey-mcp` reads this depot directly. If you clone it as a sibling of `autohotkey-mcp` (`../autohotkey-tools`), it's found automatically — no configuration needed. Otherwise, point it explicitly:

```
AUTOHOTKEY_SCRIPT_DEPOT=C:\path\to\autohotkey-tools
AUTOHOTKEY_BRIDGE_URL=http://127.0.0.1:10764
```

When the bridge is running, `list_scriptlets` / `run_scriptlet` / `stop_scriptlet` go through it. When it's not, `autohotkey-mcp` scans `scriptlets/` directly and launches AHK via subprocess.

## Port

`10764` — ScriptletCOMBridge HTTP server. Registered in `mcp-central-docs/operations/WEBAPP_PORTS.md`. (Historical note: this used to be 10744, migrated 2026-08-27 due to a collision with `openclaw-molt-mcp` — as of 2026-09-22 all internal references are consistent on 10764.)

## Requirements

- AutoHotkey v2.0+ — [autohotkey.com](https://www.autohotkey.com/)
- Windows 10/11
- PowerShell 5+

## Security

AHK scripts have full desktop access. Only run trusted scripts. Review `ai_generated/` output before executing.

The in-repo **Security Guide** (`security_guide_pro.ahk`, dashboard Utilities tab) is complete: Overview, Limitations (no sandbox, AV flags, UAC/UIPI, compiled scripts leak secrets), Best Practices (read-first, least privilege, no secrets in scripts), Emergency (kill chain, persistence spots, credential rotation), and AI Safety (sandboxed generation, promote checklist, prompt injection). Tab content lives in `docs/security_topics/*.md`.

## Known gaps

- `just bootstrap` references `uv sync`/`pre-commit` — there's no `pyproject.toml` or `.pre-commit-config.yaml` in this repo; that recipe doesn't currently work.
- No CI/CD pipeline.
- See [ASSESSMENT.md](ASSESSMENT.md) for the current full status.

## License

MIT
