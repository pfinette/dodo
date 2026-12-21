# Dodo — Stack, architecture and design proposal

Proposal for review. Approved parts move to `docs/decisions.md` and `SPEC.md`. Everything here is approved (D20–D26). Mockups are in `docs/mockups/dodo.html`.

---

## 1. Stack

### 1.1 Options against the hard requirements

| Requirement | Rust + egui | Tauri | Swift app on a Rust core |
|---|---|---|---|
| Global hotkey quick entry | `global-hotkey` crate works. A floating panel over full-screen apps on every Space needs `objc2` calls on the raw `NSWindow`. eframe quits when the last window closes, so the main window must hide instead | Global-shortcut plugin. The floating panel needs the community `tauri-nspanel` plugin | `NSPanel` with `.nonactivatingPanel` and `.canJoinAllSpaces`, plus Carbon `RegisterEventHotKey`. About 80 lines, all first-party API |
| Keyboard-first lists, drag to rank | All custom. Immediate mode makes selection and arrow keys easy to write. Drag animation is hand-built | All custom in JS. Mature drag libraries | `NSTableView` gives arrow keys, type-select, multi-select and drag reorder. SwiftUI `List` covers less, so the list drops to AppKit |
| Notes with light markdown, clickable URLs, emails, phones | Weakest. `TextEdit` has no spell check, autocorrect, dictation support or Services, and draws emoji in monochrome. Links can only be clickable in a separate read mode | Good. CodeMirror styles markdown while you type. WebKit spell check works. Autocorrect and Services are partial | Best. `NSTextView` brings spell check, autocorrect, dictation, Services and color emoji. `NSDataDetector` finds URLs, emails, phone numbers and addresses in editable text. Markdown styles in place through `NSTextStorage` |
| Live refresh when the CLI writes | Equal. Every option polls SQLite's `PRAGMA data_version` in the Rust core | Equal | Equal |
| Menu bar item (later) | `tray-icon` gives a plain `NSMenu`. Drawing the plan in it needs another window | Tray plugin plus a small window | `MenuBarExtra` with `.window` style can draw the plan directly |
| WebDAV polling | Equal. It lives in the Rust core and runs from the CLI too | Equal | Equal |
| Things-level Mac feel | No. Scrolling, text fields, focus and text rendering are egui's own, not the Mac's | Close, but scrolling, focus rings and text fields still feel like a web page. Roughly 150 MB of memory | Yes. Behaviors are native even though the hardware look is drawn custom |
| Logic in Rust, erg pattern | Direct | Direct. Tauri commands call the library | Kept. The app talks to the Rust core over a pipe (§2.2) |
| Toolchain | cargo only | cargo plus npm | cargo plus Swift (Xcode 26 is installed) |

### 1.2 Recommendation

Swift app on a Rust core.

- The Rust crate holds every rule, query and write, exactly as in erg. The CLI is that crate's binary.
- The Swift app only draws. It runs `dodo serve` as a child process and sends it the same commands the CLI exposes.
- The app can do nothing the CLI can't, because it has no other way to touch the data. That makes SPEC 3.111 (full CLI parity) structural.
- Typing is the main act in a todo app. `NSTextView` and `NSPanel` settle the two requirements egui handles worst.

### 1.3 Where the recommendation falls short

- **Two languages.** A bug can sit on either side of the pipe, and every change to a command touches Rust and Swift.
- **Hand-mirrored types.** Swift `Codable` structs copy the Rust JSON shapes, and drift shows up as a runtime decode error. Shared JSON fixtures, tested on both sides, catch most of it.
- **SwiftUI on macOS is uneven.** Keyboard focus and inline editing are its weak spots. The list and the notes editor will be AppKit views wrapped for SwiftUI, which is more code than the SwiftUI version would suggest.
- **The look is all custom.** Native controls give behavior, not the hardware look. Every switch, LCD and lamp gets drawn again in SwiftUI `Canvas`.
- **erg's painting code doesn't carry over.** `erg/desk/src/paint.rs` is egui. The skill's SwiftUI notes are thin, so Dodo becomes the SwiftUI reference for hardware-ui.
- **Version coupling.** The app needs a `dodo` binary that speaks its protocol. The app bundle carries its own copy, built in the same `install.sh` run as `~/.local/bin/dodo`.

