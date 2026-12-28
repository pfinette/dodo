// The list views of SPEC 3.7, sidebar counts and search.

use crate::dates::Date;
use crate::db::{err, Res};
use crate::plan;
use crate::store::{self, Todo};
use rusqlite::types::Value as Sql;
use rusqlite::Connection;
use serde_json::{json, Value};

/// Optional filters every view accepts.
#[derive(Default)]
pub struct Filter {
    /// Focus mode: the todo carries any of these tags.
    pub tags: Vec<String>,
    /// Created by this actor ("added by AI").
    pub source: Option<String>,
    /// Title or notes contain this text.
    pub q: Option<String>,
}

const HAS_TAG: &str = "EXISTS (SELECT 1 FROM todo_tag tt JOIN tag g ON g.id = tt.tag_id WHERE tt.todo_id = t.id AND g.name = ?)";
const NO_TAGS: &str = "NOT EXISTS (SELECT 1 FROM todo_tag tt WHERE tt.todo_id = t.id)";

impl Filter {
    fn apply(&self, clauses: &mut Vec<String>, args: &mut Vec<Sql>) {
        if !self.tags.is_empty() {
            clauses.push(format!(
                "EXISTS (SELECT 1 FROM todo_tag tt JOIN tag g ON g.id = tt.tag_id WHERE tt.todo_id = t.id AND g.name IN ({}))",
                vec!["?"; self.tags.len()].join(", ")
            ));
            args.extend(self.tags.iter().map(|t| Sql::Text(t.clone())));
        }
        if let Some(s) = &self.source {
            clauses.push("t.source = ?".into());
            args.push(Sql::Text(s.clone()));
        }
        if let Some(q) = self.q.as_deref().filter(|q| !q.is_empty()) {
            clauses.push("(contains_ci(t.title, ?) OR contains_ci(t.notes, ?))".into());
            args.push(Sql::Text(q.into()));
            args.push(Sql::Text(q.into()));
        }
    }
}

/// Undated todos first, newest first, since they still need a decision. Then dated ones by date.
const UNDATED_FIRST: &str = "t.date IS NOT NULL, t.date, t.created_at DESC, t.rowid DESC";

/// The WHERE clause, its arguments and the ORDER BY for a view name.
fn query(name: &str, today: Date) -> Res<(Vec<String>, Vec<Sql>, &'static str)> {
    let today_s = Sql::Text(today.to_string());
    let open = "t.state = 'open'".to_string();
    let active = "t.state IN ('open', 'waiting')".to_string();
    Ok(match name {
        // Waiting todos join Today once their check-back date arrives (3.155). The Inbox comes last (3.7).
        "today" => (
            vec![
                active,
                format!("(t.date <= ? OR t.state = 'open' AND t.date IS NULL AND {NO_TAGS})"),
                "NOT EXISTS (SELECT 1 FROM plan_item p WHERE p.todo_id = t.id AND p.date = ?)".into(),
            ],
            vec![today_s.clone(), today_s],
            "t.date IS NULL, t.date, t.created_at, t.rowid",
        ),
        "overdue" => (vec![open, "t.date < ?".into()], vec![today_s], "t.date, t.created_at, t.rowid"),
        "inbox" => (vec![open, "t.date IS NULL".into(), NO_TAGS.into()], vec![], "t.created_at, t.rowid"),
        "scheduled" => (vec![active, "t.date IS NOT NULL".into()], vec![], "t.date, t.created_at, t.rowid"),
        "waiting" => (vec!["t.state = 'waiting'".into()], vec![], "t.date, t.created_at, t.rowid"),
        "anytime" => (vec![open, "t.date IS NULL".into(), format!("NOT {NO_TAGS}")], vec![], "t.created_at DESC, t.rowid DESC"),
        "logbook" => (vec!["t.state = 'done'".into()], vec![], "t.completed_at DESC"),
        "trash" => (vec!["t.state = 'deleted'".into()], vec![], "t.deleted_at DESC"),
        _ => {
            let Some(tag) = name.strip_prefix("tag:") else {
                return err(format!("no view '{name}'"));
            };
            (vec![active, HAS_TAG.into()], vec![Sql::Text(store::tag_name(tag)?)], UNDATED_FIRST)
        }
    })
}

pub fn todos(conn: &Connection, today: Date, name: &str, f: &Filter, limit: Option<i64>) -> Res<Vec<Todo>> {
    let (mut clauses, mut args, order) = query(name, today)?;
    f.apply(&mut clauses, &mut args);
    let limit = limit.or(if name == "logbook" { Some(200) } else { None });
    let order = match limit {
        Some(n) => format!("{order} LIMIT {n}"),
        None => order.to_string(),
    };
    store::todos(conn, today, &clauses.join(" AND "), &order, &args)
}

