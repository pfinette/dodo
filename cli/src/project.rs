// The project table: cards in Now, Today and This week (SPEC 3.18).

use crate::dates::{days_between, Date};
use crate::db::{self, err, Error, Res};
use crate::log::Tx;
use crate::store::{key, row};
use rusqlite::Connection;
use serde::Serialize;
use serde_json::{json, Map, Value};

/// The app holds the ink for each name (`ProjectInk` in Projects.swift).
const COLORS: [&str; 10] = ["vermilion", "cobalt", "verdigris", "brass", "plum", "orange", "bottle", "navy", "roast", "heather"];

#[derive(Serialize, Clone, Debug)]
pub struct Project {
    pub id: String,
    pub name: String,
    pub outcome: String,
    pub color: String,
    /// `now`, `today`, `week`, `off` or `box`, after the overnight and Monday clearing.
    pub zone: String,
    pub moved_at: i64,
    /// Days since the card was last in play, made, kept or put back.
    pub idle_days: i64,
    /// Days spent in Now or Today.
    pub played: Vec<String>,
    /// Mondays of the weeks spent in Now, Today or This week.
    pub weeks: Vec<String>,
    pub ended: Option<String>,
    pub finished: Option<bool>,
    pub epitaph: String,
}

fn monday(today: Date) -> Date {
    today.add_days(-(today.weekday() as i64))
}

/// Where a card lies today. Now and Today clear overnight into This week, and all three clear on
/// Monday. This is worked out on every read, so no write ever has to clear the table.
fn settled(zone: String, moved: &str, today: Date) -> String {
    match zone.as_str() {
        "now" | "today" | "week" if moved < monday(today).to_string().as_str() => "off".into(),
        "now" | "today" if moved < today.to_string().as_str() => "week".into(),
        _ => zone,
    }
}

/// Every card. Those off the table come freshest first, the others in the order they arrived.
pub fn list(conn: &Connection, today: Date) -> Res<Vec<Project>> {
    let mut stmt = conn.prepare(
        "SELECT id, name, outcome, color, zone, moved, moved_at, fresh, played, weeks, ended, finished, epitaph FROM project",
    )?;
    let mut rows = stmt
        .query_map([], |r| {
            let (moved, fresh): (String, String) = (r.get(5)?, r.get(7)?);
            let days = |s: String| serde_json::from_str(&s).unwrap_or_default();
            Ok(Project {
                id: r.get(0)?,
                name: r.get(1)?,
                outcome: r.get(2)?,
                color: r.get(3)?,
                zone: settled(r.get(4)?, &moved, today),
                moved_at: r.get(6)?,
                idle_days: Date::parse_iso(&fresh).map_or(0, |d| days_between(d, today).max(0)),
                played: days(r.get(8)?),
                weeks: days(r.get(9)?),
                ended: r.get(10)?,
                finished: r.get(11)?,
                epitaph: r.get(12)?,
            })
        })?
        .collect::<Result<Vec<_>, _>>()?;
    rows.sort_by_key(|p| (if p.zone == "off" { p.idle_days } else { p.moved_at }, p.name.clone()));
    Ok(rows)
}

fn get(conn: &Connection, today: Date, id: &str) -> Res<Project> {
    list(conn, today)?.into_iter().find(|p| p.id == id).ok_or_else(|| Error(format!("no project {id}")))
}

