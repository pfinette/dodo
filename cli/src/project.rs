// The GYSHIDO list (SPEC 3.18). A project is one line to get done, with what done looks like. It holds no todos.

use crate::db::{self, err, Error, Res};
use crate::log::Tx;
use crate::store::{key, row};
use rusqlite::Connection;
use serde::Serialize;
use serde_json::{json, Map, Value};

#[derive(Serialize, Clone, Debug)]
pub struct Project {
    pub id: String,
    pub name: String,
    pub outcome: String,
}

/// Every project, the one that comes first on top.
pub fn list(conn: &Connection) -> Res<Vec<Project>> {
    Ok(conn
        .prepare("SELECT id, name, outcome FROM project ORDER BY sort, id")?
        .query_map([], |r| Ok(Project { id: r.get(0)?, name: r.get(1)?, outcome: r.get(2)? }))?
        .collect::<Result<_, _>>()?)
}

fn get(conn: &Connection, id: &str) -> Res<Project> {
    list(conn)?.into_iter().find(|p| p.id == id).ok_or_else(|| Error(format!("no project {id}")))
}

pub fn write(tx: &mut Tx, cmd: &str, args: &Value) -> Res<(String, Value)> {
    let mut set = Map::new();
    for k in ["name", "outcome"] {
        if let Some(v) = args[k].as_str() {
            set.insert(k.into(), json!(v.trim()));
        }
    }
    if set.get("name") == Some(&json!("")) || cmd == "project.add" && !set.contains_key("name") {
        return err("a project needs a name");
    }
    if cmd == "project.add" {
        let id = db::new_id(tx, "project")?;
        let sort: i64 = tx.query_row("SELECT coalesce(max(sort), 0) + 1 FROM project", [], |r| r.get(0))?;
        set.extend(row(vec![("id", json!(id)), ("sort", json!(sort))]));
        tx.insert("project", set)?;
        let p = get(tx, &id)?;
        return Ok((format!("project add {}", p.name), json!(p)));
    }
    let p = get(tx, args["id"].as_str().ok_or_else(|| Error("missing 'id'".into()))?)?;
    match cmd {
        "project.edit" => {
            if !set.is_empty() {
                tx.update("project", &key(&p.id), set)?;
            }
            Ok((format!("project edit {}", p.name), json!(get(tx, &p.id)?)))
        }
        "project.move" => {
            let mut order: Vec<String> = list(tx)?.into_iter().map(|q| q.id).filter(|id| *id != p.id).collect();
            let to = args["to"].as_u64().map(|n| n as usize).filter(|n| *n <= order.len()).ok_or_else(|| Error("'to' must be a place in the list, from 0".into()))?;
            order.insert(to, p.id.clone());
            for (i, id) in order.iter().enumerate() {
                tx.update("project", &key(id), row(vec![("sort", json!(i + 1))]))?;
            }
            Ok((format!("project move {} to {}", p.name, to + 1), json!(list(tx)?)))
        }
        "project.delete" => {
            tx.delete("project", &key(&p.id))?;
            Ok((format!("project delete {}", p.name), json!({})))
        }
        _ => err(format!("unknown command '{cmd}'")),
    }
}
