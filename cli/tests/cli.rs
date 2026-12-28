// The `dodo` binary's argv handling, on a temp database.

use std::io::Write;
use std::process::{Command, Output, Stdio};

fn dodo(name: &str, args: &[&str], stdin: Option<&str>) -> Output {
    let db = std::env::temp_dir().join(format!("dodo-cli-{}-{name}", std::process::id())).join("dodo.db");
    let mut c = Command::new(env!("CARGO_BIN_EXE_dodo"));
    c.args(args).env("DODO_DB", db).env("DODO_TODAY", "2026-11-24").env("DODO_NO_FETCH", "1");
    c.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = c.spawn().unwrap();
    child.stdin.take().unwrap().write_all(stdin.unwrap_or("").as_bytes()).unwrap();
    child.wait_with_output().unwrap()
}

#[test]
fn raw_reads_args_from_stdin() {
    let out = dodo("raw", &["raw", "todo.add", "-"], Some(r#"{"text": "From stdin", "parse": false}"#));
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    assert!(String::from_utf8_lossy(&out.stdout).contains("From stdin"));
}

#[test]
fn unknown_flags_are_errors() {
    let out = dodo("flags", &["wait", "abcdef", "--date", "fri"], None);
    assert!(!out.status.success());
    assert!(String::from_utf8_lossy(&out.stderr).contains("--date does not apply"));
    let out = dodo("flags", &["done", "abcdef", "--tag", "x"], None);
    assert!(String::from_utf8_lossy(&out.stderr).contains("--tag does not apply"));
    let out = dodo("flags", &["add", "ok", "--tag", "x", "--json", "--raw"], None);
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
}

#[test]
fn daily_upkeep_prunes_stale_snapshot_temp_files() {
    let dir = std::env::temp_dir().join(format!("dodo-cli-{}-prune", std::process::id()));
    let backups = dir.join("backups");
    std::fs::create_dir_all(&backups).unwrap();
    let old = backups.join(".dodo-2026-01-01.1.tmp");
    let fresh = backups.join(".dodo-2026-11-24.2.tmp");
    for p in [&old, &fresh] {
        std::fs::write(p, "x").unwrap();
    }
    let two_days = std::time::SystemTime::now() - std::time::Duration::from_secs(2 * 86_400);
    std::fs::File::options().write(true).open(&old).unwrap().set_modified(two_days).unwrap();
    assert!(dodo("prune", &["add", "x", "--raw"], None).status.success());
    assert!(!old.exists() && fresh.exists());
}

#[test]
fn agenda_reads_a_day() {
    let db = std::env::temp_dir().join(format!("dodo-cli-{}-agenda", std::process::id())).join("dodo.db");
    let out = Command::new(env!("CARGO_BIN_EXE_dodo"))
        .args(["agenda", "--date", "tomorrow", "--json"])
        .env("DODO_DB", db)
        .env("DODO_TODAY", "2026-11-24")
        .env("DODO_AGENDA", concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures/agenda.json"))
        .env("TZ", "America/Denver")
        .output()
        .unwrap();
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    let v: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    let rows: Vec<_> = v["events"].as_array().unwrap().iter().map(|e| (e["title"].as_str().unwrap(), e["start"].as_i64().unwrap(), e["end"].as_i64().unwrap(), e["routine"] == true)).collect();
    assert_eq!(rows, [("Dana 1:1", 600, 630, false), ("Lunch", 720, 780, true), ("Berlin call", 810, 840, false), ("Night train", 1320, 1440, false)]);
    assert_eq!((v["events"][0]["url"].as_str(), v["date"].as_str()), (Some("https://example.com/call"), Some("2026-11-25")));
    assert_eq!((v["open"].as_i64(), v["longest"].as_i64()), (Some(360), Some(180)));
}

#[test]
fn agenda_reads_several_days() {
    let dir = std::env::temp_dir().join(format!("dodo-cli-{}-agenda-days", std::process::id()));
    let run = |args: &str| {
        Command::new(env!("CARGO_BIN_EXE_dodo"))
            .args(["raw", "agenda", args])
            .env("DODO_DB", dir.join("dodo.db"))
            .env("DODO_TODAY", "2026-11-24")
            .env("DODO_AGENDA", concat!(env!("CARGO_MANIFEST_DIR"), "/tests/fixtures/agenda.json"))
            .env("TZ", "America/Denver")
            .output()
            .unwrap()
    };
    let out = run(r#"{"date":"2026-11-24","days":3}"#);
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    let v: serde_json::Value = serde_json::from_slice(&out.stdout).unwrap();
    let days: Vec<_> = v.as_array().unwrap().iter().map(|d| (d["date"].as_str().unwrap(), d["events"].as_array().unwrap().len())).collect();

    // The night train runs past midnight, so it shows on both days.
    assert_eq!(days, [("2026-11-24", 0), ("2026-11-25", 4), ("2026-11-26", 1)]);
    assert_eq!((v[2]["events"][0]["start"].as_i64(), v[2]["events"][0]["end"].as_i64()), (Some(0), Some(360)));
    assert!(!run(r#"{"days":8}"#).status.success());
}