pub fn write(tx: &mut Tx, cmd: &str, args: &Value) -> Res<(String, Value)> {
    let today = tx.today;
    let day = json!(today.to_string());
    let text = |k: &str| args[k].as_str().map(str::trim);
    let id = || text("id").ok_or_else(|| Error("missing 'id'".into()));

    if cmd == "project.add" {
        let name = text("name").filter(|n| !n.is_empty()).ok_or_else(|| Error("a project needs a name".into()))?;
        let used: Vec<String> = list(tx, today)?.into_iter().filter(|p| p.zone != "box").map(|p| p.color).collect();
        let color = text("color").unwrap_or_else(|| COLORS.into_iter().find(|c| !used.iter().any(|u| u == c)).unwrap_or(COLORS[0]));
        check_color(color)?;
        let id = db::new_id(tx, "project")?;
        let now = tx.now;
        tx.insert(
            "project",
            row(vec![
                ("id", json!(id)),
                ("name", json!(name)),
                ("outcome", json!(text("outcome").unwrap_or(""))),
                ("color", json!(color)),
                ("zone", json!("off")),
                ("moved", day.clone()),
                ("moved_at", json!(now)),
                ("fresh", day),
            ]),
        )?;
        return Ok((format!("project add {name}"), json!(get(tx, today, &id)?)));
    }

    let p = get(tx, today, id()?)?;
    let verb = match cmd {
        "project.edit" => {
            let mut set = Map::new();
            for k in ["name", "outcome", "color"] {
                if let Some(v) = text(k) {
                    set.insert(k.into(), json!(v));
                }
            }
            if set.get("name") == Some(&json!("")) {
                return err("a project needs a name");
            }
            if let Some(c) = text("color") {
                check_color(c)?;
            }
            if !set.is_empty() {
                tx.update("project", &key(&p.id), set)?;
            }
            "edit"
        }
        "project.move" => {
            shift(tx, &p, text("zone"), text("onto"))?;
            "move"
        }
        "project.keep" => {
            tx.update("project", &key(&p.id), row(vec![("fresh", day)]))?;
            "keep"
        }
        "project.end" => {
            let finished = args["finished"].as_bool().ok_or_else(|| Error("missing 'finished'".into()))?;
            let epitaph = text("epitaph").unwrap_or("");
            let set = row(vec![("zone", json!("box")), ("ended", day), ("finished", json!(finished as i64)), ("epitaph", json!(epitaph))]);
            tx.update("project", &key(&p.id), set)?;
            if finished { "finish" } else { "kill" }
        }
        "project.delete" => {
            tx.delete("project", &key(&p.id))?;
            return Ok((format!("project delete {}", p.name), json!({})));
        }
        _ => return err(format!("unknown command '{cmd}'")),
    };
    Ok((format!("project {verb} {}", p.name), json!(get(tx, today, &p.id)?)))
}

fn check_color(c: &str) -> Res<()> {
    if COLORS.contains(&c) { Ok(()) } else { err(format!("no color '{c}' ({})", COLORS.join(", "))) }
}

/// Moves a card to `zone`, or swaps it with the card it lands `onto`. A taken Now always swaps.
fn shift(tx: &mut Tx, p: &Project, zone: Option<&str>, onto: Option<&str>) -> Res<()> {
    let cards = list(tx, tx.today)?;
    let mut other = match onto {
        Some(o) => Some(cards.iter().find(|c| c.id == o).ok_or_else(|| Error(format!("no project {o}")))?),
        None => None,
    };
    let zone = match other {
        Some(o) => o.zone.as_str(),
        None => zone.ok_or_else(|| Error("missing 'zone'".into()))?,
    };
    let (label, limit) = match zone {
        "now" => ("Now", "one card"),
        "today" => ("Today", "three"),
        "week" => ("This week", "five"),
        "off" => ("", ""),
        _ => return err(format!("no zone '{zone}' (now, today, week or off)")),
    };
    if p.zone == zone {
        return Ok(());
    }
    if zone == "now" {
        other = cards.iter().find(|c| c.zone == "now");
    }
    if let Some(o) = other {
        // A card out of the box can't send another one in.
        place(tx, o, if p.zone == "box" { "off" } else { &p.zone })?;
    } else {
        let max = match zone { "today" => 3, "week" => 5, _ => usize::MAX };
        if cards.iter().filter(|c| c.zone == zone).count() >= max {
            return err(format!("{label} holds {limit}. Move one off first, or drop onto a card to swap."));
        }
    }
    place(tx, p, zone)
}

fn place(tx: &mut Tx, p: &Project, zone: &str) -> Res<()> {
    let day = tx.today.to_string();
    let add = |list: &[String], s: String| {
        let mut l = list.to_vec();
        if !l.contains(&s) {
            l.push(s);
        }
        json!(json!(l).to_string())
    };
    let mut set = row(vec![("zone", json!(zone)), ("moved", json!(day)), ("moved_at", json!(tx.now))]);
    if zone != "off" {
        set.insert("weeks".into(), add(&p.weeks, monday(tx.today).to_string()));
    }
    if zone == "now" || zone == "today" {
        set.insert("played".into(), add(&p.played, day.clone()));
        set.insert("fresh".into(), json!(day));
    }
    if p.zone == "box" {
        set.extend(row(vec![("fresh", json!(day)), ("ended", Value::Null), ("finished", Value::Null), ("epitaph", json!(""))]));
    }
    tx.update("project", &key(&p.id), set)
}
