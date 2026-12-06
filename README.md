# Dodo

![Dodo's Today view with the day's plan on top](assets/screenshot.png)

Dodo is a small, keyboard-first todo app for macOS, built around the Ivy Lee method. Each evening you pick up to six todos for tomorrow and rank them. The next day you work them in order, and whatever is left carries forward. Everything the app does, a command-line tool called `dodo` does too, so an AI assistant can read and write your todos.

![Planning tomorrow: candidates on the left, the ranked plan on the right](assets/planning.png)

## Why

Dodo replaces Things for me. Before I built it, I looked at how I actually used Things. I had no projects and no checklists, I used deadlines only to mark the day's picks, and I never canceled a todo. What I did need was a daily plan, quick capture from the phone, and a way for Claude to add and sort todos. So Dodo has one date per todo, tags instead of areas, a planning session that doubles as a daily review, and a CLI that covers the whole app.

## Install

Requirements:

- Apple Silicon Mac (M1 or later). There is no Intel build.
- macOS 15 Sequoia or later.

Steps:

1. Download `Dodo-<version>-arm64.zip` from [GitHub Releases](https://github.com/pfinette/dodo/releases).
2. Unzip it and move `Dodo.app` to `/Applications`.
3. Open it once as described below.

The app is not signed with an Apple Developer ID or notarized, so macOS blocks it the first time. On macOS 15 Sequoia and later, right-click → Open no longer bypasses this. Use one of these instead:

- **System Settings.** Open the app once and dismiss the warning. Go to System Settings → Privacy & Security, scroll to the Security section, and click **Open Anyway** next to Dodo. Confirm with your password.
- **Terminal.** Remove the quarantine flag that macOS added when you downloaded the zip:

  ```sh
  xattr -dr com.apple.quarantine /Applications/Dodo.app
  ```

Either step is needed only once. Building from source avoids it entirely.

The `dodo` CLI ships inside the app. To use it from a shell, link it onto your `PATH`:

```sh
ln -s /Applications/Dodo.app/Contents/Resources/dodo ~/.local/bin/dodo
```

## Use

Todos land in the Inbox unless you give them a date or a tag. A dated todo shows in Today on its date and stays there until you finish or move it. Past its date it shows in red how many days it is overdue.

Quick entry (⌃Space, from any app) reads dates and tags as you type:

| Typed | Result |
|---|---|
| `call the bank fri #personal` | Dated Friday, tagged `personal` |
| `draft the intro in 3w` | Dated three weeks out |
| `water the plants every mon` | Repeats each Monday |
| `quote from the roofer ~` | Waiting, check back in a week |
| A pasted URL | The page's title becomes the todo, the URL goes in its notes |

| Key | Action |
|---|---|
| ⌃Space | Quick entry, from any app |
| ⌘N | New todo, or a note in Notes |
| ⌘F, ⌘P | Search, command palette |
| ⌘1 … ⌘9 | Inbox, Today, Scheduled, Anytime, Waiting, Untagged, Notes, Logbook, Trash |
| ↩, Esc | Open the todo's card, close it |
| ⌘K | Complete |
| ⌘⇧K | Mark waiting, or open again |
| ⌘T, ⌘S | Date today, reschedule |
| ⌫, ⌘Z | Delete, undo |
| A tag's letter | Add or remove that tag on the selected todo |
| ⌘⇧I | Plan tomorrow |
| ⌘/ | Every shortcut |

- **Planning.** PLAN or ⌘⇧I opens the session for tomorrow, and a TODAY switch plans today instead. Candidates come in order: today's unfinished picks, tomorrow's todos, overdue ones, the Inbox, then everything else. Each overdue todo needs a decision (today, reschedule, move to Notes, delete) before ⌘↩ commits the plan. The cap of six is soft.
- **Evening prompt.** If Dodo is running and tomorrow has no plan, planning opens on its own at 20:00. Change the time with `defaults write local.dodo planTime 21:30`.
- **Today.** The plan sits on top, numbered, with the next unfinished item highlighted. An item that carries over shows how often it has ("CARRIED 2×").
- **Waiting.** A waiting todo is one where someone else owes the next move. Its date is the check-back date. It sits in the Waiting view and comes back to Today on that date.
- **Tags.** Tags replace projects and areas. Pinned tags get their own view, and FOCUS limits every view to one tag.
- **Notes.** Ideas that aren't todos yet. A note turns into a todo, and back, in one step.
- **Repeats.** Every N days, weeks, months or years, on set weekdays, or one interval after you finish. Only the next instance shows, and missed ones don't pile up.
- **Logbook and Trash.** Done todos stay in the Logbook for 90 days, deleted ones in the Trash for 30.
- Closing the window leaves Dodo running, so ⌃Space and phone capture keep working. Click the Dock icon to bring the window back.

## Phone capture

The iPhone only captures. A Shortcut adds each capture as a reminder to a Reminders list named `Dodo`, iCloud syncs it, and the Mac app imports it into the Inbox and deletes the reminder. The same inline syntax works on the phone. [docs/phone-capture.md](docs/phone-capture.md) has the setup. Dodo asks for Reminders access on its first pull.

## Command line

```sh
dodo                                  # today
dodo add "renew passport feb 1 #personal"
dodo inbox --json
dodo done 4pp9q3
dodo plan set 25fn5s 71f411 kcyq2a    # plan tomorrow
dodo undo                             # undo the last change
```

`dodo --help` lists every command. Every command takes `--json`, every write takes `--dry-run`, and every change is logged with who made it. The CLI writes as `claude` when it runs inside Claude Code, so `dodo log --by claude` shows what an assistant changed and `dodo undo` takes it back. The CLI and the app can run at the same time, and the app updates live.

`dodo import things FILE` imports open todos from Things. `scripts/things/export.js` writes the file.

## Privacy

Your todos live in one SQLite file at `~/.config/dodo/dodo.db`. The first change each day saves a copy to `~/.config/dodo/backups/`, and the last 14 are kept. There is no server, no account and no analytics. Dodo goes online only to fetch the title of a link you paste, and it reads the Reminders list only for phone capture.

## Build from source

Needs Rust (`rustup`) and the Xcode command-line tools (`xcode-select --install`) with Swift 6.

```sh
git clone https://github.com/pfinette/dodo.git
cd dodo
./install.sh --build-only   # builds target/bundle.noindex/Dodo.app
./install.sh                # also installs ~/.local/bin/dodo and /Applications/Werkzeuge/Dodo.app
```

`APPS_DIR=/Applications ./install.sh` installs the app somewhere else. `install.sh` signs the app ad hoc, which is enough to run a copy you built yourself. `cargo test` runs the core's tests, and `swift test --package-path mac` runs the app's.

`mac/run-dev.sh` seeds a scratch database with invented todos and runs the app on it, so development never touches your real data. `DODO_DB` points the CLI and the app at another database, and `DODO_TODAY` pins the date.

## Layout

| Path | Contents |
|---|---|
| `cli/` | Rust crate `dodo`: the database, every rule, the CLI and `dodo serve` |
| `mac/` | Swift app. It draws only and talks to `dodo serve` over stdin and stdout |
| `SPEC.md` | What Dodo does, feature by feature |
| `docs/protocol.md` | The JSON commands the CLI and the app share |
| `docs/decisions.md` | Decision log |
| `docs/phone-capture.md` | Reminders list and iOS Shortcut setup |
| `scripts/things/` | JXA scripts that read Things for the import |
| `mac/assets/icon.swift` | Draws `mac/assets/icon.png` from the dodo head in `dodo.svg` |
| `install.sh` | Builds, signs and installs the app and CLI, or zips them for a release |
| `about.toml`, `about.hbs` | `cargo about` config that generates `THIRD_PARTY_LICENSES` |

## License

Dodo is under the [MIT License](LICENSE). It is provided AS IS, without warranty of any kind. The author accepts no liability for any damage or data loss from using it.

### Notice for binaries

Release binaries include SQLite, which is in the public domain, and Rust crates under the MIT and Unicode licenses. [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES) lists each with its full license text. A copy ships inside the app at `Dodo.app/Contents/Resources/`. To regenerate it after changing dependencies:

```sh
cargo install cargo-about --locked --features cli
cargo about generate about.hbs -o THIRD_PARTY_LICENSES
```
