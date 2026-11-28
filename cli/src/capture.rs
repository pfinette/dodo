// Phone-capture importer (docs/plan.md §2.8). The app reads Reminders and hands them over.

use crate::cmd::{insert_add, prepare_text, NewAdd};
use crate::dates::Date;
use crate::db::{self, err, Res};
use crate::log::Tx;
use crate::store::{self, row};
use rusqlite::Connection;
use serde_json::{json, Value};

/// Imports reminders the app read from the Doit list as Inbox todos. `items` holds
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
        let body = item["text"].as_str().unwrap_or("");
        let spec = if is_quick_entry(body) {
            // A body the parser empties (only "#foo") keeps its raw text as the title.
            prepare_text(body, "", today, true).or_else(|_| prepare_text(body, "", today, false)).ok()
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

/// Unix ms of a leading UTC timestamp such as `2026-11-24T08-31-05Z` or `2026-11-24T08:31:05.000Z`.
pub fn timestamp_ms(s: &str) -> Option<i64> {
    let date = Date::parse_iso(s.get(..10)?)?;
    let mut secs = date.to_days() * 86400;
    if s.as_bytes().get(10) == Some(&b'T') {
        let num = |a: usize| s.get(a..a + 2).and_then(|p| p.parse::<i64>().ok());
        secs += num(11)? * 3600 + num(14)? * 60 + num(17)?;
        // An offset such as -08:00 (iOS Shortcuts' ISO 8601) shifts to UTC. Z or nothing means UTC.
        let rest = s.get(19..).unwrap_or("").trim_start_matches(|c: char| c == '.' || c.is_ascii_digit());
        if let Some(sign) = rest.chars().next().filter(|c| *c == '+' || *c == '-') {
            let digits: String = rest[1..].chars().filter(char::is_ascii_digit).take(4).collect();
            if digits.len() == 4 {
                let off = digits[..2].parse::<i64>().ok()? * 3600 + digits[2..].parse::<i64>().ok()? * 60;
                secs -= if sign == '+' { off } else { -off };
            }
        }
    }
    Some(secs * 1000)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn timestamps() {
        assert_eq!(timestamp_ms("2026-11-24T08-31-05Z-x7.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T08:31:05.000Z"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T00:31:05-08:00-x7.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T09-31-05+0100.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("junk"), None);
    }
}
