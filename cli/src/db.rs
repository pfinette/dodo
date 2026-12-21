// Opening the database, the schema, "today", ids and the daily snapshot.

use crate::dates::Date;
use rusqlite::{Connection, OptionalExtension};
use std::fmt;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

const SCHEMA_VERSION: i64 = 5;
const SNAPSHOTS_KEPT: usize = 14;
const TRASH_DAYS: i64 = 30;
const LOGBOOK_DAYS: i64 = 90;
const LOG_DAYS: i64 = 90;

#[derive(Debug)]
pub struct Error(pub String);

pub type Res<T> = Result<T, Error>;

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for Error {}

impl From<rusqlite::Error> for Error {
    fn from(e: rusqlite::Error) -> Self {
        Error(format!("database: {e}"))
    }
}

impl From<serde_json::Error> for Error {
    fn from(e: serde_json::Error) -> Self {
        Error(format!("json: {e}"))
    }
}

impl From<std::io::Error> for Error {
    fn from(e: std::io::Error) -> Self {
        Error(e.to_string())
    }
}

pub fn err<T>(msg: impl Into<String>) -> Res<T> {
    Err(Error(msg.into()))
}

/// `$DODO_DB`, else `~/.config/dodo/dodo.db`.
pub fn default_path() -> PathBuf {
    if let Ok(p) = std::env::var("DODO_DB") {
        return PathBuf::from(p);
    }
    let home = std::env::var("HOME").unwrap_or_else(|_| ".".into());
    PathBuf::from(home).join(".config/dodo/dodo.db")
}

pub fn open(path: &std::path::Path) -> Res<Connection> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let conn = Connection::open(path)?;
    conn.busy_timeout(std::time::Duration::from_secs(5))?;
    // SQLite's LIKE folds case for ASCII only.
    conn.create_scalar_function(
        "contains_ci",
        2,
        rusqlite::functions::FunctionFlags::SQLITE_UTF8 | rusqlite::functions::FunctionFlags::SQLITE_DETERMINISTIC,
        |ctx| {
            let (h, n) = (ctx.get::<Option<String>>(0)?, ctx.get::<String>(1)?);
            Ok(h.is_some_and(|h| h.to_lowercase().contains(&n.to_lowercase())))
        },
    )?;
    conn.pragma_update(None, "journal_mode", "WAL")?;
    migrate(&conn)?;
    Ok(conn)
}

