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

The Projects window (3.18) came later. It answers which project gets attention, and its cards hold no todos.

---

## 2. Concepts

| Concept | Fields |
|---|---|
| Todo | id, title, notes, date?, tags[], repeat?, state (open / waiting / done / deleted), waiting since?, created, modified, completed, source |
| Note (sticky) | id, title?, body, tags[], pinned, archived, created, modified |
| Tag | name, color?, pinned-as-view |
| Repeat rule | belongs to a series; generates one open todo at a time |
| Day plan (Ivy Lee) | date, ordered todo ids, soft cap |
| Project card | id, name, outcome, color, zone (now / today / week / off / box), days and weeks in play, ended, finished, epitaph |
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
- 3.34 Each todo shows its age once it is older than a few days: days up to two weeks ("9 days"), then weeks ("7 weeks"), months from two months ("4 months") and years from a year ("1 year"). Dated and repeating todos show no age, since they are scheduled and a missed one already shows as late.

### 3.4 Date

- 3.41 A todo has at most one date. There are no deadlines.
- 3.42 A dated todo appears in Today on its date and stays there until done or moved. The date says both "show up" and "due".
- 3.43 A todo past its date shows how late it is, in darker text than other facts ("4 days late"). With no reminders, this is the main signal.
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
- 3.62 Tag names show on the list row in small grey type right after the title, and give way when the row is narrow (D52). A tag's own view leaves its name out. Tags get edited in the todo's detail view, by keyboard shortcut, and in quick entry.
- 3.621 Each tag can have a one-key shortcut, a letter or a digit other than J and K (3.126). With a todo selected, pressing that key applies or removes the tag. ⌘/ lists the letters.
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
| Scheduled | Every todo with a date, grouped by day / week / month |
| Notes | Stickies |
| Untagged | Every open todo without a tag, dated ones first by date, so nothing escapes filing |
| Logbook | Done todos by day, searchable |
| Trash | Deleted todos, newest first |
| Tag views | One per pinned tag |

Tag views and Untagged list undated todos first, newest first, since those still need a decision. A Scheduled section follows with dated todos by date, then a Repeating section, each todo showing its date. Tag views end with a Waiting section.

There is no Someday. Parked ideas go to Notes. Parked todos stay in Anytime.

### 3.8 Ivy Lee mode

The method: at the end of each day, pick up to six todos for tomorrow, rank them, work them in order, carry the unfinished ones forward.

- 3.81 Planning is for tomorrow by default. A Today | Tomorrow switch in the planning window plans today instead. The picks move with the switch when they are unsaved or the other day has no plan, and commit takes them off the day they came from. Otherwise the switch loads that day's saved plan (D47).
- 3.82 Planning for tomorrow opens at a set time, or on demand. The time is the `planTime` default ("HH:mm", default 20:00). Dodo opens it once a day if it is running and tomorrow has no plan, and does not reopen it after Pascal cancels. The timed prompt comes to the front without taking the keyboard, and the Dock icon bounces.
- 3.83 Candidates are listed in this order: unfinished plan items from today, todos dated tomorrow, overdue todos, Inbox, then every other open todo, then search across everything. Due waiting todos are listed after overdue ones for review but can't be picked. A nudged one is open again and can be picked.
- 3.84 Pascal picks and drags to rank. The cap is a soft 6. A seventh pick works but shows a warning.
- 3.85 Picking a todo for the plan leaves its date unchanged.
- 3.86 Today shows the plan numbered. The next unfinished step is set in bold over a yellow highlighter swipe, at the size of the other rows, and finishing it moves the swipe to the one after it. Clicking a number finishes that step. Done steps show a check mark and a grey title, struck through. Other todos for today sit below.
- 3.87 Unfinished plan items carry into the next plan with a "carried 2×" count.
- 3.88 The planning session doubles as a daily review. An overdue todo can take a decision: today, reschedule, move to Notes, or delete. A due waiting todo can take one too: got it, nudge, or wait more (3.156). Decisions are optional (D48). ⌘Z in planning undoes the last decision, and the todo comes back as a candidate.
- 3.89 Plan vs done is kept per day, so the history is queryable.
- 3.810 AI can propose a plan through the CLI. Pascal confirms it.
- 3.811 Commit works once the candidates and the plan have loaded (D48).
- 3.812 ⇧↩ in the planning search adds the typed text as a new todo, parsed like quick entry, and picks it. Clicking the field's "⇧Return adds it" hint does the same.
- 3.813 Esc closes planning at once unless the picks are unsaved. Then it asks, and a second Esc within three seconds drops them. The close button asks the same way.

