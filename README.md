# Dodo

> I built Dodo for my own use. It has no releases, no support and no roadmap. Fork it freely.

![Dodo's Today view with the day's plan on top](assets/screenshot.png)

Dodo is a small, keyboard-first todo app for macOS, built around the Ivy Lee method. Each evening you pick up to six todos for tomorrow and rank them. The next day you work them in order, and whatever is left carries forward. Everything the app does, a command-line tool called `dodo` does too, so an AI assistant can read and write your todos.

![Planning tomorrow: candidates on the left, the ranked plan on the right](assets/planning.png)

![The week: meetings and todos by day, undated todos on a shelf below](assets/week.png)

## Why

Dodo replaces Things for me. Before I built it, I looked at how I actually used Things. I had no projects and no checklists, I used deadlines only to mark the day's picks, and I never canceled a todo. What I did need was a daily plan, quick capture from the phone, and a way for Claude to add and sort todos. So Dodo has one date per todo, tags instead of areas, a planning session that doubles as a daily review, and a CLI that covers the whole app.

## Install

Dodo is build-only. There is no download, so you build it on your own Mac as [Build from source](#build-from-source) describes. It needs macOS 15 Sequoia or later and is built and tested on Apple Silicon.

`./install.sh` puts `Dodo.app` in `/Applications/Werkzeuge` and the `dodo` CLI in `~/.local/bin`. A copy you build yourself opens without a Gatekeeper warning.

## Use

Todos land in the Inbox unless you give them a date or a tag. A dated todo shows in Today on its date and stays there until you finish or move it. Past its date it shows how many days it is late.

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
| ⌘1 … ⌘9 | Inbox, Today, Anytime, Waiting, Scheduled, Notes, Untagged, Logbook, Trash |
| ↩, Esc | Open the todo's card, close it |
| ⌘K | Complete |
| ⌘⇧K | Mark waiting, or open again |
| ⌘T, ⌘S | Date today, reschedule |
| ⌫, ⌘Z | Delete, undo |
| A tag's letter | Add or remove that tag on the selected todo |
| ⌘⇧I | Plan tomorrow |
| ⌘0 | The week |
| ⌘J | The project table |
| ⌘/ | Every shortcut |

- **Planning.** Plan or ⌘⇧I opens the session for tomorrow, and a Today switch plans today instead. Candidates come in order: today's unfinished picks, tomorrow's todos, overdue ones, the Inbox, then everything else. Overdue todos can take a decision on the spot (today, reschedule, move to Notes, delete), and ⌘↩ commits the plan. The cap of six is soft.
- **Evening prompt.** If Dodo is running and tomorrow has no plan, planning opens on its own at 20:00. Change the time with `defaults write local.dodo planTime 21:30`.
- **Today.** The plan sits on top, numbered, with the next unfinished item bold on a yellow highlighter swipe. Done steps are struck through. An item that carries over shows how often it has ("carried 2×").
- **Week.** Week or ⌘0 opens the week in its own window, with meetings and todos by day. Drag a todo to another day to change its date, or to the shelf below to clear it. ⌘[ and ⌘] move between weeks, and a past day shows what you finished.
- **Projects.** Projects or ⌘J opens a table with a card per project. Pick one for now, up to three for today and five for the week, by dragging or with 1, 2, 3 and 0. Now and Today clear overnight, and Monday clears the table. Cards you leave alone fade after two weeks, and after 30 days they ask to be kept or killed. A card holds no todos.
- **Waiting.** A waiting todo is one where someone else owes the next move. Its date is the check-back date. It sits in the Waiting view and comes back to Today on that date.
- **Tags.** Tags group todos in place of projects and areas. Pinned tags get their own view, and focus limits every view to one tag.
- **Notes.** Ideas that aren't todos yet. A note turns into a todo, and back, in one step.
- **Repeats.** Every N days, weeks, months or years, on set weekdays, or one interval after you finish. Only the next instance shows, and missed ones don't pile up.
- **Logbook and Trash.** Done todos stay in the Logbook for 90 days, deleted ones in the Trash for 30.
- The main window opens in the top right corner of the main screen each time.
- Closing the window leaves Dodo running, so ⌃Space and phone capture keep working. Click the Dock icon to bring the window back.

## Phone capture

The iPhone only captures. A Shortcut posts each capture to a topic on your own [ntfy](https://ntfy.sh) server, and the Mac app streams the topic and drops each capture into the Inbox within a second or two. A Mac that was asleep or closed picks up what it missed when it wakes. Offline, the Shortcut leaves the capture as a text file in the iCloud Drive folder `Dodo`, which the app imports when iCloud syncs it. The same inline syntax works on the phone. [docs/phone-capture.md](docs/phone-capture.md) has the setup.

## Calendar

Dodo can show your day's meetings from Google Calendar as a day scale in Today, in planning and in the week, with the open time they leave between 9:00 and 17:00. A red pointer marks the time now. It only reads the calendar. Clicking a meeting opens its call link. Events in Google's graphite color count as routine and draw as thin grey bars.

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project and enable the **Google Calendar API**.
2. Set up the OAuth consent screen. On Google Workspace choose **Internal**. On a personal account choose **External** and add yourself as a test user, which makes Google ask for a new sign-in every 7 days.
3. Create an **OAuth client ID** of type **Desktop app** and save its JSON file as `~/.config/dodo/google.json`.
4. Run `dodo agenda --login`.

The sign-in lives in the Keychain item `dodo-calendar`. Delete that item to sign out.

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

Your todos live in one SQLite file at `~/.config/dodo/dodo.db`. The first change each day saves a copy to `~/.config/dodo/backups/`, and the last 14 are kept. There is no account and no analytics. Dodo goes online only to fetch the title of a link you paste, to read your Google Calendar if you sign in, and to read phone captures from your ntfy topic and the `Dodo` folder in iCloud Drive.

## Build from source

Needs Rust (`rustup`) and the Xcode command-line tools (`xcode-select --install`) with Swift 6.

```sh
git clone https://github.com/pfinette/dodo.git
cd dodo
./install.sh --build-only   # builds target/bundle.noindex/Dodo.app
./install.sh                # also installs ~/.local/bin/dodo and /Applications/Werkzeuge/Dodo.app
```

`APPS_DIR=/Applications ./install.sh` installs the app somewhere else. `install.sh` signs the app ad hoc, which is enough to run a copy you built yourself. `cargo test` runs the core's tests, and `swift test --package-path mac` runs the app's.

`mac/run-dev.sh` seeds a scratch database with invented todos and runs the app on it, so development never touches your real data. `DODO_DB` points the CLI and the app at another database, `DODO_TODAY` pins the date and `DODO_NOW=HH:MM` pins the time. `DODO_AGENDA` names a calendar file to read in place of Google. `DODO_OPEN=plan|week|projects|search|palette` opens that window at launch and `DODO_APPEARANCE=light|dark` pins the appearance. The screenshots come from this setup.

## Layout

| Path | Contents |
|---|---|
| `cli/` | Rust crate `dodo`: the database, every rule, the CLI and `dodo serve` |
| `mac/` | Swift app. It draws only and talks to `dodo serve` over stdin and stdout |
| `SPEC.md` | What Dodo does, feature by feature |
| `docs/protocol.md` | The JSON commands the CLI and the app share |
| `docs/decisions.md` | Decision log |
| `docs/phone-capture.md` | ntfy topic, iCloud Drive backup folder and iOS Shortcut setup |
| `scripts/things/` | JXA scripts that read Things for the import |
| `mac/assets/icon.svg` | App icon source. `icon.png` is its 1024 px render, made with the hardware-ui `render_icon.swift` |
| `install.sh` | Builds, signs and installs the app and CLI |
| `about.toml`, `about.hbs` | `cargo about` config that generates `THIRD_PARTY_LICENSES` |

## License

Dodo is under the [MIT License](LICENSE). It is provided AS IS, without warranty of any kind. The author accepts no liability for any damage or data loss from using it.

### Third-party code

A build includes SQLite, which is in the public domain, and Rust crates under the MIT and Unicode licenses. [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES) lists each with its full license text. `install.sh` copies it into the app at `Dodo.app/Contents/Resources/`. To regenerate it after changing dependencies:

```sh
cargo install cargo-about --locked --features cli
cargo about generate about.hbs -o THIRD_PARTY_LICENSES
```
