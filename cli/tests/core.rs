// Commands end to end through `cmd::dispatch`, on a temp database. Never the real one.

use serde_json::{json, Value};
use std::sync::atomic::{AtomicU64, Ordering};
use dodo::cmd::{dispatch, Ctx};

static N: AtomicU64 = AtomicU64::new(0);

struct T {
    conn: rusqlite::Connection,
    ctx: Ctx,
}

impl T {
    fn new() -> T {
        std::env::set_var("DODO_TODAY", "2026-11-24");
        std::env::set_var("DODO_NO_FETCH", "1");
        let dir = std::env::temp_dir().join(format!("dodo-test-{}-{}", std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
        let _ = std::fs::remove_dir_all(&dir);
        let path = dir.join("dodo.db");
        T { conn: dodo::db::open(&path).unwrap(), ctx: Ctx { actor: "pascal".into() } }
    }

    fn ok(&mut self, cmd: &str, args: Value) -> Value {
        dispatch(&mut self.conn, &self.ctx, cmd, &args).unwrap_or_else(|e| panic!("{cmd}: {e}"))
    }

    fn err(&mut self, cmd: &str, args: Value) -> String {
        dispatch(&mut self.conn, &self.ctx, cmd, &args).expect_err(cmd).0
    }

    fn add(&mut self, text: &str) -> String {
        self.ok("todo.add", json!({ "text": text }))["id"].as_str().unwrap().to_string()
    }

    fn add_state(&mut self, text: &str) -> String {
        self.ok("todo.add", json!({ "text": text }))["state"].as_str().unwrap().to_string()
    }

    fn titles(&mut self, view: &str) -> Vec<String> {
        self.ok("view", json!({ "name": view }))["todos"]
            .as_array()
            .unwrap()
            .iter()
            .map(|t| t["title"].as_str().unwrap().to_string())
            .collect()
    }
}

#[test]
fn add_parses_and_views_sort_todos() {
    let mut t = T::new();
    let becky = t.ok("todo.add", json!({ "text": "Call Becky fri #call" }));
    assert_eq!(becky["title"], "Call Becky");
    assert_eq!(becky["date"], "2026-11-27");
    assert_eq!(becky["tags"], json!(["call"]));
    assert_eq!(becky["source"], "pascal");
    t.add("stray capture");
    t.add("Milk #buy");
    t.add("Rewire the shed #rewire");
    t.ok("todo.add", json!({ "text": "Fix the gate", "date": "2026-11-20" }));
    assert_eq!(t.titles("inbox"), ["stray capture"]);
    assert_eq!(t.titles("anytime"), ["Rewire the shed", "Milk"]);
    assert_eq!(t.titles("tag:buy"), ["Milk"]);
    // Today takes the Inbox in, after everything with a date.
    assert_eq!(t.titles("today"), ["Fix the gate", "stray capture"]);
    assert_eq!(t.titles("scheduled"), ["Fix the gate", "Call Becky"]);
    let gate = &t.ok("view", json!({ "name": "today" }))["todos"][0];
    assert_eq!(gate["overdue_days"], 4);
    let c = t.ok("counts", json!({}));
    assert_eq!((c["inbox"].as_i64(), c["overdue"].as_i64(), c["today"].as_i64()), (Some(1), Some(1), Some(2)));
    let focus = t.ok("view", json!({ "name": "scheduled", "tags": ["call"] }));
    assert_eq!(focus["todos"].as_array().unwrap().len(), 1);
}

#[test]
fn empty_todos_are_discarded() {
    let mut t = T::new();
    assert!(t.err("todo.add", json!({ "text": "  ", "notes": "" })).contains("empty"));
    let from_notes = t.ok("todo.add", json!({ "text": "", "notes": "\nfirst line\nsecond" }));
    assert_eq!(from_notes["title"], "first line");
}

#[test]
fn completing_a_repeat_spawns_one_next_and_undo_removes_it() {
    let mut t = T::new();
    let id = t.ok("todo.add", json!({ "text": "Water the plants every day", "date": "2026-11-20" }))["id"].as_str().unwrap().to_string();
    let out = t.ok("todo.complete", json!({ "ids": [id] }));
    // Missed days don't pile up (3.54): the next instance lands after today.
    assert_eq!(out["next"][0]["date"], "2026-11-25");
    assert_eq!(out["next"][0]["series"]["text"], "every day");
    let next = out["next"][0]["id"].as_str().unwrap().to_string();
    t.ok("undo", json!({}));
    assert_eq!(t.ok("todo.show", json!({ "id": id }))["state"], "open");
    assert!(t.err("todo.show", json!({ "id": next })).contains("no todo"));
}

#[test]
fn deleting_a_repeat_instance_skips_to_the_next() {
    let mut t = T::new();
    let id = t.ok("todo.add", json!({ "text": "Backflush every week", "date": "2026-11-24" }))["id"].as_str().unwrap().to_string();
    let out = t.ok("todo.delete", json!({ "ids": [id] }));
    assert_eq!(out["next"][0]["date"], "2026-12-01");
}

#[test]
fn ending_a_series_stops_new_instances() {
    let mut t = T::new();
    let id = t.add("Water filter every month");
    t.ok("todo.repeat", json!({ "id": id, "repeat": null }));
    let out = t.ok("todo.complete", json!({ "ids": [id] }));
    assert_eq!(out["next"], json!([]));
}

#[test]
fn edits_to_the_whole_series_reach_the_next_instance() {
    let mut t = T::new();
    let id = t.add("Briefing every fri");
    t.ok("todo.edit", json!({ "id": id, "title": "Write the Briefing", "scope": "all" }));
    let out = t.ok("todo.complete", json!({ "ids": [id] }));
    assert_eq!(out["next"][0]["title"], "Write the Briefing");
}

#[test]
fn undo_refuses_after_a_later_change_unless_forced() {
    let mut t = T::new();
    let id = t.add("Original");
    let batch = t.ok("todo.edit", json!({ "id": id, "title": "Second" }))["batch"].clone();
    t.ok("todo.edit", json!({ "id": id, "title": "Third" }));
    assert!(t.err("undo", json!({ "batch": batch })).contains("changed since"));
    t.ok("undo", json!({ "batch": batch, "force": true }));
    assert_eq!(t.ok("todo.show", json!({ "id": id }))["title"], "Original");
}

#[test]
fn default_undo_takes_only_the_actors_own_batches() {
    let mut t = T::new();
    let mine = t.add("Mine");
    t.ctx.actor = "claude".into();
    t.add("Claude's");
    t.ctx.actor = "pascal".into();
    t.ok("undo", json!({}));
    assert!(t.err("todo.show", json!({ "id": mine })).contains("no todo"));
    assert_eq!(t.titles("inbox"), ["Claude's"]);
    // A second undo goes further back, not to the undo itself.
    assert!(t.err("undo", json!({})).contains("nothing"));
}

#[test]
fn dry_run_leaves_nothing_behind() {
    let mut t = T::new();
    let out = t.ok("todo.add", json!({ "text": "Maybe", "dry_run": true }));
    assert_eq!(out["title"], "Maybe");
    assert_eq!(t.titles("inbox"), Vec::<String>::new());
    assert_eq!(t.ok("log", json!({})), json!([]));
}

fn ranked(t: &mut T) -> Vec<(i64, String)> {
    let plan = t.ok("view", json!({ "name": "today" }))["plan"].clone();
    plan.as_array().unwrap().iter().map(|i| (i["rank"].as_i64().unwrap(), i["todo"]["title"].as_str().unwrap().into())).collect()
}

#[test]
fn ranks_stay_as_pressed_and_push_down_to_the_next_gap() {
    let mut t = T::new();
    let ids: Vec<String> = ["A", "B", "C", "D", "E", "F", "G"]
        .iter()
        .map(|n| t.ok("todo.add", json!({ "text": n, "date": "today" }))["id"].as_str().unwrap().to_string())
        .collect();
    let put = |t: &mut T, i: usize, n: i64| t.ok("todo.rank", json!({ "id": ids[i], "rank": n }));
    let show = |t: &mut T| ranked(t).iter().map(|(n, s)| format!("{n}{s}")).collect::<String>();

    // Pressed 3, 2, 1, with gaps left alone.
    put(&mut t, 0, 5);
    put(&mut t, 1, 2);
    put(&mut t, 2, 1);
    assert_eq!(show(&mut t), "1C2B5A");
    assert_eq!(t.titles("today"), ["D", "E", "F", "G"]);

    // A taken number moves its todo down, only as far as the gap.
    put(&mut t, 3, 1);
    assert_eq!(show(&mut t), "1D2C3B5A");
    put(&mut t, 0, 2);
    assert_eq!(show(&mut t), "1D2A3C4B");

    // The seventh falls back to the tray, and one undo brings it all back.
    put(&mut t, 4, 5);
    put(&mut t, 5, 6);
    put(&mut t, 6, 1);
    assert_eq!(show(&mut t), "1G2D3A4C5B6E");
    assert_eq!(t.titles("today"), ["F"]);
    t.ok("undo", json!({}));
    assert_eq!(show(&mut t), "1D2A3C4B5E6F");

    // A finished todo gives up its number and stays on top. Reopened, it goes to the tray.
    t.ok("todo.complete", json!({ "ids": [ids[3]] }));
    put(&mut t, 6, 1);
    assert_eq!(show(&mut t), "0D1G2A3C4B5E6F");
    t.ok("todo.reopen", json!({ "ids": [ids[3]] }));
    assert_eq!(show(&mut t), "1G2A3C4B5E6F");
    t.ok("todo.rank", json!({ "id": ids[6], "rank": null }));
    assert_eq!(show(&mut t), "2A3C4B5E6F");

    // Several take consecutive numbers.
    t.ok("todo.rank", json!({ "ids": [ids[5], ids[4]], "rank": 1 }));
    assert_eq!(show(&mut t), "1F2E3A4C5B");
    assert!(t.err("todo.rank", json!({ "id": ids[0], "rank": 7 })).contains("1 to 6"));
    assert!(t.err("todo.rank", json!({ "ids": [ids[0], ids[1]], "rank": 6 })).contains("1 to 6"));
}

#[test]
fn ranking_puts_a_todo_in_today_and_leaving_today_drops_the_rank() {
    let mut t = T::new();
    let inbox = t.add("From the inbox");
    let later = t.ok("todo.add", json!({ "text": "Later", "date": "2026-12-01" }))["id"].as_str().unwrap().to_string();
    let late = t.ok("todo.add", json!({ "text": "Late", "date": "2026-11-01" }))["id"].as_str().unwrap().to_string();
    let out = t.ok("todo.rank", json!({ "ids": [inbox, later, late], "rank": 1 }));
    let dates: Vec<_> = out["todos"].as_array().unwrap().iter().map(|t| t["date"].as_str().unwrap()).collect();
    assert_eq!(dates, ["2026-11-24", "2026-11-24", "2026-11-01"]);

    t.ok("todo.date", json!({ "ids": [inbox], "date": "tomorrow" }));
    t.ok("todo.wait", json!({ "ids": [later] }));
    assert_eq!(ranked(&mut t), [(3, "Late".into())]);
    t.ok("undo", json!({}));
    t.ok("todo.edit", json!({ "id": late, "date": null }));
    assert_eq!(ranked(&mut t), [(2, "Later".into())]);
}

#[test]
fn tags_toggle_across_a_selection() {
    let mut t = T::new();
    let a = t.add("A #work");
    let b = t.add("B");
    let out = t.ok("todo.tag", json!({ "ids": [a, b], "toggle": ["work"] }));
    assert_eq!(out["todos"][1]["tags"], json!(["work"]));
    let out = t.ok("todo.tag", json!({ "ids": [a, b], "toggle": ["work"] }));
    assert_eq!(out["todos"][0]["tags"], json!([]));
    t.ok("tag.edit", json!({ "name": "work", "letter": "w", "pinned": true }));
    t.ok("tag.add", json!({ "name": "call" }));
    assert!(t.err("tag.edit", json!({ "name": "call", "letter": "w" })).contains("belongs to work"));
    assert!(t.err("tag.edit", json!({ "name": "call", "letter": "K" })).contains("move the cursor"));
    assert!(t.err("tag.edit", json!({ "name": "call", "letter": "7" })).contains("rank"));
}

#[test]
fn search_finds_todos_and_tags() {
    let mut t = T::new();
    t.add("Lease call #becky");
    let id = t.add("Done thing about becky");
    t.ok("todo.complete", json!({ "ids": [id] }));
    let out = t.ok("search", json!({ "q": "becky" }));
    assert_eq!(out["todos"].as_array().unwrap().len(), 2);
}

#[test]
fn undoing_an_add_that_a_rank_holds_keeps_today_working() {
    let mut t = T::new();
    let id = t.add("Short-lived");
    t.ok("todo.rank", json!({ "id": id, "rank": 1 }));
    t.ok("undo", json!({ "batch": 1, "force": true }));
    assert_eq!(t.ok("view", json!({ "name": "today" }))["plan"], json!([]));
    assert_eq!(t.ok("counts", json!({}))["today"], 0);
}

#[test]
fn reopening_a_repeat_keeps_one_open_instance() {
    let mut t = T::new();
    let id = t.add("Water the ferns every week");
    let next = t.ok("todo.complete", json!({ "ids": [id] }))["next"][0]["id"].clone();
    t.ok("todo.reopen", json!({ "ids": [id] }));
    assert_eq!(t.ok("todo.show", json!({ "id": next }))["state"], "deleted");
    assert_eq!(t.titles("scheduled"), ["Water the ferns"]);
}

#[test]
fn redo_is_live_again_for_plain_undo() {
    let mut t = T::new();
    t.add("alpha");
    let beta = t.add("beta");
    t.ok("undo", json!({}));
    t.ok("undo", json!({ "batch": 3 }));
    assert_eq!(t.ok("todo.show", json!({ "id": beta }))["state"], "open");
    t.ok("undo", json!({}));
    assert_eq!(t.titles("inbox"), ["alpha"]);
}

#[test]
fn month_end_repeats_stay_on_their_day() {
    let mut t = T::new();
    let mut id = t.ok("todo.add", json!({ "text": "Pay rent every month", "date": "2027-01-31" }))["id"].as_str().unwrap().to_string();
    let mut dates = vec![];
    for _ in 0..3 {
        let next = t.ok("todo.complete", json!({ "ids": [id] }))["next"][0].clone();
        dates.push(next["date"].as_str().unwrap().to_string());
        id = next["id"].as_str().unwrap().to_string();
    }
    assert_eq!(dates, ["2027-02-28", "2027-03-31", "2027-04-30"]);
}

#[test]
fn moving_one_fixed_instance_keeps_the_schedule() {
    let mut t = T::new();
    let next = |t: &mut T, text: &str, date: &str, moved: &str| {
        let id = t.ok("todo.add", json!({ "text": text, "date": date }))["id"].as_str().unwrap().to_string();
        t.ok("todo.date", json!({ "ids": [id], "date": moved }));
        t.ok("todo.complete", json!({ "ids": [id] }))["next"][0]["date"].as_str().unwrap().to_string()
    };
    assert_eq!(next(&mut t, "Pay rent every month", "2026-11-15", "2026-11-30"), "2026-12-15");
    assert_eq!(next(&mut t, "Standup every week", "2026-11-23", "2026-11-25"), "2026-11-30");
    assert_eq!(next(&mut t, "Bins every 2 weeks", "2026-11-24", "2026-12-01"), "2026-12-08");
    assert_eq!(next(&mut t, "Gutters every 3 months", "2026-11-24", "2026-12-20"), "2027-02-24");
}

#[test]
fn a_database_older_than_version_4_is_refused() {
    let t = T::new();
    let path = t.conn.path().unwrap().to_string();
    t.conn.execute("UPDATE meta SET value = '3' WHERE key = 'schema_version'", []).unwrap();
    assert!(dodo::db::open(std::path::Path::new(&path)).unwrap_err().0.contains("before 2026-12-05"));
}

#[test]
fn opening_a_version_5_database_drops_projects_and_keeps_the_rest() {
    let mut t = T::new();
    t.ok("todo.add", json!({ "text": "Buy milk #home" }));
    let path = t.conn.path().unwrap().to_string();
    t.conn
        .execute_batch(
            "CREATE TABLE project (id TEXT PRIMARY KEY, name TEXT NOT NULL, outcome TEXT NOT NULL DEFAULT '', sort INTEGER NOT NULL);
             INSERT INTO project VALUES ('abc123', 'Harbor book', '', 1);
             INSERT INTO batch (id, at, actor, cmd) VALUES (99, 0, 'pascal', 'project.add');
             INSERT INTO change (batch_id, seq, entity, entity_id, after) VALUES (99, 1, 'project', 'abc123', '{}');
             UPDATE meta SET value = '5' WHERE key = 'schema_version';",
        )
        .unwrap();
    for _ in 0..2 {
        t.conn = dodo::db::open(std::path::Path::new(&path)).unwrap();
        let left: i64 = t
            .conn
            .query_row(
                "SELECT (SELECT count(*) FROM sqlite_master WHERE name = 'project') + (SELECT count(*) FROM change WHERE entity = 'project')
                      + (SELECT count(*) FROM batch WHERE id = 99)",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(left, 0);
    }

    // Undo reaches past the dropped batch to the todo.
    assert!(t.ok("undo", json!({}))["summary"].as_str().unwrap().contains("Buy milk"));
}

#[test]
fn a_new_database_is_closed_to_other_accounts() {
    use std::os::unix::fs::PermissionsExt;
    let mut t = T::new();
    t.add("Buy milk");
    let dir = std::path::Path::new(t.conn.path().unwrap()).parent().unwrap().to_path_buf();
    for d in [dir.join("backups"), dir] {
        assert_eq!(d.metadata().unwrap().permissions().mode() & 0o777, 0o700, "{d:?}");
    }
}

#[test]
fn bad_args_change_nothing() {
    let mut t = T::new();
    let id = t.add("Idea z every week");
    assert!(t.err("todo.repeat", json!({ "id": id, "repeat": 5 })).contains("rule text or null"));
    assert_eq!(t.ok("todo.show", json!({ "id": id }))["series"]["active"], true);
    assert!(t.err("tag.add", json!({ "name": "a\u{1f}b" })).contains("bad tag name"));
}

#[test]
fn after_completion_months_count_from_the_completion() {
    let mut t = T::new();
    let id = t.ok("todo.add", json!({ "text": "Trim the hedge every month after done", "date": "2026-10-31" }))["id"].as_str().unwrap().to_string();
    let next = t.ok("todo.complete", json!({ "ids": [id] }))["next"][0].clone();
    assert_eq!(next["date"], "2026-12-24");
}

#[test]
fn search_matches_percent_literally() {
    let mut t = T::new();
    t.add("Raise rates 5%");
    t.add("Plain");
    assert_eq!(t.ok("search", json!({ "q": "%" }))["todos"].as_array().unwrap().len(), 1);
}

#[test]
fn dry_runs_return_no_batch() {
    let mut t = T::new();
    assert_eq!(t.ok("todo.add", json!({ "text": "Maybe", "dry_run": true }))["batch"], Value::Null);
}

#[test]
fn focus_narrows_the_ranks_too() {
    let mut t = T::new();
    let w = t.add("Work thing #work");
    let p = t.add("Home thing #home");
    t.ok("todo.rank", json!({ "ids": [w, p], "rank": 1 }));
    let today = t.ok("view", json!({ "name": "today", "tags": ["work"] }));
    assert_eq!(today["plan"].as_array().unwrap().len(), 1);
    assert_eq!(t.ok("counts", json!({ "tags": ["work"] }))["today"], 1);
}

#[test]
fn undo_keeps_a_tag_that_another_actor_still_uses() {
    let mut t = T::new();
    t.add("foo #newtag");
    t.ctx.actor = "claude".into();
    let bar = t.add("bar #newtag");
    t.ctx.actor = "pascal".into();
    t.ok("undo", json!({}));
    assert_eq!(t.ok("todo.show", json!({ "id": bar }))["tags"], json!(["newtag"]));
}

#[test]
fn daily_upkeep_purges_old_trash_and_logbook() {
    let mut t = T::new();
    let old_done = t.add("Old done");
    let new_done = t.add("New done");
    let old_trash = t.add("Old trash");
    let new_trash = t.add("New trash");
    t.ok("todo.complete", json!({ "ids": [old_done, new_done] }));
    t.ok("todo.delete", json!({ "ids": [old_trash, new_trash] }));
    let day = 86_400_000i64;
    let now = dodo::db::now_ms();
    let set = |t: &T, col: &str, id: &str, at: i64| {
        t.conn.execute(&format!("UPDATE todo SET {col} = ?1 WHERE id = ?2"), rusqlite::params![at, id]).unwrap();
    };
    set(&t, "completed_at", &old_done, now - 91 * day);
    set(&t, "completed_at", &new_done, now - 89 * day);
    set(&t, "deleted_at", &old_trash, now - 31 * day);
    set(&t, "deleted_at", &new_trash, now - 29 * day);

    // The next write is the day's first again.
    t.conn.execute("DELETE FROM meta WHERE key = 'last_snapshot'", []).unwrap();
    t.add("trigger");
    assert_eq!(t.titles("logbook"), ["New done"]);
    assert_eq!(t.titles("trash"), ["New trash"]);
}

#[test]
fn daily_upkeep_drops_change_log_older_than_90_days() {
    let mut t = T::new();
    t.add("Old");
    t.add("Recent");
    let day = 86_400_000i64;
    t.conn.execute("UPDATE batch SET at = ?1 WHERE id = 1", [dodo::db::now_ms() - 91 * day]).unwrap();
    t.conn.execute("DELETE FROM meta WHERE key = 'last_snapshot'", []).unwrap();
    t.add("trigger");
    let count = |t: &T, sql: &str| t.conn.query_row(sql, [], |r| r.get::<_, i64>(0)).unwrap();
    assert_eq!(count(&t, "SELECT count(*) FROM batch WHERE id = 1"), 0);
    assert_eq!(count(&t, "SELECT count(*) FROM change WHERE batch_id = 1"), 0);
    assert_eq!(count(&t, "SELECT count(*) FROM batch WHERE id = 2"), 1);
}

#[test]
fn daily_upkeep_drops_a_series_with_no_todos_left() {
    let mut t = T::new();
    let id = t.add("Water plants every week #home");
    t.ok("todo.repeat", json!({ "id": id, "repeat": null }));
    t.ok("todo.complete", json!({ "ids": [id] }));
    t.conn.execute("UPDATE todo SET completed_at = ?1 WHERE id = ?2", rusqlite::params![dodo::db::now_ms() - 91 * 86_400_000i64, id]).unwrap();
    t.conn.execute("DELETE FROM meta WHERE key = 'last_snapshot'", []).unwrap();
    t.add("trigger");
    let count = |t: &T, sql: &str| t.conn.query_row(sql, [], |r| r.get::<_, i64>(0)).unwrap();
    assert_eq!(count(&t, "SELECT count(*) FROM series"), 0);
    assert_eq!(count(&t, "SELECT count(*) FROM series_tag"), 0);
}

#[test]
fn age_counts_calendar_days_to_the_pinned_today() {
    let mut t = T::new();
    let id = t.add("Old idea");

    // 2026-11-20 12:00 UTC, the 20th in any US time zone. DODO_TODAY is 2026-11-24.
    t.conn.execute("UPDATE todo SET created_at = 1795176000000 WHERE id = ?1", [&id]).unwrap();
    assert_eq!(t.ok("todo.show", json!({ "id": id }))["age_days"], 4);
}

#[test]
fn edits_that_change_nothing_leave_no_batch() {
    let mut t = T::new();
    let id = t.add("Buy milk #home");
    let batches = |t: &T| t.conn.query_row("SELECT count(*) FROM batch", [], |r| r.get::<_, i64>(0)).unwrap();
    let before = batches(&t);
    t.ok("todo.edit", json!({ "id": id, "title": "Buy milk" }));
    t.ok("todo.tag", json!({ "ids": [id], "remove": ["work"], "add": ["home"] }));
    assert_eq!(batches(&t), before);

    // A real tag change still counts as an edit.
    let at = t.ok("todo.show", json!({ "id": id }))["modified_at"].clone();
    t.conn.execute("UPDATE todo SET modified_at = 0 WHERE id = ?1", [&id]).unwrap();
    t.ok("todo.tag", json!({ "ids": [id], "add": ["work"] }));
    assert_eq!(batches(&t), before + 1);
    assert!(t.ok("todo.show", json!({ "id": id }))["modified_at"].as_i64() >= at.as_i64());
}

#[test]
fn a_tag_view_ignores_case() {
    let mut t = T::new();
    t.add("Reply to Priya #work");
    assert_eq!(t.titles("tag:Work"), ["Reply to Priya"]);
}

#[test]
fn merging_a_tag_moves_its_todos() {
    let mut t = T::new();
    let mail = t.add("Reply to Priya #email");
    let both = t.add("Ping Max #email #call");
    t.add("Call the dentist #call");
    t.ok("tag.edit", json!({ "name": "call", "letter": "c", "pinned": true }));
    let tag = t.ok("tag.merge", json!({ "name": "email", "into": "call" }));
    assert_eq!((tag["name"].as_str(), tag["letter"].as_str(), tag["count"].as_i64()), (Some("call"), Some("c"), Some(3)));
    assert_eq!(t.ok("todo.show", json!({ "id": mail }))["tags"], json!(["call"]));
    assert_eq!(t.ok("todo.show", json!({ "id": both }))["tags"], json!(["call"]));
    assert!(t.err("tag.merge", json!({ "name": "email", "into": "call" })).contains("no tag email"));
    assert!(t.err("tag.merge", json!({ "name": "call", "into": "call" })).contains("itself"));
}

#[test]
fn waiting_todos_leave_lists_and_come_back_when_due() {
    let mut t = T::new();
    let sent = t.add("Proposal to Becky #work");
    let w = t.ok("todo.wait", json!({ "ids": [sent] }))["todos"][0].clone();
    assert_eq!((w["state"].as_str(), w["date"].as_str(), w["age_days"].as_i64()), (Some("waiting"), Some("2026-12-01"), Some(0)));
    let q = t.ok("todo.add", json!({ "text": "Quote from roofer ~ #work", "date": "2026-11-20" }));
    assert_eq!((q["state"].as_str(), q["date"].as_str()), (Some("waiting"), Some("2026-11-20")));
    assert_eq!(t.add_state("Ask Dad ~"), "waiting");

    assert!(t.titles("anytime").is_empty());
    assert_eq!(t.titles("scheduled"), t.titles("waiting"));
    assert_eq!(t.titles("today"), ["Quote from roofer"]);
    assert_eq!(t.titles("waiting"), ["Quote from roofer", "Proposal to Becky", "Ask Dad"]);
    assert_eq!(t.titles("tag:work"), ["Quote from roofer", "Proposal to Becky"]);
    assert_eq!(t.ok("counts", json!({}))["waiting"], 3);

    // Nudge keeps the date, so the todo sits in Today as an open todo.
    let qid = q["id"].as_str().unwrap();
    let n = t.ok("todo.wait", json!({ "ids": [qid], "on": false }))["todos"][0].clone();
    assert_eq!((n["state"].as_str(), n["date"].as_str()), (Some("open"), Some("2026-11-20")));
    assert_eq!(t.ok("todo.complete", json!({ "ids": [sent] }))["todos"][0]["state"], "done");
}

#[test]
fn fixed_repeat_keeps_its_grid_when_a_todo_moves() {
    let mut t = T::new();
    let a = t.ok("todo.add", json!({ "text": "Pay rent", "date": "2026-12-04", "repeat": "every fri", "parse": false }))["id"].as_str().unwrap().to_string();
    t.ok("todo.date", json!({ "ids": [a], "date": "2026-12-03" }));
    let out = t.ok("todo.complete", json!({ "ids": [a] }));
    assert_eq!(out["next"][0]["date"], "2026-12-11");

    let b = t.ok("todo.add", json!({ "text": "Water", "date": "2026-12-04", "repeat": "every fri", "parse": false }))["id"].as_str().unwrap().to_string();
    t.ok("todo.date", json!({ "ids": [b], "date": "2026-12-07" }));
    let out = t.ok("todo.complete", json!({ "ids": [b] }));
    assert_eq!(out["next"][0]["date"], "2026-12-11");
}

#[test]
fn waiting_todos_keep_their_date_and_stay_unranked() {
    let mut t = T::new();
    let id = t.add("Proposal");
    t.ok("todo.wait", json!({ "ids": [id] }));
    assert!(t.err("todo.date", json!({ "ids": [id], "date": null })).contains("needs a date"));
    assert!(t.err("todo.edit", json!({ "id": id, "date": null })).contains("needs a date"));
    assert!(t.err("todo.rank", json!({ "id": id, "rank": 1 })).contains("waiting"));
}

#[test]
fn search_ignores_case_beyond_ascii() {
    let mut t = T::new();
    t.add("Über uns page");
    t.add("Überraschung 50% off");
    let found = t.ok("search", json!({ "q": "über" }));
    assert_eq!(found["todos"].as_array().unwrap().len(), 2);
    assert_eq!(t.ok("search", json!({ "q": "ÜBERR" }))["todos"].as_array().unwrap().len(), 1);
    assert_eq!(t.ok("search", json!({ "q": "%" }))["todos"].as_array().unwrap().len(), 1);
}

#[test]
fn unchanged_write_cannot_undo_the_next_add() {
    let mut t = T::new();
    let id = t.add("First");
    let unchanged = t.ok("todo.edit", json!({"id": id, "title": "First"}));
    assert_eq!(unchanged.get("batch"), Some(&Value::Null));
    t.add("Second");
    assert!(t.err("undo", json!({"batch": unchanged["batch"]})).contains("invalid"));
    assert_eq!(t.titles("inbox"), ["First", "Second"]);
}

#[test]
fn reopening_and_finishing_keeps_the_next_repeat() {
    let mut t = T::new();
    let id = t.add("Water every day");
    let first = t.ok("todo.complete", json!({"ids": [id]}));
    t.ok("todo.reopen", json!({"ids": [id]}));
    let second = t.ok("todo.complete", json!({"ids": [id]}));
    assert_eq!(first["next"][0]["date"], "2026-11-25");
    assert_eq!(second["next"][0]["date"], "2026-11-25");
    assert_eq!(t.titles("scheduled"), ["Water"]);
}

#[test]
fn starting_a_repeat_from_the_logbook_schedules_one_instance() {
    let mut t = T::new();
    let id = t.add("Water");
    t.ok("todo.complete", json!({"ids": [id]}));
    t.ok("todo.repeat", json!({"id": id, "repeat": "every week"}));
    let v = t.ok("view", json!({"name": "scheduled"}));
    assert_eq!(v["todos"][0]["date"], "2026-12-01");
    assert_eq!(t.titles("logbook"), ["Water"]);
    t.ok("undo", json!({}));
    assert!(t.titles("scheduled").is_empty());
}

#[test]
fn today_filters_ranks_by_title_and_notes() {
    let mut t = T::new();
    let id = t.ok("todo.add", json!({"text":"Water", "notes":"Bäume"}))["id"].clone();
    t.ok("todo.rank", json!({"id":id, "rank":1}));
    for (q, n) in [("water", 1), ("BÄUME", 1), ("other", 0)] {
        let result = t.ok("view", json!({"name":"today","q":q}));
        assert_eq!(result["plan"].as_array().unwrap().len(), n);
    }
}

#[test]
fn week_limits_dates_and_keeps_overdue_tasks_focus_and_shelf() {
    let mut t = T::new();
    t.add("Old 2026-11-10 #work");
    t.add("Current 2026-11-29 #work");
    t.add("Later 2026-11-30 #work");
    t.add("Home 2026-11-25 #home");
    t.add("Shelf #work");
    t.add("Inbox");
    let id = t.add("Finished #work");
    t.ok("todo.complete", json!({"ids":[id]}));
    t.conn.execute("UPDATE todo SET completed_at = unixepoch('2026-11-29 23:59', 'utc') * 1000 WHERE id = ?", [&id]).unwrap();
    let current = t.ok("week", json!({"start":"2026-11-23", "tags":["work"]}));
    assert_eq!(current["dated"].as_array().unwrap().len(), 2);
    assert_eq!(current["dated"][0]["title"], "Old");
    assert_eq!(current["done"][0]["id"], id);
    assert_eq!(current["shelf"].as_array().unwrap().len(), 1);
    let next = t.ok("week", json!({"start":"2026-11-30"}));
    assert_eq!(next["dated"].as_array().unwrap().len(), 1);
    assert_eq!(next["dated"][0]["title"], "Later");
    assert_eq!(next["done"], json!([]));
    assert_eq!(next["shelf"].as_array().unwrap().len(), 2);
}

#[test]
fn daily_cleanup_keeps_only_counts_for_current_and_old_purges() {
    let mut t = T::new();
    let id = t.add("Expired");
    t.ok("todo.complete", json!({"ids":[id]}));
    t.conn.execute_batch("UPDATE todo SET completed_at = 0;
        UPDATE batch SET at = 0;
        INSERT INTO batch (at,actor,cmd,summary) VALUES (9999999999999,'dodo','purge','old counts');
        INSERT INTO change (batch_id,seq,entity,entity_id,before) VALUES (last_insert_rowid(),1,'todo','123456','old contents');
        DELETE FROM meta WHERE key = 'last_snapshot';").unwrap();
    t.add("Trigger");
    let count: i64 = t.conn.query_row("SELECT count(*) FROM change JOIN batch ON batch.id=change.batch_id WHERE cmd='purge'", [], |r| r.get(0)).unwrap();
    assert_eq!(count, 0);
    let batch: i64 = t.conn.query_row("SELECT max(id) FROM batch WHERE cmd='purge'", [], |r| r.get(0)).unwrap();
    assert!(t.err("undo", json!({"batch":batch, "force":true})).contains("cannot be undone"));
}

#[test]
fn reopening_an_early_repeat_keeps_its_original_slot() {
    let mut t = T::new();
    let id = t.add("Water 2026-12-04 every fri");
    t.ok("todo.date", json!({"ids":[id],"date":"2026-12-03"}));
    t.ok("todo.complete", json!({"ids":[id]}));
    t.ok("todo.reopen", json!({"ids":[id]}));
    let out = t.ok("todo.complete", json!({"ids":[id]}));
    assert_eq!(out["next"][0]["date"], "2026-12-11");
}
