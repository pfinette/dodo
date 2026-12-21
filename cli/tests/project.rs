// The project table on a temp database. DODO_TODAY moves through one week, so this file holds a single test.

use dodo::cmd::{dispatch, Ctx};
use serde_json::{json, Value};

struct T(rusqlite::Connection);

impl T {
    fn run(&mut self, cmd: &str, args: Value) -> Result<Value, String> {
        dispatch(&mut self.0, &Ctx { actor: "pascal".into() }, cmd, &args).map_err(|e| e.0)
    }
    fn ok(&mut self, cmd: &str, args: Value) -> Value {
        self.run(cmd, args).unwrap_or_else(|e| panic!("{cmd}: {e}"))
    }
    fn add(&mut self, name: &str) -> String {
        self.ok("project.add", json!({ "name": name }))["id"].as_str().unwrap().into()
    }
    fn to(&mut self, id: &str, zone: &str) -> Result<Value, String> {
        self.run("project.move", json!({ "id": id, "zone": zone }))
    }
    fn get(&mut self, id: &str) -> Value {
        self.ok("project.list", json!({})).as_array().unwrap().iter().find(|p| p["id"] == id).unwrap().clone()
    }
    fn zone(&mut self, id: &str) -> String {
        self.get(id)["zone"].as_str().unwrap().into()
    }
}

fn day(d: &str) {
    std::env::set_var("DODO_TODAY", d);
}

#[test]
fn a_week_on_the_table() {
    let dir = std::env::temp_dir().join(format!("dodo-project-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut t = T(dodo::db::open(&dir.join("dodo.db")).unwrap());

    // Friday. New cards lie off the table, each in a color of its own.
    day("2026-12-18");
    let ids: Vec<String> = ["A", "B", "C", "D", "E"].iter().map(|n| t.add(n)).collect();
    let [a, b, c, d, e] = &ids[..] else { unreachable!() };
    assert_eq!((t.zone(a).as_str(), t.get(a)["color"] == t.get(b)["color"]), ("off", false));
    assert!(t.run("project.add", json!({ "name": " " })).is_err());
    assert!(t.run("project.edit", json!({ "id": a, "color": "pink" })).is_err());

    // A full zone refuses, and a drop onto a card swaps.
    for id in [a, b, c] {
        t.to(id, "today").unwrap();
    }
    assert!(t.to(d, "today").unwrap_err().starts_with("Today holds three."));
    t.ok("project.move", json!({ "id": d, "onto": a }));
    assert_eq!((t.zone(d), t.zone(a)), ("today".into(), "off".into()));

    // A taken Now swaps, and undo puts both cards back.
    t.to(e, "now").unwrap();
    t.to(d, "now").unwrap();
    assert_eq!((t.zone(d), t.zone(e)), ("now".into(), "today".into()));
    t.ok("undo", json!({}));
    assert_eq!((t.zone(d), t.zone(e)), ("today".into(), "now".into()));
    assert_eq!(t.get(e)["played"], json!(["2026-12-18"]));
    assert_eq!(t.get(e)["weeks"], json!(["2026-12-14"]));

    // A box card put into a taken Now sends the other card off the table, never into the box.
    t.ok("project.end", json!({ "id": b, "finished": true, "epitaph": "Shipped" }));
    assert_eq!((t.zone(b), t.get(b)["epitaph"].clone()), ("box".into(), json!("Shipped")));
    t.to(b, "now").unwrap();
    assert_eq!((t.zone(b), t.zone(e), t.get(b)["ended"].clone()), ("now".into(), "off".into(), Value::Null));

    // Overnight, Now and Today clear into This week. On Monday the week clears too.
    day("2026-12-19");
    assert_eq!((t.zone(b), t.zone(d), t.get(b)["idle_days"].clone()), ("week".into(), "week".into(), json!(1)));
    day("2026-12-21");
    assert!(ids.iter().all(|i| t.zone(i) == "off"));
    t.to(d, "week").unwrap();
    assert_eq!(t.get(d)["weeks"], json!(["2026-12-14", "2026-12-21"]));

    // Keep starts the count again. The box never clears.
    day("2027-01-25");
    assert_eq!(t.get(a)["idle_days"], 38);
    t.ok("project.keep", json!({ "id": a }));
    assert_eq!(t.get(a)["idle_days"], 0);
    t.ok("project.end", json!({ "id": c, "finished": false }));
    day("2027-02-25");
    assert_eq!(t.zone(c), "box");

    // The export holds the cards, and a deleted one comes back with undo.
    assert!(t.ok("export", json!({}))["text"].as_str().unwrap().contains("\"projects\""));
    t.ok("project.delete", json!({ "id": c }));
    t.ok("undo", json!({}));
    assert_eq!(t.zone(c), "box");
}
