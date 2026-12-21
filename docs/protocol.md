# Dodo core protocol

The contract between the Rust core (`cli/`) and its two clients, the `dodo` CLI and Dodo.app. The app speaks it through `dodo serve`. The CLI builds the same requests from argv.

## Transport

- `dodo serve` reads one JSON request per line on stdin and writes one JSON line per response on stdout.
- Request: `{"id":7,"cmd":"todo.complete","args":{"id":"k3f9qa"}}`
- Success: `{"id":7,"ok":<result>}`
- Failure: `{"id":7,"err":"no todo k3f9qa"}`

One-shot: `dodo raw CMD '{"json":"args"}'` runs one command and prints its result. `dodo raw CMD -` reads the args JSON from stdin, which suits payloads too big for argv (`dodo raw capture.import -`).

The CLI errors on a flag the command doesn't read (`dodo wait ID --date fri`) instead of ignoring it.
- A line that isn't UTF-8 or JSON gets `{"id":null,"err":"bad request: …"}`, and `serve` reads on.
- Event: `{"event":"changed"}`, sent within about 250 ms of a commit by another process, such as the CLI or a phone pull. `serve`'s own commits raise none, since the app refetches after each write. The app refetches what it shows.
- Replies carry the request's `id` and can arrive out of order. A `todo.add` whose text holds a link runs beside other requests, since its title lookup can take seconds, and its commit raises a change event. `agenda` runs beside them too.
- `serve` writes as actor `pascal` unless started with `--actor`.
- Any write command accepts `"dry_run":true` in `args`. It runs, returns its result with `"batch":null`, and rolls back.

## Conventions

- Ids are 6 lowercase Crockford base32 characters (`k3f9qa`).
- Dates are civil `YYYY-MM-DD` strings. Timestamps are Unix milliseconds.
- "Today" is the local date. `$DODO_TODAY=YYYY-MM-DD` overrides it for tests and screenshots.
- `$DODO_DB` overrides the database path.
- A date argument takes either `YYYY-MM-DD` or a phrase the parser knows (`tomorrow`, `fri`, `next week`, `in 3w`, `dec 3`). `null` clears it.
- Commands that act on todos take `"ids":[...]`. A single `"id"` also works.
- Every write returns `"batch"`, the change-log batch number, so a client can undo it.

## Shapes

### Todo

```json
{
  "id": "k3f9qa",
  "title": "Call Becky about the lease",
  "notes": "",
  "date": "2026-11-28",
  "state": "open",
  "tags": ["call", "personal"],
  "series": {"id": "p2m8xz", "rule": "FREQ=WEEKLY;BYDAY=FR", "mode": "fixed", "text": "every Fri", "active": true},
  "source": "pascal",
  "created_at": 1764000000000,
  "modified_at": 1764000000000,
  "completed_at": null,
  "deleted_at": null,
  "age_days": 3,
  "overdue_days": 0
}
```

- `state` is `open`, `waiting`, `done` or `deleted`. A waiting todo always has a `date`, its check-back date.
- `age_days` counts calendar days since creation, or since a waiting todo started waiting.
- `series` is `null` for a todo that doesn't repeat.
- A fixed `rule` with an interval above 1 carries `DTSTART=YYYY-MM-DD`, its first instance. Every later instance falls on that grid.
- `source` is the actor that created it: `pascal`, `claude`, `cli`, `phone` or `things`. Todos from the import that is now gone still carry `things`.
- `overdue_days` is today minus `date` when positive, else 0.
- `tags` are names, sorted by the tags' `sort` order.

### Tag

```json
{"name": "call", "letter": "c", "pinned": false, "sort": 3, "count": 4}
```

`count` is the number of open todos carrying the tag.

### Note

```json
{"id": "r7d2ka", "title": "", "body": "…", "tags": [], "pinned": false, "archived": false, "created_at": 0, "modified_at": 0}
```

### Project