### 1.4 Runners-up

- **egui** is the fallback if one language matters more than text quality. It is the fastest path, and erg's painted parts carry over. Its costs are the text gaps in §1.1 and roughly a day of `objc2` work for the quick-entry panel.
- **Tauri** fixes text but not feel, and adds npm. Swift beats it on both counts, so it never becomes the very good reason.
- **All Swift** (core and CLI in Swift too) removes the pipe and the second language. It also moves the logic out of Rust and away from the erg pattern, so it is not recommended.

### 1.5 Spikes before building

One day, throwaway code in `scratch/`, to retire the three biggest risks:

1. Quick-entry `NSPanel` opened by a global hotkey over a full-screen app, typing straight away.
2. `NSTextView` with markdown styled in place and data-detector links that open on click.
3. `dodo serve` round trip under 2 ms, and a `changed` event within 500 ms of a CLI write.

The spikes ran as the first pieces of the real build, not as throwaway code, since each one is the production component. Spike 3 measured 0.19 ms per `view today` round trip and a `changed` event about 210 ms after a CLI write.

---

## 2. Architecture

### 2.1 Layout

```
dodo/
  Cargo.toml        workspace
  cli/              crate `dodo`, library + CLI binary; all logic
    src/main.rs     CLI dispatch, hand-parsed args
    src/lib.rs
    src/db.rs       open, migrate, path resolution, daily snapshot
    src/model.rs    Todo, Note, Tag, Series, Plan, Change
    src/cmd.rs      Request enum and dispatch; every write goes through here
    src/serve.rs    `dodo serve`: JSON lines on stdin/stdout, change events
    src/views.rs    Today, Inbox, Scheduled, Anytime, Untagged, Logbook, Trash, tag views
    src/parse.rs    quick-entry grammar: dates, tags, repeats, URLs
    src/dates.rs    civil dates, local "today", calendar math
    src/repeat.rs   the repeat engine
    src/plan.rs     Ivy Lee sessions, candidates, carry counts
    src/log.rs      change log, undo, dry run
    src/capture.rs  phone-capture importer (files from the app)
    src/fetch.rs    page titles for pasted URLs
    src/export.rs   JSON and Markdown export
    src/things.rs   one-time Things import
    tests/
  mac/              Swift package, Dodo.app; draws only
    Package.swift
    Sources/Dodo/
      App.swift         lifecycle, windows, menus, keys
      Bus.swift         runs `dodo serve`, sends requests, receives events
      Model.swift       Codable mirrors of the core's JSON
      Theme.swift       palette, fonts, painted parts (screen, LCD, lamp, switch, button)
      ListView.swift    NSTableView wrapper: keys, multi-select, drag to rank
      Today.swift
      Detail.swift
      NotesEditor.swift NSTextView: markdown styling, data detectors
      QuickEntry.swift  NSPanel and global hotkey
      PlanSession.swift
      Week.swift        the week window: days, meetings, drag to a date
      Palette.swift     ⌘P command palette
    Tests/          decodes the shared fixtures in cli/tests/fixtures/json
  install.sh        builds both, installs `dodo` and Dodo.app together
```

### 2.2 How the app talks to the core

- `dodo serve --actor pascal` reads one JSON request per line and writes one JSON response per line.
- Request: `{"id":7,"cmd":"todo.complete","args":{"id":"k3f9qa"}}`
- Response: `{"id":7,"ok":{...}}` or `{"id":7,"err":"..."}`
- Event: `{"event":"changed"}` when another process commits.
- Every CLI subcommand builds the same `Request` and calls the same `cmd::dispatch`. `dodo todo done k3f9qa --json` and the app's ✓ run identical code.
- The app restarts the child if it exits, and shows `CORE OFFLINE` in the status LCD while it does.

### 2.3 Dependencies

| Crate | Why |
|---|---|
| `rusqlite` (bundled) | Storage, as in erg |
| `serde`, `serde_json` | `serve` parses requests. A hand-rolled JSON writer was enough for erg, which only writes JSON |

- Network goes through `/usr/bin/curl`, so no TLS stack is compiled in.
- The Swift app has no packages. The hotkey uses Carbon directly.

### 2.4 Database location and backup

