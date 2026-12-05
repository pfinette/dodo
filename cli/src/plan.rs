// Ivy Lee day plans (SPEC 3.8).

use crate::dates::Date;
use crate::db::{err, Res};
use crate::log::Tx;
use crate::views::{NO_TAGS, OPEN, OVERDUE, UNDATED, WAITING};
use crate::store::{self, row, Todo};
use rusqlite::types::Value as Sql;
use rusqlite::Connection;
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::HashSet;

#[derive(Serialize, Clone, Debug)]
pub struct PlanItem {
    pub rank: i64,
    pub todo: Todo,
}

pub fn items(conn: &Connection, today: Date, date: Date) -> Res<Vec<PlanItem>> {
    let d = Sql::Text(date.to_string());
    let rank = "(SELECT rank FROM plan_item p WHERE p.todo_id = t.id AND p.date = ?1)";
    let todos = store::todos(
        conn,
        today,
        "t.state != 'deleted' AND t.id IN (SELECT todo_id FROM plan_item WHERE date = ?1)",
        rank,
        &[d],
    )?;
    Ok(todos.into_iter().enumerate().map(|(i, todo)| PlanItem { rank: i as i64 + 1, todo }).collect())
}

pub fn show(conn: &Connection, today: Date, date: Date) -> Res<Value> {
    Ok(json!({ "date": date.to_string(), "items": items(conn, today, date)? }))
}

/// Candidates for planning `date`, in the order of SPEC 3.83. Each todo shows up in the first group
/// that holds it.
pub fn candidates(conn: &Connection, today: Date, date: Date) -> Res<Value> {
    let d = Sql::Text(date.to_string());
    let carried = "t.state = 'open' AND t.id IN (SELECT todo_id FROM plan_item WHERE date = (SELECT max(date) FROM plan WHERE date < ?1))";
    let groups: [(&str, String, &str); 6] = [
        ("carried", carried.into(), "(SELECT rank FROM plan_item p WHERE p.todo_id = t.id AND p.date = (SELECT max(date) FROM plan WHERE date < ?1))"),
        ("dated", format!("{OPEN} AND t.date = ?1"), "t.created_at"),
        ("overdue", format!("{OPEN} AND {OVERDUE}"), "t.date, t.created_at"),

        // Due waiting todos, for the review (3.88). They can't be picked until nudged.
        ("waiting", format!("{WAITING} AND t.date <= ?1"), "t.date, t.created_at"),
        (
            "inbox",
            format!("{OPEN} AND {UNDATED} AND {NO_TAGS}"),
            "t.created_at",
        ),

        // Every other open todo, so Pascal can pick one whose name he forgot. Undated newest first,
        // then dated by date.
        ("rest", OPEN.into(), "t.date IS NOT NULL, t.date, t.created_at DESC"),
    ];
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for (key, where_sql, order) in groups {
        let args = if where_sql.contains("?1") { vec![d.clone()] } else { vec![] };
        let todos: Vec<Todo> = store::todos(conn, today, &where_sql, order, &args)?
            .into_iter()
            .filter(|t| seen.insert(t.id.clone()))
            .collect();
        out.push(json!({ "key": key, "todos": todos }));
    }
    Ok(json!({ "date": date.to_string(), "groups": out }))
}

/// Replaces the plan for `date` with `ids` in rank order.
pub fn set(tx: &mut Tx, date: Date, ids: &[String]) -> Res<()> {
    let ds = date.to_string();
    for id in ids {
        if store::todo(tx, tx.today, id)?.state == "waiting" {
            return err("a waiting todo can't be planned");
        }
    }
    let old: Vec<String> = tx
        .prepare("SELECT todo_id FROM plan_item WHERE date = ?1")?
        .query_map([&ds], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    for id in old.iter().filter(|id| !ids.contains(id)) {
        tx.delete("plan_item", &[("date", json!(ds)), ("todo_id", json!(id))])?;
    }
    for (i, id) in ids.iter().enumerate() {
        let key = [("date", json!(ds)), ("todo_id", json!(id))];
        let rank = json!(i as i64 + 1);
        if tx.get("plan_item", &key)?.is_some() {
            tx.update("plan_item", &key, row(vec![("rank", rank)]))?;
        } else {
            tx.insert("plan_item", row(vec![("date", json!(ds)), ("todo_id", json!(id)), ("rank", rank)]))?;
        }
    }
    // `plan.session` is unused. It stays in the schema so older change-log images still restore.
    if tx.get("plan", &[("date", json!(ds))])?.is_none() {
        let now = tx.now;
        tx.insert("plan", row(vec![("date", json!(ds)), ("session", json!("")), ("created_at", json!(now))]))?;
    }
    Ok(())
}
