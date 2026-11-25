// Ivy Lee day plans (SPEC 3.8).

use crate::dates::Date;
use crate::db::{err, Res};
use crate::log::Tx;
use crate::store::{self, row, Todo};
use rusqlite::types::Value as Sql;
use rusqlite::{Connection, OptionalExtension};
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
    let session: Option<String> = conn
        .query_row("SELECT session FROM plan WHERE date = ?1", [date.to_string()], |r| r.get(0))
        .optional()?;
    Ok(json!({ "date": date.to_string(), "session": session, "items": items(conn, today, date)? }))
}

/// The day a session plans: tomorrow in the evening, today in the morning.
pub fn session_date(session: &str, today: Date) -> Res<Date> {
    match session {
        "evening" => Ok(today.add_days(1)),
        "morning" => Ok(today),
        _ => err(format!("session must be evening or morning, not '{session}'")),
    }
}

/// Candidates in the order of SPEC 3.83. Each todo shows up in the first group that holds it.
pub fn candidates(conn: &Connection, today: Date, session: &str) -> Res<Value> {
    let date = session_date(session, today)?;
    let d = Sql::Text(date.to_string());
    let carried = "t.state = 'open' AND t.id IN (SELECT todo_id FROM plan_item WHERE date = (SELECT max(date) FROM plan WHERE date < ?1))";
    let groups: [(&str, &str, &str); 4] = [
        ("carried", carried, "(SELECT rank FROM plan_item p WHERE p.todo_id = t.id AND p.date = (SELECT max(date) FROM plan WHERE date < ?1))"),
        ("dated", "t.state = 'open' AND t.date = ?1", "t.created_at"),
        ("overdue", "t.state = 'open' AND t.date < ?1", "t.date, t.created_at"),
        (
            "inbox",
            "t.state = 'open' AND t.date IS NULL AND NOT EXISTS (SELECT 1 FROM todo_tag tt WHERE tt.todo_id = t.id)",
            "t.created_at",
        ),
    ];
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for (key, where_sql, order) in groups {
        let args = if where_sql.contains("?1") { vec![d.clone()] } else { vec![] };
        let todos: Vec<Todo> = store::todos(conn, today, where_sql, order, &args)?
            .into_iter()
            .filter(|t| seen.insert(t.id.clone()))
            .collect();
        out.push(json!({ "key": key, "todos": todos }));
    }
    Ok(json!({ "date": date.to_string(), "groups": out }))
}

/// Replaces the plan for `date` with `ids` in rank order.
pub fn set(tx: &mut Tx, date: Date, ids: &[String], session: &str) -> Res<()> {
    let ds = date.to_string();
    for id in ids {
        store::todo(tx, tx.today, id)?;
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
    let key = [("date", json!(ds))];
    if tx.get("plan", &key)?.is_some() {
        tx.update("plan", &key, row(vec![("session", json!(session))]))?;
    } else {
        let now = tx.now;
        tx.insert("plan", row(vec![("date", json!(ds)), ("session", json!(session)), ("created_at", json!(now))]))?;
    }
    Ok(())
}
