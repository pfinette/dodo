// Phone-capture importer (docs/plan.md §2.8). The app reads them and hands them over.

use crate::cmd::{insert_add, prepare_text, NewAdd};
use crate::dates::Date;
use crate::db::{self, err, Res};
use crate::log::Tx;
use crate::store::{self, row};
use rusqlite::Connection;
use serde_json::{json, Value};

/// Imports phone captures as todos. `items` holds
/// `{id, text, created_at}`. Every id lands in `capture_seen`, so the app may delete them all
/// after success, and a resend after a failed delete is skipped.
pub fn import(conn: &mut Connection, items: &[Value], dry_run: bool) -> Res<Value> {
    let today = db::today(conn)?;

    // Every URL title lookup finishes before the transaction opens.
    let mut fresh: Vec<(String, Option<NewAdd>)> = vec![];
    for item in items {
        let Some(id) = item["id"].as_str().filter(|s| !s.is_empty()) else {
            return err("each capture needs an id");
        };
        let seen: bool = conn.query_row("SELECT EXISTS (SELECT 1 FROM capture_seen WHERE name = ?1)", [id], |r| r.get(0))?;
        if seen || fresh.iter().any(|(n, _)| n == id) {
            continue;
        }
        // Shared text can hold escape sequences, which `dodo show` would send to the terminal.
        let body: String = item["text"].as_str().unwrap_or("").chars().filter(|c| !c.is_control() || matches!(c, '\n' | '\t')).collect();
        let body = body.as_str();
        let spec = if is_quick_entry(body) {
            // A body the parser empties (only "#foo") keeps its raw text as the title.
            prepare_text(&waiting(body), "", today, true).or_else(|_| prepare_text(body, "", today, false)).ok()
        } else {
            unparsed(body, today)
        };
        let spec = spec.map(|mut s| {
            if let Some(ms) = item["created_at"].as_i64() {
                s.todo.created_at = Some(ms);
            }
            s
        });
        fresh.push((id.to_string(), spec));
    }

    let mut ids = vec![];
    if !fresh.is_empty() {
        if !dry_run {
            db::daily_upkeep(conn, today);
        }
        let mut tx = Tx::begin(conn, "phone", "capture.import", today)?;
        for (name, spec) in fresh {
            if let Some(spec) = spec {
                ids.push(insert_add(&mut tx, spec)?);
            }
            let now = tx.now;
            tx.insert("capture_seen", row(vec![("name", json!(name)), ("imported_at", json!(now))]))?;
        }
        tx.finish(&format!("capture {} todos", ids.len()), dry_run)?;
    }
    if dry_run {
        return Ok(json!({ "imported": ids.len(), "todos": [] }));
    }
    let todos = ids.iter().map(|id| store::todo(conn, today, id)).collect::<Res<Vec<_>>>()?;
    Ok(json!({ "imported": todos.len(), "todos": todos }))
}

const PARSE_MAX: usize = 1000;
const TITLE_MAX: usize = 200;
const NOTES_MAX: usize = 10_000;

/// A capture is parsed only when it looks like quick entry: one line, at most `PARSE_MAX` characters.
/// Anything bigger, such as a shared page's HTML, would turn its `#` colors and ids into tags.
fn is_quick_entry(body: &str) -> bool {
    let body = body.trim();
    !body.contains('\n') && body.chars().count() <= PARSE_MAX
}

/// "Waiting: Dana's reply" means what a `~` does, since a phone keyboard hides that key.
fn waiting(body: &str) -> String {
    match body.split_once(':') {
        Some((w, rest)) if w.trim().eq_ignore_ascii_case("waiting") && !rest.trim().is_empty() => format!("~ {rest}"),
        _ => body.to_string(),
    }
}

/// An oversized capture lands with no tags, date or repeat.
/// Its first line, clipped, is the title, and the body, clipped, is the notes.
fn unparsed(body: &str, today: Date) -> Option<NewAdd> {
    let body = body.trim();
    let first = body.lines().map(str::trim).find(|l| !l.is_empty())?;
    let notes = if body.chars().count() > NOTES_MAX {
        format!("{}\n\n[cut at {NOTES_MAX} characters]", clip(body, NOTES_MAX))
    } else {
        body.to_string()
    };
    prepare_text(&clip(first, TITLE_MAX), &notes, today, false).ok()
}

/// The first `max` characters of `s`, with an ellipsis when it was longer.
fn clip(s: &str, max: usize) -> String {
    match s.char_indices().nth(max) {
        Some((i, _)) => format!("{}…", &s[..i]),
        None => s.to_string(),
    }
}