fn migrate(conn: &Connection) -> Res<()> {
    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT);
         CREATE TABLE IF NOT EXISTS todo (
           id           TEXT PRIMARY KEY,
           title        TEXT NOT NULL,
           notes        TEXT NOT NULL DEFAULT '',
           date         TEXT,
           state        TEXT NOT NULL,
           series_id    TEXT,
           source       TEXT NOT NULL,
           created_at   INTEGER NOT NULL,
           modified_at  INTEGER NOT NULL,
           completed_at INTEGER,
           deleted_at   INTEGER,
           waiting_at   INTEGER
         );
         CREATE INDEX IF NOT EXISTS todo_state_date ON todo(state, date);
         CREATE INDEX IF NOT EXISTS todo_state_completed ON todo(state, completed_at);
         CREATE TABLE IF NOT EXISTS tag (
           id     TEXT PRIMARY KEY,
           name   TEXT NOT NULL UNIQUE,
           letter TEXT UNIQUE,
           pinned INTEGER NOT NULL DEFAULT 0,
           sort   INTEGER NOT NULL DEFAULT 0
         );
         CREATE TABLE IF NOT EXISTS todo_tag (todo_id TEXT NOT NULL, tag_id TEXT NOT NULL, PRIMARY KEY (todo_id, tag_id));
         CREATE TABLE IF NOT EXISTS note (
           id          TEXT PRIMARY KEY,
           title       TEXT NOT NULL DEFAULT '',
           body        TEXT NOT NULL DEFAULT '',
           pinned      INTEGER NOT NULL DEFAULT 0,
           archived    INTEGER NOT NULL DEFAULT 0,
           created_at  INTEGER NOT NULL,
           modified_at INTEGER NOT NULL,
           deleted_at  INTEGER
         );
         CREATE TABLE IF NOT EXISTS note_tag (note_id TEXT NOT NULL, tag_id TEXT NOT NULL, PRIMARY KEY (note_id, tag_id));
         CREATE TABLE IF NOT EXISTS series (
           id     TEXT PRIMARY KEY,
           rule   TEXT NOT NULL,
           mode   TEXT NOT NULL,
           title  TEXT NOT NULL,
           notes  TEXT NOT NULL DEFAULT '',
           active INTEGER NOT NULL DEFAULT 1,
           last_due TEXT
         );
         CREATE TABLE IF NOT EXISTS series_tag (series_id TEXT NOT NULL, tag_id TEXT NOT NULL, PRIMARY KEY (series_id, tag_id));
         -- `plan` is unused. Undo restores its rows from change-log images made before 2026-12-21.
         CREATE TABLE IF NOT EXISTS plan (date TEXT PRIMARY KEY, session TEXT NOT NULL, created_at INTEGER NOT NULL);
         CREATE TABLE IF NOT EXISTS plan_item (date TEXT NOT NULL, todo_id TEXT NOT NULL, rank INTEGER NOT NULL, PRIMARY KEY (date, todo_id));
         CREATE TABLE IF NOT EXISTS project (
           id      TEXT PRIMARY KEY,
           name    TEXT NOT NULL,
           outcome TEXT NOT NULL DEFAULT '',
           sort    INTEGER NOT NULL
         );
         CREATE TABLE IF NOT EXISTS batch (
           id      INTEGER PRIMARY KEY,
           at      INTEGER NOT NULL,
           actor   TEXT NOT NULL,
           cmd     TEXT NOT NULL,
           summary TEXT NOT NULL DEFAULT '',
           undoes  INTEGER
         );
         CREATE TABLE IF NOT EXISTS change (
           batch_id  INTEGER NOT NULL,
           seq       INTEGER NOT NULL,
           entity    TEXT NOT NULL,
           entity_id TEXT NOT NULL,
           before    TEXT,
           after     TEXT,
           PRIMARY KEY (batch_id, seq)
         );
         CREATE TABLE IF NOT EXISTS capture_seen (name TEXT PRIMARY KEY, imported_at INTEGER NOT NULL);
         CREATE INDEX IF NOT EXISTS plan_item_todo ON plan_item(todo_id);
         CREATE INDEX IF NOT EXISTS todo_series ON todo(series_id);
         CREATE INDEX IF NOT EXISTS todo_tag_tag ON todo_tag(tag_id);
         CREATE INDEX IF NOT EXISTS note_tag_tag ON note_tag(tag_id);
         CREATE INDEX IF NOT EXISTS series_tag_tag ON series_tag(tag_id);
         CREATE INDEX IF NOT EXISTS batch_undoes ON batch(undoes);",
    )?;
    conn.execute(
        "INSERT OR IGNORE INTO meta (key, value) VALUES ('schema_version', ?1)",
        [SCHEMA_VERSION.to_string()],
    )?;
    let version: i64 = meta_get(conn, "schema_version")?.and_then(|v| v.parse().ok()).unwrap_or(0);
    if version < 2 {
        anchor_series(conn)?;
    }
    if version < 3 {
        add_waiting_at(conn)?;
    }
    if version < 4 {
        add_last_due(conn)?;
    }
    if version < 5 {
        list_projects(conn)?;
    }
    Ok(())
}

/// Version 5 turns the project table's cards into one ordered list. Undo can't restore an image of
/// the old cards, so their batches leave the change log.
fn list_projects(conn: &Connection) -> Res<()> {
    let tx = rusqlite::Transaction::new_unchecked(conn, rusqlite::TransactionBehavior::Immediate)?;
    let old: bool = tx.query_row("SELECT EXISTS (SELECT 1 FROM pragma_table_info('project') WHERE name = 'zone')", [], |r| r.get(0))?;
    if old {
        tx.execute_batch(
            "ALTER TABLE project RENAME TO project_card;
             CREATE TABLE project (id TEXT PRIMARY KEY, name TEXT NOT NULL, outcome TEXT NOT NULL DEFAULT '',
                                   sort INTEGER NOT NULL);
             INSERT INTO project (id, name, outcome, sort) SELECT id, name, outcome, row_number() OVER (ORDER BY moved_at) FROM project_card;
             DROP TABLE project_card;
             DELETE FROM batch WHERE id IN (SELECT batch_id FROM change WHERE entity = 'project');
             DELETE FROM change WHERE entity = 'project';",
        )?;
    }
    tx.execute("UPDATE meta SET value = '5' WHERE key = 'schema_version'", [])?;
    tx.commit()?;
    Ok(())
}

/// Version 4 adds `series.last_due`, the date the latest instance was scheduled for. Existing rows
/// stay NULL. The column check keeps a second process from adding it twice.
fn add_last_due(conn: &Connection) -> Res<()> {
    let tx = rusqlite::Transaction::new_unchecked(conn, rusqlite::TransactionBehavior::Immediate)?;
    let has: bool = tx.query_row("SELECT EXISTS (SELECT 1 FROM pragma_table_info('series') WHERE name = 'last_due')", [], |r| r.get(0))?;
    if !has {
        tx.execute("ALTER TABLE series ADD COLUMN last_due TEXT", [])?;
    }
    tx.execute("UPDATE meta SET value = '4' WHERE key = 'schema_version'", [])?;
    tx.commit()?;
    Ok(())
}

