// The change log. Every write goes through `Tx`, which records each row's JSON image before and
// after. Undo replays the before images, so it works for every command without its own code.

use crate::dates::Date;
use crate::db::{err, now_ms, Error, Res};
use rusqlite::types::{Value as Sql, ValueRef};
use rusqlite::{params, params_from_iter, Connection, OptionalExtension, Transaction};
use serde_json::{json, Map, Value};

pub type Row = Map<String, Value>;

/// Key columns of every logged table.
fn key_cols(table: &str) -> Res<&'static [&'static str]> {
    Ok(match table {
        "todo" | "tag" | "note" | "series" => &["id"],
        "todo_tag" => &["todo_id", "tag_id"],
        "note_tag" => &["note_id", "tag_id"],
        "series_tag" => &["series_id", "tag_id"],
        "plan" => &["date"],
        "plan_item" => &["date", "todo_id"],
        "capture_seen" => &["name"],
        _ => return err(format!("unlogged table {table}")),
    })
}

pub struct Tx<'c> {
    pub tx: Transaction<'c>,
    pub batch: i64,
    pub actor: String,
    pub today: Date,
    pub now: i64,
    seq: i64,
    summary_only: bool,
}

impl std::ops::Deref for Tx<'_> {
    type Target = Connection;
    fn deref(&self) -> &Connection {
        &self.tx
    }
}