/// Today's ranked todos, narrowed by the focus filter like every other list (3.65).
fn plan_items(conn: &Connection, today: Date, f: &Filter) -> Res<Vec<plan::PlanItem>> {
    let items = plan::items(conn, today)?;
    let query = f.q.as_ref().map(|q| q.to_lowercase()).filter(|q| !q.is_empty());
    Ok(items
        .into_iter()
        .filter(|i| f.tags.is_empty() || i.todo.tags.iter().any(|t| f.tags.contains(t)))
        .filter(|i| query.as_ref().is_none_or(|q| i.todo.title.to_lowercase().contains(q) || i.todo.notes.to_lowercase().contains(q)))
        .filter(|i| f.source.as_ref().is_none_or(|s| &i.todo.source == s))
        .collect())
}

pub fn view(conn: &Connection, today: Date, name: &str, f: &Filter, limit: Option<i64>) -> Res<Value> {
    let todos = todos(conn, today, name, f, limit)?;
    let mut out = json!({ "name": name, "todos": todos });
    if name == "today" {
        out["plan"] = json!(plan_items(conn, today, f)?);
    }
    Ok(out)
}

/// One snapshot for the visible week. Only the current week includes overdue work.
pub fn week(conn: &Connection, today: Date, start: Date, f: &Filter) -> Res<Value> {
    let tx = conn.unchecked_transaction()?;
    let end = start.add_days(7);
    let current = start <= today && today < end;
    let dated = if end <= today {
        vec![]
    } else {
        let (mut clauses, mut args, order) = query("scheduled", today)?;
        clauses.push("t.date < ?".into());
        args.push(Sql::Text(end.to_string()));
        if !current {
            clauses.push("t.date >= ?".into());
            args.push(Sql::Text(start.to_string()));
        }
        f.apply(&mut clauses, &mut args);
        store::todos(&tx, today, &clauses.join(" AND "), order, &args)?
    };

    // Convert each local midnight separately across daylight saving changes.

    let (mut clauses, mut args, order) = query("logbook", today)?;
    clauses.push("t.completed_at >= unixepoch(?, 'utc') * 1000 AND t.completed_at < unixepoch(?, 'utc') * 1000".into());
    args.extend([Sql::Text(start.to_string()), Sql::Text(end.to_string())]);
    f.apply(&mut clauses, &mut args);
    let done = store::todos(&tx, today, &clauses.join(" AND "), order, &args)?;
    let mut shelf = todos(&tx, today, "anytime", f, None)?;
    shelf.extend(todos(&tx, today, "inbox", f, None)?);
    let plan = if current { plan_items(&tx, today, f)? } else { vec![] };
    tx.commit()?;
    Ok(json!({ "dated": dated, "done": done, "shelf": shelf, "plan": plan }))
}

fn count(conn: &Connection, today: Date, name: &str, f: &Filter) -> Res<i64> {
    let (mut clauses, mut args, _) = query(name, today)?;
    f.apply(&mut clauses, &mut args);
    let sql = format!("SELECT count(*) FROM todo t WHERE {}", clauses.join(" AND "));
    Ok(conn.query_row(&sql, rusqlite::params_from_iter(args.iter()), |r| r.get(0))?)
}

pub fn counts(conn: &Connection, today: Date, f: &Filter) -> Res<Value> {
    let mut out = json!({});
    for name in ["inbox", "scheduled", "anytime", "waiting"] {
        out[name] = json!(count(conn, today, name, f)?);
    }
    let ranked = plan_items(conn, today, f)?.iter().filter(|i| i.todo.state == "open").count() as i64;
    out["today"] = json!(count(conn, today, "today", f)? + ranked);
    out["overdue"] = json!(count(conn, today, "overdue", f)?);
    let mut tags = json!({});
    for t in store::tags(conn)?.as_array().into_iter().flatten() {
        tags[t["name"].as_str().unwrap_or("")] = t["count"].clone();
    }
    out["tags"] = tags;
    Ok(out)
}

/// Todos in any state but deleted whose text or tags match.
pub fn search(conn: &Connection, today: Date, q: &str) -> Res<Value> {
    let pat = Sql::Text(q.into());
    let tag = Sql::Text(q.trim_start_matches('#').to_lowercase());
    let todos = store::todos(
        conn,
        today,
        &format!("t.state != 'deleted' AND (contains_ci(t.title, ?1) OR contains_ci(t.notes, ?1) OR {})", HAS_TAG.replace('?', "?2")),
        "t.state = 'done', t.modified_at DESC LIMIT 100",
        &[pat, tag],
    )?;
    Ok(json!({ "todos": todos }))
}
