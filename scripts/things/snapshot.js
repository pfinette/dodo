const T = Application("Things3");
const out = [];
const d = x => { try { const v = x(); return v ? v.toISOString().slice(0,10) : ""; } catch(e) { return ""; } };
const s = x => { try { return x() || ""; } catch(e) { return ""; } };
out.push("## AREAS");
T.areas().forEach(a => out.push(`${a.name()} | tags: ${s(()=>a.tagNames())} | todos: ${a.toDos().length}`));
out.push("## PROJECTS");
T.projects().forEach(p => out.push(`${p.name()} | area: ${s(()=>p.area().name())} | status: ${p.status()} | todos: ${p.toDos().length} | due: ${d(()=>p.dueDate())} | tags: ${s(()=>p.tagNames())} | notes: ${s(()=>p.notes()).length}`));
out.push("## TAGS");
T.tags().forEach(t => out.push(`${t.name()} | parent: ${s(()=>t.parentTag().name())} | todos: ${t.toDos().length}`));
out.push("## LIST COUNTS");
["Inbox","Today","Anytime","Upcoming","Someday","Logbook","Trash"].forEach(l => { try { out.push(`${l}: ${T.lists.byName(l).toDos().length}`); } catch(e) { out.push(`${l}: err`); } });
["Inbox","Today","Upcoming","Anytime","Someday"].forEach(l => {
  out.push(`## LIST ${l}`);
  T.lists.byName(l).toDos().forEach(t => out.push(`- ${t.name()} | proj: ${s(()=>t.project().name())} | area: ${s(()=>t.area().name())} | tags: ${s(()=>t.tagNames())} | due: ${d(()=>t.dueDate())} | when: ${d(()=>t.activationDate())} | created: ${d(()=>t.creationDate())} | notes: ${s(()=>t.notes()).slice(0,80).replace(/\n/g,' ⏎ ')}`));
});
out.join("\n");