/// Version 3 adds `todo.waiting_at`. The column check keeps a second process that opened the
/// database at the same time from adding it twice.
fn add_waiting_at(conn: &Connection) -> Res<()> {
    let tx = rusqlite::Transaction::new_unchecked(conn, rusqlite::TransactionBehavior::Immediate)?;
    let has: bool = tx.query_row("SELECT EXISTS (SELECT 1 FROM pragma_table_info('todo') WHERE name = 'waiting_at')", [], |r| r.get(0))?;
    if !has {
        tx.execute("ALTER TABLE todo ADD COLUMN waiting_at INTEGER", [])?;
    }
    tx.execute("UPDATE meta SET value = '3' WHERE key = 'schema_version'", [])?;
    tx.commit()?;
    Ok(())
}

/// Version 2 anchors fixed series with an interval above 1 on a `DTSTART`, taken from the open
/// instance, else the latest one.
fn anchor_series(conn: &Connection) -> Res<()> {
    let tx = conn.unchecked_transaction()?;
    let rows: Vec<(String, String, Option<String>)> = tx
        .prepare(
            "SELECT s.id, s.rule, (SELECT date FROM todo t WHERE t.series_id = s.id AND date IS NOT NULL
                                   ORDER BY t.state = 'open' DESC, t.date DESC LIMIT 1)
             FROM series s WHERE s.mode = 'fixed' AND s.rule NOT LIKE '%DTSTART=%'",
        )?
        .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
        .collect::<Result<_, _>>()?;
    for (id, rule, date) in rows {
        let Some(date) = date.as_deref().and_then(Date::parse_iso) else { continue };
        let pinned = crate::repeat::pin_day(&rule, date, crate::repeat::Mode::Fixed);
        if pinned != rule {
            tx.execute("UPDATE series SET rule = ?1 WHERE id = ?2", [&pinned, &id])?;
        }
    }
    tx.execute("UPDATE meta SET value = '2' WHERE key = 'schema_version'", [])?;
    tx.commit()?;
    Ok(())
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// The local date, or `$DODO_TODAY` for tests and screenshots.
pub fn today(conn: &Connection) -> Res<Date> {
    if let Some(d) = std::env::var("DODO_TODAY").ok().and_then(|s| Date::parse_iso(&s)) {
        return Ok(d);
    }
    let s: String = conn.query_row("SELECT date('now', 'localtime')", [], |r| r.get(0))?;
    Date::parse_iso(&s).ok_or_else(|| Error(format!("bad local date {s}")))
}

/// Local date of a Unix-millisecond timestamp.
pub fn local_date(conn: &Connection, ms: i64) -> Res<Date> {
    let s: String = conn.query_row(
        "SELECT date(?1 / 1000, 'unixepoch', 'localtime')",
        [ms],
        |r| r.get(0),
    )?;
    Date::parse_iso(&s).ok_or_else(|| Error(format!("bad local date {s}")))
}

pub fn meta_get(conn: &Connection, key: &str) -> Res<Option<String>> {
    Ok(conn
        .query_row("SELECT value FROM meta WHERE key = ?1", [key], |r| r.get(0))
        .optional()?)
}

/// A fresh 6-character Crockford base32 id that `table` doesn't hold yet.
pub fn new_id(conn: &Connection, table: &str) -> Res<String> {
    const ALPHABET: &[u8] = b"0123456789abcdefghjkmnpqrstvwxyz";
    loop {
        let mut bytes = [0u8; 4];
        std::io::Read::read_exact(&mut std::fs::File::open("/dev/urandom")?, &mut bytes)?;
        let mut n = u32::from_le_bytes(bytes);
        let id: String = (0..6)
            .map(|_| {
                let c = ALPHABET[(n & 31) as usize] as char;
                n >>= 5;
                c
            })
            .collect();
        let taken: bool = conn.query_row(
            &format!("SELECT EXISTS (SELECT 1 FROM {table} WHERE id = ?1)"),
            [&id],
            |r| r.get(0),
        )?;
        if !taken {
            return Ok(id);
        }
    }
}

