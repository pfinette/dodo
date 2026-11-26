// Phone-capture importer (docs/plan.md §2.8).

use crate::cmd::{insert_add, prepare_text, NewAdd};
use crate::dates::Date;
use crate::db::{self, err, meta_get, Res};
use crate::log::Tx;
use crate::store::{self, row};
use rusqlite::Connection;
use serde_json::{json, Value};
use std::io::Write;
use std::process::{Command, Stdio};

/// Imports every capture file on the WebDAV folder as an Inbox todo, then deletes the files.
pub fn pull(conn: &mut Connection, dry_run: bool) -> Res<Value> {
    let (Some(url), Some(user)) = (meta_get(conn, "capture_url")?, meta_get(conn, "capture_user")?) else {
        return err("capture isn't configured. Run: doit capture config URL USER");
    };
    let auth = format!("{user}:{}", password()?);
    let base = if url.ends_with('/') { url } else { format!("{url}/") };
    let today = db::today(conn)?;

    let listing = curl(&auth, &["-X", "PROPFIND", "-H", "Depth: 1"], &base)?;
    let mut names = txt_names(&String::from_utf8_lossy(&listing));
    names.sort();

    // Every GET and URL title lookup finishes before the transaction opens.
    let mut fresh: Vec<(String, Option<NewAdd>)> = vec![];
    for name in &names {
        let seen: bool = conn.query_row("SELECT EXISTS (SELECT 1 FROM capture_seen WHERE name = ?1)", [name], |r| r.get(0))?;
        if seen {
            continue;
        }
        // A file that can't be fetched waits for the next pull instead of blocking the others.
        let Ok(body) = curl(&auth, &[], &format!("{base}{}", encode(name))) else { continue };
        let body = String::from_utf8_lossy(&body);
        let spec = if is_quick_entry(&body) {
            // A body the parser empties (only "#foo") keeps its raw text as the title.
            prepare_text(&body, "", today, true).or_else(|_| prepare_text(&body, "", today, false)).ok()
        } else {
            unparsed(&body, today)
        };
        let spec = spec.map(|mut s| {
            s.todo.created_at = timestamp_ms(name);
            s
        });
        fresh.push((name.clone(), spec));
    }

    let mut ids = vec![];
    if !fresh.is_empty() {
        if !dry_run {
            db::daily_upkeep(conn, today);
        }
        let mut tx = Tx::begin(conn, "phone", "capture.pull", today)?;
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
        return Ok(json!({ "imported": ids.len(), "todos": [], "delete_failed": 0 }));
    }

    // A failed delete is harmless. capture_seen turns the next pull into a plain delete.
    // Only files recorded in capture_seen are deleted, so an unfetched capture is never lost.
    let mut failed = 0;
    for n in &names {
        let seen: bool = conn.query_row("SELECT EXISTS (SELECT 1 FROM capture_seen WHERE name = ?1)", [n], |r| r.get(0))?;
        if seen && curl(&auth, &["-X", "DELETE"], &format!("{base}{}", encode(n))).is_err() {
            failed += 1;
        }
    }
    let todos = ids.iter().map(|id| store::todo(conn, today, id)).collect::<Res<Vec<_>>>()?;
    Ok(json!({ "imported": todos.len(), "todos": todos, "delete_failed": failed }))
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

/// The Keychain password. `$DOIT_CAPTURE_PASSWORD`, when set, replaces the Keychain lookup (tests only).
fn password() -> Res<String> {
    if let Ok(p) = std::env::var("DOIT_CAPTURE_PASSWORD") {
        return Ok(p);
    }
    let out = Command::new("/usr/bin/security").args(["find-generic-password", "-s", "al1-capture", "-w"]).output()?;
    let pw = String::from_utf8_lossy(&out.stdout).trim_end_matches('\n').to_string();
    if !out.status.success() || pw.is_empty() {
        return err("no capture password in the Keychain (service al1-capture). Add it with: security add-generic-password -s al1-capture -a USER -w");
    }
    Ok(pw)
}

/// Runs curl with the credentials on stdin, so the password never shows in `ps`.
fn curl(auth: &str, args: &[&str], url: &str) -> Res<Vec<u8>> {
    let quoted = auth.replace('\\', "\\\\").replace('"', "\\\"").replace('\n', "");
    let mut child = Command::new("/usr/bin/curl")
        .args(["-sSf", "--max-time", "30", "-K", "-"])
        .args(args)
        .args(["-g", "--", url])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    child.stdin.take().expect("piped").write_all(format!("user = \"{quoted}\"\n").as_bytes())?;
    let out = child.wait_with_output()?;
    if !out.status.success() {
        return err(format!("capture request failed: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(out.stdout)
}

/// Decoded file names of every `.txt` href in a PROPFIND multistatus body.
fn txt_names(xml: &str) -> Vec<String> {
    let mut names = vec![];
    let mut rest = xml;
    while let Some(i) = rest.find('<') {
        rest = &rest[i + 1..];
        let Some(close) = rest.find('>') else { break };
        let tag = &rest[..close];
        if tag.rsplit(':').next().unwrap_or(tag).eq_ignore_ascii_case("href") {
            let after = &rest[close + 1..];
            let href = after[..after.find('<').unwrap_or(after.len())].trim().trim_end_matches('/');
            let name = decode(href.rsplit('/').next().unwrap_or(""));
            if name.ends_with(".txt") && !names.contains(&name) {
                names.push(name);
            }
        }
    }
    names
}

fn decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        let hex = b.get(i + 1..i + 3).filter(|_| b[i] == b'%').and_then(|h| std::str::from_utf8(h).ok()).and_then(|h| u8::from_str_radix(h, 16).ok());
        match hex {
            Some(v) => {
                out.push(v);
                i += 3;
            }
            None => {
                out.push(b[i]);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn encode(s: &str) -> String {
    s.bytes()
        .map(|b| if b.is_ascii_alphanumeric() || b"-._~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") })
        .collect()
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
    fn hrefs_and_timestamps() {
        let xml = "<D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/cap/</D:href></D:response>\
            <d:response><d:href>/cap/2026-11-24T08-31-05Z-x7.txt</d:href></d:response>\
            <response><href>https://h/cap/a%20b.txt</href></response><href>/cap/x.png</href></D:multistatus>";
        assert_eq!(txt_names(xml), ["2026-11-24T08-31-05Z-x7.txt", "a b.txt"]);
        assert_eq!(timestamp_ms("2026-11-24T08-31-05Z-x7.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T08:31:05.000Z"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T00:31:05-08:00-x7.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("2026-11-24T09-31-05+0100.txt"), Some(1_795_509_065_000));
        assert_eq!(timestamp_ms("junk"), None);
        assert_eq!(encode("a b.txt"), "a%20b.txt");
    }
}
