// A day's meetings from Google Calendar, read only (SPEC 3.16). Nothing is stored but the sign-in.
// curl and the Keychain run as subprocesses (D21). Secrets go over stdin, so `ps` never shows them.

use crate::dates::Date;
use crate::db::{err, Error, Res};
use crate::fetch::clean;
use rusqlite::Connection;
use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Read, Write};
use std::process::{Command, Stdio};
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

/// Open time counts between 9:00 and 17:00, in minutes since midnight.
const WORK: (i64, i64) = (9 * 60, 17 * 60);

/// Google's id for graphite, the color of routine blocks (SPEC 3.165).
const GRAPHITE: &str = "8";

const TOKEN_URL: &str = "https://oauth2.googleapis.com/token";
const SCOPE: &str = "https://www.googleapis.com/auth/calendar.events.readonly";
const FIELDS: &str = "items(summary,start,end,colorId,transparency,eventType,hangoutLink,location,attendees(self,responseStatus),conferenceData(entryPoints(entryPointType,uri)))";

/// `$DODO_AGENDA` names a file to read in place of Google, for tests and dev runs.
/// With `days` the answer is a list, one entry per day from `day` on.
pub fn show(conn: &Connection, day: Date, days: Option<i64>, today: Date) -> Res<Value> {
    let n = days.unwrap_or(1);
    if !(1..=7).contains(&n) {
        return err("days must be 1 to 7");
    }
    let raw = match std::env::var("DODO_AGENDA") {
        Ok(file) => serde_json::from_str(&std::fs::read_to_string(file)?).map_err(|e| Error(format!("calendar: {e}")))?,
        Err(_) => download(conn, day, n)?,
    };
    if days.is_none() {
        return one(conn, &raw, day, today);
    }
    (0..n).map(|i| one(conn, &raw, day.add_days(i), today)).collect()
}

/// The part of `raw` that falls on `day`.
fn one(conn: &Connection, raw: &Value, day: Date, today: Date) -> Res<Value> {
    let mut events = vec![];
    for e in raw["items"].as_array().into_iter().flatten() {
        // All-day events have a date and no time. Free, declined and working-location events take no time.
        let (Some(start), Some(end)) = (e["start"]["dateTime"].as_str(), e["end"]["dateTime"].as_str()) else { continue };
        let declined = e["attendees"].as_array().into_iter().flatten().any(|a| a["self"] == true && a["responseStatus"] == "declined");
        if declined || e["transparency"] == "transparent" || e["eventType"] == "workingLocation" {
            continue;
        }
        let (start, end) = (minute(conn, start, day)?, minute(conn, end, day)?);
        if start >= end {
            continue;
        }
        events.push(json!({
            "title": clean(e["summary"].as_str().unwrap_or("Busy")),
            "start": start,
            "end": end,
            "routine": e["colorId"] == GRAPHITE,
            "url": link(e),
        }));
    }
    // `$DODO_NOW=HH:MM` pins the clock, for screenshots.
    let pinned = std::env::var("DODO_NOW").ok().and_then(|s| {
        let (h, m) = s.split_once(':')?;
        Some(h.parse::<i64>().ok()? * 60 + m.parse::<i64>().ok()?)
    });
    let now = if let (true, Some(p)) = (day == today, pinned) { p } else if day == today { conn.query_row("SELECT strftime('%H', 'now', 'localtime') * 60 + strftime('%M', 'now', 'localtime')", [], |r| r.get(0))? } else { 0 };
    let busy = events.iter().filter_map(|e| Some((e["start"].as_i64()?, e["end"].as_i64()?)));
    let (open, longest) = open_time(busy, now);
    Ok(json!({ "date": day.to_string(), "events": events, "open": open, "longest": longest }))
}