/// The first write each day saves a consistent copy beside the database and purges old trash
/// and Logbook entries.
/// Runs outside any transaction, since `VACUUM INTO` can't run inside one. A failure is reported
/// and retried on the next write, and never blocks the write that triggered it.
pub fn daily_upkeep(conn: &mut Connection, today: Date) {
    let day = today.to_string();
    if meta_get(conn, "last_snapshot").ok().flatten().as_deref() == Some(day.as_str()) {
        return;
    }
    let done = snapshot(conn, &day).and_then(|_| purge(conn, today)).and_then(|_| {
        conn.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('last_snapshot', ?1)", [&day])?;
        Ok(())
    });
    if let Err(e) = done {
        eprintln!("dodo: daily upkeep failed: {e}");
    }
}

fn snapshot(conn: &Connection, day: &str) -> Res<()> {
    let Some(path) = conn.path().map(PathBuf::from) else { return Ok(()) };
    let dir = path.with_file_name("backups");
    std::fs::create_dir_all(&dir)?;
    let target = dir.join(format!("dodo-{day}.db"));
    if !target.exists() {
        // A temp name and a rename keep a second process from reading a half-written copy.
        let tmp = dir.join(format!(".dodo-{day}.{}.tmp", std::process::id()));
        let done = conn
            .execute("VACUUM INTO ?1", [tmp.to_string_lossy()])
            .map_err(Error::from)
            .and_then(|_| std::fs::rename(&tmp, &target).map_err(Error::from));
        if done.is_err() {
            let _ = std::fs::remove_file(&tmp);
        }
        done?;
    }
    // A killed VACUUM leaves its temp file behind.
    let stale = SystemTime::now() - std::time::Duration::from_secs(86_400);
    let entries: Vec<PathBuf> = std::fs::read_dir(&dir)?.filter_map(|e| e.ok().map(|e| e.path())).collect();
    for p in &entries {
        let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
        if name.starts_with(".dodo-") && name.ends_with(".tmp") && p.metadata().and_then(|m| m.modified()).is_ok_and(|t| t < stale) {
            let _ = std::fs::remove_file(p);
        }
    }
    let mut snaps: Vec<PathBuf> = entries
        .into_iter()
        .filter(|p| {
            let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
            name.starts_with("dodo-") && name.ends_with(".db")
        })
        .collect();
    snaps.sort();
    while snaps.len() > SNAPSHOTS_KEPT {
        std::fs::remove_file(snaps.remove(0))?;
    }
    Ok(())
}

/// Removes todos and notes deleted more than 30 days ago, todos done more than 90 days ago, series
/// left with no todos, and change-log batches older than 90 days. Ids are chosen inside the write lock.
fn purge(conn: &mut Connection, today: Date) -> Res<()> {
    let now = now_ms();
    let mut tx = crate::log::Tx::begin(conn, "dodo", "purge", today)?;
    let ids = |tx: &crate::log::Tx, sql: &str, days: i64| -> Res<Vec<String>> {
        let cutoff = now - days * 86_400_000;
        Ok(tx.prepare(sql)?.query_map([cutoff], |r| r.get(0))?.collect::<Result<_, _>>()?)
    };
    let trashed = ids(&tx, "SELECT id FROM todo WHERE state = 'deleted' AND deleted_at < ?1", TRASH_DAYS)?;
    let logged = ids(&tx, "SELECT id FROM todo WHERE state = 'done' AND completed_at < ?1", LOGBOOK_DAYS)?;
    let notes = ids(&tx, "SELECT id FROM note WHERE deleted_at < ?1", TRASH_DAYS)?;
    for id in trashed.iter().chain(&logged) {
        crate::store::delete_todo_rows(&mut tx, id)?;
    }
    for id in &notes {
        crate::store::delete_note_rows(&mut tx, id)?;
    }

    // A series whose every todo is gone has nothing left to repeat from.
    let series: Vec<String> = tx
        .prepare("SELECT id FROM series s WHERE NOT EXISTS (SELECT 1 FROM todo t WHERE t.series_id = s.id)")?
        .query_map([], |r| r.get(0))?
        .collect::<Result<_, _>>()?;
    for id in &series {
        crate::store::clear_tags(&mut tx, "series_tag", "series_id", id)?;
        tx.delete("series", &crate::store::key(id))?;
    }

    // Old row images would keep purged text alive. These deletes aren't logged themselves.
    let log_cutoff = now - LOG_DAYS * 86_400_000;
    tx.execute("DELETE FROM change WHERE batch_id IN (SELECT id FROM batch WHERE at < ?1)", [log_cutoff])?;
    tx.execute("DELETE FROM batch WHERE at < ?1", [log_cutoff])?;
    let summary = format!(
        "purge {} trashed todos, {} done todos, {} notes, {} series",
        trashed.len(),
        logged.len(),
        notes.len(),
        series.len()
    );
    tx.finish(&summary, false)?;
    Ok(())
}
