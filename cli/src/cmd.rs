// Every command in docs/protocol.md. The CLI and `doit serve` both call `dispatch`, so they can't drift.

use crate::dates::Date;
use crate::db::{self, err, Error, Res};
use crate::log::{self, Tx};
use crate::parse;
use crate::repeat::{self, Mode};
use crate::store::{self, key, row, NewTodo};
use crate::views::{self, Filter};
use crate::{capture, export, fetch, plan, things};
use rusqlite::Connection;
use serde_json::{json, Map, Value};

#[derive(Clone)]
pub struct Ctx {
    pub actor: String,
}

pub fn dispatch(conn: &mut Connection, ctx: &Ctx, cmd: &str, args: &Value) -> Res<Value> {
    let today = db::today(conn)?;
    let a = Args(args);
    // Reads
    match cmd {
        "todo.show" => return Ok(json!(store::todo(conn, today, a.str("id")?)?)),
        "view" => return views::view(conn, today, a.str("name")?, &a.filter()?, a.int("limit")),
        "counts" => return views::counts(conn, today, &a.filter()?),
        "search" => return views::search(conn, today, a.str("q")?),
        "plan.show" => return plan::show(conn, today, a.date("date", today)?.flatten().unwrap_or(today)),
        "plan.candidates" => return plan::candidates(conn, today, plan_date(&a, today)?),
        "tag.list" => return store::tags(conn),
        "note.list" => {
            let mut sql = String::from("n.archived = ?1");
            let mut params = vec![rusqlite::types::Value::Integer(a.bool("archived") as i64)];
            if let Some(q) = a.opt_str("q").filter(|q| !q.is_empty()) {
                sql.push_str(" AND (n.title LIKE ?2 ESCAPE '\\' OR n.body LIKE ?2 ESCAPE '\\')");
                params.push(rusqlite::types::Value::Text(views::like(q)));
            }
            return Ok(json!(store::notes(conn, &sql, &params)?));
        }
        "log" => return log::list(conn, a.int("limit").unwrap_or(50), a.opt_str("actor")),
        "parse" => return Ok(parsed_json(&parse::parse(a.str("text")?, today))),
        "export" => return export::run(conn, today, a.opt_str("format").unwrap_or("json")),
        "capture.pull" => return capture::pull(conn, a.bool("dry_run")),
        "import.things" => return things::import(conn, a.str("path")?, a.bool("dry_run")),
        _ => {}
    }

    // Network work happens before the write transaction opens, so the lock stays short.
    let prepared = if cmd == "todo.add" { Some(prepare_add(&a, today)?) } else { None };

    let dry_run = a.bool("dry_run");
    if !dry_run {
        db::daily_upkeep(conn, today);
    }
    let mut tx = Tx::begin(conn, &ctx.actor, cmd, today)?;
    let (summary, mut out) = write(&mut tx, cmd, &a, prepared)?;
    let batch = tx.finish(&summary, dry_run)?;
    if let Value::Object(m) = &mut out {
        m.insert("batch".into(), if dry_run { Value::Null } else { json!(batch) });
    }
    Ok(out)
}

