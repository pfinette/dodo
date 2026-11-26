// capture.pull against a std-only WebDAV stand-in on localhost, on a temp database.

use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Write};
use std::net::TcpListener;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use doit::cmd::{dispatch, Ctx};

static N: AtomicU64 = AtomicU64::new(0);

#[derive(Default)]
struct Dav {
    files: Mutex<BTreeMap<String, String>>,
    keep_on_delete: AtomicBool,
    saw_auth: Mutex<Vec<String>>,
}

fn serve(dav: Arc<Dav>) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/cap/", listener.local_addr().unwrap());
    std::thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let mut r = BufReader::new(stream.try_clone().unwrap());
            let mut first = String::new();
            r.read_line(&mut first).unwrap();
            let (method, path) = {
                let mut p = first.split_whitespace();
                (p.next().unwrap_or("").to_string(), p.next().unwrap_or("").to_string())
            };
            loop {
                let mut h = String::new();
                r.read_line(&mut h).unwrap();
                if h.to_lowercase().starts_with("authorization:") {
                    dav.saw_auth.lock().unwrap().push(h.trim().to_string());
                }
                if h.trim().is_empty() {
                    break;
                }
            }
            let name = path.trim_start_matches("/cap/").replace("%20", " ");
            let mut files = dav.files.lock().unwrap();
            let (status, body) = match method.as_str() {
                "PROPFIND" => {
                    let mut xml = String::from("<?xml version=\"1.0\"?><D:multistatus xmlns:D=\"DAV:\"><D:response><D:href>/cap/</D:href></D:response>");
                    for n in files.keys() {
                        xml += &format!("<D:response><D:href>/cap/{}</D:href></D:response>", n.replace(' ', "%20"));
                    }
                    ("207 Multi-Status", xml + "</D:multistatus>")
                }
                "GET" => match files.get(&name) {
                    Some(b) if b == "__404__" => ("404 Not Found", String::new()),
                    Some(b) => ("200 OK", b.clone()),
                    None => ("404 Not Found", String::new()),
                },
                "DELETE" => {
                    if !dav.keep_on_delete.load(Ordering::SeqCst) {
                        files.remove(&name);
                    }
                    ("204 No Content", String::new())
                }
                _ => ("405 Method Not Allowed", String::new()),
            };
            let mut s = stream;
            let _ = write!(s, "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
        }
    });
    url
}

struct T {
    conn: rusqlite::Connection,
    dav: Arc<Dav>,
}

