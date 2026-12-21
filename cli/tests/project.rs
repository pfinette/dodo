// The GYSHIDO list on a temp database.

use dodo::cmd::{dispatch, Ctx};
use serde_json::{json, Value};

fn run(c: &mut rusqlite::Connection, cmd: &str, args: Value) -> Result<Value, String> {
    dispatch(c, &Ctx { actor: "pascal".into() }, cmd, &args).map_err(|e| e.0)
}

fn path(name: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!("dodo-project-{name}-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    dir.join("dodo.db")
}

#[test]
fn projects_keep_their_order_and_come_back_with_undo() {
    let mut c = dodo::db::open(&path("list")).unwrap();
    let names = |c: &mut rusqlite::Connection| -> Vec<String> {
        run(c, "project.list", json!({})).unwrap().as_array().unwrap().iter().map(|p| p["name"].as_str().unwrap().into()).collect()
    };
    let a = run(&mut c, "project.add", json!({ "name": " Harbor book ", "outcome": "Manuscript by March" })).unwrap();
    run(&mut c, "project.add", json!({ "name": "Boat survey" })).unwrap();
    assert_eq!(names(&mut c), ["Harbor book", "Boat survey"]);
    assert!(run(&mut c, "project.add", json!({})).is_err());
    assert!(run(&mut c, "project.edit", json!({ "id": a["id"], "name": " " })).is_err());

    let p = run(&mut c, "project.edit", json!({ "id": a["id"], "name": "Harbor book" })).unwrap();
    assert_eq!(p["outcome"], "Manuscript by March");
    run(&mut c, "project.delete", json!({ "id": a["id"] })).unwrap();
    assert_eq!(names(&mut c), ["Boat survey"]);
    run(&mut c, "undo", json!({})).unwrap();
    assert_eq!(names(&mut c), ["Harbor book", "Boat survey"]);
    assert!(run(&mut c, "export", json!({ "format": "md" })).unwrap()["text"].as_str().unwrap().contains("- Harbor book: Manuscript by March"));
}

#[test]
fn a_project_moves_to_any_place_as_one_undo() {
    let mut c = dodo::db::open(&path("move")).unwrap();
    let ids: Vec<Value> = ["A", "B", "C", "D"].iter().map(|n| run(&mut c, "project.add", json!({ "name": n })).unwrap()["id"].clone()).collect();
    let names = |v: Value| -> String { v.as_array().unwrap().iter().map(|p| p["name"].as_str().unwrap()).collect() };
    for (i, to, want) in [(2, 0, "CABD"), (2, 3, "ABDC"), (0, 1, "BADC"), (0, 1, "BADC")] {
        assert_eq!(names(run(&mut c, "project.move", json!({ "id": ids[i], "to": to })).unwrap()), want);
    }
    run(&mut c, "undo", json!({})).unwrap();
    assert_eq!(names(run(&mut c, "project.list", json!({})).unwrap()), "ABDC");

    // A new one goes last, also after a delete.
    run(&mut c, "project.delete", json!({ "id": ids[0] })).unwrap();
    run(&mut c, "project.add", json!({ "name": "E" })).unwrap();
    assert_eq!(names(run(&mut c, "project.list", json!({})).unwrap()), "BDCE");
    for to in [json!(4), json!(-1), json!(null)] {
        assert!(run(&mut c, "project.move", json!({ "id": ids[1], "to": to })).is_err());
    }
}

#[test]
fn a_card_of_the_old_table_lands_on_the_list() {
    let path = path("old");
    let mut c = dodo::db::open(&path).unwrap();
    run(&mut c, "todo.add", json!({ "text": "Buy milk" })).unwrap();
    c.execute_batch(
        "DROP TABLE project;
         CREATE TABLE project (id TEXT PRIMARY KEY, name TEXT NOT NULL, outcome TEXT NOT NULL DEFAULT '', color TEXT NOT NULL,
           zone TEXT NOT NULL, moved TEXT NOT NULL, moved_at INTEGER NOT NULL, fresh TEXT NOT NULL, played TEXT NOT NULL DEFAULT '[]');
         INSERT INTO project (id, name, outcome, color, zone, moved, moved_at, fresh) VALUES ('abc123', 'Harbor book', 'By March', 'brass', 'off', '2026-12-20', 7, '2026-12-20');
         INSERT INTO batch (id, at, actor, cmd) VALUES (99, 0, 'pascal', 'project.add');
         INSERT INTO change (batch_id, seq, entity, entity_id, after) VALUES (99, 1, 'project', 'abc123', '{\"zone\":\"off\"}');
         UPDATE meta SET value = '4' WHERE key = 'schema_version';",
    )
    .unwrap();
    drop(c);

    let mut c = dodo::db::open(&path).unwrap();
    let list = run(&mut c, "project.list", json!({})).unwrap();
    assert_eq!(list, json!([{ "id": "abc123", "name": "Harbor book", "outcome": "By March" }]));

    // Undo skips the old card's batch, which it couldn't restore.
    assert!(run(&mut c, "undo", json!({})).unwrap()["summary"].as_str().unwrap().contains("Buy milk"));
}