fn write(tx: &mut Tx, cmd: &str, a: &Args, prepared: Option<NewAdd>) -> Res<(String, Value)> {
    let today = tx.today;
    Ok(match cmd {
        "todo.add" => {
            let id = insert_add(tx, prepared.expect("prepared"))?;
            let t = store::todo(tx, today, &id)?;
            (format!("add {}", t.title), json!(t))
        }
        "todo.edit" => {
            let id = a.str("id")?;
            let t = store::todo(tx, today, id)?;
            let mut set = Map::new();
            if let Some(title) = a.opt_str("title") {
                if title.trim().is_empty() {
                    return err("title can't be empty");
                }
                set.insert("title".into(), json!(title.trim()));
            }
            if let Some(notes) = a.opt_str("notes") {
                set.insert("notes".into(), json!(notes));
            }
            if let Some(d) = a.date("date", today)? {
                set.insert("date".into(), json!(d.map(|d| d.to_string())));
            }
            store::update_todo(tx, id, set.clone())?;
            if a.opt_str("scope") == Some("all") {
                if let Some(s) = &t.series {
                    set.remove("date");
                    if !set.is_empty() {
                        tx.update("series", &key(&s.id), set)?;
                    }
                }
            }
            (format!("edit {}", t.title), json!(store::todo(tx, today, id)?))
        }
        "todo.complete" | "todo.delete" => {
            let done = cmd == "todo.complete";
            let (mut todos, mut next) = (vec![], vec![]);
            for id in a.ids()? {
                let t = store::todo(tx, today, &id)?;
                if !t.is_active() {
                    todos.push(t);
                    continue;
                }
                let now = tx.now;
                let set = if done {
                    row(vec![("state", json!("done")), ("completed_at", json!(now))])
                } else {
                    row(vec![("state", json!("deleted")), ("deleted_at", json!(now))])
                };
                store::update_todo(tx, &id, set)?;
                if let Some(s) = t.series.as_ref().filter(|s| s.active) {
                    let due = t.date.as_deref().and_then(Date::parse_iso);
                    if let Some(n) = store::spawn_next(tx, &s.id, due)? {
                        next.push(store::todo(tx, today, &n)?);
                    }
                }
                todos.push(store::todo(tx, today, &id)?);
            }
            let verb = if done { "complete" } else { "delete" };
            (summary(verb, &todos), json!({ "todos": todos, "next": next }))
        }
        "todo.reopen" => {
            let mut todos = vec![];
            for id in a.ids()? {
                let t = store::todo(tx, today, &id)?;
                if t.state == "open" {
                    todos.push(t);
                    continue;
                }
                // The series' newer open instance gives way, so one open instance remains (3.54).
                if let Some(s) = &t.series {
                    let others: Vec<String> = tx
                        .prepare("SELECT id FROM todo WHERE series_id = ?1 AND state IN ('open', 'waiting') AND id != ?2")?
                        .query_map([&s.id, &id], |r| r.get(0))?
                        .collect::<Result<_, _>>()?;
                    for other in others {
                        let now = tx.now;
                        store::update_todo(tx, &other, row(vec![("state", json!("deleted")), ("deleted_at", json!(now))]))?;
                    }
                }
                store::update_todo(
                    tx,
                    &id,
                    row(vec![("state", json!("open")), ("completed_at", Value::Null), ("deleted_at", Value::Null)]),
                )?;
                todos.push(store::todo(tx, today, &id)?);
            }
            (summary("reopen", &todos), json!({ "todos": todos }))
        }
        "todo.date" => {
            let Some(date) = a.date("date", today)? else { return err("date is required (null clears it)") };
            let mut todos = vec![];
            for id in a.ids()? {
                store::todo(tx, today, &id)?;
                store::update_todo(tx, &id, row(vec![("date", json!(date.map(|d| d.to_string())))]))?;
                todos.push(store::todo(tx, today, &id)?);
            }
            let when = date.map(|d| d.to_string()).unwrap_or_else(|| "no date".into());
            (format!("{} → {when}", summary("date", &todos)), json!({ "todos": todos }))
        }
        "todo.wait" => {
            let on = a.bool_or("on", true);
            let date = a.date("date", today)?.flatten();
            let mut todos = vec![];
            for id in a.ids()? {
                let t = store::todo(tx, today, &id)?;
                match (on, t.state.as_str()) {
                    (true, "open") => store::wait(tx, &id, date)?,
                    (true, "waiting") if date.is_some() => {
                        store::update_todo(tx, &id, row(vec![("date", json!(date.map(|d| d.to_string())))]))?
                    }
                    (false, "waiting") => store::update_todo(tx, &id, row(vec![("state", json!("open"))]))?,
                    _ => {}
                }
                todos.push(store::todo(tx, today, &id)?);
            }
            (summary(if on { "wait" } else { "unwait" }, &todos), json!({ "todos": todos }))
        }
        "todo.tag" => {
            let ids = a.ids()?;
            let all = a.opt_str("scope") == Some("all");
            let mut changes: Vec<(String, bool)> = vec![];
            changes.extend(a.strs("add")?.into_iter().map(|t| (t, true)));
            changes.extend(a.strs("remove")?.into_iter().map(|t| (t, false)));
            for t in a.strs("toggle")? {
                let name = store::tag_name(&t)?;
                let every = ids.iter().try_fold(true, |acc, id| {
                    Ok::<_, Error>(acc && store::owner_tags(tx, "todo_tag", "todo_id", id)?.contains(&name))
                })?;
                changes.push((name, !every));
            }
            let mut todos = vec![];
            for id in &ids {
                let t = store::todo(tx, today, id)?;
                for (tag, on) in &changes {
                    store::set_tag(tx, "todo_tag", "todo_id", id, tag, *on)?;
                    if let (true, Some(s)) = (all, &t.series) {
                        store::set_tag(tx, "series_tag", "series_id", &s.id, tag, *on)?;
                    }
                }
                if store::owner_tags(tx, "todo_tag", "todo_id", id)? != t.tags {
                    let now = tx.now;
                    tx.update("todo", &key(id), row(vec![("modified_at", json!(now))]))?;
                }
                todos.push(store::todo(tx, today, id)?);
            }
            let what: Vec<String> = changes.iter().map(|(t, on)| format!("{}{t}", if *on { "+" } else { "-" })).collect();
            (format!("{} {}", summary("tag", &todos), what.join(" ")), json!({ "todos": todos }))
        }
        "todo.repeat" => {
            let id = a.str("id")?;
            let t = store::todo(tx, today, id)?;
            match a.0.get("repeat") {
                None => return err("missing 'repeat' (a rule, or null to end the series)"),
                Some(Value::Null) => {
                    if let Some(s) = &t.series {
                        tx.update("series", &key(&s.id), row(vec![("active", json!(0))]))?;
                    }
                }
                Some(Value::String(text)) => {
                    let r = repeat_arg(text)?;
                    match &t.series {
                        Some(s) => {
                            let anchor = t.date.as_deref().and_then(Date::parse_iso).unwrap_or(today);
                            let rule = repeat::pin_day(&r.rule, anchor, r.mode);
                            tx.update(
                                "series",
                                &key(&s.id),
                                row(vec![("rule", json!(rule)), ("mode", json!(r.mode.as_str())), ("active", json!(1))]),
                            )?;
                            if t.state != "open" {
                                store::spawn_next(tx, &s.id, t.date.as_deref().and_then(Date::parse_iso))?;
                            }
                        }
                        None => {
                            store::create_series(tx, id, &r.rule, r.mode)?;
                        }
                    }
                }
                Some(_) => return err("'repeat' must be rule text or null"),
            }
            let t = store::todo(tx, today, id)?;
            let what = t.series.as_ref().filter(|s| s.active).map(|s| s.text.clone()).unwrap_or("no repeat".into());
            (format!("repeat {} {what}", t.title), json!(t))
        }
        "todo.to_note" => {
            let (mut todos, mut notes) = (vec![], vec![]);
            for id in a.ids()? {
                let t = store::todo(tx, today, &id)?;
                if !t.is_active() {
                    continue;
                }
                let note = insert_note(tx, &t.title, &t.notes, &t.tags)?;
                let now = tx.now;
                store::update_todo(tx, &id, row(vec![("state", json!("deleted")), ("deleted_at", json!(now))]))?;
                if let Some(s) = t.series.as_ref().filter(|s| s.active) {
                    store::spawn_next(tx, &s.id, t.date.as_deref().and_then(Date::parse_iso))?;
                }
                notes.push(store::note(tx, &note)?);
                todos.push(t);
            }
            (summary("to note", &todos), json!({ "notes": notes }))
        }
        "plan.set" => {
            let date = plan_date(a, today)?;
            let ids = a.strs("ids")?;
            if ids.iter().any(|id| ids.iter().filter(|x| *x == id).count() > 1) {
                return err("a todo can be in the plan only once");
            }
            plan::set(tx, date, &ids)?;
            (format!("plan {date}: {} items", ids.len()), plan::show(tx, today, date)?)
        }
        "tag.add" => {
            let name = store::tag_name(a.str("name")?)?;
            if store::tag_id(tx, &name)?.is_some() {
                return err(format!("tag {name} exists"));
            }
            let id = store::ensure_tag(tx, &name)?;
            tag_fields(tx, &id, a)?;
            (format!("tag add {name}"), store::tag_json(tx, &name)?)
        }
        "tag.edit" => {
            let name = store::tag_name(a.str("name")?)?;
            let Some(id) = store::tag_id(tx, &name)? else { return err(format!("no tag {name}")) };
            let mut final_name = name.clone();
            if let Some(new) = a.opt_str("rename") {
                final_name = store::tag_name(new)?;
                if final_name != name && store::tag_id(tx, &final_name)?.is_some() {
                    return err(format!("tag {final_name} exists"));
                }
                tx.update("tag", &key(&id), row(vec![("name", json!(final_name))]))?;
            }
            tag_fields(tx, &id, a)?;
            (format!("tag edit {name}"), store::tag_json(tx, &final_name)?)
        }
        "tag.merge" => {
            let name = store::tag_name(a.str("name")?)?;
            let into = store::tag_name(a.str("into")?)?;
            let Some(id) = store::tag_id(tx, &name)? else { return err(format!("no tag {name}")) };
            let Some(into_id) = store::tag_id(tx, &into)? else { return err(format!("no tag {into}")) };
            if id == into_id {
                return err("a tag can't merge into itself");
            }

            // Every todo, note and series with `name` gets `into`, then `name` goes.
            for (link, col) in [("todo_tag", "todo_id"), ("note_tag", "note_id"), ("series_tag", "series_id")] {
                let owners: Vec<String> = tx
                    .prepare(&format!("SELECT {col} FROM {link} WHERE tag_id = ?1"))?
                    .query_map([&id], |r| r.get(0))?
                    .collect::<Result<_, _>>()?;
                for o in owners {
                    tx.delete(link, &[(col, json!(o)), ("tag_id", json!(id))])?;
                    if tx.get(link, &[(col, json!(o)), ("tag_id", json!(into_id))])?.is_none() {
                        tx.insert(link, row(vec![(col, json!(o)), ("tag_id", json!(into_id))]))?;
                    }
                }
            }
            tx.delete("tag", &key(&id))?;
            (format!("tag merge {name} into {into}"), store::tag_json(tx, &into)?)
        }
        "tag.delete" => {
            let name = store::tag_name(a.str("name")?)?;
            let Some(id) = store::tag_id(tx, &name)? else { return err(format!("no tag {name}")) };
            for (link, col) in [("todo_tag", "todo_id"), ("note_tag", "note_id"), ("series_tag", "series_id")] {
                let owners: Vec<String> = tx
                    .prepare(&format!("SELECT {col} FROM {link} WHERE tag_id = ?1"))?
                    .query_map([&id], |r| r.get(0))?
                    .collect::<Result<_, _>>()?;
                for o in owners {
                    tx.delete(link, &[(col, json!(o)), ("tag_id", json!(id))])?;
                }
            }
            tx.delete("tag", &key(&id))?;
            (format!("tag delete {name}"), json!({}))
        }
        "note.add" => {
            let body = a.opt_str("body").unwrap_or("");
            let title = a.opt_str("title").unwrap_or("");
            if body.trim().is_empty() && title.trim().is_empty() {
                return err("a note needs a title or a body");
            }
            let id = insert_note(tx, title, body, &a.strs("tags")?)?;
            let n = store::note(tx, &id)?;
            (format!("note add {}", note_label(&n)), json!(n))
        }
        "note.edit" => {
            let id = a.str("id")?;
            store::note(tx, id)?;
            let mut set = Map::new();
            for f in ["title", "body"] {
                if let Some(v) = a.opt_str(f) {
                    set.insert(f.into(), json!(v));
                }
            }
            for f in ["pinned", "archived"] {
                if a.0.get(f).is_some() {
                    set.insert(f.into(), json!(a.bool(f) as i64));
                }
            }
            let had = store::owner_tags(tx, "note_tag", "note_id", id)?;
            if a.0.get("tags").is_some() {
                let want: Vec<String> = a.strs("tags")?.iter().map(|t| store::tag_name(t)).collect::<Res<_>>()?;
                for t in &had {
                    if !want.contains(t) {
                        store::set_tag(tx, "note_tag", "note_id", id, t, false)?;
                    }
                }
                for t in &want {
                    store::set_tag(tx, "note_tag", "note_id", id, t, true)?;
                }
            }

            // An edit that changes nothing writes nothing, so it leaves no batch for undo to land on.
            let cur = tx.get("note", &key(id))?.unwrap_or_default();
            if !set.iter().all(|(k, v)| cur.get(k) == Some(v)) || store::owner_tags(tx, "note_tag", "note_id", id)? != had {
                set.insert("modified_at".into(), json!(tx.now));
                tx.update("note", &key(id), set)?;
            }
            let n = store::note(tx, id)?;
            (format!("note edit {}", note_label(&n)), json!(n))
        }
        "note.delete" => {
            let ids = a.ids()?;
            let mut last = String::new();
            for id in &ids {
                last = note_label(&store::note(tx, id)?);
                let now = tx.now;
                tx.update("note", &key(id), row(vec![("deleted_at", json!(now))]))?;
            }
            let what = if ids.len() == 1 { last } else { format!("{} notes", ids.len()) };
            (format!("note delete {what}"), json!({}))
        }
        "note.to_todo" => {
            let id = a.str("id")?;
            let n = store::note(tx, id)?;
            let (title, notes) = if n.title.trim().is_empty() {
                let mut lines = n.body.trim().splitn(2, '\n');
                (lines.next().unwrap_or("").trim().to_string(), lines.next().unwrap_or("").trim().to_string())
            } else {
                (n.title.clone(), n.body.clone())
            };
            if title.is_empty() {
                return err("empty note: nothing to turn into a todo");
            }
            let todo = store::insert_todo(
                tx,
                NewTodo { title, notes, date: None, tags: n.tags.clone(), series_id: None, created_at: Some(n.created_at) },
            )?;
            let now = tx.now;
            tx.update("note", &key(id), row(vec![("deleted_at", json!(now))]))?;
            let t = store::todo(tx, today, &todo)?;
            (format!("to todo {}", t.title), json!(t))
        }
        "undo" => {
            let batch = match a.int("batch") {
                Some(b) => b,
                None => match log::last_undoable(tx, &tx.actor.clone(), tx.batch)? {
                    Some(b) => b,
                    None => return err(format!("nothing of {}'s to undo", tx.actor)),
                },
            };
            let summary = log::undo(tx, batch, a.bool("force"))?;
            (summary.clone(), json!({ "undid": batch, "summary": summary }))
        }
        "capture.config" => {
            let url = a.str("url")?;
            let host = url.split("://").nth(1).unwrap_or("").split('/').next().unwrap_or("");

            // The whole host must be local. A prefix match would accept http://localhost.example.com.
            let name = host.rsplit_once(':').map_or(host, |(h, port)| if port.bytes().all(|b| b.is_ascii_digit()) { h } else { host });
            let local = url.starts_with("http://") && (name == "127.0.0.1" || name == "localhost");
            // Basic auth over plain http would send the password in the clear, and userinfo would land in argv.
            if !(url.starts_with("https://") || local) || host.contains('@') {
                return err("the capture URL must be https:// with no user or password in it");
            }
            for (k, v) in [("capture_url", url), ("capture_user", a.str("user")?)] {
                let key = [("key", json!(k))];
                if tx.get("meta", &key)?.is_some() {
                    tx.update("meta", &key, row(vec![("value", json!(v))]))?;
                } else {
                    tx.insert("meta", row(vec![("key", json!(k)), ("value", json!(v))]))?;
                }
            }
            ("capture config".into(), json!({}))
        }
        _ => return err(format!("unknown command '{cmd}'")),
    })
}