impl T {
    fn new() -> T {
        std::env::set_var("DOIT_TODAY", "2026-11-24");
        std::env::set_var("DOIT_NO_FETCH", "1");
        std::env::set_var("DOIT_CAPTURE_PASSWORD", "p\"w\\d s3cret");
        let dir = std::env::temp_dir().join(format!("doit-cap-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
        let _ = std::fs::remove_dir_all(&dir);
        let mut t = T { conn: doit::db::open(&dir.join("doit.db")).unwrap(), dav: Arc::default() };
        let url = serve(t.dav.clone());
        t.run("capture.config", json!({ "url": url, "user": "phone" })).unwrap();
        t
    }

    fn run(&mut self, cmd: &str, args: Value) -> Result<Value, String> {
        dispatch(&mut self.conn, &Ctx { actor: "pascal".into() }, cmd, &args).map_err(|e| e.0)
    }

    fn put(&self, name: &str, body: &str) {
        self.dav.files.lock().unwrap().insert(name.into(), body.into());
    }

    fn remote(&self) -> Vec<String> {
        self.dav.files.lock().unwrap().keys().cloned().collect()
    }
}

#[test]
fn imports_deletes_and_undoes() {
    let mut t = T::new();
    t.put("2026-11-24T08-31-05Z-x7.txt", "call Becky fri #call");
    t.put("2026-11-24T09-00-00Z-b2.txt", "  \n");
    t.put("2026-11-24T07-00-00Z-a1.txt", "buy milk");
    let out = t.run("capture.pull", json!({})).unwrap();
    assert_eq!(out["imported"], 2);
    let todos = out["todos"].as_array().unwrap();
    assert_eq!(todos[0]["title"], "buy milk");
    assert_eq!(todos[0]["source"], "phone");
    assert_eq!(todos[0]["created_at"], 1_795_503_600_000i64);
    assert_eq!(todos[1]["title"], "call Becky");
    assert_eq!(todos[1]["created_at"], 1_795_509_065_000i64);
    assert_eq!(todos[1]["tags"], json!(["call"]));
    assert!(t.remote().is_empty(), "files deleted after commit");
    let seen: i64 = t.conn.query_row("SELECT count(*) FROM capture_seen", [], |r| r.get(0)).unwrap();
    assert_eq!(seen, 3, "empty body is recorded too");
    assert!(!t.dav.saw_auth.lock().unwrap().is_empty());

    let batch = t.run("log", json!({ "limit": 1 })).unwrap()[0].clone();
    assert_eq!(batch["actor"], "phone");
    assert_eq!(batch["cmd"], "capture.pull");
    let ctx = Ctx { actor: "phone".into() };
    dispatch(&mut t.conn, &ctx, "undo", &json!({})).unwrap();
    let left: i64 = t.conn.query_row("SELECT count(*) FROM todo", [], |r| r.get(0)).unwrap();
    let seen: i64 = t.conn.query_row("SELECT count(*) FROM capture_seen", [], |r| r.get(0)).unwrap();
    assert_eq!((left, seen), (0, 0));
}

#[test]
fn retry_after_failed_delete_does_not_duplicate() {
    let mut t = T::new();
    t.dav.keep_on_delete.store(true, Ordering::SeqCst);
    t.put("2026-11-24T08-31-05Z-x7.txt", "buy milk");
    assert_eq!(t.run("capture.pull", json!({})).unwrap()["imported"], 1);
    assert_eq!(t.remote().len(), 1, "crash-like: file survived");

    t.dav.keep_on_delete.store(false, Ordering::SeqCst);
    assert_eq!(t.run("capture.pull", json!({})).unwrap()["imported"], 0);
    assert!(t.remote().is_empty());
    let n: i64 = t.conn.query_row("SELECT count(*) FROM todo", [], |r| r.get(0)).unwrap();
    assert_eq!(n, 1);
}

#[test]
fn missing_config_is_an_error() {
    let mut t = T::new();
    t.conn.execute("DELETE FROM meta WHERE key = 'capture_url'", []).unwrap();
    assert!(t.run("capture.pull", json!({})).unwrap_err().contains("isn't configured"));
}

#[test]
fn one_bad_file_does_not_block_the_others() {
    let mut t = T::new();
    t.put("2026-11-24T08-00-00Z-a.txt", "#foo");
    t.put("2026-11-24T08-01-00Z-b.txt", "__404__");
    t.put("2026-11-24T08-02-00Z-c.txt", "good one");
    let out = t.run("capture.pull", json!({})).unwrap();
    let titles: Vec<&str> = out["todos"].as_array().unwrap().iter().map(|t| t["title"].as_str().unwrap()).collect();
    assert_eq!(titles, ["#foo", "good one"]);
    assert_eq!(t.remote(), ["2026-11-24T08-01-00Z-b.txt"], "the unfetched file waits for the next pull");
}

#[test]
fn oversized_or_multiline_captures_are_not_parsed() {
    let mut t = T::new();
    let html = format!("<!DOCTYPE html><style>a {{ color: #cccccc }} #popuptitle {{ }}</style> every day fri {}", "x".repeat(20_000));
    t.put("2026-11-24T08-00-00Z-a.txt", &html);
    t.put("2026-11-24T08-01-00Z-b.txt", "Article title #read\nhttps://example.com/a fri");
    let out = t.run("capture.pull", json!({})).unwrap();
    let todos = out["todos"].as_array().unwrap();

    let page = &todos[0];
    assert_eq!(page["tags"], json!([]));
    assert!(page["date"].is_null() && page["series"].is_null());
    assert_eq!(page["title"].as_str().unwrap().chars().count(), 201, "200 characters and an ellipsis");
    assert!(page["notes"].as_str().unwrap().ends_with("[cut at 10000 characters]"));

    let shared = &todos[1];
    assert_eq!(shared["title"], "Article title #read");
    assert_eq!(shared["tags"], json!([]));
    assert_eq!(shared["notes"], "Article title #read\nhttps://example.com/a fri");
    let tags: i64 = t.conn.query_row("SELECT count(*) FROM tag", [], |r| r.get(0)).unwrap();
    assert_eq!(tags, 0);
}

#[test]
fn plain_http_only_for_a_local_host() {
    let mut t = T::new();
    for url in ["http://localhost.example.com/dav/", "http://127.0.0.1.example.com/dav/", "http://example.com/dav/", "https://u:p@example.com/dav/"] {
        assert!(t.run("capture.config", json!({ "url": url, "user": "phone" })).is_err(), "{url} was accepted");
    }
    for url in ["http://localhost:8080/dav/", "http://127.0.0.1/dav/", "https://example.com/dav/"] {
        assert!(t.run("capture.config", json!({ "url": url, "user": "phone" })).is_ok(), "{url} was refused");
    }
}
