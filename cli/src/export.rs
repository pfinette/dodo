// JSON and Markdown export (SPEC 3.132).

use crate::dates::Date;
use crate::db::{err, local_date, Res};
use crate::store::{self, Todo};
use rusqlite::Connection;
use serde_json::{json, Map, Value};
use std::collections::BTreeMap;
use std::fmt::Write;

pub fn run(conn: &Connection, today: Date, format: &str) -> Res<Value> {
    let todos = store::todos(conn, today, "1 = 1", "t.created_at, t.id", &[])?;
    let notes = store::notes(conn, "1 = 1", &[])?;
    let text = match format {
        "json" => {
            let series = series(conn)?;
            let plans = plans(conn)?;
            let doc = json!({
                "exported": today.to_string(),
                "todos": todos,
                "notes": notes,
                "tags": store::tags(conn)?,
                "series": series,
                "plans": plans,
                "projects": crate::project::list(conn, today)?,
            });
            serde_json::to_string_pretty(&doc)? + "\n"
        }
        "md" => markdown(conn, today, &todos, &notes)?,
        other => return err(format!("unknown export format '{other}' (json or md)")),
    };
    Ok(json!({ "text": text }))
}

fn series(conn: &Connection) -> Res<Vec<Value>> {
    let rows: Vec<(String, String, String, String, String, bool)> = conn
        .prepare("SELECT id, rule, mode, title, notes, active FROM series ORDER BY id")?
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get::<_, i64>(5)? != 0)))?
        .collect::<Result<_, _>>()?;
    rows.into_iter()
        .map(|(id, rule, mode, title, notes, active)| {
            let tags = store::owner_tags(conn, "series_tag", "series_id", &id)?;
            Ok(json!({ "id": id, "rule": rule, "mode": mode, "title": title, "notes": notes, "active": active, "tags": tags }))
        })
        .collect()
}

/// Date to ranked todo ids.
fn plans(conn: &Connection) -> Res<Value> {
    let mut out: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut stmt = conn.prepare("SELECT date, todo_id FROM plan_item ORDER BY date, rank")?;
    for r in stmt.query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))? {
        let (d, id) = r?;
        out.entry(d).or_default().push(id);
    }
    Ok(Value::Object(out.into_iter().map(|(d, ids)| (d, json!(ids))).collect::<Map<_, _>>()))
}

fn line(t: &Todo, check: &str) -> String {
    let mut s = format!("- [{check}] {}", t.title);
    if let Some(d) = &t.date {
        let _ = write!(s, " ({d})");
    }
    for tag in &t.tags {
        let _ = write!(s, " #{tag}");
    }
    s.push('\n');
    for n in t.notes.lines() {
        let _ = writeln!(s, "  > {n}");
    }
    s
}

fn markdown(conn: &Connection, today: Date, todos: &[Todo], notes: &[store::Note]) -> Res<String> {
    let today_s = today.to_string();
    let mut open: Vec<&Todo> = todos.iter().filter(|t| t.is_active()).collect();
    open.sort_by(|a, b| (&a.date, a.created_at).cmp(&(&b.date, b.created_at)));
    let mut out = format!("# Dodo export {today_s}\n");
    let group = |t: &Todo| match &t.date {
        _ if t.state == "waiting" => 4,
        Some(d) if *d <= today_s => 0,
        Some(_) => 1,
        None if !t.tags.is_empty() => 2,
        None => 3,
    };
    for (i, name) in ["Today", "Scheduled", "Anytime", "Inbox", "Waiting"].iter().enumerate() {
        let items: Vec<_> = open.iter().filter(|t| group(t) == i).collect();
        if items.is_empty() {
            continue;
        }
        let _ = write!(out, "\n## {name}\n\n");
        items.iter().for_each(|t| out.push_str(&line(t, " ")));
    }
    if !notes.is_empty() {
        out.push_str("\n## Notes\n");
        for n in notes {
            let tags: String = n.tags.iter().map(|t| format!(" #{t}")).collect();
            let title = if n.title.is_empty() { "(untitled)" } else { &n.title };
            let _ = write!(out, "\n### {title}{tags}\n\n{}\n", n.body.trim_end());
        }
    }
    let projects = crate::project::list(conn, today)?;
    if !projects.is_empty() {
        out.push_str("\n## Projects\n\n");
        for p in &projects {
            let _ = writeln!(out, "- {} ({}) {}", p.name, p.zone, p.outcome);
        }
    }
    let mut days: BTreeMap<Date, Vec<&Todo>> = BTreeMap::new();
    for t in todos.iter().filter(|t| t.state == "done") {
        let day = local_date(conn, t.completed_at.unwrap_or(t.modified_at))?;
        days.entry(day).or_default().push(t);
    }
    if !days.is_empty() {
        out.push_str("\n## Logbook\n");
    }
    for (day, mut items) in days.into_iter().rev() {
        items.sort_by_key(|t| t.completed_at);
        let _ = write!(out, "\n### {day}\n\n");
        items.iter().for_each(|t| out.push_str(&line(t, "x")));
    }
    Ok(out)
}