| Item | Value |
|---|---|
| Live database | `~/.config/dodo/dodo.db`, as erg does |
| Physical path | `~/dotfiles/config/dodo/`, since `~/.config` links there |
| Backed up by | restic, daily, through `~/dotfiles` |
| Git | `~/dotfiles` is not a git repo, so the database can't be committed by accident |
| Override | `$DODO_DB`. Tests and screenshots always set it |
| Journal | WAL, `busy_timeout` 5 s |
| Consistent copy | The first write each day runs `VACUUM INTO backups/dodo-YYYY-MM-DD.db` and keeps 14. Restic can catch the live file mid-write, but never these |

### 2.5 Schema

Dates are civil `YYYY-MM-DD` strings with no time zone. Timestamps are Unix milliseconds in UTC. Ids are 6-character Crockford base32 (`k3f9qa`), short enough to type in the CLI.

```sql
todo (
  id            TEXT PRIMARY KEY,
  title         TEXT NOT NULL,
  notes         TEXT NOT NULL DEFAULT '',
  date          TEXT,                         -- one date, no deadline (D2)
  state         TEXT NOT NULL,                -- open | waiting | done | deleted
  series_id     TEXT REFERENCES series(id),
  source        TEXT NOT NULL,                -- pascal | claude | cli | phone | things
  created_at    INTEGER NOT NULL,
  modified_at   INTEGER NOT NULL,
  completed_at  INTEGER,                      -- purged after 90 days
  deleted_at    INTEGER,                      -- purged after 30 days
  waiting_at    INTEGER                       -- when it last started waiting (schema 3)
)
tag       (id, name UNIQUE, letter UNIQUE, pinned, sort)
todo_tag  (todo_id, tag_id)
note      (id, title, body, pinned, archived, created_at, modified_at, deleted_at)
note_tag  (note_id, tag_id)
series    (id, rule, mode, title, notes, active)   -- template; mode = fixed | after
series_tag(series_id, tag_id)
plan      (date PRIMARY KEY, session, created_at)  -- session is unused, kept so old change-log images restore
plan_item (date, todo_id, rank)
batch     (id INTEGER PRIMARY KEY, at, actor, cmd, summary, undoes)
change    (batch_id, seq, entity, entity_id, before, after)   -- JSON row images
capture_seen (name PRIMARY KEY, imported_at)
meta      (key PRIMARY KEY, value)                 -- schema version, settings
```

- "Carried 2×" is derived. It counts the earlier plans holding the todo while it stayed open.
- Plan vs done (3.89) is derived from `plan_item` and `completed_at`.
- `source` repeats the actor of the creating batch, so "added by AI" filters without a join.

### 2.6 Change log and undo

- Each command runs in one transaction and writes one `batch`.
- Each changed row gets a `change` with its JSON image before and after. An insert has no before, and a purge has no after.
- **Actor.** `serve` runs as `pascal`. The CLI defaults to `claude` when `CLAUDECODE=1`, which Claude Code sets in its shell, and to `cli` otherwise. `--actor` and `$DODO_ACTOR` override. The importer writes as `phone`.
- **Undo.** `dodo undo [batch]` restores the before images in reverse order as a new batch that points back at the old one.
- **Conflicts.** Undo refuses when a row has changed since the batch, and `--force` overrides.
- **⌘Z in the app** undoes Pascal's own last batch. The log view can undo any batch, including Claude's.
- **Retention.** The daily purge drops batches older than 90 days, with their changes (D34).
- **Dry run.** `--dry-run` runs the command, prints its batch and rolls back, so it is exact for free.

### 2.7 Repeat engine

- A series is a template plus a rule. Exactly one open todo per series exists at any time.
- **Rule.** A small RRULE subset, stored as text: `FREQ=WEEKLY;INTERVAL=2;BYDAY=MO`. It covers every N days, weeks, months or years, set weekdays, the nth weekday (`BYDAY=2TU`) and the last day of the month (`BYMONTHDAY=-1`).
- **Input.** People type `every 2 weeks on mon` or `monthly on the last day`, and `parse.rs` turns it into a rule.
- **Fixed mode.** On completion, the next date is the first occurrence after both the due date and the completion date. A missed daily todo yields one instance, never a backlog (3.54).
- **After mode.** The next date is the completion date plus one interval (3.52).
- **Generation.** The next instance is written in the same batch as the completion, so undoing the completion removes it too.
- **This or all (3.55).** "This" edits the todo. "All" edits the series template and the open todo together.
- **Delete.** Deleting an instance skips to the next one. Ending the series is a separate command.
- **Engine shape.** `repeat::next(rule, mode, due, completed_on) -> Date` is a pure function with table-driven tests.

