// `wopr serve`: JSON lines on stdin and stdout for WOPR.app (docs/protocol.md).

use crate::cmd::{dispatch, Ctx};
use crate::db::{self, Res};
use serde_json::{json, Value};
use std::io::{BufRead, Write};
use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub fn run(path: &Path, actor: &str) -> Res<()> {
    let mut conn = db::open(path)?;
    let out = Arc::new(Mutex::new(std::io::stdout()));
    watch(path, out.clone())?;
    let ctx = Ctx { actor: actor.into() };
    for line in std::io::stdin().lock().lines() {
        let line = line?;
        if line.trim().is_empty() {
            continue;
        }
        let reply = match serde_json::from_str::<Value>(&line) {
            Err(e) => json!({ "id": null, "err": format!("bad request: {e}") }),
            Ok(req) => {
                let id = req.get("id").cloned().unwrap_or(Value::Null);
                let cmd = req.get("cmd").and_then(Value::as_str).unwrap_or("");
                let args = req.get("args").cloned().unwrap_or(json!({}));
                match dispatch(&mut conn, &ctx, cmd, &args) {
                    Ok(v) => json!({ "id": id, "ok": v }),
                    Err(e) => json!({ "id": id, "err": e.0 }),
                }
            }
        };
        send(&out, &reply);
    }
    Ok(())
}

fn send(out: &Mutex<std::io::Stdout>, v: &Value) {
    let mut out = out.lock().unwrap_or_else(|e| e.into_inner());
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

/// Polls `PRAGMA data_version` on a second connection and announces commits from any other connection.
fn watch(path: &Path, out: Arc<Mutex<std::io::Stdout>>) -> Res<()> {
    let conn = db::open(path)?;
    std::thread::spawn(move || {
        let version = |c: &rusqlite::Connection| c.query_row("PRAGMA data_version", [], |r| r.get::<_, i64>(0)).ok();
        let mut last = version(&conn);
        loop {
            std::thread::sleep(Duration::from_millis(250));
            let now = version(&conn);
            if now != last {
                last = now;
                send(&out, &json!({ "event": "changed" }));
            }
        }
    });
    Ok(())
}
