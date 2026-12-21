// Reading todos, notes and tags into their protocol shapes, and the row-level writes commands share.

use crate::dates::Date;
use crate::db::{err, new_id, Res};
use crate::log::Tx;
use crate::repeat;
use rusqlite::types::Value as Sql;
use rusqlite::{params_from_iter, Connection, OptionalExtension};
use serde::Serialize;
use serde_json::{json, Map, Value};

#[derive(Serialize, Clone, Debug)]
pub struct Series {
    pub id: String,
    pub rule: String,
    pub mode: String,
    pub text: String,
    pub active: bool,
}

#[derive(Serialize, Clone, Debug)]
pub struct Todo {
    pub id: String,
    pub title: String,
    pub notes: String,
    pub date: Option<String>,
    pub state: String,
    pub tags: Vec<String>,
    pub series: Option<Series>,
    pub source: String,
    pub created_at: i64,
    pub modified_at: i64,
    pub completed_at: Option<i64>,
    pub deleted_at: Option<i64>,
    pub age_days: i64,
    pub overdue_days: i64,
}

#[derive(Serialize, Clone, Debug)]
pub struct Note {
    pub id: String,
    pub title: String,
    pub body: String,
    pub tags: Vec<String>,
    pub pinned: bool,
    pub archived: bool,
    pub created_at: i64,
    pub modified_at: i64,
}

const SEP: char = '\u{1f}';

const TODO_SELECT: &str = "SELECT t.id, t.title, t.notes, t.date, t.state, t.source, t.created_at, t.modified_at,
       t.completed_at, t.deleted_at, s.id, s.rule, s.mode, s.active,
       (SELECT group_concat(name, char(31)) FROM
          (SELECT g.name FROM todo_tag tt JOIN tag g ON g.id = tt.tag_id WHERE tt.todo_id = t.id ORDER BY g.sort, g.name)),
       date(coalesce(CASE WHEN t.state = 'waiting' THEN t.waiting_at END, t.created_at) / 1000, 'unixepoch', 'localtime')
     FROM todo t LEFT JOIN series s ON s.id = t.series_id";

