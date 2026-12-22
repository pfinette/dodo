# Dodo

> I built Dodo for my own use. It has no releases, no support and no roadmap. Fork it freely.

![Dodo's Today view with the ranked todos on top](assets/screenshot.png)

Dodo is a small, keyboard-first todo app for macOS, built around the Ivy Lee method. You press 1 to 6 on the todos that matter today and work them in order. Everything the app does, a command-line tool called `dodo` does too, so an AI assistant can read and write your todos.

![The GYSHIDO list: the first project large, the rest below](assets/gyshido.png)

![The week: meetings and todos by day, undated todos on a shelf below](assets/week.png)

## Why

Dodo replaces Things for me. Before I built it, I looked at how I actually used Things. I had no projects and no checklists, I used deadlines only to mark the day's picks, and I never canceled a todo. What I did need was a ranked day, quick capture from the phone, and a way for Claude to add and sort todos. So Dodo has one date per todo, tags instead of areas, ranks for today, and a CLI that covers the whole app.

## Install

Dodo is build-only. There is no download, so you build it on your own Mac as [Build from source](#build-from-source) describes. It needs macOS 15 Sequoia or later and is built and tested on Apple Silicon.

`./install.sh` puts `Dodo.app` in `/Applications/Werkzeuge` and the `dodo` CLI in `~/.local/bin`. A copy you build yourself opens without a Gatekeeper warning.

## Use

A new todo shows at the end of Today until you date it, tag it or finish it. A dated todo shows in Today on its date and stays there until you finish or move it. Past its date it shows how many days it is late.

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
| ⌘N | New todo, or a project in GYSHIDO |
| ⌘F, ⌘P | Search, command palette |
| ⌘1 … ⌘3 | Today, Anytime, Scheduled |
| ↩, Esc | Open the todo's card, close it |
| ⌘K | Complete |
| ⌘⇧K | Mark waiting, or open again |
| ⌘T, ⌘S | Date today, reschedule |
| ⌫, ⌘Z | Delete, undo |
| 1 … 6, 0 | Rank the selected todo in Today, or take its number off |
| A tag's letter | Add or remove that tag on the selected todo |
| ⌘0 | The week |
| ⌘J | GYSHIDO |
| ⌘/ | Every shortcut |

- **Today.** 1 to 6 puts the selected todo on top under that number. A taken number pushes its todo down, and the same number again takes it off. Dragging works too. The first open one is bold on a yellow highlighter swipe, and finished ones are struck through. Ranks clear overnight.
- **Week.** Week or ⌘0 opens the week in its own window, with meetings and todos by day. Drag a todo to another day to change its date, or to the shelf below to clear it. ⌘[ and ⌘] move between weeks, and a past day shows what you finished.
- **GYSHIDO.** GYSHIDO or ⌘J shows your big projects as orders to yourself, such as "Finish the book". The name comes from [gyshido.com](https://gyshido.com), short for Get Your Shit Done. Drag them into your order, and the top one is always the big one. The page comes up first each day as a reminder, and any key goes on to Today. A project holds no todos.
- **Waiting.** A waiting todo is one where someone else owes the next move. Its date is the check-back date. It sits in Scheduled and comes back to Today on that date. `dodo waiting` lists them alone.
- **Tags.** Tags group todos in place of projects and areas, and a todo is fine without one. Pinned tags get their own view, and focus limits every view to one tag.
- **Links.** URLs, addresses and phone numbers in a todo open with a click. A link to a Gmail thread opens in [Emailer](https://github.com/pfinette/emailer) when it is installed.
- **Repeats.** Every N days, weeks, months or years, on set weekdays, or one interval after you finish. Only the next instance shows, and missed ones don't pile up.
- **Logbook and Trash.** Done todos stay in the Logbook for 90 days, deleted ones in the Trash for 30. Both open from the palette and the View menu.
- The main window opens in the top right corner of the main screen each time.
- Closing the window leaves Dodo running, so ⌃Space and phone capture keep working. Click the Dock icon to bring the window back.

## Phone capture

The iPhone only captures. A Shortcut posts each capture to a topic on your own [ntfy](https://ntfy.sh) server, and the Mac app streams the topic and drops each capture into Today within a second or two. A Mac that was asleep or closed picks up what it missed when it wakes. The same inline syntax works on the phone, and a line that starts with "Waiting:" is marked waiting. [docs/phone-capture.md](docs/phone-capture.md) has the setup.

## Calendar

Dodo can show your day's meetings from Google Calendar as a day scale in Today and in the week, with the open time they leave between 9:00 and 17:00. A red pointer marks the time now. It only reads the calendar. Clicking a meeting opens its call link. Events in Google's graphite color count as routine and draw as thin grey bars.

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project and enable the **Google Calendar API**.
2. Set up the OAuth consent screen. On Google Workspace choose **Internal**. On a personal account choose **External** and add yourself as a test user, which makes Google ask for a new sign-in every 7 days.
3. Create an **OAuth client ID** of type **Desktop app** and save its JSON file as `~/.config/dodo/google.json`.
4. Run `dodo agenda --login`.

The sign-in lives in the Keychain item `dodo-calendar`. Delete that item to sign out.

## Command line

```sh
dodo                                  # today
dodo add "renew passport feb 1 #personal"
dodo scheduled --json
dodo done 4pp9q3
dodo rank 25fn5s 71f411 1             # first and second for today
dodo undo                             # undo the last change
```

`dodo --help` lists every command. Every command takes `--json`, every write takes `--dry-run`, and every change is logged with who made it. The CLI writes as `claude` when it runs inside Claude Code, so `dodo log --by claude` shows what an assistant changed and `dodo undo` takes it back. The CLI and the app can run at the same time, and the app updates live.

## Privacy

Your todos live in one SQLite file at `~/.config/dodo/dodo.db`. The first change each day saves a copy to `~/.config/dodo/backups/`, and the last 14 are kept. There is no account and no analytics. Dodo goes online only to fetch the title of a link you paste, to read your Google Calendar if you sign in, and to read phone captures from your ntfy topic. A link that leads to an address on your local network is never fetched.

## Build from source

Needs Rust (`rustup`) and the Xcode command-line tools (`xcode-select --install`) with Swift 6.

```sh
git clone https://github.com/pfinette/dodo.git
cd dodo
./install.sh --build-only   # builds target/bundle.noindex/Dodo.app
./install.sh                # also installs ~/.local/bin/dodo and /Applications/Werkzeuge/Dodo.app
```

`APPS_DIR=/Applications ./install.sh` installs the app somewhere else. `install.sh` signs the app ad hoc, which is enough to run a copy you built yourself. `cargo test` runs the core's tests, and `swift test --package-path mac` runs the app's.

`mac/run-dev.sh` seeds a scratch database with invented todos and runs the app on it, so development never touches your real data. `DODO_DB` points the CLI and the app at another database, `DODO_TODAY` pins the date and `DODO_NOW=HH:MM` pins the time. `DODO_AGENDA` names a calendar file to read in place of Google. `DODO_OPEN=week|projects|search|palette` opens that window at launch and `DODO_APPEARANCE=light|dark` pins the appearance. The screenshots come from this setup.

## Layout

| Path | Contents |
|---|---|
| `cli/` | Rust crate `dodo`: the database, every rule, the CLI and `dodo serve` |
| `mac/` | Swift app. It draws only and talks to `dodo serve` over stdin and stdout |
| `SPEC.md` | What Dodo does, feature by feature |
| `docs/protocol.md` | The JSON commands the CLI and the app share |
| `docs/decisions.md` | Decision log |
| `docs/phone-capture.md` | ntfy topic and iOS Shortcut setup |
| `mac/assets/icon.svg` | App icon source. `icon.png` is its 1024 px render, made with the hardware-ui `render_icon.swift` |
| `install.sh` | Builds, signs and installs the app and CLI |
| `about.toml`, `about.hbs` | `cargo about` config that generates `THIRD_PARTY_LICENSES` |

## License

Dodo is under the [MIT License](LICENSE). It is provided AS IS, without warranty of any kind. The author accepts no liability for any damage or data loss from using it.

### Third-party code

A build uses the SQLite that comes with macOS and includes Rust crates under the MIT and Unicode licenses. [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES) lists each with its full license text. `install.sh` copies it into the app at `Dodo.app/Contents/Resources/`. To regenerate it after changing dependencies:

```sh
cargo install cargo-about --locked --features cli
cargo about generate about.hbs -o THIRD_PARTY_LICENSES
```