fn summary(verb: &str, todos: &[store::Todo]) -> String {
    match todos {
        [t] => format!("{verb} {}", t.title),
        _ => format!("{verb} {} todos", todos.len()),
    }
}

fn note_label(n: &store::Note) -> String {
    if n.title.is_empty() { n.body.lines().next().unwrap_or("").to_string() } else { n.title.clone() }
}

pub fn insert_note(tx: &mut Tx, title: &str, body: &str, tags: &[String]) -> Res<String> {
    let id = db::new_id(tx, "note")?;
    let now = tx.now;
    tx.insert(
        "note",
        row(vec![
            ("id", json!(id)),
            ("title", json!(title.trim())),
            ("body", json!(body)),
            ("pinned", json!(0)),
            ("archived", json!(0)),
            ("created_at", json!(now)),
            ("modified_at", json!(now)),
            ("deleted_at", Value::Null),
        ]),
    )?;
    for t in tags {
        store::set_tag(tx, "note_tag", "note_id", &id, t, true)?;
    }
    Ok(id)
}

/// The day a plan command works on: `date`, default tomorrow (SPEC 3.81).
fn plan_date(a: &Args, today: Date) -> Res<Date> {
    Ok(a.date("date", today)?.flatten().unwrap_or(today.add_days(1)))
}

