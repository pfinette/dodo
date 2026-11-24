# CLAUDE.md — WOPR

Pascal's personal todo app, built to replace Things for one user. The app is WOPR; the CLI is `wopr`.

## Status

Spec phase. No code yet. Design, stack and implementation come after `SPEC.md` settles.

## Files

| Path | What |
|---|---|
| `SPEC.md` | Feature spec. The source of truth for behavior |
| `docs/decisions.md` | Decision log and open questions |
| `scripts/things/` | JXA scripts that read Things through AppleScript |

## Rules

- **Read `SPEC.md` first.** Answer spec questions from it before asking Pascal.
- **Log decisions.** When Pascal settles an open question, move it to the decided table in `docs/decisions.md` and update `SPEC.md` in the same change.
- **Docs move with code.** A change to a command or a screen updates `SPEC.md`.
- **Things access.** The Things MCP server is blocked by macOS privacy settings. Read Things with the scripts in `scripts/things/` (`osascript -l JavaScript scripts/things/snapshot.js`). AppleScript can't see repeat rules or checklists.
- **Personal data stays out of git.** Things snapshots hold personal data. Write them to `scratch/`, which is gitignored.
- **Never the real database in tests or screenshots.** Once a database exists, tests use a copy.
- **Design language.** The GUI follows the `hardware-ui` skill unless Pascal picks another look.
