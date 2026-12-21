#!/bin/zsh
# Builds the core, seeds a scratch database with invented todos and runs the app against it.
# Never touches ~/.config/dodo. Pass --keep to reuse the existing scratch database.
set -e
ROOT=${0:A:h:h}
export DODO_BIN=${DODO_BIN:-$ROOT/target/debug/dodo}
export DODO_DB=$ROOT/scratch.noindex/dev.db
export DODO_AGENDA=$ROOT/scratch.noindex/agenda.json
export DODO_TODAY=${DODO_TODAY:-2026-11-24}

[[ -n $SKIP_CARGO ]] || (cd $ROOT && cargo build)

if [[ $1 != --keep ]]; then
  mkdir -p $ROOT/scratch.noindex
  rm -f $DODO_DB $DODO_DB-wal $DODO_DB-shm
  python3 -I - <<'PY'
import datetime, json, os, subprocess

p = subprocess.Popen([os.environ["DODO_BIN"], "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
n = 0

def call(cmd, **args):
    global n
    n += 1
    p.stdin.write(json.dumps({"id": n, "cmd": cmd, "args": args}) + "\n")
    p.stdin.flush()
    while True:
        r = json.loads(p.stdout.readline())
        if r.get("id") == n:
            if "err" in r:
                raise SystemExit(f"{cmd}: {r['err']}")
            return r["ok"]

for name, letter, pinned in [("work", "w", True), ("personal", "p", False), ("contact", "c", True),
                             ("rewire", "r", True)]:
    call("tag.add", name=name, letter=letter, pinned=pinned)

def add(title, date=None, tags=()):
    return call("todo.add", text=title, date=date, tags=list(tags), parse=False)["id"]

# Invented data. Dates are relative to DODO_TODAY.
c1 = add("Send Dana the harbor contract", "2026-11-24", ["work"])
c2 = add("Reboot the office router", "2026-11-24")
c3 = add("Draft the newsletter intro", "2026-11-24", ["work"])
c4 = add("Ping Uncle Max", "2026-11-24", ["contact"])
c5 = add("Renew the boat registration", "2026-12-03")
c6 = add("Review the backup prune results", "2026-11-24", ["work"])
add("Descale the kettle", "2026-11-24")
add("Replace the furnace filter", "2026-11-20")
add("Reply to Priya about the demo token", "2026-11-23", ["contact", "work"])
add("Sketch the chapter 3 outline", "2026-11-12", ["rewire", "work"])
add("Buy lemons and tonic", None, ["personal"])
add("Read the tide tables paper", None, ["work"])
add("Fix the garage door sensor", None, ["personal"])
add("Call the dentist", "2026-11-28", ["contact", "personal"])
add("Renew passport", "2027-02-01")
add("Pick up the parcel")
add("Look into a standing desk")

# The rest of the week.
add("Water the plants", "2026-11-25", ["personal"])
add("Print the workshop handouts", "2026-11-25", ["work"])
add("Write the chapter 3 opening", "2026-11-26", ["rewire"])
add("Back up the old laptop", "2026-11-26", ["personal"])
add("Call the landlord about the lease", "2026-11-27", ["contact"])
add("Oil the deck", "2026-11-28", ["personal"])
add("Weekly review", "2026-11-29", ["work"])

# Yesterday's plan carries c3 and c4 into today's.
call("plan.set", date="2026-11-23", ids=[c3, c4, c2])
call("plan.set", date="2026-11-24", ids=[c1, c2, c3, c4, c5, c6])
call("todo.complete", ids=[c1, c2])
call("todo.wait", ids=[add("Quote from the roofer", None, ["personal"])], date="2026-11-22")
call("todo.wait", ids=[add("Dana's sign-off on the harbor contract", None, ["work"])])
call("note.add", title="Boat names", body="Brainstorm\n- Lemon Squeezy\n- Second Wind", tags=[])
call("note.add", title="", body="Ask the landlord about the porch light", tags=[])

def event(day, start, end, title, **more):
    at = lambda h: {"dateTime": datetime.datetime(2026, 11, day, int(h), int(h % 1 * 60)).astimezone().isoformat()}
    return {"summary": title, "start": at(start), "end": at(end), **more}

call_link = {"location": "https://example.com/call"}
json.dump({"items": [
    event(23, 10, 10.5, "Dana 1:1", **call_link), event(23, 13.5, 14, "Standup", **call_link),
    event(24, 10, 10.5, "Dana 1:1", **call_link), event(24, 12, 13, "Lunch", colorId="8"),
    event(24, 13.5, 14, "Standup", **call_link), event(24, 15, 16, "Roof inspection"),
    event(25, 9.5, 10, "Planning call", **call_link), event(25, 11, 12, "Harbor board"),
    event(25, 12, 13, "Lunch", colorId="8"), event(25, 14, 15.5, "Client workshop"),
    event(26, 18, 20, "Dinner at Priya's"),
    event(27, 10, 10.5, "Dana 1:1", **call_link), event(27, 12, 13, "Lunch", colorId="8"),
    event(27, 16, 16.5, "Week wrap-up", **call_link), event(28, 9, 11, "Farmers market"),
]}, open(os.environ["DODO_AGENDA"], "w"))
p.stdin.close()
p.wait()

def on(day, cmd, **args):
    """Runs one project command as if it were `day`, so the cards get a past."""
    out = subprocess.run([os.environ["DODO_BIN"], "raw", "project." + cmd, json.dumps(args)], check=True,
                         capture_output=True, text=True, env={**os.environ, "DODO_TODAY": day}).stdout
    return json.loads(out).get("id")

def card(name, outcome, *moves, made="2026-11-10"):
    id = on(made, "add", name=name, outcome=outcome)
    for day, zone in moves:
        on(day, "move", id=id, zone=zone)
    return id

# Oldest first, or a later card would fill a zone too early.
card("Rebuild the server", "Move every service to the new disks", made="2026-10-20")
card("Rowing block", "Sub-7:00 2k by April", ("2026-11-06", "today"), made="2026-11-02")
on("2026-11-12", "end", id=card("Podcast", ""), finished=False, epitaph="No time this year.")
card("Harbor board", "Budget approved", ("2026-11-18", "today"))
on("2026-11-20", "end", id=card("Office move", ""), finished=True, epitaph="Four rooms down to one.")
card("Harbor book", "Manuscript to Dana by March 1", ("2026-11-17", "today"), ("2026-11-23", "today"), ("2026-11-24", "now"))
card("Boat survey", "Hull checked before the lift-out", ("2026-11-23", "today"), ("2026-11-23", "week"))
card("New website", "Three pages live", ("2026-11-23", "week"))
card("Newsletter", "Two issues banked before the holidays", ("2026-11-23", "today"), ("2026-11-24", "today"))
card("Client workshop", "Handouts printed, room booked", ("2026-11-24", "today"))
PY
fi

cd ${0:A:h} && swift build && exec swift run