/// Minutes from midnight of `day` to `at` on the local clock, kept within the day.
fn minute(conn: &Connection, at: &str, day: Date) -> Res<i64> {
    let m: i64 = conn.query_row("SELECT (strftime('%s', ?1, 'localtime') - strftime('%s', ?2)) / 60", [at, &day.to_string()], |r| r.get(0))?;
    Ok(m.clamp(0, 24 * 60))
}

/// Open minutes in what is left of the workday after `now`, and the longest stretch. `busy` is sorted by start.
fn open_time(busy: impl Iterator<Item = (i64, i64)>, now: i64) -> (i64, i64) {
    let (mut at, mut open, mut longest) = (now.max(WORK.0), 0, 0);
    for (start, end) in busy.chain([(WORK.1, WORK.1)]) {
        let gap = (start.min(WORK.1) - at).max(0);
        open += gap;
        longest = longest.max(gap);
        at = at.max(end);
    }
    (open, longest)
}

/// The call's link. Invites come from anyone, so only https passes.
fn link(e: &Value) -> Option<&str> {
    let video = e["conferenceData"]["entryPoints"].as_array().into_iter().flatten().find(|p| p["entryPointType"] == "video");
    [video.and_then(|p| p["uri"].as_str()), e["hangoutLink"].as_str(), e["location"].as_str()]
        .into_iter()
        .flatten()
        .find(|u| u.starts_with("https://") && !u.contains(char::is_whitespace))
}

// Google

// Today and Week share one in-memory token. Only the refresh holds the lock.

#[derive(Default)]
struct TokenCache(Mutex<Option<(String, SystemTime)>>);

impl TokenCache {
    fn get(&self, rejected: Option<&str>, refresh: impl FnOnce() -> Res<(String, u64)>) -> Res<String> {
        let mut cached = self.0.lock().unwrap_or_else(|e| e.into_inner());
        let now = SystemTime::now();
        if let Some((token, until)) = cached.as_ref() {
            if now < *until && rejected != Some(token.as_str()) {
                return Ok(token.clone());
            }
        }
        *cached = None;
        let (token, seconds) = refresh()?;
        let lifetime = Duration::from_secs(seconds.min(3600).saturating_sub(60));
        *cached = Some((token.clone(), now + lifetime));
        Ok(token)
    }
}

static ACCESS: TokenCache = TokenCache(Mutex::new(None));

fn refresh_token() -> Res<(String, u64)> {
    let Some(refresh) = run("/usr/bin/security", &["find-generic-password", "-s", "dodo-calendar", "-a", "google", "-w"], "").ok().filter(|t| !t.is_empty()) else {
        return err("calendar: not signed in. Run `dodo agenda --login`");
    };
    let (id, secret) = client()?;
    let grant = curl(TOKEN_URL, &format!("data = \"grant_type=refresh_token&client_id={id}&client_secret={secret}&refresh_token={refresh}\""))?;
    let token = grant["access_token"].as_str().filter(|s| !s.is_empty() && !s.contains(['"', '\\']) && !s.chars().any(char::is_control))
        .ok_or_else(|| Error("calendar: missing access token".into()))?;
    Ok((token.to_string(), grant["expires_in"].as_u64().unwrap_or(0)))
}

fn download(conn: &Connection, day: Date, days: i64) -> Res<Value> {
    let utc = |d: Date| conn.query_row("SELECT strftime('%Y-%m-%dT%H:%M:%SZ', ?1, 'utc')", [d.to_string()], |r| r.get::<_, String>(0));
    let url = format!(
        "https://www.googleapis.com/calendar/v3/calendars/primary/events?singleEvents=true&orderBy=startTime&timeMin={}&timeMax={}&fields={FIELDS}",
        utc(day)?,
        utc(day.add_days(days))?
    );
    let request = |token: &str| request_json(&url, &format!("header = \"Authorization: Bearer {token}\""));
    let token = ACCESS.get(None, refresh_token)?;
    let mut result = request(&token)?;
    if result["error"]["code"] == 401 {
        let fresh = ACCESS.get(Some(&token), refresh_token)?;
        result = request(&fresh)?;
    }
    checked(result)
}

