# Dodo — Spec v0.3

Settled spec. The stack and look are decided (§7), and the V1 build is under way. Decisions and their dates are in `docs/decisions.md`.

---

## 0. Principles

- One user, one Mac. No accounts, sharing, assignees, collaboration or sync.
- As fast and calm as Things. Every common action works from the keyboard.
- Fewer concepts than Things. Each concept has to earn its place from how Pascal actually works.
- AI is a first-class user. Anything the UI can do, the CLI can do.
- Data is local, plain and exportable.

---

## 1. Background

Dodo replaces Things. How Things was actually used shaped the concept list: no projects, checklists or deadlines, tags instead of areas, and a daily plan in place of This Evening.

---

## 2. Concepts

| Concept | Fields |
|---|---|
| Todo | id, title, notes, date?, tags[], repeat?, state (open / waiting / done / deleted), waiting since?, created, modified, completed, source |
| Note (sticky) | id, title?, body, tags[], pinned, archived, created, modified |
| Tag | name, color?, pinned-as-view |
| Repeat rule | belongs to a series; generates one open todo at a time |
| Day plan (Ivy Lee) | date, ordered todo ids, soft cap |
| Change log | every write, with actor (pascal / claude / cli / phone) and timestamp |

---

## 3. Features

### 3.1 Capture on the Mac

- 3.11 Global hotkey opens quick entry from anywhere on the Mac.
- 3.12 New todos land in the Inbox unless the entry sets a date or tag.
- 3.13 The title parses inline dates and tags ("tomorrow", "fri", "dec 3", "in 3w", `#work`). The entry shows what it understood before saving. Parsed tags and dates are stripped from the title. A `~` marks the todo waiting (3.15).
- 3.14 A pasted or dropped URL fetches the page title as the todo title and puts the URL in notes.
- 3.15 A todo closed with an empty title and empty notes is discarded. If only the title is empty, the first line of notes fills it in. A failed save puts the text back in the entry with the error. A failed save from a closed card reopens the card with the typed text.
- 3.16 Capture also works from the CLI and from AI.

### 3.2 Capture on the iPhone

- 3.21 Write-only. The phone never shows lists.
- 3.22 A quick pop-up takes one line and drops it into the Inbox.
- 3.23 Entry points: Action Button, home or lock-screen widget, share sheet, Siri.
- 3.24 A link shared from Safari or any app arrives in the Inbox as a link todo (3.14).
- 3.25 The same inline syntax works (`milk #personal`, `call Becky fri`). The Mac parses it on arrival.
  - Only a one-line capture of at most 1,000 characters is parsed. A longer or multi-line one arrives with no tags, date or repeat. Its first line, cut to 200 characters, is the title, and its text, cut to 10,000 characters, is the notes.
- 3.26 Items arrive when the Mac next picks them up. The Mac does not need to be awake when the phone captures.
- 3.27 Transport:
  - an iOS Shortcut posts each capture to the topic `dodo` on Pascal's ntfy server, which keeps messages 30 days
  - the Mac app holds a stream open to the topic. It imports each message into the Inbox as it arrives, and on connect it replays every message since the last import
  - the stream reconnects on launch, after wake and after an error
- 3.28 Capture works offline. The Shortcut first saves the capture as a text file in the iCloud Drive folder `Dodo`, and deletes the file once ntfy accepts the message. An offline or failed send leaves the file, which the Mac app imports every few minutes and on focus. The file and the message share one id, so a capture never imports twice.

### 3.3 Todo anatomy

- 3.31 One-line title, optional multi-line notes.
- 3.32 Notes render light markdown.
- 3.33 URLs, email addresses and phone numbers in titles and notes are clickable (browser, mailto, tel/FaceTime).
- 3.34 Each todo shows its age once it is older than a few days: days up to two weeks ("9D"), then weeks ("7W"), months from two months ("4M") and years from a year ("1Y"). The card keeps the exact days. Dated and repeating todos show no age, since they are scheduled and a missed one already shows as overdue. Waiting todos show their own age (3.154).

### 3.4 Date

- 3.41 A todo has at most one date. There are no deadlines.
- 3.42 A dated todo appears in Today on its date and stays there until done or moved. The date says both "show up" and "due".
- 3.43 A todo past its date shows how long it has been overdue ("4d"). With no reminders, this is the main signal.
- 3.44 One-key reschedule: tomorrow, next week, next month, pick a date, clear. Pick a date opens a month calendar on the todo's current date.
- 3.45 Dates can be far out (years). The tickler use case must stay cheap.

### 3.5 Repeats