```json
{"id": "p4k9sd", "name": "Harbor book", "outcome": "Manuscript to Dana by March 1"}
```

`outcome` is what done looks like, or empty.

### Parse result

```json
{
  "title": "Call Becky",
  "date": "2026-11-28",
  "tags": ["call"],
  "repeat": {"rule": "FREQ=WEEKLY;BYDAY=FR", "mode": "fixed", "text": "every Fri"},
  "url": null,
  "waiting": false,
  "spans": [{"start": 11, "end": 14, "kind": "date"}, {"start": 5, "end": 10, "kind": "tag"}]
}
```

- `spans` mark what the parser recognized, in UTF-16 code units, so `NSString` ranges line up.
- `kind` is `date`, `tag`, `repeat`, `url` or `wait`. A `~` glued to a date sits inside the `date` span.
- `waiting` is true when the text holds a lone `~` or a `~` glued to the parsed date.

## Commands

### Todos

| cmd | args | ok |
|---|---|---|
| `todo.add` | `text`, `notes?`, `date?`, `tags?`, `repeat?`, `parse?` (default true) | Todo |
| `todo.show` | `id` | Todo |
| `todo.edit` | `id`, `title?`, `notes?`, `date?`, `scope?` (`this` or `all`) | Todo. A null `date` on a waiting todo is an error |
| `todo.complete` | `ids` | `{"todos":[Todo], "next":[Todo]}`, where `next` holds new repeat instances. Works on open and waiting todos |
| `todo.reopen` | `ids` | `{"todos":[Todo]}`. Works on done and deleted todos |
| `todo.delete` | `ids` | `{"todos":[Todo], "next":[Todo]}`. Deleting a repeat instance skips to the next one |
| `todo.date` | `ids`, `date` | `{"todos":[Todo]}`. A null date on a waiting todo is an error. A todo that leaves today loses its rank |
| `todo.rank` | `id` or `ids`, `rank` (1 to 6, or `null` for none) | `{"todos":[Todo], "plan":[PlanItem]}`. Several `ids` take the ranks from `rank` on. A taken rank pushes its todo down to the next gap, and past 6 off the list. An undated or later todo gets today's date. A waiting or done todo is an error |
| `todo.wait` | `ids`, `on?` (default true), `date?` | `{"todos":[Todo]}`. On marks open todos waiting until `date`, default a week out. On a waiting todo it only moves the date, when one is given. Off makes waiting todos open and keeps their date. Other todos are skipped |
| `todo.tag` | `ids`, `add?`, `remove?`, `toggle?` (tag names), `scope?` | `{"todos":[Todo]}`. Unknown names create the tag. Toggle removes the tag when every todo has it, else adds it to all |
| `todo.repeat` | `id`, `repeat` (rule text such as `every 2 weeks`, or `null` to end the series). Any other value is an error | Todo |
| `todo.to_note` | `ids` | `{"notes":[Note]}`. Done and deleted todos are skipped |

`todo.add` with `parse` on runs the quick-entry parser over `text`. Parsed tokens are removed from the title. An explicit `date` or `repeat` arg wins over a parsed one, and explicit `tags` are added to parsed ones. A parsed `~` marks the new todo waiting, until the parsed or given date, else a week out. A title that is only a URL takes the page title as its title and the URL as its notes. An empty title takes the first line of the notes. An empty title with empty notes is an error and saves nothing.

`todo.edit` with `scope` `all` on a repeat instance also edits the series template. `date` is never applied to the template.

### Views

| cmd | args | ok |
|---|---|---|
| `view` | `name`, `tags?` (focus filter, any of), `source?`, `q?`, `limit?` | `{"name":…, "todos":[Todo], "plan":[PlanItem]?}` |
| `counts` | `tags?` | `{"inbox":2, "today":7, "overdue":3, "scheduled":31, "anytime":14, "waiting":4, "untagged":6, "notes":12, "tags":{"work":5}}` |
| `search` | `q` | `{"todos":[Todo], "notes":[Note]}`. Open and done todos, open first, at most 100. Deleted todos are left out. Matching ignores case for all of Unicode |

