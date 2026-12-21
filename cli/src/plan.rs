// Today's ranked todos, one to six (SPEC 3.8). `plan_item` keeps each day's ranks as history.

use crate::dates::Date;
use crate::db::{err, Res};
use crate::log::Tx;
use crate::store::{self, row, Todo};
use rusqlite::types::Value as Sql;
use rusqlite::Connection;
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::HashMap;

const MAX: i64 = 6;

#[derive(Serialize, Clone, Debug)]
pub struct PlanItem {
    /// 0 once the todo is done, since a finished todo gives up its number.
    pub rank: i64,
    pub todo: Todo,
}

/// Today's ranked todos: the finished ones in the order they were finished, then the open ones by rank.
pub fn items(conn: &Connection, today: Date) -> Res<Vec<PlanItem>> {
    let day = today.to_string();
    let ranks: HashMap<String, i64> = conn
        .prepare("SELECT todo_id, rank FROM plan_item WHERE date = ?1")?
        .query_map([&day], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<Result<_, _>>()?;
    let todos = store::todos(
        conn,
        today,
        "t.state != 'deleted' AND t.id IN (SELECT todo_id FROM plan_item WHERE date = ?1)",
        "t.completed_at",
        &[Sql::Text(day)],
    )?;
    let mut out: Vec<PlanItem> = todos
        .into_iter()
        .map(|todo| PlanItem { rank: if todo.state == "done" { 0 } else { ranks[&todo.id] }, todo })
        .collect();
    out.sort_by_key(|i| i.rank);
    Ok(out)
}

fn item_key(day: Date, id: &str) -> [(&'static str, Value); 2] {
    [("date", json!(day.to_string())), ("todo_id", json!(id))]
}

/// Takes a todo off today's ranks.
pub fn unrank(tx: &mut Tx, id: &str) -> Res<()> {
    tx.delete("plan_item", &item_key(tx.today, id))
}

/// Gives `ids` the ranks from `rank` on, or none. A todo holding a rank already moves down one, and so on
/// to the next gap. One pushed past the last rank loses its number. A ranked todo is a todo for today, so
/// one without a date or with a later one gets today's.
pub fn rank(tx: &mut Tx, ids: &[String], rank: Option<i64>) -> Res<()> {
    let today = tx.today;
    let Some(first) = rank else {
        return ids.iter().try_for_each(|id| store::todo(tx, today, id).and_then(|_| unrank(tx, id)));
    };
    if first < 1 || first + ids.len() as i64 - 1 > MAX {
        return err(format!("ranks go from 1 to {MAX}"));
    }
    for (id, first) in ids.iter().zip(first..) {
        let t = store::todo(tx, today, id)?;
        if t.state != "open" {
            return err(format!("a {} todo can't be ranked", t.state));
        }
        if t.date.is_none_or(|d| d > today.to_string()) {
            store::update_todo(tx, id, row(vec![("date", json!(today.to_string()))]))?;
        }
        unrank(tx, id)?;
        let mut moving = id.clone();
        for at in first.. {
            if at > MAX {
                unrank(tx, &moving)?;
                break;
            }
            let was = items(tx, today)?.into_iter().find(|i| i.rank == at && i.todo.id != moving);
            let key = item_key(today, &moving);
            if tx.get("plan_item", &key)?.is_some() {
                tx.update("plan_item", &key, row(vec![("rank", json!(at))]))?;
            } else {
                tx.insert("plan_item", key.into_iter().chain([("rank", json!(at))]).map(|(k, v)| (k.into(), v)).collect())?;
            }
            let Some(was) = was else { break };
            moving = was.todo.id;
        }
    }
    Ok(())
}