### 2.8 Phone-capture importer

- **Source.** Two of them (D50):
  - **ntfy.** `PhoneStream.swift` streams `<url>/<topic>/json?since=<last id>` with the token in `~/.config/dodo/ntfy.json` (`{url, topic, token}`, mode 600). Without the file the stream stays off. The last imported message id sits in the `ntfySince` default; without it the stream replays all cached messages and `capture_seen` skips the old ones. The cursor moves only after an import succeeds. A failed import reconnects and replays.
  - **iCloud Drive.** The visible files in the folder `Dodo` (`~/Library/Mobile Documents/com~apple~CloudDocs/Dodo`), the Shortcut's offline backup. A file's text, trimmed, is the capture.
- **Ids.** The Shortcut names its backup `dodo-<time>.txt` and sends that name as the message title. Both sources then use `dodo-<time>` as the id, so a backup that reaches the Mac before its delete imports nothing. A message without such a title gets `ntfy-<id>`. A file without the prefix gets its name plus its creation time, since names may repeat.
- **Import.** The app runs `dodo raw capture.import` with `{id, text, created_at}` per capture. The core parses each with the quick-entry grammar and inserts it into the Inbox as `phone`. The same transaction records the id in `capture_seen`.
- **Size guard.** Only one line of at most 1,000 characters is parsed (SPEC 3.25). Anything bigger, such as a shared page's HTML, would turn its `#` colors and ids into tags.
- **Clean up.** The app deletes iCloud files after the import succeeds. A crash in between leaves them, and `capture_seen` turns the resend into a no-op.
- **Capture time.** A message's ntfy time, or a file's creation date, becomes `created_at`.
- **Links.** A body that is only a URL becomes a todo, and `fetch.rs` fills the title.
- **When.** The stream imports as messages arrive, and the footer reads "Phone live" while it's connected. The app reads the iCloud folder every 5 minutes and when it becomes active. A dev run (`DODO_DB` set) does neither.
- **iCloud.** iCloud Drive syncs the folder in the background. Reading a file it hasn't downloaded yet waits for it, so the read runs off the main actor.
- **App closed.** Captures wait in the folder until Dodo runs again (3.26).

### 2.9 Quick-entry parser

- `parse.rs` returns the cleaned title, date, tags, repeat and URL, plus the character span of each token it recognized.
- The app underlines those spans as Pascal types and shows what it understood before saving (3.13).
- The CLI's `dodo add`, the phone importer and the Things import use the same parser.

---

## 3. Design

### 3.1 Look

Less, but better, after Dieter Rams (D52). The window shows the day and the todos, and drops everything that only decorates them.

| Choice | Value | Why |
|---|---|---|
| Type | Akkurat, regular and bold, in sentence case. The system font, regular and semibold, on a Mac without Akkurat. `Theme.swift` corrects Akkurat's height in the line and its headline spacing | One voice for a window read all day |
| Sizes | 15 for text, 13 for buttons and facts, 12 for small grey text. Headlines are 26 | One size for every row keeps the list calm |
| Color | Warm greys, a red pointer and a yellow highlighter | Red is the pointer on the day scale, like a radio dial's needle. Yellow is the highlighter swipe behind the step you are on. Nothing else takes a color (D64), except the cards in the Projects window (D68) |
| Late | "4 days late" in ink, where other facts are grey. Grey in the week, where it sits under the title | Bold was too loud once the text moved to Akkurat (D54) |
| Piles | Inbox and Untagged have a 6 pt ink dot in the left margin while they hold something, level with the middle of the capitals. Untagged shows only then, as the last row | The sidebar needs no counts (D55), and a darker name was hard to see (D56) |
| Separation | Space, and one step of tone for the sidebar, Today's day scale and Today's todos outside the plan. A field has an 8 pt radius and no edge | No rules, boxes or lines between rows. Tone tells the plan from what is left over without a word (D58) |
| Controls | 28 pt buttons with a 6 pt radius, none highlighted | Red and yellow stay free for the pointer and the swipe |