fn tag_fields(tx: &mut Tx, id: &str, a: &Args) -> Res<()> {
    let mut set = Map::new();
    if let Some(v) = a.0.get("letter") {
        let letter = match v.as_str() {
            Some(s) => {
                let s = s.to_lowercase();
                if s.chars().count() != 1 || !s.chars().all(|c| c.is_ascii_alphanumeric()) {
                    return err("a tag letter is one letter or digit");
                }
                let taken: Option<String> = rusqlite::OptionalExtension::optional(tx.query_row(
                    "SELECT name FROM tag WHERE letter = ?1 AND id != ?2",
                    [&s, id],
                    |r| r.get(0),
                ))?;
                if let Some(other) = taken {
                    return err(format!("letter {s} belongs to {other}"));
                }
                json!(s)
            }
            None => Value::Null,
        };
        set.insert("letter".into(), letter);
    }
    if a.0.get("pinned").is_some() {
        set.insert("pinned".into(), json!(a.bool("pinned") as i64));
    }
    if let Some(s) = a.int("sort") {
        set.insert("sort".into(), json!(s));
    }
    if !set.is_empty() {
        tx.update("tag", &key(id), set)?;
    }
    Ok(())
}

// Adding todos, shared with the phone importer and the Things import.

pub struct NewAdd {
    pub todo: NewTodo,
    pub repeat: Option<parse::Repeat>,
    pub wait: bool,
}

