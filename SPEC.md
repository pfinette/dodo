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

Dodo replaces Things. How Things was actually used shaped the concept list: no projects, checklists or deadlines, tags instead of areas, and ranks for today in place of This Evening.

The GYSHIDO page (3.18) came later. It keeps the big projects in sight, and they hold no todos.

---

## 2. Concepts

| Concept | Fields |
|---|---|
| Todo | id, title, notes, date?, tags[], repeat?, state (open / waiting / done / deleted), waiting since?, created, modified, completed, source |
| Note (sticky) | id, title?, body, tags[], pinned, archived, created, modified |
| Tag | name, color?, pinned-as-view |
| Repeat rule | belongs to a series; generates one open todo at a time |
| Rank (Ivy Lee) | date, todo id, 1 to 6 |
| Project | id, name, what done looks like, place in the list |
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
| Today | Ranked todos on top (3.8), then everything else dated today or earlier, then a WAITING section of waiting todos due today or earlier |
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

### 3.8 Ranking today

The Ivy Lee method, inside Today: rank up to six todos and work them in order. There is no planning session (D69).

- 3.81 1 to 6 gives the selected todo that number and moves it to the top of Today. The numbers stay as pressed, so gaps are fine.
- 3.82 A number that is taken pushes its todo down one, and so on to the next gap. A todo pushed past 6 goes back to the tray.
- 3.83 The todo's own number again, or 0, takes it off. ⌘Z undoes any of this.
- 3.84 After a todo leaves the tray the selection moves to the next one there, so a row of digits ranks a day.
- 3.85 Dragging ranks too. A drop on a ranked todo takes its number, a drop under the last one adds one, and a drop in the tray takes the number off.
- 3.86 The open ranked todo with the lowest number is set in bold over a yellow highlighter swipe, at the size of the other rows. Finishing it moves the swipe to the next.
- 3.87 A finished ranked todo gives up its number. It moves above the open ones, in the order of finishing, with a check mark and a grey title, struck through. Reopening it puts it back in the tray.
- 3.88 1 to 6 works in every list. A todo without a date, or with a later one, gets today's date. A waiting or done todo can't be ranked.
- 3.89 Ranks last for the day. The next morning every todo is unranked, and the day's ranks stay in the history and in the JSON export.
- 3.810 A ranked todo that starts waiting, loses its date or moves to a later day loses its number.
- 3.811 With nothing ranked, the top of Today asks "What matters today?".
- 3.812 `dodo rank ID... N` ranks from the CLI, and `dodo rank ID... off` takes the numbers off.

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

- 3.111 The CLI covers everything the GUI does: add, list by view, show, edit, complete, reopen, delete, reschedule, tag, wait, repeat, notes, ranks, search, Logbook queries, export.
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
- 3.126 J and K move down and up wherever ↓ and ↑ do, in lists, except while typing. A tag's letter is a letter other than J or K, since digits rank todos.
- 3.127 An open todo card takes ⌘K, ⌘S, ⌘⇧K and ⌘T as the list does, even while a field has focus.

### 3.13 Data

- 3.131 One local SQLite file at `~/.config/dodo/dodo.db`, which restic backs up through `~/dotfiles`. The first write each day saves a `VACUUM INTO` snapshot, and 14 are kept.
- 3.132 Export to JSON and Markdown.

### 3.14 Window

- 3.141 The window opens at 800×668 (D52). Each time it opens, it snaps to the top right of the main screen, 12 pt in from the edges, and keeps the size it was last given (D60).
  - Views run down a slightly darker sidebar, the current one in bold. Pinned tags follow. The sidebar shows no counts (D55).
  - Inbox and Untagged are the piles to empty. Each has a dot in the left margin, in the tone of its name, while it holds something (D56, D61). Untagged sits last, under the pinned tags, and shows only while it holds something or is open. ⌘7, the View menu and the palette always reach it.
  - Each view opens with its name and count. Today opens with the date alone. Its day scale and open time sit on a field one step darker, and todos without a rank sit on a tray of the same tone below the ranked ones (D58).
  - The footer holds the New, Search and Week buttons on the right.
  - The footer's left side shows one line, only when there is something to say: the core not answering, an error, focus, the last phone check while the phone link is down, what done looks like for the project under the pointer, or what 1 to 6 do to the selected todo. Clicking the focus line changes or ends focus.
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
- 3.155 Waiting todos show in the Waiting view, at the end of Today once their date arrives, at the end of tag views, and in search. They never show in Inbox, Scheduled, Anytime or Untagged, and they can't be ranked. Focus mode filters them like any todo.
- 3.156 A due waiting todo needs one of three decisions:

  | Decision | Key | Result |
  |---|---|---|
  | Got it | ⌘K | Done, into the Logbook |
  | Nudge | ⌘⇧K | Open again with its date, so it sits in Today and can be ranked. Pascal marks it waiting again once he has nudged |
  | Wait more | ⌘S | New check-back date |
