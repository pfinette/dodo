# CLAUDE.md — Doit

Pascal's personal todo app, built to replace Things for one user. The app is Doit; the CLI is `doit`.

## Status

V1 build in progress. The core (`cli/`) and the app (`mac/`) both run, and `install.sh` installs them. Spec, stack (D20) and look (D25) are decided.

## Files

| Path | What |
|---|---|
| `SPEC.md` | Feature spec. The source of truth for behavior |
| `docs/decisions.md` | Decision log and open questions |
| `docs/plan.md` | Stack, architecture and design proposal |
| `docs/protocol.md` | The core's JSON commands, shared by the CLI and the app |
| `docs/phone-capture.md` | Reminders list and iOS Shortcut setup |
| `cli/` | Rust crate `doit`: library, CLI and `doit serve`. All logic lives here |
| `mac/` | Swift package for Doit.app. Draws only, talks to `doit serve` |
| `mac/run-dev.sh` | Seeds `scratch/dev.db` with invented data and runs the app on it |
| `install.sh` | Builds both and installs `~/.local/bin/doit` and `/Applications/Werkzeuge/Doit.app`. `--zip` writes the release zip |
| `assets/` | README screenshots, taken from `mac/run-dev.sh` data |
| `docs/mockups/` | HTML mockups of the main screens |
| `scripts/things/` | JXA scripts that read Things. `export.js` feeds `doit import things` |

## Rules

- **Read `SPEC.md` first.** Answer spec questions from it before asking Pascal.
- **Log decisions.** When Pascal settles an open question, move it to the decided table in `docs/decisions.md` and update `SPEC.md` in the same change.
- **Docs move with code.** A change to a command or a screen updates `SPEC.md`.
- **Keep Claude's guide current.** `~/Werkstatt/reference/doit.md` tells Claude in every other session how to use Doit. A change to a command, view, tag, rule or behavior updates it in the same session. It lives outside the repo, so it never goes into a commit.
- **Things access.** The Things MCP server is blocked by macOS privacy settings. Read Things with the scripts in `scripts/things/` (`osascript -l JavaScript scripts/things/snapshot.js`). AppleScript can't see repeat rules or checklists.
- **Personal data stays out of git.** Things snapshots hold personal data. Write them to `scratch/`, which is gitignored.
- **Never the real database in tests or screenshots.** Set `DOIT_DB` to a file in `scratch/`. `DOIT_TODAY` pins the date and `DOIT_NO_FETCH` skips page-title fetches.
- **Commands change in one place.** A new or changed command updates `cli/src/cmd.rs`, `docs/protocol.md` and, if the app uses it, `mac/Sources/Doit/Model.swift`.
- **Design language.** The GUI follows the `hardware-ui` skill's flat form, which Doit defined. The window has no faceplate and is all screen, Paper (`#F8F8F5`) in light mode and graphite in dark (D25, D33, SPEC 3.14). Tokens are in `docs/plan.md` §3.1 and `Theme.swift`, and the window lives in `MainWindow.swift`. A change to Doit's look updates the skill's flat form too.
