# CLAUDE.md — Dodo

Pascal's personal todo app, built to replace Things for one user. The app is Dodo; the CLI is `dodo`.

## Status

V1 build in progress. The core (`cli/`) and the app (`mac/`) both run, and `install.sh` installs them. Spec, stack (D20) and look (D52) are decided.

## Files

| Path | What |
|---|---|
| `SPEC.md` | Feature spec. The source of truth for behavior |
| `docs/decisions.md` | Decision log and open questions |
| `docs/plan.md` | Stack, architecture and design proposal |
| `docs/protocol.md` | The core's JSON commands, shared by the CLI and the app |
| `docs/phone-capture.md` | ntfy topic, iCloud Drive backup folder and iOS Shortcut setup |
| `cli/` | Rust crate `dodo`: library, CLI and `dodo serve`. All logic lives here |
| `mac/` | Swift package for Dodo.app. Draws only, talks to `dodo serve` |
| `mac/run-dev.sh` | Seeds `scratch.noindex/dev.db` with invented data and runs the app on it |
| `install.sh` | Builds both and installs `~/.local/bin/dodo` and `/Applications/Werkzeuge/Dodo.app` |
| `assets/` | README screenshots, taken from `mac/run-dev.sh` data |
| `docs/mockups/` | HTML mockups of the main screens |
| `scripts/things/` | JXA scripts that read Things. `export.js` feeds `dodo import things` |

## Rules

- **Read `SPEC.md` first.** Answer spec questions from it before asking Pascal.
- **Log decisions.** When Pascal settles an open question, move it to the decided table in `docs/decisions.md` and update `SPEC.md` in the same change.
- **Docs move with code.** A change to a command or a screen updates `SPEC.md`.
- **Keep Claude's guide current.** `~/Werkstatt/reference/dodo.md` tells Claude in every other session how to use Dodo. A change to a command, view, tag, rule or behavior updates it in the same session. It lives outside the repo, so it never goes into a commit.
- **Things access.** The Things MCP server is blocked by macOS privacy settings. Read Things with the scripts in `scripts/things/` (`osascript -l JavaScript scripts/things/snapshot.js`). AppleScript can't see repeat rules or checklists.
- **Personal data stays out of git.** Things snapshots hold personal data. Write them to `scratch.noindex/`, which is gitignored.
- **Never the real database in tests or screenshots.** Set `DODO_DB` to a file in `scratch.noindex/`. `DODO_TODAY` pins the date and `DODO_NO_FETCH` skips page-title fetches. `DODO_AGENDA` names a file to read in place of Google Calendar, and `DODO_APPEARANCE=light|dark` pins the appearance.
- **Commands change in one place.** A new or changed command updates `cli/src/cmd.rs`, `docs/protocol.md` and, if the app uses it, `mac/Sources/Dodo/Model.swift`.
- **Design language.** Less, but better (D52). One typeface, warm greys, a red pointer for now on the day scale and a yellow highlighter behind the next step (D64). Nothing else takes a color, except the cards in the Projects window (D68). The rules, tokens and measures are in `docs/plan.md` §3.1, the tokens in `Theme.swift`. Dodo left the `hardware-ui` flat form, so that skill no longer decides its look.
- **App icon.** `mac/assets/icon.svg` is the source and `mac/assets/icon.png` its render. Make the SVG with `~/Werkstatt/reference/hardware-ui/scripts/phosphor_icon.py` and render with `swift ~/Werkstatt/reference/hardware-ui/scripts/render_icon.swift mac/assets/icon.svg mac/assets/icon.png 1024`.
