// capture.import on a temp database.

use dodo::cmd::{dispatch, Ctx};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering};

static N: AtomicU64 = AtomicU64::new(0);

struct T {
    conn: rusqlite::Connection,
}

impl T {
    fn new() -> T {
        std::env::set_var("DODO_TODAY", "2026-11-24");
        std::env::set_var("DODO_NO_FETCH", "1");
        let dir = std::env::temp_dir().join(format!("dodo-cap-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
        let _ = std::fs::remove_dir_all(&dir);
        T { conn: dodo::db::open(&dir.join("dodo.db")).unwrap() }
    }

    fn run(&mut self, cmd: &str, args: Value) -> Result<Value, String> {
        dispatch(&mut self.conn, &Ctx { actor: "pascal".into() }, cmd, &args).map_err(|e| e.0)
    }

    fn import(&mut self, items: Value) -> Value {
        self.run("capture.import", json!({ "items": items })).unwrap()
    }

    fn count(&self, table: &str) -> i64 {
        self.conn.query_row(&format!("SELECT count(*) FROM {table}"), [], |r| r.get(0)).unwrap()
    }
}

#[test]
fn imports_and_undoes() {
    let mut t = T::new();
    let out = t.import(json!([
        { "id": "a1", "text": "buy milk", "created_at": 1_795_503_600_000i64 },
        { "id": "x7", "text": "call Becky fri #call", "created_at": 1_795_509_065_000i64 },
        { "id": "b2", "text": "  \n" },
    ]));
    assert_eq!(out["imported"], 2);
    let todos = out["todos"].as_array().unwrap();
    assert_eq!(todos[0]["title"], "buy milk");
    assert_eq!(todos[0]["source"], "phone");
    assert_eq!(todos[0]["created_at"], 1_795_503_600_000i64);
    assert_eq!(todos[1]["title"], "call Becky");
    assert_eq!(todos[1]["tags"], json!(["call"]));
    assert_eq!(t.count("capture_seen"), 3, "empty text is recorded too, so the app deletes it");

    let batch = t.run("log", json!({ "limit": 1 })).unwrap()[0].clone();
    assert_eq!(batch["actor"], "phone");
    assert_eq!(batch["cmd"], "capture.import");
    dispatch(&mut t.conn, &Ctx { actor: "phone".into() }, "undo", &json!({})).unwrap();
    assert_eq!((t.count("todo"), t.count("capture_seen")), (0, 0));
}

#[test]
fn resend_after_failed_delete_does_not_duplicate() {
    let mut t = T::new();
    let item = json!({ "id": "x7", "text": "buy milk" });
    assert_eq!(t.import(json!([item, item]))["imported"], 1, "a repeat within one batch is skipped");
    assert_eq!(t.import(json!([item]))["imported"], 0);
    assert_eq!(t.count("todo"), 1);
}

#[test]
fn parser_emptied_text_keeps_its_raw_title() {
    let mut t = T::new();
    let out = t.import(json!([{ "id": "a", "text": "#foo" }]));
    assert_eq!(out["todos"][0]["title"], "#foo");
}

#[test]
fn missing_id_is_refused() {
    let mut t = T::new();
    assert!(t.run("capture.import", json!({ "items": [{ "text": "buy milk" }] })).is_err());
    assert_eq!(t.count("todo"), 0);
}

#[test]
fn oversized_or_multiline_captures_are_not_parsed() {
    let mut t = T::new();
    let html = format!("<!DOCTYPE html><style>a {{ color: #cccccc }} #popuptitle {{ }}</style> every day fri {}", "x".repeat(20_000));
    let out = t.import(json!([
        { "id": "a", "text": html },
        { "id": "b", "text": "Article title #read\nhttps://example.com/a fri" },
    ]));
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
    assert_eq!(t.count("tag"), 0);
}

#[test]
fn control_characters_never_reach_a_todo() {
    let mut t = T::new();
    let out = t.import(json!([{ "id": "a", "text": "one\u{1b}]0;x\u{7}\r\n\ttwo\u{9b}2J" }]));
    assert_eq!(out["todos"][0]["notes"], "one]0;x\n\ttwo2J");
}

#[test]
fn a_waiting_prefix_marks_a_capture_waiting() {
    let mut t = T::new();
    let out = t.import(json!([
        { "id": "a", "text": "Waiting: Dana's reply" },
        { "id": "b", "text": "waiting : roofer's quote fri #personal" },
        { "id": "c", "text": "Waiting room chairs" },
        { "id": "d", "text": "Waiting:" },
        { "id": "e", "text": "Waiting: Bob's redline ~fri" },
    ]));
    let got: Vec<_> = out["todos"].as_array().unwrap().iter().map(|t| (t["title"].as_str().unwrap(), t["state"].as_str().unwrap(), t["date"].as_str())).collect();
    assert_eq!(got, [
        ("Dana's reply", "waiting", Some("2026-12-01")),
        ("roofer's quote", "waiting", Some("2026-11-27")),
        ("Waiting room chairs", "open", None),
        ("Waiting:", "open", None),
        ("Bob's redline", "waiting", Some("2026-11-27")),
    ]);
}
