# Decisions

## Decided

| # | Date | Decision | Why |
|---|---|---|---|
| D1 | 2026-11-24 | Single user. No accounts, sharing or collaboration | The app is for Pascal only |
| D2 | 2026-11-24 | One optional date per todo. No deadlines (Q1) | Things deadlines only ever marked Ivy Lee picks. One date means both "show up" and "due" |
| D3 | 2026-11-24 | iPhone capture, write-only (Q2) | Capture happens on the phone; reviewing happens on the Mac |
| D4 | 2026-11-24 | Drop Someday (Q3) | Notes hold parked ideas; parked todos stay in Anytime |
| D5 | 2026-11-24 | Ivy Lee cap is a soft 6 (Q4) | A seventh pick warns but works |
| D6 | 2026-11-24 | Ivy Lee planning in evening (default) and morning (Q5). Superseded by D31 | Classic method plus a fallback |
| D7 | 2026-11-24 | Shopping is a `#buy` tag (Q6). Superseded by D27 | No separate list concept |
| D8 | 2026-11-24 | No reminders or notifications (Q7) | Overdue todos show prominently instead |
| D9 | 2026-11-24 | No calendar in Today for V1 (Q8) | V2 candidate |
| D10 | 2026-11-24 | No checklists (Q9) | Not used |
| D11 | 2026-11-24 | Saved links become `#read` todos (Q10). Superseded by D27 | Keeps links in the same system |
| D12 | 2026-11-24 | One Mac, no sync (Q11) | Only the phone capture path crosses devices |
| D13 | 2026-11-24 | Tag names never show in a todo's title or list row | Rows stay clean; tags live in the detail view |
| D14 | 2026-11-24 | Empty todos are discarded, never kept | Things kept abandoned drafts |
| D15 | 2026-11-24 | `#buy` and `#read` show only in their own views, not in Anytime (Q14). Superseded by D27 | Anytime stays a list of real todos |
| D16 | 2026-11-24 | No iCloud Drive. Superseded by D43 | Pascal doesn't use it |
| D17 | 2026-11-24 | Rows show each tag's shortcut letter in a small grey box, Things-style (Q12) | Quiet marker; the letter doubles as the tag's shortcut |
| D18 | 2026-11-24 | Phone capture goes through a Storage Box sub-account over WebDAV (Q13). Superseded by D38 | No iCloud; Shortcuts has no FTP action, and plain FTP sends the password in the clear |
| D19 | 2026-11-24 | The app is WOPR, the CLI `wopr` (Q15). Superseded by D29 | The *WarGames* computer, same film as the IMSAI; its name already says "plan" |
| D20 | 2026-11-24 | Swift app on a Rust core. The app runs `wopr serve` and sends it the CLI's own commands (Q16) | `NSTextView` and `NSPanel` beat egui on text and quick entry. Logic stays in Rust, erg-style, and CLI parity is structural |
| D21 | 2026-11-24 | Core depends on `rusqlite`, `serde` and `serde_json`. Network and Keychain go through `curl` and `security` subprocesses (Q17) | `serve` must parse JSON. No TLS stack compiled in |
| D22 | 2026-11-24 | Database at `~/.config/wopr/wopr.db`, with a daily `VACUUM INTO` snapshot, 14 kept (Q18) | `~/.config` links into `~/dotfiles`, which restic backs up daily. Snapshots stay consistent when restic catches the live file mid-write |
| D23 | 2026-11-24 | One day of throwaway spikes before the build: quick-entry panel, notes editor, `serve` round trip (Q21) | Retires the three biggest risks first |
| D24 | 2026-11-24 | No launchd agent for phone pulls. A batch records only `undoes`, not `undone_by` | Nobody asked for the agent. One link direction is enough |
| D25 | 2026-11-24 | hardware-ui, with Paper in light mode (dark mode and the faceplate superseded by D33): a near-white screen (`#F8F8F5`) one step lighter than its face (`#DCD9D1`). Dark mode keeps the backlit screen (Q19) | A dark screen in a light window tires the eye in an app read all day. Paper beat a tinted daylight LCD |
| D26 | 2026-11-24 | LED green for the plan, red for overdue. Darker values on Paper: green text `#2A7434`, red `#B5342B` (Q20) | One hue each across themes. Text stays above 4.5:1 on either screen |
| D27 | 2026-11-25 | No Buy or Read views. `buy` and `read` are ordinary tags, Anytime shows every tagged undated todo, and links land in the Inbox untagged | Pascal doesn't use them. They cluttered the sidebar |
| D28 | 2026-11-25 | The Logbook keeps done todos 90 days. Trash keeps 30. The daily upkeep purges both | The Logbook was kept forever. Old done todos are noise, and the daily snapshots cover recovery |
| D29 | 2026-11-25 | The app is AL 1, the CLI `al1`. Data lives in `~/.config/al1`, env vars start `AL1_`, and the Keychain item is `al1-capture`. `install.sh` moves a WOPR install over once | A Braun-style model code: AL for Aufgabenliste (task list), 1 for the first. Rams named products by function and number. WOPR was a costume. Every identifier is the name without its space, since "AL" alone names a family, not a product, and can't be searched |
| D30 | 2026-11-25 | The icon is six round keys on the warm grey face: two lit green, the next ringed in green, three blank. `scripts/icon.py` draws it | The day plan as a Braun keypad. It still reads at 16 px, where the plan-screen device turned to mush |
| D31 | 2026-11-26 | Planning has one TODAY \| TOMORROW switch, default tomorrow. Plan commands take a `date`, not a session (supersedes D6) | Evening/morning and today/tomorrow said the same thing twice |
| D32 | 2026-11-26 | `email` and `call` merge into one tag, `contact`, letter C. `tag.merge` does the merge | Both mean "reach a person". One tag, one letter |
| D33 | 2026-11-26 | One layout: the flat window, all screen, graphite in dark mode. The Classic faceplate is gone (Q26) | Pascal uses only the compact layout |
| D34 | 2026-11-26 | The daily upkeep drops change-log batches older than 90 days. They can no longer be undone | Old row images kept purged todos alive and grew the file without end. Nobody undoes a three-month-old batch |
| D35 | 2026-11-26 | The app, the Swift target and the bundle are Doit (`local.doit`). The CLI is `doit`, data lives in `~/.config/doit/doit.db`, and env vars start `DOIT_`. The Keychain item and Storage Box folder keep the name `al1-capture`. Supersedes D29's names | Pascal wanted one plain name. `do` is reserved in zsh, bash and Swift, so Doit it is. `al1-capture` lives off this Mac, on the phone and the Storage Box |
| D36 | 2026-11-27 | Waiting is a todo state (open / waiting / done / deleted), not a tag. Its one date is the check-back date, and it always has one. Waiting todos get their own view and a WAITING section in Today once due, and stay out of Inbox, Scheduled, Anytime, Untagged and the plan | Things had a Waiting tag with 0 uses. A tag files a todo but neither moves it out of the way nor brings it back |
| D37 | 2026-11-27 | Marking a todo waiting flips the same todo. There is no done copy. The default check-back is one week, and who it waits on stays in the title | Pascal doesn't use the Logbook as a record of work. One week fits email. He always knows who he waits on |
| D38 | 2026-11-28 | Phone capture goes through a Reminders list named `Doit` over iCloud. The app reads it with EventKit and hands it to `doit raw capture.import`. The Storage Box, WebDAV and the `al1-capture` Keychain item are gone. Supersedes D18. Superseded by D43 | Captures queue on the phone when it's offline, and the phone holds no password. iCloud Reminders syncs in seconds and needs no iCloud Drive, so D16 stands |
| D39 | 2026-11-30 | In the plan, the next step's number is a full green fill. Done steps' numbers are accent text on accent at 20% over the screen (`doneTint`). Unplanned slots stay outlined. Supersedes the lit done steps and outlined next step of D25 | Full green on done steps pulled the eye to finished work. The next step is the one to do, and the title meter already counts what's done |
| D40 | 2026-12-01 | Keys are keycaps: a capsule with a hairline edge, a face a step lighter than the screen, and the legend in DIN. The main key on a screen (PLAN, COMMIT, SET) is lit, a green fill with an ink legend. Switches are a track with a raised thumb. ⌘/ opens its own window, picking a date opens a flat month calendar, and planning captions are short names with the instructions in a plain sentence. Supersedes "no outlined buttons" in plan §3.1 | Bare-word keys in the same DIN capitals as captions read as captions (PLAN the key beside PLAN the heading). The shortcuts sheet was wider than the window, which blocked dragging and Quit. The system calendar brought system blue. Learned on rdcl Invoice first |
| D41 | 2026-12-03 | A done plan step's title is struck through, on top of its dimmed text and tinted number. Todos outside the plan are not | A dimmed title alone reads as quieter, not finished. The line makes a finished step read as crossed off the list |
| D42 | 2026-12-06 | Doit is renamed Dodo, for the bird and for "do do". The app, Swift target and Reminders list are `Dodo`, the bundle is `local.dodo`, the CLI and crate are `dodo`, data lives in `~/.config/dodo/dodo.db`, and env vars start `DODO_`. The Keychain item and Storage Box folder keep `al1-capture`. Supersedes D35's names | Dodo is free to publish. The repo is public with MIT-licensed releases again. The icon is a dodo head in ink on the Braun face, with a green eye |
| D43 | 2026-12-07 | Phone capture goes through text files in the iCloud Drive folder `Dodo`, one per capture. The app reads the folder, hands the files to `dodo raw capture.import` and deletes them. EventKit and the Reminders permission are gone. Supersedes D38 and D16 | The Mac's reminders daemon fetches from iCloud only when Reminders.app asks, and other apps can't ask, so captures waited until Reminders opened. iCloud Drive syncs in the background, and Pascal uses it again |
| D44 | 2026-12-07 | Dodo is build-only. GitHub Releases carry notes but no zips, and `install.sh` has no `--zip` | Pascal doesn't want to ship binaries |
| D45 | 2026-12-07 | J and K move down and up next to the arrows, in lists and planning. Planning's Got it moves from K to ⌘K, as in lists, and no tag can take J or K as its letter | Pascal moves with J/K in Post too. Lists and planning now share one key for Got it |
| D46 | 2026-12-09 | The sidebar runs Inbox, Today, Anytime, Waiting, Scheduled (⌘1–⌘5), then a gap, then Notes, Untagged, Logbook, Trash. Scheduled shows no count. Supersedes the slot in Q28 | Scheduled todos come to Pascal on their date, so he doesn't browse that view for work |
| D47 | 2026-12-10 | Planning's TODAY \| TOMORROW switch moves unsaved picks to the other day. Otherwise it loads that day's saved plan, so a saved plan never lands on the other day by accident. No separate copy command | The switch threw away unsaved picks, and Pascal had to redo a plan drafted for the wrong day |
| D48 | 2026-12-10 | Planning no longer requires a decision on each overdue and due waiting todo before commit. The DECIDE counter goes. The decision keys stay, as optional review | The gate blocked Commit with no clear reason, three times. Picking a todo already says Pascal will do it today |
| D49 | 2026-12-10 | The day switch also moves a saved plan into a day with no plan, and commit takes the moved todos off the day they came from. Refines D47 | Pascal committed a plan to tomorrow by accident and couldn't move it to an empty today |
| D50 | 2026-12-11 | Phone capture posts to the ntfy topic `dodo` on IMSAI. The app streams the topic and imports each message as it arrives. The Shortcut saves an iCloud Drive backup file first and deletes it after a good send, so the iCloud folder stays as the offline path. The phone's token can only write to `dodo` and the Mac's can only read it. Refines D43 | iCloud Drive took minutes to a day to bring captures to an awake Mac, and up to 43 minutes after wake. ntfy delivers in about a second and replays a sleeping Mac's backlog on wake. An own iPhone app could queue offline, but a free signing team makes it expire weekly |
| D51 | 2026-12-12 | A day strip in Today and planning shows meetings and open time from Google Calendar, read only. The core asks Google's API through `curl`, with the refresh token in the Keychain item `dodo-calendar`. Open time counts 9:00 to 17:00. Graphite events are routine. Supersedes D9 | Six picks meant the same on a free day and a full one. Apple's Calendar hides an event's color and risks the sync lag of D43, and the API gives the CLI the same view |
| D52 | 2026-12-12 | A new look, less but better: the system font, warm greys, and one orange that means now. The next step is the headline. The day strip is a scale with a pointer. Tag names show on rows, late todos are bold instead of red, and the sidebar is a step of tone with no keys, letters or most counts. The icon's bird turns orange. Supersedes D13, D17, D25, D26, D33 and D40, and the plan colors of D39 and D41 | Every part of the old window asked for attention: two signal colors, three typefaces, boxed letters, meters and rules. Now the eye lands on the hour and the step |
| D53 | 2026-12-12 | The week has its own window: meetings and todos by day, with undated todos on a shelf below. Dragging sets the date and takes the todo out of another day's plan. It opens from a Week button, ⌘0, the Edit menu and the palette. Scheduled stays as it is | A date is easier to pick with the meetings in view. The main window is too narrow for seven days. ⌘⇧W was the first shortcut, but the key never reached Dodo in testing, most likely because another app takes it |

