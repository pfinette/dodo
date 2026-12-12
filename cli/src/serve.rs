// `dodo serve`: JSON lines on stdin and stdout for Dodo.app (docs/protocol.md).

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
    let watch = Arc::new(Mutex::new(Watch::open(path)?));
    spawn_watch(watch.clone(), out.clone());
    let ctx = Ctx { actor: actor.into() };
    for bytes in std::io::stdin().lock().split(b'\n') {
        let Ok(line) = String::from_utf8(bytes?) else {
            send(&out, &json!({ "id": null, "err": "bad request: not UTF-8" }));
            continue;
        };
        if line.trim().is_empty() {
            continue;
        }
        let reply = match serde_json::from_str::<Value>(&line) {
            Err(e) => json!({ "id": null, "err": format!("bad request: {e}") }),
            Ok(req) => {
                let id = req.get("id").cloned().unwrap_or(Value::Null);
                let cmd = req.get("cmd").and_then(Value::as_str).unwrap_or("");
                let args = req.get("args").cloned().unwrap_or(json!({}));

                // The network can take seconds, for a link's title or the calendar. These run on their
                // own connection, so other requests don't wait behind them. A commit raises a change
                // event like any outside write.
                if cmd == "agenda" || cmd == "todo.add" && args["text"].as_str().is_some_and(|t| t.contains("://")) {
                    let (path, ctx, out, cmd) = (path.to_owned(), ctx.clone(), out.clone(), cmd.to_owned());
                    std::thread::spawn(move || {
                        // A panic still answers, or the app would wait out its timeout.
                        let res = std::panic::catch_unwind(|| {
                            db::open(&path).and_then(|mut c| dispatch(&mut c, &ctx, &cmd, &args))
                        })
                        .unwrap_or_else(|_| Err(db::Error("internal error".into())));
                        send(&out, &reply_json(id, res));
                    });
                    continue;
                }
                let before = total_changes(&conn);
                let res = dispatch(&mut conn, &ctx, cmd, &args);

                // The app refetches after its own writes, so their commits raise no event. Any commit
                // before this point is visible to that refetch, which starts after the reply.
                // A read swallows nothing, or it would hide a commit the app never refetches for.
                if res.is_ok() && total_changes(&conn) != before {
                    lock(&watch).changed();
                }
                reply_json(id, res)
            }
        };
        send(&out, &reply);
    }
    Ok(())
}

/// Rows this connection has written so far. It moves only when a command wrote.
fn total_changes(conn: &rusqlite::Connection) -> Option<i64> {
    conn.query_row("SELECT total_changes()", [], |r| r.get(0)).ok()
}

fn reply_json(id: Value, res: Res<Value>) -> Value {
    match res {
        Ok(v) => json!({ "id": id, "ok": v }),
        Err(e) => json!({ "id": id, "err": e.0 }),
    }
}

fn lock<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn send(out: &Mutex<std::io::Stdout>, v: &Value) {
    let mut out = lock(out);
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

/// `PRAGMA data_version` on a second connection. It moves on every commit by any other connection.
struct Watch {
    conn: rusqlite::Connection,
    last: Option<i64>,
}

impl Watch {
    fn open(path: &Path) -> Res<Watch> {
        let mut w = Watch { conn: db::open(path)?, last: None };
        w.changed();
        Ok(w)
    }

    fn changed(&mut self) -> bool {
        let now = self.conn.query_row("PRAGMA data_version", [], |r| r.get::<_, i64>(0)).ok();
        std::mem::replace(&mut self.last, now) != now
    }
}

/// Announces commits from other processes, such as the CLI or a phone pull.
fn spawn_watch(watch: Arc<Mutex<Watch>>, out: Arc<Mutex<std::io::Stdout>>) {
    std::thread::spawn(move || loop {
        std::thread::sleep(Duration::from_millis(250));
        if lock(&watch).changed() {
            send(&out, &json!({ "event": "changed" }));
        }
    });
}