impl<'c> Tx<'c> {
    pub fn begin(conn: &'c mut Connection, actor: &str, cmd: &str, today: Date) -> Res<Tx<'c>> {
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let now = now_ms();
        tx.execute(
            "INSERT INTO batch (at, actor, cmd) VALUES (?1, ?2, ?3)",
            params![now, actor, cmd],
        )?;
        let batch = tx.last_insert_rowid();
        Ok(Tx { tx, batch, actor: actor.into(), today, now, seq: 0, summary_only: cmd == "purge" })
    }

    /// Commits, or rolls back for a dry run. A batch that changed nothing leaves no trace.
    pub fn finish(self, summary: &str, dry_run: bool) -> Res<Option<i64>> {
        if dry_run {
            return Ok(None);
        }
        if self.seq == 0 {
            self.tx.execute("DELETE FROM batch WHERE id = ?1", [self.batch])?;
        } else {
            self.tx.execute(
                "UPDATE batch SET summary = ?1 WHERE id = ?2",
                params![summary, self.batch],
            )?;
        }
        self.tx.commit()?;
        Ok((self.seq != 0).then_some(self.batch))
    }

    pub fn mark_undo(&self, of: i64) -> Res<()> {
        self.tx.execute("UPDATE batch SET undoes = ?1 WHERE id = ?2", params![of, self.batch])?;
        Ok(())
    }

    pub fn get(&self, table: &str, key: &[(&str, Value)]) -> Res<Option<Row>> {
        read_row(&self.tx, table, key)
    }

    pub fn insert(&mut self, table: &str, row: Row) -> Res<()> {
        self.insert_raw(table, &row)?;
        let key = key_of(table, &row)?;
        let after = self.get(table, &key)?;
        self.record(table, &key, None, after)
    }

    pub fn update(&mut self, table: &str, key: &[(&str, Value)], set: Row) -> Res<()> {
        let Some(before) = self.get(table, key)? else {
            return err(format!("no {table} {}", key_text(key)));
        };
        let assigns: Vec<String> = set.keys().map(|c| format!("{c} = ?")).collect();
        let sql = format!("UPDATE {table} SET {} WHERE {}", assigns.join(", "), where_sql(key));
        let vals = set.values().map(to_sql).chain(key.iter().map(|(_, v)| to_sql(v)));
        self.tx.execute(&sql, params_from_iter(vals))?;
        let after = self.get(table, key)?;
        if after.as_ref() != Some(&before) {
            self.record(table, key, Some(before), after)?;
        }
        Ok(())
    }

    pub fn delete(&mut self, table: &str, key: &[(&str, Value)]) -> Res<()> {
        let Some(before) = self.get(table, key)? else { return Ok(()) };
        let sql = format!("DELETE FROM {table} WHERE {}", where_sql(key));
        self.tx.execute(&sql, params_from_iter(key.iter().map(|(_, v)| to_sql(v))))?;
        self.record(table, key, Some(before), None)
    }

    /// Puts a row back to `image`, or removes it when `image` is None.
    fn restore(&mut self, table: &str, key: &[(&str, Value)], image: Option<Row>) -> Res<()> {
        let current = self.get(table, key)?;
        if current == image {
            return Ok(());
        }
        if current.is_some() {
            let sql = format!("DELETE FROM {table} WHERE {}", where_sql(key));
            self.tx.execute(&sql, params_from_iter(key.iter().map(|(_, v)| to_sql(v))))?;
        }
        if let Some(row) = &image {
            self.insert_raw(table, row)?;
        }
        self.record(table, key, current, image)
    }

    fn insert_raw(&self, table: &str, row: &Row) -> Res<()> {
        let cols: Vec<&str> = row.keys().map(String::as_str).collect();
        let sql = format!("INSERT INTO {table} ({}) VALUES ({})", cols.join(", "), vec!["?"; cols.len()].join(", "));
        self.tx.execute(&sql, params_from_iter(row.values().map(to_sql)))?;
        Ok(())
    }

    fn record(&mut self, table: &str, key: &[(&str, Value)], before: Option<Row>, after: Option<Row>) -> Res<()> {
        self.seq += 1;
        if self.summary_only {
            return Ok(());
        }
        let enc = |r: Option<Row>| r.map(|r| Value::Object(r).to_string());
        self.tx.execute(
            "INSERT INTO change (batch_id, seq, entity, entity_id, before, after) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![self.batch, self.seq, table, key_text(key), enc(before), enc(after)],
        )?;
        Ok(())
    }
}

fn where_sql(key: &[(&str, Value)]) -> String {
    key.iter().map(|(c, _)| format!("{c} = ?")).collect::<Vec<_>>().join(" AND ")
}

fn key_text(key: &[(&str, Value)]) -> String {
    key.iter()
        .map(|(_, v)| v.as_str().map(String::from).unwrap_or_else(|| v.to_string()))
        .collect::<Vec<_>>()
        .join("/")
}

fn key_of(table: &str, row: &Row) -> Res<Vec<(&'static str, Value)>> {
    key_cols(table)?
        .iter()
        .map(|c| match row.get(*c) {
            Some(v) => Ok((*c, v.clone())),
            None => err(format!("{table} row without {c}")),
        })
        .collect()
}

fn read_row(conn: &Connection, table: &str, key: &[(&str, Value)]) -> Res<Option<Row>> {
    let sql = format!("SELECT * FROM {table} WHERE {}", where_sql(key));
    let mut stmt = conn.prepare(&sql)?;
    let names: Vec<String> = stmt.column_names().into_iter().map(String::from).collect();
    let row = stmt
        .query_row(params_from_iter(key.iter().map(|(_, v)| to_sql(v))), |r| {
            let mut m = Row::new();
            for (i, n) in names.iter().enumerate() {
                m.insert(n.clone(), from_sql(r.get_ref(i)?));
            }
            Ok(m)
        })
        .optional()?;
    Ok(row)
}

pub fn to_sql(v: &Value) -> Sql {
    match v {
        Value::Null => Sql::Null,
        Value::Bool(b) => Sql::Integer(*b as i64),
        Value::Number(n) => n.as_i64().map(Sql::Integer).unwrap_or_else(|| Sql::Real(n.as_f64().unwrap_or(0.0))),
        Value::String(s) => Sql::Text(s.clone()),
        other => Sql::Text(other.to_string()),
    }
}

fn from_sql(v: ValueRef) -> Value {
    match v {
        ValueRef::Null => Value::Null,
        ValueRef::Integer(i) => json!(i),
        ValueRef::Real(f) => json!(f),
        ValueRef::Text(t) => Value::String(String::from_utf8_lossy(t).into_owned()),
        ValueRef::Blob(b) => Value::String(String::from_utf8_lossy(b).into_owned()),
    }
}

// Undo

/// Whether a batch's effect is currently reverted: some undo of it is itself still in effect.
/// So undo, then undo of that undo (a redo), leaves the original batch live again.
pub fn is_undone(conn: &Connection, batch: i64) -> Res<bool> {
    let undoers: Vec<i64> = conn
        .prepare("SELECT id FROM batch WHERE undoes = ?1")?
        .query_map([batch], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    for u in undoers {
        if !is_undone(conn, u)? {
            return Ok(true);
        }
    }
    Ok(false)
}

/// The actor's newest batch before `before` that isn't an undo and is still in effect.
pub fn last_undoable(conn: &Connection, actor: &str, before: i64) -> Res<Option<i64>> {
    let ids: Vec<i64> = conn
        .prepare("SELECT id FROM batch WHERE actor = ?1 AND id < ?2 AND undoes IS NULL AND cmd != 'purge' ORDER BY id DESC")?
        .query_map(params![actor, before], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    for id in ids {
        if !is_undone(conn, id)? {
            return Ok(Some(id));
        }
    }
    Ok(None)
}

pub fn undo(tx: &mut Tx, batch: i64, force: bool) -> Res<String> {
    let entry: Option<(String, String)> = tx
        .query_row("SELECT cmd, summary FROM batch WHERE id = ?1", [batch], |r| Ok((r.get(0)?, r.get(1)?)))
        .optional()?;
    let Some((cmd, summary)) = entry else { return err(format!("no batch {batch}")) };
    if batch >= tx.batch || cmd == "purge" {
        return err("this batch cannot be undone");
    }
    if is_undone(tx, batch)? && !force {
        return err(format!("batch {batch} is already undone"));
    }
    let changes: Vec<(String, Option<String>, Option<String>)> = tx
        .prepare("SELECT entity, before, after FROM change WHERE batch_id = ?1 ORDER BY seq DESC")?
        .query_map([batch], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
        .collect::<Result<_, _>>()?;
    let parse = |s: Option<String>| -> Res<Option<Row>> {
        match s {
            None => Ok(None),
            Some(s) => match serde_json::from_str(&s)? {
                Value::Object(m) => Ok(Some(m)),
                _ => err("bad row image"),
            },
        }
    };
    for (table, before, after) in changes {
        let before = parse(before)?;
        let after = parse(after)?;
        let image = before.as_ref().or(after.as_ref()).ok_or_else(|| Error("empty change".into()))?;
        let key = key_of(&table, image)?;
        if !force && tx.get(&table, &key)? != after {
            return err(format!(
                "{table} {} changed since batch {batch}; use --force to undo anyway",
                key_text(&key)
            ));
        }

        // A tag that a later batch still links to stays, or those links would point at nothing.
        if table == "tag" && before.is_none() && tag_in_use(tx, &key[0].1)? {
            continue;
        }
        tx.restore(&table, &key, before)?;
    }
    tx.mark_undo(batch)?;
    Ok(format!("undo {batch}: {summary}"))
}

fn tag_in_use(conn: &Connection, id: &Value) -> Res<bool> {
    let sql = "SELECT EXISTS (SELECT 1 FROM todo_tag WHERE tag_id = ?1)
            OR EXISTS (SELECT 1 FROM note_tag WHERE tag_id = ?1)
            OR EXISTS (SELECT 1 FROM series_tag WHERE tag_id = ?1)";
    Ok(conn.query_row(sql, [to_sql(id)], |r| r.get(0))?)
}

pub fn list(conn: &Connection, limit: i64, actor: Option<&str>) -> Res<Value> {
    let mut stmt = conn.prepare(
        "SELECT id, at, actor, cmd, summary, undoes FROM batch
         WHERE ?1 IS NULL OR actor = ?1 ORDER BY id DESC LIMIT ?2",
    )?;
    let rows = stmt
        .query_map(params![actor, limit], |r| {
            Ok(json!({
                "id": r.get::<_, i64>(0)?,
                "at": r.get::<_, i64>(1)?,
                "actor": r.get::<_, String>(2)?,
                "cmd": r.get::<_, String>(3)?,
                "summary": r.get::<_, String>(4)?,
                "undoes": r.get::<_, Option<i64>>(5)?,
            }))
        })?
        .collect::<Result<Vec<_>, _>>()?;
    Ok(Value::Array(rows))
}
