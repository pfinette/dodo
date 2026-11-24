# ToDo App — Spec v0.1

Draft for iteration. Design, stack and implementation come after this settles.

---

## 0. Principles

- One user. No accounts, sharing, assignees or collaboration.
- As fast and calm as Things. Every common action works from the keyboard.
- Fewer concepts than Things. Each concept has to earn its place from how Pascal actually works.
- AI is a first-class user. Anything the UI can do, the CLI can do.
- Data is local, plain and exportable.

---

## 1. Background

Doit replaces Things. How Things was actually used shaped the concept list: no projects, checklists or deadlines, tags instead of areas, and a daily plan in place of This Evening.

---

## 2. Concepts

| Concept | Fields |
|---|---|
| Todo | id, title, notes, date?, deadline?, tags[], repeat?, state (open / done / deleted), created, modified, completed, source |
| Note (sticky) | id, title?, body, tags[], pinned, archived, created, modified |
| Tag | name, color?, pinned-as-view |
| Repeat rule | belongs to a series; generates one open todo at a time |
| Day plan (Ivy Lee) | date, ordered todo ids, cap |
| Change log | every write, with actor (pascal / claude / cli) and timestamp |

---

## 3. Features

### 3.1 Capture

- 3.11 Global hotkey opens quick entry from anywhere on the Mac.
- 3.12 New todos land in the Inbox unless the entry sets a date or tag.
- 3.13 The title parses inline dates and tags ("tomorrow", "fri", "dec 3", "in 3w", `#work`). The entry shows what it understood before saving.
- 3.14 A pasted or dropped URL fetches the page title as the todo title and puts the URL in notes.
- 3.15 A todo never saves with a blank title. The first line of notes or the URL fills in.
- 3.16 Capture also works from the CLI and from AI. iPhone and email capture depend on Q2.

### 3.2 Todo anatomy

- 3.21 One-line title, optional multi-line notes.
- 3.22 Notes render light markdown.
- 3.23 URLs, email addresses and phone numbers in titles and notes are clickable (browser, mailto, tel/FaceTime).
- 3.24 Each todo shows its age once it is older than a few days.

### 3.3 Dates