- 3.51 Fixed schedule: every N days / weeks / months / years, specific weekdays, nth weekday of a month, last day of a month. A fixed series keeps the weekday or day of month of its first instance, so moving one instance doesn't move the ones after it. A series with an interval above 1 also keeps its first instance's date (`DTSTART` in the rule), so "every 2 weeks" stays on its original weeks.
- 3.52 After-completion mode: the next todo lands one interval after the completion date. Example: weekly todo dated Monday, completed Wednesday, next one lands the following Wednesday.
- 3.53 Only the next instance appears in views. Templates never show up as todos.
- 3.54 Missed fixed repeats don't pile up. One open instance exists at a time, so a missed daily todo shows once, not twice.
- 3.55 Edits ask whether they apply to this instance or the whole series.

### 3.6 Tags

- 3.61 Tags replace areas. A todo can carry several.
- 3.62 Tag names never appear in a todo's title or its list row. Tags show by name and get edited in the todo's detail view, by keyboard shortcut, and in quick entry.
- 3.621 Each tag can have a one-key shortcut, a letter or a digit other than J and K (3.126), shown in a box (as in Things). With a todo selected, pressing that key applies or removes the tag.
- 3.622 Rows show each tag's letter box at the right end, small and grey, so it doesn't pop. Tags without a letter show nothing. Several boxes sit in a fixed order. A tag's own view leaves out its box.
- 3.63 Pinned tags appear as sidebar views.
- 3.64 Any view can filter by one or more tags.
- 3.65 Focus mode sets a tag filter across every view ("only Work" until switched off).
- 3.66 Starting set, from current areas: `work`, `personal`, `contact`. `contact` covers emails and calls (D32). Pseudo-projects become tags (`#rewire`, `#960`).

### 3.7 Views

| View | Shows |
|---|---|
| Today | Ivy Lee list on top, then everything else dated today or earlier, then a WAITING section of waiting todos due today or earlier |
| Inbox | Unprocessed captures |
| Anytime | Open tagged todos without a date |
| Waiting | Every waiting todo, by check-back date (3.15) |
| Scheduled | Every todo with a date, grouped by day / week / month. Shows no count in the sidebar |
| Notes | Stickies |
| Untagged | Every open todo without a tag, dated ones first by date, so nothing escapes filing |
| Logbook | Done todos by day, searchable |
| Trash | Deleted todos, newest first |
| Tag views | One per pinned tag |

Tag views and Untagged list undated todos first, newest first, since those still need a decision. A SCHEDULED section follows with dated todos by date, then a REPEATING section, each todo showing its date. Tag views end with a WAITING section.

There is no Someday. Parked ideas go to Notes. Parked todos stay in Anytime.

### 3.8 Ivy Lee mode

The method: at the end of each day, pick up to six todos for tomorrow, rank them, work them in order, carry the unfinished ones forward.

- 3.81 Planning is for tomorrow by default. A TODAY | TOMORROW switch in the planning window plans today instead. The picks move with the switch when they are unsaved or the other day has no plan, and commit takes them off the day they came from. Otherwise the switch loads that day's saved plan (D47).
- 3.82 Planning for tomorrow opens at a set time, or on demand. The time is the `planTime` default ("HH:mm", default 20:00). Dodo opens it once a day if it is running and tomorrow has no plan, and does not reopen it after Pascal cancels. The timed prompt comes to the front without taking the keyboard, and the Dock icon bounces.
- 3.83 Candidates are listed in this order: unfinished plan items from today, todos dated tomorrow, overdue todos, Inbox, then every other open todo, then search across everything. Due waiting todos are listed after overdue ones for review but can't be picked. A nudged one is open again and can be picked.
- 3.84 Pascal picks and drags to rank. The cap is a soft 6. A seventh pick works but shows a warning.
- 3.85 Picking a todo for the plan leaves its date unchanged.
- 3.86 Today shows the plan numbered and prominent. The next unfinished item's number is lit green, and done items' numbers sit back in a faint green tint, with their titles struck through. Only taken slots show, and the bars in the title count to 6. Other todos for today sit below.
- 3.87 Unfinished plan items carry into the next plan with a "carried 2×" count.
- 3.88 The planning session doubles as a daily review. An overdue todo can take a decision: today, reschedule, move to Notes, or delete. A due waiting todo can take one too: got it, nudge, or wait more (3.156). Decisions are optional (D48).
- 3.89 Plan vs done is kept per day, so the history is queryable.
- 3.810 AI can propose a plan through the CLI. Pascal confirms it.
- 3.811 Commit works once the candidates and the plan have loaded (D48).
- 3.812 ⇧↩ in the planning search adds the typed text as a new todo, parsed like quick entry, and picks it. Clicking the field's ⇧↩ NEW hint does the same.