- 3.157 A repeating instance can wait. Getting it completes it, and the series moves on as usual.

### 3.16 Calendar

Dodo reads the day's meetings from Google Calendar, so the ranked todos can fit the day. It never writes to the calendar and stores no events.

- 3.161 A day scale shows the meetings between 8:00 and 18:00 as bars over the hours, with the open time above it.
- 3.162 Today shows the scale under the date, with a red pointer at the current time and the name of the meeting that is on or next.
- 3.163 Open time is what meetings leave free between 9:00 and 17:00. Today counts only what is left of the day.
- 3.164 A meeting isn't a todo. It has no checkbox, is never overdue and never takes a rank. Clicking one opens its call link, if it has one.
- 3.165 Events in Google's graphite color are routine (lunch, drives, training). They draw as thin grey bars and take up time, but Today never names one as the next meeting.
- 3.166 All-day, declined, free and working-location events are left out. Only the account's primary calendar is read.
- 3.167 `dodo agenda` prints a day's meetings and open time. `dodo agenda --login` signs in to Google.
- 3.168 The app reads the calendar every 5 minutes, on focus and on wake. Without a sign-in or a network it shows no scale.

### 3.17 Week

The week has its own window, so a todo can move to a day with room for it. The Week button, ⌘0, the Edit menu and the palette open it (D53).

- 3.171 Monday to Friday are five columns, and the weekend shares a sixth. On a weekend, today takes two thirds of that column. Every day is a darker field except today, which is light.
- 3.172 A day shows its scale and open time (3.16), its meetings by name, then its todos. A day with more than five meetings names four and counts the rest. Routine meetings show only on the scale.
- 3.173 Today lists the ranked todos, then late ones, then the day's others. The first ranked one is set in bold over the highlighter swipe of 3.86, one swipe per line, at the size of the other todos. What is finished folds into one line, "2 done", and a click on that line shows the list.
- 3.174 A past day shows only its meetings and what was finished on it, folded the same way.
- 3.175 A shelf below the days holds every open todo without a date.
- 3.176 Dragging a todo to a day gives it that date, and dragging it to the shelf clears the date. A todo that leaves today loses its rank. ⌘Z undoes both at once. A past day takes no drops.
- 3.177 The ring finishes a todo, and a click on its title opens it in the main window.
- 3.178 ⌘[ and ⌘] move a week back or ahead. Focus applies here too.

### 3.18 GYSHIDO

A page in the sidebar that keeps the big projects in sight (D70), named after the Get Your Shit Done rules at gyshido.com. Each is an order to yourself, such as "Finish the book". The sidebar, ⌘J, the View menu and the palette open it.

- 3.181 A project has a name and one line on what done looks like. It holds no todos, dates or states, and no links to todos.
- 3.182 The order is yours, and the first line is the main thing. It is set large, in capitals, behind a red 一、, which means first. The others stay small.
- 3.183 The page opens by itself the first time the app comes forward each day, unless it is empty or something is open. Any key goes on to Today.
- 3.184 Dragging a line onto another gives it that place, so the top makes it the big one. ⌘Z undoes it.
- 3.185 The verb and its small words are grey and end where the names begin, so the names read down one edge. "Finish the book" splits after "the". A name of one word has no verb.
- 3.186 What done looks like shows under the first line, and in the footer for the line under the pointer.
- 3.187 Clicking a line opens both texts, with Put first and Delete. It saves when it closes. New, or ⌘N on the page, adds one at the end, and one without a name is never made.

---

## 4. Out of scope

| Feature | Status |
|---|---|
| Projects that hold todos, and headings | Out. 0 in use. A project (3.18) has no link to todos |
| Areas | Out. Become tags |
| Deadlines | Out. One date does both jobs |
| Someday | Out. Notes and Anytime absorb it |
| Checklists | Out. Not used |
| Reminders / notifications | Out. Overdue items show prominently instead |
| Canceled state | Out. Never used |
| This Evening | Out. Ranks cover the shape of the day |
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
| Tags, focus mode | Menu bar item showing the ranked todos |
| All views, Notes, Logbook | Ranked-vs-done stats |
| Ranking today | |
| CLI with full parity | |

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
