const T = Application("Things3");
const out = [];
const d = x => { try { const v = x(); return v ? v.toISOString().slice(0,10) : ""; } catch(e) { return ""; } };
const s = x => { try { return x() || ""; } catch(e) { return ""; } };
const items = T.lists.byName("Logbook").toDos();
const names = {}; const months = {}; let canceled = 0, withNotes = 0, withTags = 0, withDue = 0, noArea = 0;
const ages = [];
items.forEach(t => {
  const n = t.name(); names[n] = (names[n]||0)+1;
  const st = t.status(); if (st === "canceled") canceled++;
  const cd = d(()=>t.completionDate()); const m = cd.slice(0,7); months[m] = (months[m]||0)+1;
  if (s(()=>t.notes())) withNotes++;
  if (s(()=>t.tagNames())) withTags++;
  if (d(()=>t.dueDate())) withDue++;
  if (!s(()=>t.area().name()) && !s(()=>t.project().name())) noArea++;
  try { const a = (t.completionDate() - t.creationDate())/86400000; if (a>=0) ages.push(a); } catch(e) {}
});
ages.sort((a,b)=>a-b);
out.push(`total ${items.length} canceled ${canceled} notes ${withNotes} tags ${withTags} due ${withDue} noArea ${noArea}`);
out.push(`age median ${ages[Math.floor(ages.length/2)].toFixed(1)}d p25 ${ages[Math.floor(ages.length/4)].toFixed(1)} p75 ${ages[Math.floor(ages.length*3/4)].toFixed(1)}`);
out.push("months: " + Object.keys(months).sort().map(k=>`${k}:${months[k]}`).join(" "));
out.push("repeated names: " + Object.entries(names).filter(([k,v])=>v>1).sort((a,b)=>b[1]-a[1]).map(([k,v])=>`${k} x${v}`).join("; "));
out.push("## recent 40");
items.slice(0,40).forEach(t => out.push(`- ${t.name()} | area: ${s(()=>t.area().name())} | ${t.status()} | done ${d(()=>t.completionDate())} | created ${d(()=>t.creationDate())}`));
out.join("\n");
