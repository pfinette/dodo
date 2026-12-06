// `dodo serve` as the app runs it: the real binary on a temp database.

use serde_json::{json, Value};
use std::io::{BufRead, BufReader, Write};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{channel, Receiver};
use std::time::{Duration, Instant};

struct Serve {
    child: Child,
    stdin: ChildStdin,
    lines: Receiver<Value>,
    db: std::path::PathBuf,
}

impl Serve {
    fn start(name: &str) -> Serve {
        let dir = std::env::temp_dir().join(format!("dodo-serve-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let db = dir.join("dodo.db");
        let mut child = Self::dodo(&db).arg("serve").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
        let stdin = child.stdin.take().unwrap();
        let out = BufReader::new(child.stdout.take().unwrap());
        let (tx, lines) = channel();
        std::thread::spawn(move || {
            for line in out.lines().map_while(Result::ok) {
                let _ = tx.send(serde_json::from_str(&line).unwrap());
            }
        });
        Serve { child, stdin, lines, db }
    }

    fn dodo(db: &std::path::Path) -> Command {
        let mut c = Command::new(env!("CARGO_BIN_EXE_dodo"));
        c.env("DODO_DB", db).env("DODO_TODAY", "2026-11-24").env("DODO_NO_FETCH", "1");
        c
    }

    fn send(&mut self, id: i64, cmd: &str, args: Value) {
        writeln!(self.stdin, "{}", json!({ "id": id, "cmd": cmd, "args": args })).unwrap();
    }

    /// The first line matching `want` within two seconds.
    fn wait(&self, want: impl Fn(&Value) -> bool) -> Option<Value> {
        let deadline = Instant::now() + Duration::from_secs(2);
        while let Ok(v) = self.lines.recv_timeout(deadline.saturating_duration_since(Instant::now())) {
            if want(&v) {
                return Some(v);
            }
        }
        None
    }
}

impl Drop for Serve {
    fn drop(&mut self) {
        let _ = self.child.kill();
    }
}

#[test]
fn reads_do_not_swallow_an_outside_commit() {
    let mut s = Serve::start("reads");
    s.send(1, "counts", json!({}));
    assert!(s.wait(|v| v["id"] == 1).is_some());

    // Reads keep arriving around the CLI's commit, as they do while quick entry parses each keystroke.
    let mut cli = Serve::dodo(&s.db).args(["add", "from the cli"]).stdout(Stdio::null()).spawn().unwrap();
    for id in 2..60 {
        s.send(id, "parse", json!({ "text": "x" }));
        std::thread::sleep(Duration::from_millis(10));
    }
    assert!(cli.wait().unwrap().success());
    assert!(s.wait(|v| v["event"] == "changed").is_some(), "no change event for the CLI's commit");
}

#[test]
fn a_link_add_answers_beside_other_requests() {
    let mut s = Serve::start("link");
    s.send(1, "todo.add", json!({ "text": "https://example.com/page" }));
    s.send(2, "counts", json!({}));

    // The two replies may come in either order.
    let (a, b) = (s.wait(|v| v["id"].is_i64()).unwrap(), s.wait(|v| v["id"].is_i64()).unwrap());
    let add = if a["id"] == 1 { &a } else { &b };
    assert_eq!(a["id"].as_i64().unwrap() + b["id"].as_i64().unwrap(), 3);
    assert_eq!(add["ok"]["tags"], json!([]));
}

#[test]
fn a_bad_line_gets_an_error_and_serve_keeps_going() {
    let mut s = Serve::start("bad-line");
    s.stdin.write_all(b"\xff\xfe\n").unwrap();
    s.send(1, "counts", json!({}));
    assert!(s.wait(|v| v["id"].is_null() && v["err"].is_string()).is_some());
    assert!(s.wait(|v| v["id"] == 1 && v["ok"].is_object()).is_some());
}