### 3.9 Notes (stickies)

- 3.91 A separate section for ideas and scraps that aren't todos. It replaces Someday.
- 3.92 Optional title, free body, tags shared with todos.
- 3.93 Pin, archive, search.
- 3.94 Convert note → todo and todo → note in one action.
- 3.95 Initial content comes from the Ideas area and the idea-like Someday items.
- 3.96 In the Notes view, ⌘N creates a note, saved on its first non-empty commit. Return opens a note as a card with title, body, tags, and PIN, ARCHIVE, TO TODO and DELETE. An ARCHIVED toggle in the header shows archived notes.

### 3.10 Completion and Logbook

- 3.101 A completed todo leaves active views after a short delay, with undo.
- 3.102 The Logbook groups by day, filters by tag, searches, and can reopen a todo.
- 3.103 Delete moves to a trash kept 30 days. There is no "canceled" state.
- 3.104 The Logbook keeps done todos for 90 days.
- 3.105 The first write each day purges done todos older than 90 days, trash older than 30 days, and any series left with no todos. A purge is logged like any other write. The same upkeep drops change-log batches older than 90 days, which can then no longer be undone (D34).

### 3.11 AI and CLI access

- 3.111 The CLI covers everything the GUI does: add, list by view, show, edit, complete, reopen, delete, reschedule, tag, wait, repeat, notes, Ivy Lee plan, search, Logbook queries, export.
- 3.112 Every command supports `--json` and uses stable ids.
- 3.113 CLI and GUI run at the same time safely. The GUI updates live when the CLI writes.
- 3.114 Every change records its actor. Views can filter "added by AI". The CLI writes as `claude` when `CLAUDECODE=1` is set, as `cli` otherwise, and `--actor` overrides.
- 3.115 AI changes can be undone from the change log. Writes support `--dry-run`.
- 3.116 A thin MCP server can wrap the CLI later.
- 3.117 Target uses: morning brief, weekly review, todo from an email, "what did I finish last week".

### 3.12 Search and keyboard

- 3.121 Instant search across todos, notes, tags and the Logbook.
- 3.122 Command palette for every action.
- 3.123 Multi-select with bulk actions (tag, reschedule, complete, delete).
- 3.124 ⌘/ opens a window that lists every keyboard shortcut, including each tag's letter. The Help menu and the palette open it too, and Esc closes it.
- 3.125 ⌘Z undoes the last batch and names what it undid in the status line.
- 3.126 J and K move down and up wherever ↓ and ↑ do, in lists and in planning, except while typing. No tag can take J or K as its letter.

### 3.13 Data

- 3.131 One local SQLite file at `~/.config/dodo/dodo.db`, which restic backs up through `~/dotfiles`. The first write each day saves a `VACUUM INTO` snapshot, and 14 are kept.
- 3.132 Export to JSON and Markdown.
- 3.133 One-time import from Things:
  - open todos with notes, dates and areas → tags
  - Things deadlines are dropped, since they only marked Ivy Lee picks
  - Someday items get sorted into Anytime or Notes by Claude, then reviewed by Pascal
  - empty-title todos are skipped
  - Logbook optional
  - AppleScript can't read repeat rules, so repeating series get re-entered by hand or by Claude

### 3.14 Window

- 3.141 The window opens at 760×560 and the whole of it is the screen, with no boxes or LCDs (D33).
  - Views run down a slightly darker panel on the left with their ⌘-numbers, the current one in bold. Pinned tags follow with their letters, and FOCUS sits at the panel's foot.
  - Each view opens with a bold title. Today's title carries the date and the plan bars, and other titles carry their count.
  - The list's footer holds NEW, SEARCH and PLAN keys on the right, with PLAN lit green.
  - Status words show top right only when they have something to say: core offline, focus, overdue, and the plan when Today isn't showing.
  - Dates read "Wed 25 Nov", with the year added for dates outside the current year.
- 3.142 Closing the window leaves Dodo running, so the hotkey and the phone pull keep working. A Dock click reopens the window (Q27).
- 3.143 A core that misses two replies in a row is restarted. A core that keeps exiting waits longer before each restart, up to 30 s.

### 3.15 Waiting

A waiting todo is one where Pascal has done his part and someone else owes the next move.