/// Opens Google's consent page in the browser and keeps the refresh token in the Keychain.
pub fn login() -> Res<()> {
    let (id, secret) = client()?;
    let listener = std::net::TcpListener::bind("127.0.0.1:0")?;
    let redirect = format!("http://127.0.0.1:{}", listener.local_addr()?.port());
    let (state, verifier) = (random()?, random()?);
    let challenge = run("/bin/sh", &["-c", "/usr/bin/openssl dgst -sha256 -binary | /usr/bin/base64 | /usr/bin/tr '+/' '-_' | /usr/bin/tr -d '='"], &verifier)?;
    let url = format!("https://accounts.google.com/o/oauth2/v2/auth?client_id={id}&redirect_uri={redirect}&response_type=code&scope={SCOPE}&code_challenge={challenge}&code_challenge_method=S256&state={state}&access_type=offline&prompt=consent");
    println!("Sign in to Google in your browser. If it didn't open, go to:\n{url}");
    let _ = run("/usr/bin/open", &[&url], "");

    let code = loop {
        let (mut s, _) = listener.accept()?;

        // Browsers also open idle sockets and ask for /favicon.ico. Only the redirect carries our state.
        s.set_read_timeout(Some(std::time::Duration::from_secs(2)))?;
        let mut line = String::new();
        let _ = BufReader::new((&s).take(16384)).read_line(&mut line);
        let query = line.split(' ').nth(1).and_then(|p| p.split_once('?')).map_or("", |(_, q)| q);
        let get = |k: &str| query.split('&').find_map(|p| p.strip_prefix(k)?.strip_prefix('='));
        if get("state") != Some(state.as_str()) {
            let _ = s.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            continue;
        }
        let body = "Back to Dodo. You can close this tab.";
        let _ = write!(s, "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
        match get("code").filter(|c| safe(c)) {
            Some(c) => break c.to_string(),
            None => return err("calendar: sign-in was cancelled"),
        }
    };

    // The code arrives percent-encoded, as the form body needs it.
    let grant = curl(TOKEN_URL, &format!("data = \"grant_type=authorization_code&client_id={id}&client_secret={secret}&redirect_uri={redirect}&code_verifier={verifier}&code={code}\""))?;
    let Some(refresh) = grant["refresh_token"].as_str().filter(|t| safe(t)) else {
        return err("calendar: Google sent no refresh token");
    };
    run("/usr/bin/security", &["-i"], &format!("add-generic-password -U -s dodo-calendar -a google -w \"{refresh}\"\n"))?;

    // `security -i` exits 0 even when its command fails, so a real read proves the sign-in.
    let conn = Connection::open_in_memory()?;
    download(&conn, crate::db::today(&conn)?, 1)?;
    println!("Signed in.");
    Ok(())
}

/// The id and secret of the OAuth desktop client in `~/.config/dodo/google.json`, as Google Cloud downloads it.
fn client() -> Res<(String, String)> {
    let home = std::env::var("HOME").unwrap_or_default();
    let file: Option<Value> = std::fs::read_to_string(format!("{home}/.config/dodo/google.json")).ok().and_then(|s| serde_json::from_str(&s).ok());
    let get = |k: &str| file.as_ref()?["installed"][k].as_str().filter(|v| safe(v)).map(String::from);
    match (get("client_id"), get("client_secret")) {
        (Some(id), Some(secret)) => Ok((id, secret)),
        _ => err("calendar: no Google client in ~/.config/dodo/google.json (README, Calendar)"),
    }
}

/// True for text that needs no quoting in a curl config, a form body or a `security` command.
fn safe(s: &str) -> bool {
    s.bytes().all(|b| b.is_ascii_alphanumeric() || b"-._~/%".contains(&b))
}

fn random() -> Res<String> {
    let mut b = [0u8; 32];
    std::fs::File::open("/dev/urandom")?.read_exact(&mut b)?;
    Ok(b.iter().map(|b| format!("{b:02x}")).collect())
}

/// Sends one request and returns Google's JSON. `config` is a curl config line, which goes over stdin.
fn curl(url: &str, config: &str) -> Res<Value> {
    checked(request_json(url, config)?)
}

fn request_json(url: &str, config: &str) -> Res<Value> {
    let out = run("/usr/bin/curl", &["-qsSg", "--max-time", "10", "--proto", "=https", "-K", "-", "--", url], config)?;
    serde_json::from_str(&out).map_err(|_| Error("calendar: Google sent no JSON".into()))
}

fn checked(v: Value) -> Res<Value> {
    match &v["error"] {
        Value::Null => Ok(v),
        // The token endpoint's error is a word, the API's an object.
        Value::String(s) if s == "invalid_grant" => err("calendar: the sign-in expired. Run `dodo agenda --login`"),
        e => err(format!("calendar: {}", e["message"].as_str().or(e.as_str()).unwrap_or("request failed"))),
    }
}

/// A command's trimmed stdout, or its stderr as the error.
fn run(bin: &str, args: &[&str], stdin: &str) -> Res<String> {
    let mut child = Command::new(bin).args(args).stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped()).spawn()?;
    child.stdin.take().expect("piped").write_all(stdin.as_bytes())?;
    let out = child.wait_with_output()?;
    if !out.status.success() {
        return err(format!("calendar: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn calendar_shares_refresh_and_replaces_only_rejected_or_expiring_tokens() {
        let cache = TokenCache::default();
        let calls = std::sync::atomic::AtomicUsize::new(0);
        std::thread::scope(|scope| {
            for _ in 0..4 {
                scope.spawn(|| {
                    let token = cache.get(None, || {
                        calls.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                        Ok(("first".into(), 3600))
                    }).unwrap();
                    assert_eq!(token, "first");
                });
            }
        });
        assert_eq!(calls.load(std::sync::atomic::Ordering::SeqCst), 1);
        assert_eq!(cache.get(Some("first"), || Ok(("second".into(), 3600))).unwrap(), "second");
        assert_eq!(cache.get(Some("first"), || panic!("already refreshed")).unwrap(), "second");
        cache.get(Some("second"), || Ok(("short".into(), 30))).unwrap();
        assert_eq!(cache.get(None, || Ok(("new".into(), 3600))).unwrap(), "new");
    }

    #[test]
    fn open_time_skips_overlaps_and_the_past() {
        let h = |v: &[(f64, f64)]| v.iter().map(|&(a, b)| ((a * 60.0) as i64, (b * 60.0) as i64)).collect::<Vec<_>>();
        let open = |v: &[(f64, f64)], now: f64| open_time(h(v).into_iter(), (now * 60.0) as i64);
        assert_eq!(open(&[], 0.0), (480, 480));
        assert_eq!(open(&[(9.5, 10.0), (11.0, 12.0), (12.0, 13.0), (14.0, 15.5)], 0.0), (240, 90));

        // A meeting inside another, one before work, one running past five and one in the evening.
        assert_eq!(open(&[(7.0, 8.0), (9.0, 10.5), (10.0, 10.25), (16.0, 18.0), (18.5, 20.0)], 0.0), (330, 330));
        assert_eq!(open(&[(10.0, 11.0), (13.0, 14.0)], 10.5), (300, 180));
        assert_eq!(open(&[(10.0, 11.0)], 17.5), (0, 0));
    }

    #[test]
    fn links_are_https_only() {
        assert_eq!(link(&json!({ "location": "file:///etc/passwd" })), None);
        assert_eq!(link(&json!({ "location": "Room 4" })), None);
        assert_eq!(link(&json!({ "location": "https://zoom.us/j/1" })), Some("https://zoom.us/j/1"));
    }
}