/// Todos matching a WHERE clause (written against alias `t`), in the given order.
pub fn todos(conn: &Connection, today: Date, where_sql: &str, order: &str, args: &[Sql]) -> Res<Vec<Todo>> {
    let sql = format!("{TODO_SELECT} WHERE {where_sql} ORDER BY {order}");
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map(params_from_iter(args.iter()), |r| {
        let date: Option<String> = r.get(3)?;
        let created_at: i64 = r.get(6)?;
        let series = match r.get::<_, Option<String>>(10)? {
            Some(id) => {
                let rule: String = r.get(11)?;
                Some(Series {
                    id,
                    text: repeat::describe(&rule),
                    rule,
                    mode: r.get(12)?,
                    active: r.get::<_, i64>(13)? != 0,
                })
            }
            None => None,
        };
        let tags: Option<String> = r.get(14)?;
        let overdue_days = date
            .as_deref()
            .and_then(Date::parse_iso)
            .map(|d| crate::dates::days_between(d, today).max(0))
            .unwrap_or(0);
        Ok(Todo {
            id: r.get(0)?,
            title: r.get(1)?,
            notes: r.get(2)?,
            state: r.get(4)?,
            source: r.get(5)?,
            created_at,
            modified_at: r.get(7)?,
            completed_at: r.get(8)?,
            deleted_at: r.get(9)?,
            tags: tags.map(|s| s.split(SEP).map(String::from).collect()).unwrap_or_default(),
            series,
            date,
            // Calendar days to `today`, so a pinned DODO_TODAY moves ages too. A waiting todo counts
            // from when it started waiting (3.154).
            age_days: Date::parse_iso(&r.get::<_, String>(15)?).map_or(0, |d| crate::dates::days_between(d, today).max(0)),
            overdue_days,
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

impl Todo {
    /// Open or waiting: not yet done or deleted.
    pub fn is_active(&self) -> bool {
        matches!(self.state.as_str(), "open" | "waiting")
    }
}

pub fn todo(conn: &Connection, today: Date, id: &str) -> Res<Todo> {
    match todos(conn, today, "t.id = ?1", "t.id", &[Sql::Text(id.into())])?.pop() {
        Some(t) => Ok(t),
        None => err(format!("no todo {id}")),
    }
}

pub fn notes(conn: &Connection, where_sql: &str, args: &[Sql]) -> Res<Vec<Note>> {
    let sql = format!(
        "SELECT n.id, n.title, n.body, n.pinned, n.archived, n.created_at, n.modified_at,
           (SELECT group_concat(name, char(31)) FROM
              (SELECT g.name FROM note_tag nt JOIN tag g ON g.id = nt.tag_id WHERE nt.note_id = n.id ORDER BY g.sort, g.name))
         FROM note n WHERE n.deleted_at IS NULL AND ({where_sql})
         ORDER BY n.pinned DESC, n.modified_at DESC"
    );
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map(params_from_iter(args.iter()), |r| {
        let tags: Option<String> = r.get(7)?;
        Ok(Note {
            id: r.get(0)?,
            title: r.get(1)?,
            body: r.get(2)?,
            pinned: r.get::<_, i64>(3)? != 0,
            archived: r.get::<_, i64>(4)? != 0,
            created_at: r.get(5)?,
            modified_at: r.get(6)?,
            tags: tags.map(|s| s.split(SEP).map(String::from).collect()).unwrap_or_default(),
        })
    })?;
    Ok(rows.collect::<Result<_, _>>()?)
}

pub fn note(conn: &Connection, id: &str) -> Res<Note> {
    match notes(conn, "n.id = ?1", &[Sql::Text(id.into())])?.pop() {
        Some(n) => Ok(n),
        None => err(format!("no note {id}")),
    }
}

pub fn tags(conn: &Connection) -> Res<Value> {
    let mut stmt = conn.prepare(
        "SELECT g.name, g.letter, g.pinned, g.sort,
           (SELECT count(*) FROM todo t CROSS JOIN todo_tag tt ON tt.todo_id = t.id AND tt.tag_id = g.id WHERE t.state = 'open')
         FROM tag g ORDER BY g.sort, g.name",
    )?;
    let rows = stmt
        .query_map([], |r| {
            Ok(json!({
                "name": r.get::<_, String>(0)?,
                "letter": r.get::<_, Option<String>>(1)?,
                "pinned": r.get::<_, i64>(2)? != 0,
                "sort": r.get::<_, i64>(3)?,
                "count": r.get::<_, i64>(4)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Value::Array(rows))
}

pub fn tag_json(conn: &Connection, name: &str) -> Res<Value> {
    let all = tags(conn)?;
    all.as_array()
        .and_then(|a| a.iter().find(|t| t["name"] == name).cloned())
        .ok_or_else(|| crate::db::Error(format!("no tag {name}")))
}

// Writes

pub fn row(pairs: Vec<(&str, Value)>) -> Map<String, Value> {
    pairs.into_iter().map(|(k, v)| (k.to_string(), v)).collect()
}

pub fn key(id: &str) -> [(&'static str, Value); 1] {
    [("id", json!(id))]
}

/// Normalizes a tag name: lowercase, no leading `#`, no spaces or control characters.
pub fn tag_name(raw: &str) -> Res<String> {
    let name = raw.trim().trim_start_matches('#').to_lowercase();
    if name.is_empty() || name.contains(|c: char| c.is_whitespace() || c.is_control()) {
        return err(format!("bad tag name '{raw}'"));
    }
    Ok(name)
}

pub fn tag_id(conn: &Connection, name: &str) -> Res<Option<String>> {
    Ok(conn
        .query_row("SELECT id FROM tag WHERE name = ?1", [name], |r| r.get(0))
        .optional()?)
}

/// The tag's id, creating the tag at the end of the sort order when it's new.
pub fn ensure_tag(tx: &mut Tx, raw: &str) -> Res<String> {
    let name = tag_name(raw)?;
    if let Some(id) = tag_id(tx, &name)? {
        return Ok(id);
    }
    let id = new_id(tx, "tag")?;
    let sort: i64 = tx.query_row("SELECT coalesce(max(sort), 0) + 1 FROM tag", [], |r| r.get(0))?;
    tx.insert(
        "tag",
        row(vec![("id", json!(id)), ("name", json!(name)), ("letter", Value::Null), ("pinned", json!(0)), ("sort", json!(sort))]),
    )?;
    Ok(id)
}

/// Sets or clears one tag on a todo, note or series (`link` is the link table, `col` its owner column).
pub fn set_tag(tx: &mut Tx, link: &str, col: &'static str, owner: &str, tag: &str, on: bool) -> Res<()> {
    let tag_id = if on {
        ensure_tag(tx, tag)?
    } else {
        match tag_id(tx, &tag_name(tag)?)? {
            Some(id) => id,
            None => return Ok(()),
        }
    };
    let key = [(col, json!(owner)), ("tag_id", json!(tag_id))];
    match (on, tx.get(link, &key)?.is_some()) {
        (true, false) => tx.insert(link, row(vec![(col, json!(owner)), ("tag_id", json!(tag_id))])),
        (false, true) => tx.delete(link, &key),
        _ => Ok(()),
    }
}

pub fn owner_tags(conn: &Connection, link: &str, col: &str, owner: &str) -> Res<Vec<String>> {
    let sql = format!("SELECT g.name FROM {link} l JOIN tag g ON g.id = l.tag_id WHERE l.{col} = ?1 ORDER BY g.sort, g.name");
    let names = conn
        .prepare(&sql)?
        .query_map([owner], |r| r.get(0))?
        .collect::<Result<Vec<String>, _>>()?;
    Ok(names)
}

pub struct NewTodo {
    pub title: String,
    pub notes: String,
    pub date: Option<Date>,
    pub tags: Vec<String>,
    pub series_id: Option<String>,
    pub created_at: Option<i64>,
}

pub fn insert_todo(tx: &mut Tx, t: NewTodo) -> Res<String> {
    let id = new_id(tx, "todo")?;
    let now = tx.now;
    let source = tx.actor.clone();
    tx.insert(
        "todo",
        row(vec![
            ("id", json!(id)),
            ("title", json!(t.title)),
            ("notes", json!(t.notes)),
            ("date", json!(t.date.map(|d| d.to_string()))),
            ("state", json!("open")),
            ("series_id", json!(t.series_id)),
            ("source", json!(source)),
            ("created_at", json!(t.created_at.unwrap_or(now))),
            ("modified_at", json!(now)),
            ("completed_at", Value::Null),
            ("deleted_at", Value::Null),
        ]),
    )?;
    for tag in &t.tags {
        set_tag(tx, "todo_tag", "todo_id", &id, tag, true)?;
    }
    Ok(id)
}

/// Updates todo columns and bumps `modified_at`. A set that changes nothing writes nothing, so it
/// leaves no batch for undo to land on.
pub fn update_todo(tx: &mut Tx, id: &str, mut set: Map<String, Value>) -> Res<()> {
    let Some(cur) = tx.get("todo", &key(id))? else { return err(format!("no todo {id}")) };
    if set.iter().all(|(k, v)| cur.get(k) == Some(v)) {
        return Ok(());
    }
    set.insert("modified_at".into(), json!(tx.now));
    tx.update("todo", &key(id), set)?;

    // Only an open todo for today keeps its rank. A finished one stays on the day's list.
    let t = todo(tx, tx.today, id)?;
    if t.state == "waiting" || t.state == "open" && t.date.is_none_or(|d| d > tx.today.to_string()) {
        crate::plan::unrank(tx, id)?;
    }
    Ok(())
}

/// Marks an open todo waiting until `date`, default a week out (3.152).
pub fn wait(tx: &mut Tx, id: &str, date: Option<Date>) -> Res<()> {
    let date = date.unwrap_or(tx.today.add_days(7));
    let now = tx.now;
    update_todo(tx, id, row(vec![("state", json!("waiting")), ("waiting_at", json!(now)), ("date", json!(date.to_string()))]))
}

/// Creates the next open instance of a series after `due`, if the series is still active.
pub fn spawn_next(tx: &mut Tx, series_id: &str, due: Option<Date>) -> Res<Option<String>> {
    let s: Option<(String, String, String, String, i64, Option<String>)> = tx
        .query_row(
            "SELECT rule, mode, title, notes, active, last_due FROM series WHERE id = ?1",
            [series_id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?, r.get(5)?)),
        )
        .optional()?;
    let Some((rule, mode, title, notes, active, last_due)) = s else { return Ok(None) };
    let open: bool = tx.query_row(
        "SELECT EXISTS (SELECT 1 FROM todo WHERE series_id = ?1 AND state IN ('open', 'waiting'))",
        [series_id],
        |r| r.get(0),
    )?;
    if active == 0 || open {
        return Ok(None);
    }
    let Some(mode) = repeat::Mode::parse(&mode) else { return err(format!("series {series_id} has bad mode '{mode}'")) };
    // A todo moved earlier still counts from its scheduled date, or the series would respawn on it.
    let due = due.max(last_due.as_deref().and_then(Date::parse_iso));
    let Some(next) = repeat::next(&rule, mode, due, tx.today) else { return Ok(None) };
    let tags = owner_tags(tx, "series_tag", "series_id", series_id)?;
    let id = insert_todo(
        tx,
        NewTodo { title, notes, date: Some(next), tags, series_id: Some(series_id.into()), created_at: None },
    )?;
    tx.update("series", &key(series_id), row(vec![("last_due", json!(next.to_string()))]))?;
    Ok(Some(id))
}

/// Creates a series from a todo's current title, notes and tags, and attaches the todo to it.
pub fn create_series(tx: &mut Tx, todo_id: &str, rule: &str, mode: repeat::Mode) -> Res<String> {
    let t = todo(tx, tx.today, todo_id)?;
    let first = match t.date.as_deref().and_then(Date::parse_iso) {
        Some(d) => d,
        None => repeat::first_on_or_after(rule, tx.today).unwrap_or(tx.today),
    };
    let rule = &repeat::pin_day(rule, first, mode);
    let id = new_id(tx, "series")?;
    tx.insert(
        "series",
        row(vec![
            ("id", json!(id)),
            ("rule", json!(rule)),
            ("mode", json!(mode.as_str())),
            ("title", json!(t.title)),
            ("notes", json!(t.notes)),
            ("active", json!(1)),
            ("last_due", json!(first.to_string())),
        ]),
    )?;
    for tag in &t.tags {
        set_tag(tx, "series_tag", "series_id", &id, tag, true)?;
    }
    let mut set = Map::new();
    set.insert("series_id".into(), json!(id));
    if t.date.is_none() {
        set.insert("date".into(), json!(first.to_string()));
    }
    update_todo(tx, todo_id, set)?;
    Ok(id)
}

/// Removes every tag link of one todo, note or series.
pub fn clear_tags(tx: &mut Tx, link: &'static str, col: &'static str, owner: &str) -> Res<()> {
    for tag in owner_tags(tx, link, col, owner)? {
        set_tag(tx, link, col, owner, &tag, false)?;
    }
    Ok(())
}

/// Every (link table, owner column, owner id) row that carries `tag_id`.
pub fn tag_links(tx: &Tx, tag_id: &str) -> Res<Vec<(&'static str, &'static str, String)>> {
    let mut out = vec![];
    for (link, col) in [("todo_tag", "todo_id"), ("note_tag", "note_id"), ("series_tag", "series_id")] {
        let owners: Vec<String> = tx
            .prepare(&format!("SELECT {col} FROM {link} WHERE tag_id = ?1"))?
            .query_map([tag_id], |r| r.get(0))?
            .collect::<Result<_, _>>()?;
        out.extend(owners.into_iter().map(|o| (link, col, o)));
    }
    Ok(out)
}

/// Removes a todo and everything that points at it. Used by the daily purge.
pub fn delete_todo_rows(tx: &mut Tx, id: &str) -> Res<()> {
    clear_tags(tx, "todo_tag", "todo_id", id)?;
    let dates: Vec<String> = tx
        .prepare("SELECT date FROM plan_item WHERE todo_id = ?1")?
        .query_map([id], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    for d in dates {
        tx.delete("plan_item", &[("date", json!(d)), ("todo_id", json!(id))])?;
    }
    tx.delete("todo", &key(id))
}

pub fn delete_note_rows(tx: &mut Tx, id: &str) -> Res<()> {
    clear_tags(tx, "note_tag", "note_id", id)?;
    tx.delete("note", &key(id))
}