- 3.151 Waiting is a state, not a tag, so a waiting todo keeps its tags. Who it waits on stays in the title.
- 3.152 Its date is the check-back date. A waiting todo always has one. Marking a todo waiting sets the date a week out unless a date is given.
- 3.153 Marking a todo waiting:
  - ⌘⇧K on a selected todo marks it waiting. On a waiting todo, ⌘⇧K makes it open again and keeps its date. The palette offers the same action, and the card has a WAITING chip, lit while the todo waits, and the same ⌘⇧K.
  - In quick entry, phone capture and `dodo add`, a lone `~` or a `~` glued to a date ("~fri") marks the capture waiting. A date anywhere in the title becomes the check-back date. A `~` glued to anything else ("~5 min") stays in the title.
  - `dodo wait <id>… [date]` marks todos waiting, and `dodo wait --off <id>…` makes them open again.
  - The flip keeps the same todo. There is no copy, and the Logbook records the todo once, when it resolves.
- 3.154 A waiting row draws its checkbox dashed and shows the time since the todo was marked waiting ("9D", then weeks, months and years as in 3.34), in grey, from its first full day. The number turns red once the check-back date has passed.
- 3.155 Waiting todos show in the Waiting view, in Today's WAITING section once their date arrives, at the end of tag views, and in search. They never show in Inbox, Scheduled, Anytime or Untagged, and they can't be picked into a plan. Focus mode filters them like any todo.
- 3.156 A due waiting todo needs one of three decisions:

  | Decision | List | Planning | Result |
  |---|---|---|---|
  | Got it | ⌘K | ⌘K | Done, into the Logbook |
  | Nudge | ⌘⇧K | W | Open again with its date, so it sits in Today and can be planned. Pascal marks it waiting again once he has nudged |
  | Wait more | ⌘S | R | New check-back date |

  In planning, W on an open todo marks it waiting.
- 3.157 A repeating instance can wait. Getting it completes it, and the series moves on as usual.

### 3.16 Calendar

Dodo reads the day's meetings from Google Calendar, so a plan can fit the day. It never writes to the calendar and stores no events.

- 3.161 A day strip shows the meetings between 8:00 and 18:00 as blocks on one bar, with the open time beside it.
- 3.162 Today shows the strip under its title, with a line at the current time and the meeting that is on or next. Planning shows it above the six slots for the day being planned, with the longest open stretch.
- 3.163 Open time is what meetings leave free between 9:00 and 17:00. Today counts only what is left of the day.
- 3.164 A meeting isn't a todo. It has no checkbox, is never overdue and never takes a plan slot. Clicking one opens its call link, if it has one.
- 3.165 Events in Google's graphite color are routine (lunch, drives, training). They draw as stripes and take up time, but Today never names one as the next meeting.
- 3.166 All-day, declined, free and working-location events are left out. Only the account's primary calendar is read.
- 3.167 `dodo agenda` prints a day's meetings and open time. `dodo agenda --login` signs in to Google.
- 3.168 The app reads the calendar every 5 minutes, on focus and on wake. Without a sign-in or a network it shows no strip.

---

## 4. Out of scope

| Feature | Status |
|---|---|
| Projects and headings | Out. 0 in use |
| Areas | Out. Become tags |
| Deadlines | Out. One date does both jobs |
| Someday | Out. Notes and Anytime absorb it |
| Checklists | Out. Not used |
| Reminders / notifications | Out. Overdue items show prominently instead |
| Canceled state | Out. Never used |
| This Evening | Out. Ivy Lee covers the shape of the day |
| Sync, multiple Macs, viewing todos on the phone | Out. One Mac; the phone only captures |
| Sharing, accounts | Out. One user |
| Writing to the calendar | Out. Meetings are read only (3.16) |

---

## 5. Open questions

None.

---

## 6. V1 cut

| V1 | Later |
|---|---|
| Mac capture, Inbox, quick entry | Weekly review view |
| iPhone capture (Shortcut) | Email → todo |
| Todo anatomy, date, repeats, waiting | MCP wrapper |
| Tags, focus mode | Menu bar item showing the plan |
| All views, Notes, Logbook | Plan-vs-done stats |
| Ivy Lee mode | Week view with meetings and todos |
| CLI with full parity | |
| Things import | |

---

## 7. Stack

| Part | Choice |
|---|---|
| Core | Rust crate `dodo` in `cli/`: library and CLI, all logic (D20) |
| App | Swift, in `mac/`. Draws only, and talks to `dodo serve` over stdin/stdout (D20) |
| Core dependencies | `rusqlite`, `serde`, `serde_json`. `curl` and `security` as subprocesses (D21) |
| Look | hardware-ui, drawn flat with no faceplate. Paper in light mode, graphite in dark mode. Green for the plan, red for overdue (D25, D26, D33) |
| Protocol | `docs/protocol.md` |

Layout, schema, change log, repeat engine and importer are in `docs/plan.md` §2.
