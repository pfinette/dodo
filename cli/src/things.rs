// One-time import from Things (SPEC 3.133). Reads the JSON that scripts/things/export.js prints.

use crate::capture::timestamp_ms;
use crate::cmd::{insert_add, insert_note, prepare_text};
use crate::dates::Date;
use crate::db::{self, err, Res};
use crate::log::Tx;
use crate::store::{self, key, row};
use rusqlite::Connection;
use serde_json::{json, Value};

pub fn import(conn: &mut Connection, path: &str, dry_run: bool) -> Res<Value> {
    let doc: Value = serde_json::from_str(&std::fs::read_to_string(path)?)?;
    let items = |k: &str| doc.get(k).and_then(Value::as_array).cloned().unwrap_or_default();
    let (open, logbook) = (items("todos"), items("logbook"));
    if open.is_empty() && logbook.is_empty() {
        return err("no todos in that file");
    }
    let today = db::today(conn)?;
    if !dry_run {
        db::daily_upkeep(conn, today);
    }
    let mut tx = Tx::begin(conn, "things", "import.things", today)?;
    let (mut todos, mut notes, mut skipped) = (0, 0, 0);
    for (item, done) in open.iter().map(|i| (i, false)).chain(logbook.iter().map(|i| (i, true))) {
        let text = |k: &str| item.get(k).and_then(Value::as_str).unwrap_or("").trim();
        let title = text("title");
        if title.is_empty() {
            skipped += 1;
            continue;
        }
        let area = text("area").to_lowercase();
        let mut tags: Vec<String> = item.get("tags").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str).map(slug).collect();
        let is_note = !done && text("kind") == "note";
        if area != "ideas" || !is_note {
            tags.insert(0, slug(&area));
        }
        tags.retain(|t| !t.is_empty());
        tags.dedup();
        let created = timestamp_ms(text("created"));
        if is_note {
            let id = insert_note(&mut tx, title, item.get("notes").and_then(Value::as_str).unwrap_or(""), &tags)?;
            if let Some(ms) = created {
                tx.update("note", &key(&id), row(vec![("created_at", json!(ms)), ("modified_at", json!(ms))]))?;
            }
            notes += 1;
            continue;
        }
        let mut spec = prepare_text(title, item.get("notes").and_then(Value::as_str).unwrap_or(""), today, false)?;
        spec.todo.tags = tags;
        spec.todo.date = Date::parse_iso(text("when"));
        spec.todo.created_at = created;
        let id = insert_add(&mut tx, spec)?;
        if done {
            let at = timestamp_ms(text("completed")).or(created).unwrap_or(tx.now);
            store::update_todo(&mut tx, &id, row(vec![("state", json!("done")), ("completed_at", json!(at))]))?;
        }
        todos += 1;
    }
    tx.finish(&format!("import things: {todos} todos, {notes} notes"), dry_run)?;
    Ok(json!({ "todos": todos, "notes": notes, "skipped": skipped }))
}

/// A Things area or tag name as a WOPR tag name (lowercase, no spaces).
fn slug(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join("-").to_lowercase().trim_start_matches('#').to_string()
}