### 3.9 Notes (stickies)

- 3.91 A separate section for ideas and scraps that aren't todos. It replaces Someday.
- 3.92 Optional title, free body, tags shared with todos.
- 3.93 Pin, archive, search.
- 3.94 Convert note → todo and todo → note in one action.
- 3.95 Initial content comes from the Ideas area and the idea-like Someday items.
- 3.96 In the Notes view, ⌘N creates a note, saved on its first non-empty commit. Return opens a note in place with title, body, tags, and Pin, Archive, Make a Todo and Delete. "Show archived" in the header shows archived notes.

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

- 3.121 Instant search across todos, notes, tags and the Logbook. Picking an archived note shows the archive and opens it.
- 3.122 Command palette for every action.
- 3.123 Multi-select with bulk actions (tag, reschedule, complete, delete).
- 3.124 ⌘/ opens a window that lists every keyboard shortcut, including each tag's letter. The Help menu and the palette open it too, and Esc closes it.
- 3.125 ⌘Z undoes the last batch and names what it undid in the status line. A todo checked off a moment before turns open again at once.
- 3.126 J and K move down and up wherever ↓ and ↑ do, in lists and in planning, except while typing. No tag can take J or K as its letter.
- 3.127 An open todo card takes ⌘K, ⌘S, ⌘⇧K and ⌘T as the list does, even while a field has focus.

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

- 3.141 The window opens at 800×668 (D52). Each time it opens, it snaps to the top right of the main screen, 12 pt in from the edges, and keeps the size it was last given (D60).
  - Views run down a slightly darker sidebar, the current one in bold. Pinned tags follow. The sidebar shows no counts (D55).
  - Inbox and Untagged are the piles to empty. Each has a dot in the left margin, in the tone of its name, while it holds something (D56, D61). Untagged sits last, under the pinned tags, and shows only while it holds something or is open. ⌘7, the View menu and the palette always reach it.
  - Each view opens with its name and count. Today opens with the date alone. Its day scale and open time sit on a field one step darker, and todos outside the plan sit on a tray of the same tone below the plan (D58).
  - The footer holds the New, Search, Week, Projects and Plan buttons on the right.
  - The footer's left side shows one line, only when there is something to say: the core not answering, an error, focus, or the last phone check while the phone link is down. Clicking the focus line changes or ends focus.
  - Dates read "Wed 25 Nov", with the year added for dates outside the current year.
- 3.142 Closing the window leaves Dodo running, so the hotkey and the phone pull keep working. A Dock click reopens the window (Q27).
- 3.143 A core that misses two replies in a row is restarted. A core that keeps exiting waits longer before each restart, up to 30 s.

### 3.15 Waiting

A waiting todo is one where Pascal has done his part and someone else owes the next move.

- 3.151 Waiting is a state, not a tag, so a waiting todo keeps its tags. Who it waits on stays in the title.
- 3.152 Its date is the check-back date. A waiting todo always has one. Marking a todo waiting sets the date a week out unless a date is given.
- 3.153 Marking a todo waiting:
  - ⌘⇧K on a selected todo marks it waiting. On a waiting todo, ⌘⇧K makes it open again and keeps its date. The palette offers the same action, and an opened todo has a Waiting button, which reads Open Again while the todo waits, and the same ⌘⇧K.
  - In quick entry, phone capture and `dodo add`, a lone `~` or a `~` glued to a date ("~fri") marks the capture waiting. A date anywhere in the title becomes the check-back date. A `~` glued to anything else ("~5 min") stays in the title.
  - `dodo wait <id>… [date]` marks todos waiting, and `dodo wait --off <id>…` makes them open again.
  - The flip keeps the same todo. There is no copy, and the Logbook records the todo once, when it resolves.
- 3.154 A waiting row draws its ring dashed and shows when it comes back ("back Fri 27 Nov"). Once that date has passed it shows how late it is.
- 3.155 Waiting todos show in the Waiting view, at the end of Today once their date arrives, at the end of tag views, and in search. They never show in Inbox, Scheduled, Anytime or Untagged, and they can't be picked into a plan. Focus mode filters them like any todo.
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