fn repeat_arg(text: &str) -> Res<parse::Repeat> {
    if repeat::validate(text) {
        return Ok(parse::Repeat { rule: text.into(), mode: Mode::Fixed });
    }
    parse::parse_repeat(text).ok_or_else(|| Error(format!("can't read repeat '{text}'")))
}

fn prepare_add(a: &Args, today: Date) -> Res<NewAdd> {
    let mut spec = prepare_text(a.str("text").unwrap_or(""), a.opt_str("notes").unwrap_or(""), today, a.bool_or("parse", true))?;
    if let Some(d) = a.date("date", today)? {
        spec.todo.date = d;
    }
    for t in a.strs("tags")? {
        let t = store::tag_name(&t)?;
        if !spec.todo.tags.contains(&t) {
            spec.todo.tags.push(t);
        }
    }
    if let Some(r) = a.opt_str("repeat") {
        spec.repeat = Some(repeat_arg(r)?);
    }
    Ok(spec)
}

/// Runs quick-entry text through the parser and applies SPEC 3.14 and 3.15. Touches no database.
pub fn prepare_text(text: &str, notes: &str, today: Date, parse_on: bool) -> Res<NewAdd> {
    let (mut title, mut notes, mut date, mut tags, mut rep, mut wait) = (text.trim().to_string(), notes.to_string(), None, vec![], None, false);
    if parse_on {
        let p = parse::parse(text, today);
        title = p.title;
        date = p.date;
        tags = p.tags;
        rep = p.repeat;
        wait = p.waiting;
        if let Some(url) = p.url.filter(|u| title.trim() == u.as_str()) {
            title = fetch::title(&url).unwrap_or_else(|| url.clone());
            notes = if notes.trim().is_empty() { url } else { format!("{url}\n\n{notes}") };
        }
    }
    if title.trim().is_empty() {
        let first = notes.lines().find(|l| !l.trim().is_empty()).unwrap_or("").trim().to_string();
        if first.is_empty() {
            return err("empty todo: nothing saved");
        }
        title = first;
    }
    Ok(NewAdd {
        todo: NewTodo { title: title.trim().to_string(), notes, date, tags, series_id: None, created_at: None },
        repeat: rep,
        wait,
    })
}

