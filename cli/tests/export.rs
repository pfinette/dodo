// export json and md on a temp database.

use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering};
use wopr::cmd::{dispatch, Ctx};

static N: AtomicU64 = AtomicU64::new(0);

fn setup() -> rusqlite::Connection {
    std::env::set_var("WOPR_TODAY", "2026-11-24");
    std::env::set_var("WOPR_NO_FETCH", "1");
    let dir = std::env::temp_dir().join(format!("wopr-exp-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
    let _ = std::fs::remove_dir_all(&dir);
    wopr::db::open(&dir.join("wopr.db")).unwrap()
}

fn run(c: &mut rusqlite::Connection, cmd: &str, args: Value) -> Value {
    dispatch(c, &Ctx { actor: "pascal".into() }, cmd, &args).unwrap_or_else(|e| panic!("{cmd}: {e}"))
}

fn fill(c: &mut rusqlite::Connection) -> Vec<String> {
    let mut ids = vec![];
    for text in ["pay rent today #personal", "plan trip dec 20", "read later #read", "loose thought", "every week water plants #home"] {
        ids.push(run(c, "todo.add", json!({ "text": text }))["id"].as_str().unwrap().to_string());
    }
    run(c, "note.add", json!({ "title": "Idea", "body": "line one\nline two", "tags": ["work"] }));
    run(c, "todo.complete", json!({ "ids": [ids[0]] }));
    run(c, "plan.set", json!({ "date": "2026-11-25", "ids": [ids[2], ids[3]], "session": "evening" }));
    ids
}

#[test]
fn json_holds_everything() {
    let mut c = setup();
    let ids = fill(&mut c);
    let out = run(&mut c, "export", json!({}));
    let doc: Value = serde_json::from_str(out["text"].as_str().unwrap()).unwrap();
    assert_eq!(doc["todos"].as_array().unwrap().len(), 5);
    assert!(doc["todos"].as_array().unwrap().iter().any(|t| t["state"] == "done"));
    assert_eq!(doc["notes"][0]["title"], "Idea");
    assert!(doc["tags"].as_array().unwrap().iter().any(|t| t["name"] == "personal"));
    assert_eq!(doc["series"].as_array().unwrap().len(), 1);
    assert_eq!(doc["plans"]["2026-11-25"], json!([ids[2], ids[3]]));
}

#[test]
fn markdown_groups_and_logbook() {
    let mut c = setup();
    fill(&mut c);
    let out = run(&mut c, "export", json!({ "format": "md" }));
    let md = out["text"].as_str().unwrap();

    // The Logbook groups by the real completion time, which WOPR_TODAY doesn't pin.
    let done_day = format!("### {}", wopr::db::local_date(&c, wopr::db::now_ms()).unwrap());
    for part in ["## Scheduled", "- [ ] plan trip (2026-12-20)", "## Anytime", "#read", "## Inbox", "- [ ] loose thought", "## Notes", "### Idea #work", "line two", "## Logbook", &done_day, "- [x] pay rent"] {
        assert!(md.contains(part), "missing {part:?} in\n{md}");
    }
}

#[test]
fn unknown_format_errors() {
    let mut c = setup();
    let e = dispatch(&mut c, &Ctx { actor: "pascal".into() }, "export", &json!({ "format": "xml" })).unwrap_err();
    assert!(e.0.contains("unknown export format"));
}
