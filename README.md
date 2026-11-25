# WOPR

A personal todo app for one user, meant to replace Things. Fast and calm, keyboard first, with an Ivy Lee daily plan and full CLI access for AI.

Named after the War Operation Plan Response computer in *WarGames*, the film with the IMSAI 8080.

Status: V1 build. The core (`cli/`) and the Mac app (`mac/`) both run. Start with `SPEC.md`, then `docs/decisions.md`. `CLAUDE.md` maps every file.

## Install

```bash
./install.sh
```

This builds both parts and installs `~/.local/bin/wopr` and `/Applications/WOPR.app`. The database lives at `~/.config/wopr/wopr.db`.

## Develop

```bash
cargo test
mac/run-dev.sh
```

`run-dev.sh` seeds `scratch/dev.db` with invented data and runs the app on it. Never point tests or screenshots at the real database. Set `WOPR_DB` to a file in `scratch/`, which is gitignored.