- 3.161 A day scale shows the meetings between 8:00 and 18:00 as bars over the hours, with the open time above it.
- 3.162 Today shows the scale under the date, with a red pointer at the current time and the name of the meeting that is on or next. Planning shows it above the six steps for the day being planned.
- 3.163 Open time is what meetings leave free between 9:00 and 17:00. Today counts only what is left of the day.
- 3.164 A meeting isn't a todo. It has no checkbox, is never overdue and never takes a plan slot. Clicking one opens its call link, if it has one.
- 3.165 Events in Google's graphite color are routine (lunch, drives, training). They draw as thin grey bars and take up time, but Today never names one as the next meeting.
- 3.166 All-day, declined, free and working-location events are left out. Only the account's primary calendar is read.
- 3.167 `dodo agenda` prints a day's meetings and open time. `dodo agenda --login` signs in to Google.
- 3.168 The app reads the calendar every 5 minutes, on focus and on wake. Without a sign-in or a network it shows no scale.

### 3.17 Week

The week has its own window, so a todo can move to a day with room for it. The Week button, ⌘0, the Edit menu and the palette open it (D53).

- 3.171 Monday to Friday are five columns, and the weekend shares a sixth. On a weekend, today takes two thirds of that column. Every day is a darker field except today, which is light.
- 3.172 A day shows its scale and open time (3.16), its meetings by name, then its todos. A day with more than five meetings names four and counts the rest. Routine meetings show only on the scale.
- 3.173 Today lists the plan's open steps by rank, then late todos, then the day's others. The first open step is set in bold over the highlighter swipe of 3.86, one swipe per line, at the size of the other todos. What is finished folds into one line, "2 done", and a click on that line shows the list.
- 3.174 A past day shows only its meetings and what was finished on it, folded the same way.
- 3.175 A shelf below the days holds every open todo without a date that isn't in a plan.
- 3.176 Dragging a todo to a day gives it that date, and dragging it to the shelf clears the date. Either way it leaves the plan of today and later days, unless that plan is for the day it lands on. ⌘Z undoes both at once. A past day takes no drops.
- 3.177 The ring finishes a todo, and a click on its title opens it in the main window.
- 3.178 ⌘[ and ⌘] move a week back or ahead. Focus applies here too.

### 3.18 Projects

The project table has its own window, where about ten projects lie as cards. Pascal opens it, picks what gets attention and closes it. The Projects button, ⌘J, the View menu and the palette open it (D68).

- 3.181 A card has a name, one line on the outcome and a color. It holds no todos and no links to them.
- 3.182 The table has four zones. Now holds one card, Today three and This week five. The rest lie under Not this week.
- 3.183 Cards move by dragging, or with 1, 2, 3 and 0 on the selected card. A full zone refuses a card, and dropping onto a card swaps the two. A card moved into a taken Now swaps with the one there.
- 3.184 Now and Today clear overnight into This week, which can then hold more than five and wraps onto a second row. Monday clears the whole table. The core works this out on every read, so nothing runs at midnight.
- 3.185 A card says when it was last in play, and seven dots show the days of this week it was in play. A card fades after 14 days out of play. After 30 it asks to be kept or killed.
- 3.186 ↩ or a double-click opens a card's editor, which saves when a field loses the caret and when it closes. A new card without a name is never made.
- 3.187 Finishing or killing a card puts it in the box with an optional last line. The box folds into one line under the table, and Put back returns a card.
- 3.188 Esc closes the card editor when one is open, else the window. Every move is one step for ⌘Z. `dodo raw project.*` covers the window for scripts and Claude.

---

## 4. Out of scope

| Feature | Status |
|---|---|
| Projects that hold todos, and headings | Out. 0 in use. A project card (3.18) has no link to todos |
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
| Ivy Lee mode | |
| CLI with full parity | |
| Things import | |

---

## 7. Stack

| Part | Choice |
|---|---|
| Core | Rust crate `dodo` in `cli/`: library and CLI, all logic (D20) |
| App | Swift, in `mac/`. Draws only, and talks to `dodo serve` over stdin/stdout (D20) |
| Core dependencies | `rusqlite`, `serde`, `serde_json`. `curl` and `security` as subprocesses (D21) |
| Look | One typeface, warm greys, a red pointer and a yellow highlighter. Light and dark follow the system (D52, D64) |
| Protocol | `docs/protocol.md` |

Layout, schema, change log, repeat engine and importer are in `docs/plan.md` §2.
