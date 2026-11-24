// Things import from an invented export, on a temp database.

use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering};
use wopr::cmd::{dispatch, Ctx};

static N: AtomicU64 = AtomicU64::new(0);

#[test]
fn imports_todos_notes_and_logbook() {
    std::env::set_var("WOPR_TODAY", "2026-11-24");
    std::env::set_var("WOPR_NO_FETCH", "1");
    let dir = std::env::temp_dir().join(format!("wopr-things-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
    let _ = std::fs::remove_dir_all(&dir);
    let mut c = wopr::db::open(&dir.join("wopr.db")).unwrap();
    let fixture = json!({
        "todos": [
            {"title": "Call plumber tomorrow #x", "notes": "ask about the pipe", "list": "upcoming", "area": "Work", "tags": ["Home Office"], "when": "2026-12-01", "created": "2026-10-01T10:00:00.000Z", "kind": "todo"},
            {"title": "  ", "notes": "", "list": "inbox", "area": "", "tags": [], "when": null, "created": "2026-10-01T10:00:00.000Z", "kind": "todo"},
            {"title": "Unclassified", "notes": "", "list": "inbox", "area": "", "tags": [], "when": null, "created": "2026-10-02T10:00:00.000Z", "kind": "todo"},
            {"title": "App idea", "notes": "a todo app", "list": "someday", "area": "Ideas", "tags": [], "when": null, "created": "2026-09-01T10:00:00.000Z", "kind": "note"}
        ],
        "logbook": [
            {"title": "Old chore", "notes": "", "list": "logbook", "area": "Personal", "tags": [], "when": null, "created": "2026-08-01T10:00:00.000Z", "completed": "2026-08-03T12:00:00.000Z", "kind": "todo"}
        ]
    });
    let path = dir.join("things.json");
    std::fs::write(&path, fixture.to_string()).unwrap();

    let ctx = Ctx { actor: "pascal".into() };
    let out = dispatch(&mut c, &ctx, "import.things", &json!({ "path": path.to_str().unwrap() })).unwrap();
    assert_eq!((out["todos"].clone(), out["notes"].clone(), out["skipped"].clone()), (json!(3), json!(1), json!(1)));

    let todos = dispatch(&mut c, &ctx, "search", &json!({ "q": "" })).unwrap();
    let find = |title: &str| -> Value { todos["todos"].as_array().unwrap().iter().find(|t| t["title"] == title).cloned().unwrap_or_else(|| panic!("no {title}")) };
    let plumber = find("Call plumber tomorrow #x");
    assert_eq!(plumber["tags"], json!(["work", "home-office"]), "parse is off, area and tags kept");
    assert_eq!(plumber["date"], "2026-12-01");
    assert_eq!(plumber["source"], "things");
    assert_eq!(plumber["created_at"], 1_790_848_800_000i64);
    assert_eq!(find("Unclassified")["tags"], json!([]));
    let old = find("Old chore");
    assert_eq!((old["state"].clone(), old["completed_at"].clone()), (json!("done"), json!(1_785_758_400_000i64)));
    assert_eq!(todos["notes"][0]["title"], "App idea");
    assert_eq!(todos["notes"][0]["tags"], json!([]));

    let undo = dispatch(&mut c, &Ctx { actor: "things".into() }, "undo", &json!({})).unwrap();
    assert!(undo["summary"].as_str().unwrap().contains("import things"));
    let n: i64 = c.query_row("SELECT count(*) FROM todo", [], |r| r.get(0)).unwrap();
    assert_eq!(n, 0);
}