#### Tokens

They live in `Theme.swift`.

| Token | Light | Dark | Use |
|---|---|---|---|
| `body` | `#F3F3F1` | `#2E2E2C` | The window |
| `side` | `#EBEBE7` | `#272725` | The sidebar, the other days in the week, and Today's scale field and tray |
| `sideSel` | `#DDDDD8` | `#393936` | The selection on a `side` field, inset 4 pt |
| `today` | `#FBFBFA` | `#3A3A37` | Today in the week |
| `ink` | `#222220` | `#DEDDD7` | Text |
| `soft` | `#62625E` | `#A6A59E` | Quiet text, 5.5:1 on the dark body |
| `mark` | `#B4B4AE` | `#7E7D77` | Rings, ticks, past and routine meetings |
| `quiet` | `#DADAD5` | `#484844` | A switch's track |
| `thumb` | `#FFFFFF` | `#60605B` | A switch's selected position |
| `sel` | `#E7E7E3` | `#393936` | The selection, an opened todo or note |
| `key`, `edge` | `#FFFFFF`, `#DDDDD9` | `#3E3E3B`, `#4A4A46` | Buttons and panel edges |
| `now` | `#E0301E` | `#FF5A45` | The pointer on the day scale. 4:1 on the light body and 3.5:1 on an ink bar. Never colors text |
| `marker` | `#FFDD33` at 45% | `#F5DA6A` at 76% | Highlighter ink behind the next step, translucent so overlaps darken |
| `pool` | `#FFDD33` at 45% | `#F5DA6A` at 22% | Ink pooled at the stroke ends, laid over `marker` |

#### Measures

- Rows are 34 pt, the next step's too. Its title is bold and dark, in both themes, over a highlighter swipe 20 pt tall that starts 5 pt before the text and ends 4 pt after it. The swipe's tips are slanted, its edges waver, and ink pools at both ends. The todo's id seeds the wobble, so a stroke never changes between redraws.
- Rings, numbers and check marks share one axis, 7 pt into a 28 pt marker column.
- The selection and an opened card reach 12 pt past the text on both sides.

### 3.2 Main window

SPEC 3.14 describes it. The code is in `mac/Sources/Dodo/MainWindow.swift`, `ListView.swift` and `RowCell.swift`.

### 3.3 Other screens

`docs/mockups/dodo.html` draws the first layout from November 2026 and no longer matches.

| Screen | What it shows |
|---|---|
| Quick entry | One large line. Words Dodo understood turn grey, and the line below says what it will do with them |
| Planning | Candidates on the left in the 3.83 order, with their rank once picked. The day and six numbered lines on the right. A seventh step adds a warning. The selected late todo lists its keys: T today, R later, N note, ⌫ delete |
| Opened todo | The row unfolds in place. Notes render markdown with live links. Date, repeat and tags follow as plain facts, then the actions |
| Week | Six columns on darker fields, with today light. `Week.swift`, SPEC 3.17 |
| Search | The typed letters are bold in each result |

### 3.4 Keys

Shortcuts follow Things wherever Dodo has the same action, so muscle memory carries over.

| Key | Action | Same as Things |
|---|---|---|
| ⌃Space (global) | Quick entry | yes |
| ↑ ↓, ⇧↑ ⇧↓ | Move, extend selection | yes |
| ↩ | Open detail | yes |
| ⌘K | Complete | yes |
| ⌘T | Date today | yes |
| ⌘S | Reschedule: tomorrow, next week, next month, pick, clear | yes |
| ⌘F | Search | yes |
| ⌘P | Command palette | no |
| Tag letter | Toggle that tag (3.621) | no |
| ⌥↑ ⌥↓ | Rank within the plan | no |
| ⌘Z | Undo Pascal's last batch | yes |
| ⌘⇧I | Planning session | no |
| ⌘0 | The week | no |
| ⌘[ ⌘] | A week back or ahead | no |

---

## 4. Decisions to make

None. Q16–Q21 are decided as D20–D23, D25 and D26.