View names:

| name | todos |
|---|---|
| `today` | open or waiting, dated today or earlier and not ranked, oldest date first. `plan` holds the ranked ones |
| `inbox` | open, no date, no tags |
| `scheduled` | open with any date, by date |
| `anytime` | open, no date, at least one tag |
| `waiting` | waiting, by check-back date |
| `untagged` | open, no tags. Undated newest first, then dated by date |
| `tag:<name>` | open or waiting with that tag. Undated newest first, then dated by date |
| `logbook` | done, newest first, `limit` default 200. Purged after 90 days |
| `trash` | deleted, newest first. Purged after 30 days |
| `overdue` | open, dated before today |

PlanItem is `{"rank":1, "todo":Todo}`. Finished todos come first, with `rank` 0, in the order they were finished.

### Calendar

| cmd | args | ok |
|---|---|---|
| `agenda` | `date?` (default today), `days?` (1 to 7) | `{"date":…, "events":[{"title":"Standup", "start":810, "end":840, "routine":false, "url":"https://…"}], "open":240, "longest":90}`. With `days`, a list of these, one per day from `date` on |

- Every number is in minutes, and `start` and `end` count from local midnight. `url` is the call link or `null`.
- `open` is the free time between 9:00 and 17:00, and `longest` its longest stretch. For today both count from now.
- It asks Google on every call. Without a sign-in or a network it is an error.
- `$DODO_AGENDA` names a file to read in place of Google's reply, for tests and dev runs.

### Tags

| cmd | args | ok |
|---|---|---|
| `tag.list` | | `[Tag]` |
| `tag.add` | `name`, `letter?`, `pinned?` | Tag |
| `tag.edit` | `name`, `rename?`, `letter?` (`null` clears, one letter, never `j` or `k`), `pinned?`, `sort?` | Tag |
| `tag.merge` | `name`, `into` | Tag `into`. Every todo, note and series with `name` gets `into`, then `name` is deleted |
| `tag.delete` | `name` | `{}` |

### Notes

| cmd | args | ok |
|---|---|---|
| `note.list` | `archived?` (default false), `q?` | `[Note]`, pinned first, then newest |
| `note.add` | `title?`, `body`, `tags?` | Note |
| `note.edit` | `id`, `title?`, `body?`, `tags?`, `pinned?`, `archived?` | Note |
| `note.delete` | `ids` | `{}` |
| `note.to_todo` | `id` | Todo |

### Projects

| cmd | args | ok |
|---|---|---|
| `project.list` | none | `[Project]`, first on top |
| `project.add` | `name`, `outcome?` | Project, at the end |
| `project.edit` | `id`, `name?`, `outcome?` | Project |
| `project.move` | `id`, `to` (its new place, from 0) | `[Project]` |
| `project.delete` | `id` | `{}` |

### Change log

| cmd | args | ok |
|---|---|---|
| `log` | `limit?` (default 50), `actor?` | `[{"id":12, "at":…, "actor":"claude", "cmd":"todo.add", "summary":"add Call Becky", "undoes":null}]` |
| `undo` | `batch?` (default the actor's own last batch that isn't undone), `force?` | the new batch |

Undo refuses when a row in the batch has changed since. `force` overrides. A tag the batch created stays when a later batch still uses it.

### Other

| cmd | args | ok |
|---|---|---|
| `parse` | `text` | Parse result. Reads nothing, writes nothing |
| `capture.import` | `items`: `[{id, text, created_at?}]` | `{"imported":2, "todos":[Todo]}`. Writes as `phone`. Every id lands in `capture_seen`, and an id already there is skipped, so the caller deletes all it sent after success. A capture longer than one line or 1,000 characters is imported unparsed (SPEC 3.25) |
| `export` | `format` (`json` or `md`) | `{"text":…}` |
