# Decisions

## Decided

| # | Date | Decision | Why |
|---|---|---|---|
| D1 | 2026-11-24 | Single user. No accounts, sharing or collaboration | The app is for Pascal only |
| D2 | 2026-11-24 | One optional date per todo. No deadlines (Q1) | Things deadlines only ever marked Ivy Lee picks. One date means both "show up" and "due" |
| D3 | 2026-11-24 | iPhone capture, write-only (Q2) | Capture happens on the phone; reviewing happens on the Mac |
| D4 | 2026-11-24 | Drop Someday (Q3) | Notes hold parked ideas; parked todos stay in Anytime |
| D5 | 2026-11-24 | Ivy Lee cap is a soft 6 (Q4) | A seventh pick warns but works |
| D6 | 2026-11-24 | Ivy Lee planning in evening (default) and morning (Q5) | Classic method plus a fallback |
| D7 | 2026-11-24 | Shopping is a `#buy` tag (Q6) | No separate list concept |
| D8 | 2026-11-24 | No reminders or notifications (Q7) | Overdue todos show prominently instead |
| D9 | 2026-11-24 | No calendar in Today for V1 (Q8) | V2 candidate |
| D10 | 2026-11-24 | No checklists (Q9) | Not used |
| D11 | 2026-11-24 | Saved links become `#read` todos (Q10) | Keeps links in the same system |
| D12 | 2026-11-24 | One Mac, no sync (Q11) | Only the phone capture path crosses devices |
| D13 | 2026-11-24 | Tag names never show in a todo's title or list row | Rows stay clean; tags live in the detail view |
| D14 | 2026-11-24 | Empty todos are discarded, never kept | Things kept abandoned drafts |
| D15 | 2026-11-24 | `#buy` and `#read` show only in their own views, not in Anytime (Q14) | Anytime stays a list of real todos |
| D16 | 2026-11-24 | No iCloud Drive | Pascal doesn't use it |
| D17 | 2026-11-24 | Rows show each tag's shortcut letter in a small grey box, Things-style (Q12) | Quiet marker; the letter doubles as the tag's shortcut |
| D18 | 2026-11-24 | Phone capture goes through a Storage Box sub-account over WebDAV (Q13) | No iCloud; Shortcuts has no FTP action, and plain FTP sends the password in the clear |
| D19 | 2026-11-24 | The app is WOPR, the CLI `wopr` (Q15) | The *WarGames* computer, same film as the IMSAI; its name already says "plan" |

## Open

None.

## Stack (not started)

Starting position from Pascal's notes:

- Rust and egui, the default
- Tauri only with a very good reason
- Swift / native macOS worth exploring, no commitment

D3 and D12 make the Mac app stack independent of the phone. With a Shortcut for capture, nothing on the phone needs code.