- 3.31 Two optional dates. **Date** says when the todo shows up (Things' "When"). **Deadline** is a hard limit and shows a countdown. See Q1.
- 3.32 A todo past its date stays in Today and shows how long it has been overdue ("4d").
- 3.33 One-key reschedule: tomorrow, next week, next month, pick a date, clear.
- 3.34 Dates can be far out (years). The tickler use case must stay cheap.

### 3.4 Repeats

- 3.41 Fixed schedule: every N days / weeks / months / years, specific weekdays, nth weekday of a month, last day of a month.
- 3.42 After-completion mode: the next todo lands one interval after the completion date. Example: weekly todo due Monday, completed Wednesday, next one lands the following Wednesday.
- 3.43 Only the next instance appears in views. Templates never show up as todos.
- 3.44 Missed fixed repeats don't pile up. One open instance exists at a time, so a missed daily todo shows once, not twice.
- 3.45 Edits ask whether they apply to this instance or the whole series.
- 3.46 Optional deadline offset per series (show Monday, deadline Friday).

### 3.5 Tags

- 3.51 Tags replace areas. A todo can carry several.
- 3.52 Pinned tags appear as sidebar views.
- 3.53 Any view can filter by one or more tags.
- 3.54 Focus mode sets a tag filter across every view ("only Work" until switched off).
- 3.55 Starting set, from current areas and captures: `work`, `personal`, `email`, `call`, `buy`, `read`. Pseudo-projects become tags (`#rewire`, `#960`).

### 3.6 Views

| View | Shows |
|---|---|
| Today | Ivy Lee list on top, then everything else dated today or earlier |
| Inbox | Unprocessed captures |
| Scheduled | Every todo with a date, grouped by day / week / month |
| Anytime | Open todos without a date |
| Notes | Stickies |
| Logbook | Done todos by day, searchable |
| Tag views | One per pinned tag |

Someday depends on Q3.

### 3.7 Ivy Lee mode

The method: at the end of each day, pick up to six todos for tomorrow, rank them, work them in order, carry the unfinished ones forward.

- 3.71 A planning session opens at a set time each evening, or on demand.
- 3.72 Candidates are listed in this order: unfinished plan items from today, todos dated tomorrow, overdue todos, Inbox, then search across everything.
- 3.73 Pascal picks and drags to rank. Default cap is 6 (see Q4).
- 3.74 Today shows the plan numbered and prominent, with the next unfinished item highlighted. Other todos for today sit below.
- 3.75 Unfinished plan items carry into the next session with a "carried 2×" count.
- 3.76 The planning session doubles as a daily review. Each overdue todo needs a decision: today, reschedule, park, or delete.
- 3.77 Plan vs done is kept per day, so the history is queryable.
- 3.78 AI can propose a plan through the CLI. Pascal confirms it.

### 3.8 Notes (stickies)

- 3.81 A separate section for ideas and scraps that aren't todos.
- 3.82 Optional title, free body, tags shared with todos.
- 3.83 Pin, archive, search.
- 3.84 Convert note → todo and todo → note in one action.
- 3.85 Initial content comes from the Ideas area and the idea-like Someday items.

### 3.9 Completion and Logbook

- 3.91 A completed todo leaves active views after a short delay, with undo.
- 3.92 The Logbook groups by day, filters by tag, searches, and can reopen a todo.
- 3.93 Delete moves to a trash kept 30 days. No "canceled" state, since it has never been used.
- 3.94 The Logbook is kept forever.

### 3.10 AI and CLI access

- 3.101 The CLI covers everything the GUI does: add, list by view, show, edit, complete, reopen, delete, reschedule, tag, repeat, notes, Ivy Lee plan, search, Logbook queries, export.
- 3.102 Every command supports `--json` and uses stable ids.
- 3.103 CLI and GUI run at the same time safely. The GUI updates live when the CLI writes.
- 3.104 Every change records its actor. Views can filter "added by AI".
- 3.105 AI changes can be undone from the change log. Writes support `--dry-run`.
- 3.106 A thin MCP server can wrap the CLI later.
- 3.107 Target uses: morning brief, weekly review, todo from an email, "what did I finish last week".

### 3.11 Search and keyboard

- 3.111 Instant search across todos, notes, tags and the Logbook.
- 3.112 Command palette for every action.
- 3.113 Multi-select with bulk actions (tag, reschedule, complete, delete).

### 3.12 Data

- 3.121 One local SQLite file in a folder restic already backs up.
- 3.122 Export to JSON and Markdown.
- 3.123 One-time import from Things: open todos, notes, dates, deadlines, areas → tags, optional Logbook. AppleScript can't read repeat rules, so repeating series get re-entered by hand or by Claude.

---

## 4. Things features left out

| Feature | Reason |
|---|---|
| Projects and headings | 0 in use |
| Areas | Become tags |
| Canceled state | Never used |
| This Evening | Ivy Lee covers the shape of the day |
| Sharing, Things Cloud account | One user |
| Checklists | Pending Q9 |
| Calendar events in Today | Pending Q8 |

---

## 5. Open questions

| # | Topic | Question | Lean |
|---|---|---|---|
| Q1 | Dates | One "show up" date plus a rare deadline, or a single due date? | Date + optional deadline. Matches real use. |
| Q2 | iPhone | Do you capture on the phone? Options are (a) desktop only, capture via Claude/CLI, (b) iOS Shortcut or share sheet posting to a small endpoint on IMSAI or Big Blue, (c) a full iOS app. | (b). This choice drives the stack more than anything else. |
| Q3 | Someday | Keep a "Later" state hidden from Anytime, fold it into Notes, or drop it? | Keep "Later". Merging would double Anytime. |
| Q4 | Ivy Lee cap | Hard 6, soft 6 with a warning, or configurable? | Soft 6. |
| Q5 | Ivy Lee timing | Plan in the evening for tomorrow, in the morning for today, or both? | Both, evening as default. |
| Q6 | Shopping | A dedicated shopping list, or a `#buy` tag? | `#buy` tag. |
| Q7 | Reminders | Do you want time-of-day notifications (e.g. a daily todo at 6pm)? | Unknown. |
| Q8 | Calendar | Show today's calendar events in Today? | Unknown. |
| Q9 | Checklists | Do you use Things checklists? Would markdown checkboxes in notes do? | Unknown. AppleScript can't see checklists. |
| Q10 | Links | Saved links as todos, as notes, or a read-later list? | `#read` tag on todos. |
| Q11 | Devices | More than one Mac? | Unknown. Affects sync. |

---

## 6. Proposed V1 cut

| V1 | Later |
|---|---|
| Capture, Inbox, quick entry | iPhone capture (after Q2) |
| Todo anatomy, dates, repeats | Weekly review view |
| Tags, focus mode | Email → todo |
| All views, Notes, Logbook | MCP wrapper |
| Ivy Lee mode | Menu bar item showing the plan |
| CLI with full parity | Plan-vs-done stats |
| Things import | Reminders (after Q7) |
