# WOPR

A personal todo app for one user, meant to replace Things. Fast and calm, keyboard first, with an Ivy Lee daily plan and full CLI access for AI.

Named after the War Operation Plan Response computer in *WarGames*, the film with the IMSAI 8080.

Status: spec phase. Start with `SPEC.md`, then `docs/decisions.md`.

## Layout

| Path | What |
|---|---|
| `SPEC.md` | Feature spec |
| `docs/decisions.md` | Decision log and open questions |
| `scripts/things/snapshot.js` | Prints areas, tags, list counts and open todos from Things |
| `scripts/things/logbook-stats.js` | Prints Logbook volume, repeats and time-to-done |

## Reading Things

```bash
mkdir -p scratch
osascript -l JavaScript scripts/things/snapshot.js > scratch/things-snapshot.txt
osascript -l JavaScript scripts/things/logbook-stats.js > scratch/logbook-stats.txt
```

The first run asks for permission to control Things. `scratch/` is gitignored because the output holds personal data.