## Open

Calls made during the build. Each is implemented as stated, and confirming it moves it to Decided.

| # | Question | Built as |
|---|---|---|
| Q22 | What puts a todo in the Inbox? | Open, no date and no tags (3.12 read literally). Giving it a tag or a date files it. There is no inbox flag |
| Q23 | How does an AI propose a plan (3.810)? | Claude writes the plan with `plan.set`. The planning session opens pre-filled with it, and Pascal's commit replaces it. There is no "proposed" state |
| Q24 | Should D23's spikes be throwaway code? | No. Each spike became the production component, and all three risks are retired (plan §1.5) |
| Q25 | What does closing quick entry by clicking away do? | Saves non-empty text, as Things does. Esc discards |
| Q28 | Which keys, syntax and view slot does waiting get? | ⌘⇧K toggles in lists and the palette, W toggles and K resolves in planning, `~` marks captures, and the Waiting view sits after Anytime at ⌘5, which moves Untagged … Trash down one key. The card has a WAITING chip next to TO NOTE and takes ⌘⇧K. Waiting rows draw a dashed checkbox |
| Q27 | Does closing the window quit Dodo? | No. The app keeps running for the ⌃Space hotkey and the phone pull. A Dock click reopens the window, and ⌘Q quits |

Proposals and their reasoning are in `docs/plan.md`.
