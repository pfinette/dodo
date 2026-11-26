# AL 1

A personal todo app for one user, meant to replace Things. Fast and calm, keyboard first, with an Ivy Lee daily plan and full CLI access for AI.

The name follows Braun's model codes: AL for Aufgabenliste (task list), 1 for the first one.

Status: V1 build. The core (`cli/`) and the Mac app (`mac/`) both run. Start with `SPEC.md`, then `docs/decisions.md`. `CLAUDE.md` maps every file.

## Install

```bash
./install.sh
```

This builds both parts and installs `~/.local/bin/al1` and `/Applications/Werkzeuge/AL 1.app`. The database lives at `~/.config/al1/al1.db`.

## Develop

```bash
cargo test
mac/run-dev.sh
```

`run-dev.sh` seeds `scratch/dev.db` with invented data and runs the app on it. Never point tests or screenshots at the real database. Set `AL1_DB` to a file in `scratch/`, which is gitignored.