pub fn insert_add(tx: &mut Tx, spec: NewAdd) -> Res<String> {
    let date = spec.todo.date;
    let id = store::insert_todo(tx, spec.todo)?;
    if spec.wait {
        store::wait(tx, &id, date)?;
    }
    if let Some(r) = spec.repeat {
        store::create_series(tx, &id, &r.rule, r.mode)?;
    }
    Ok(id)
}

fn parsed_json(p: &parse::Parsed) -> Value {
    json!({
        "title": p.title,
        "date": p.date.map(|d| d.to_string()),
        "tags": p.tags,
        "repeat": p.repeat.as_ref().map(|r| json!({"rule": r.rule, "mode": r.mode.as_str(), "text": repeat::describe(&r.rule)})),
        "url": p.url,
        "waiting": p.waiting,
        "spans": p.spans.iter().map(|s| json!({"start": s.start, "end": s.end, "kind": s.kind})).collect::<Vec<_>>(),
    })
}

// Argument access

pub struct Args<'a>(pub &'a Value);

impl Args<'_> {
    fn opt_str(&self, k: &str) -> Option<&str> {
        self.0.get(k).and_then(Value::as_str)
    }

    fn str(&self, k: &str) -> Res<&str> {
        self.opt_str(k).ok_or_else(|| Error(format!("missing '{k}'")))
    }

    fn int(&self, k: &str) -> Option<i64> {
        self.0.get(k).and_then(|v| v.as_i64().or_else(|| v.as_str().and_then(|s| s.parse().ok())))
    }

    fn bool(&self, k: &str) -> bool {
        self.bool_or(k, false)
    }

    fn bool_or(&self, k: &str, default: bool) -> bool {
        match self.0.get(k) {
            Some(Value::Bool(b)) => *b,
            Some(Value::Number(n)) => n.as_i64() != Some(0),
            _ => default,
        }
    }

    fn strs(&self, k: &str) -> Res<Vec<String>> {
        match self.0.get(k) {
            None | Some(Value::Null) => Ok(vec![]),
            Some(Value::String(s)) => Ok(vec![s.clone()]),
            Some(Value::Array(a)) => a
                .iter()
                .map(|v| v.as_str().map(String::from).ok_or_else(|| Error(format!("'{k}' holds a non-string"))))
                .collect(),
            _ => err(format!("'{k}' must be a list of strings")),
        }
    }

    fn ids(&self) -> Res<Vec<String>> {
        let mut ids = self.strs("ids")?;
        if let Some(id) = self.opt_str("id") {
            ids.push(id.into());
        }
        if ids.is_empty() {
            return err("missing 'ids'");
        }
        Ok(ids)
    }

    /// None when absent, Some(None) for null, Some(Some(date)) for a date or a phrase.
    fn date(&self, k: &str, today: Date) -> Res<Option<Option<Date>>> {
        match self.0.get(k) {
            None => Ok(None),
            Some(Value::Null) => Ok(Some(None)),
            Some(Value::String(s)) if s == "none" || s.is_empty() => Ok(Some(None)),
            Some(Value::String(s)) => Date::parse_iso(s)
                .or_else(|| parse::parse_date(s, today))
                .map(|d| Some(Some(d)))
                .ok_or_else(|| Error(format!("can't read date '{s}'"))),
            _ => err(format!("'{k}' must be a date")),
        }
    }

    fn filter(&self) -> Res<Filter> {
        Ok(Filter {
            tags: self.strs("tags")?.iter().map(|t| store::tag_name(t)).collect::<Res<_>>()?,
            source: self.opt_str("source").map(String::from),
            q: self.opt_str("q").map(String::from),
        })
    }
}
