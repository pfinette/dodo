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
const NOT_BUY_READ: &str = "NOT EXISTS (SELECT 1 FROM todo_tag tt JOIN tag g ON g.id = tt.tag_id WHERE tt.todo_id = t.id AND g.name IN ('buy', 'read'))";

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
            clauses.push("(t.title LIKE ? ESCAPE '\\' OR t.notes LIKE ? ESCAPE '\\')".into());
            let pat = like(q);
            args.push(Sql::Text(pat.clone()));
            args.push(Sql::Text(pat));
        }
    }
}

/// Undated todos first, newest first, since they still need a decision. Then dated ones by date.
const UNDATED_FIRST: &str = "t.date IS NOT NULL, t.date, t.created_at DESC";

/// The WHERE clause, its arguments and the ORDER BY for a view name.
fn query(name: &str, today: Date) -> Res<(Vec<String>, Vec<Sql>, &'static str)> {
    let today_s = Sql::Text(today.to_string());
    let open = "t.state = 'open'".to_string();
    Ok(match name {
        "today" => (
            vec![
                open,
                "t.date <= ?".into(),
                "NOT EXISTS (SELECT 1 FROM plan_item p WHERE p.todo_id = t.id AND p.date = ?)".into(),
            ],
            vec![today_s.clone(), today_s],
            "t.date, t.created_at",
        ),
        "overdue" => (vec![open, "t.date < ?".into()], vec![today_s], "t.date, t.created_at"),
        "inbox" => (vec![open, "t.date IS NULL".into(), NO_TAGS.into()], vec![], "t.created_at"),
        "scheduled" => (vec![open, "t.date IS NOT NULL".into()], vec![], "t.date, t.created_at"),
        "untagged" => (vec![open, NO_TAGS.into()], vec![], UNDATED_FIRST),
        "anytime" => (
            vec![open, "t.date IS NULL".into(), format!("NOT {NO_TAGS}"), NOT_BUY_READ.into()],
            vec![],
            "t.created_at DESC",
        ),
        "logbook" => (vec!["t.state = 'done'".into()], vec![], "t.completed_at DESC"),
        "trash" => (vec!["t.state = 'deleted'".into()], vec![], "t.deleted_at DESC"),
        _ => {
            let tag = name.strip_prefix("tag:").unwrap_or(name);
            if name != "buy" && name != "read" && !name.starts_with("tag:") {
                return err(format!("no view '{name}'"));
            }
            (vec![open, HAS_TAG.into()], vec![Sql::Text(tag.into())], UNDATED_FIRST)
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

/// A LIKE pattern for "contains q", with `%`, `_` and `\` matched literally. Pair it with `ESCAPE '\'`.
pub fn like(q: &str) -> String {
    let esc = q.replace('\\', "\\\\").replace('%', "\\%").replace('_', "\\_");
    format!("%{esc}%")
}

/// Today's plan, narrowed by the focus filter like every other list (3.65).
fn plan_items(conn: &Connection, today: Date, f: &Filter) -> Res<Vec<plan::PlanItem>> {
    let items = plan::items(conn, today, today)?;
    Ok(items
        .into_iter()
        .filter(|i| f.tags.is_empty() || i.todo.tags.iter().any(|t| f.tags.contains(t)))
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

fn count(conn: &Connection, today: Date, name: &str, f: &Filter) -> Res<i64> {
    let (mut clauses, mut args, _) = query(name, today)?;
    f.apply(&mut clauses, &mut args);
    let sql = format!("SELECT count(*) FROM todo t WHERE {}", clauses.join(" AND "));
    Ok(conn.query_row(&sql, rusqlite::params_from_iter(args.iter()), |r| r.get(0))?)
}

pub fn counts(conn: &Connection, today: Date, f: &Filter) -> Res<Value> {
    let mut out = json!({});
    for name in ["inbox", "scheduled", "anytime", "untagged", "buy", "read"] {
        out[name] = json!(count(conn, today, name, f)?);
    }
    let plan = plan_items(conn, today, f)?;
    let plan_open = plan.iter().filter(|i| i.todo.state == "open").count() as i64;
    out["today"] = json!(count(conn, today, "today", f)? + plan_open);
    out["overdue"] = json!(count(conn, today, "overdue", f)?);
    out["notes"] = json!(conn.query_row::<i64, _, _>(
        "SELECT count(*) FROM note WHERE deleted_at IS NULL AND archived = 0",
        [],
        |r| r.get(0)
    )?);
    out["plan_total"] = json!(plan.iter().filter(|i| i.todo.state != "deleted").count());
    out["plan_done"] = json!(plan.iter().filter(|i| i.todo.state == "done").count());
    let mut tags = json!({});
    for t in store::tags(conn)?.as_array().into_iter().flatten() {
        tags[t["name"].as_str().unwrap_or("")] = t["count"].clone();
    }
    out["tags"] = tags;
    Ok(out)
}

/// Todos in any state but deleted, and notes, whose text or tags match.
pub fn search(conn: &Connection, today: Date, q: &str) -> Res<Value> {
    let pat = Sql::Text(like(q));
    let tag = Sql::Text(q.trim_start_matches('#').to_lowercase());
    let todos = store::todos(
        conn,
        today,
        &format!("t.state != 'deleted' AND (t.title LIKE ?1 ESCAPE '\\' OR t.notes LIKE ?1 ESCAPE '\\' OR {})", HAS_TAG.replace('?', "?2")),
        "t.state = 'done', t.modified_at DESC LIMIT 100",
        &[pat.clone(), tag.clone()],
    )?;
    let notes = store::notes(
        conn,
        "n.title LIKE ?1 ESCAPE '\\' OR n.body LIKE ?1 ESCAPE '\\' OR EXISTS (SELECT 1 FROM note_tag nt JOIN tag g ON g.id = nt.tag_id WHERE nt.note_id = n.id AND g.name = ?2)",
        &[pat, tag],
    )?;
    Ok(json!({ "todos": todos, "notes": notes }))
}
