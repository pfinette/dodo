# CLAUDE.md — WOPR

Pascal's personal todo app, built to replace Things for one user. The app is WOPR; the CLI is `wopr`.

## Status

V1 build in progress. The core (`cli/`) and the app (`mac/`) both run; nothing is installed yet. Spec, stack (D20) and look (D25) are decided.

## Files

| Path | What |
|---|---|
| `SPEC.md` | Feature spec. The source of truth for behavior |
| `docs/decisions.md` | Decision log and open questions |
| `docs/plan.md` | Stack, architecture and design proposal |
| `docs/protocol.md` | The core's JSON commands, shared by the CLI and the app |
| `docs/phone-capture.md` | Storage Box and iOS Shortcut setup |
| `cli/` | Rust crate `wopr`: library, CLI and `wopr serve`. All logic lives here |
| `mac/` | Swift package for WOPR.app. Draws only, talks to `wopr serve` |
| `mac/run-dev.sh` | Seeds `scratch/dev.db` with invented data and runs the app on it |
| `install.sh` | Builds both and installs `~/.local/bin/wopr` and `/Applications/WOPR.app` |
| `docs/mockups/` | HTML mockups of the main screens |
| `scripts/things/` | JXA scripts that read Things. `export.js` feeds `wopr import things` |

## Rules

- **Read `SPEC.md` first.** Answer spec questions from it before asking Pascal.
- **Log decisions.** When Pascal settles an open question, move it to the decided table in `docs/decisions.md` and update `SPEC.md` in the same change.
- **Docs move with code.** A change to a command or a screen updates `SPEC.md`.
- **Things access.** The Things MCP server is blocked by macOS privacy settings. Read Things with the scripts in `scripts/things/` (`osascript -l JavaScript scripts/things/snapshot.js`). AppleScript can't see repeat rules or checklists.
- **Personal data stays out of git.** Things snapshots hold personal data. Write them to `scratch/`, which is gitignored.
- **Never the real database in tests or screenshots.** Set `WOPR_DB` to a file in `scratch/`. `WOPR_TODAY` pins the date and `WOPR_NO_FETCH` skips page-title fetches.
- **Commands change in one place.** A new or changed command updates `cli/src/cmd.rs`, `docs/protocol.md` and, if the app uses it, `mac/Sources/WOPR/Model.swift`.
- **Design language.** The GUI follows the `hardware-ui` skill, with one exception. In light mode the screens are Paper (`#F8F8F5`), not dark (D25). Tokens are in `docs/plan.md` §3.1. The compact layout (SPEC 3.14) drops the faceplate, so the window is all screen. It lives in `CompactWindow.swift`, and `Layout.compact` switches the list's title rows.
