// Prints Things as one JSON document for `dodo import things FILE` (SPEC 3.133).
//   osascript -l JavaScript scripts/things/export.js > scratch.noindex/things.json
//   osascript -l JavaScript scripts/things/export.js --logbook > scratch.noindex/things.json
// Edit "kind" in the output ("todo" or "note") before importing to re-sort Someday items.

function run(argv) {
  const T = Application("Things3");
  const s = f => { try { return f() || ""; } catch (e) { return ""; } };
  const day = f => { try { const v = f(); return v ? v.toISOString().slice(0, 10) : null; } catch (e) { return null; } };
  const iso = f => { try { const v = f(); return v ? v.toISOString() : null; } catch (e) { return null; } };

  const item = (t, list) => {
    const area = s(() => t.area().name()) || s(() => t.project().area().name());
    return {
      title: s(() => t.name()),
      notes: s(() => t.notes()),
      list,
      area,
      tags: s(() => t.tagNames()).split(",").map(x => x.trim()).filter(Boolean),
      when: day(() => t.activationDate()),
      created: iso(() => t.creationDate()),
      kind: area === "Ideas" ? "note" : "todo",
    };
  };

  const seen = new Set();
  const todos = [];
  // Most specific list first, since Today items also sit in Anytime.
  [["Inbox", "inbox"], ["Today", "today"], ["Upcoming", "upcoming"], ["Someday", "someday"], ["Anytime", "anytime"]].forEach(([name, key]) => {
    T.lists.byName(name).toDos().forEach(t => {
      const id = t.id();
      if (seen.has(id)) return;
      seen.add(id);
      todos.push(item(t, key));
    });
  });

  const logbook = [];
  if (argv.includes("--logbook")) {
    T.lists.byName("Logbook").toDos().forEach(t => {
      if (s(() => t.status()) !== "completed") return;
      const o = item(t, "logbook");
      o.completed = iso(() => t.completionDate());
      logbook.push(o);
    });
  }
  return JSON.stringify({ todos, logbook }, null, 1);
}
