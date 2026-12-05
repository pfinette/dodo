// The `doit` binary's argv handling, on a temp database.

use std::io::Write;
use std::process::{Command, Output, Stdio};

fn doit(name: &str, args: &[&str], stdin: Option<&str>) -> Output {
    let db = std::env::temp_dir().join(format!("doit-cli-{}-{name}", std::process::id())).join("doit.db");
    let mut c = Command::new(env!("CARGO_BIN_EXE_doit"));
    c.args(args).env("DOIT_DB", db).env("DOIT_TODAY", "2026-11-24").env("DOIT_NO_FETCH", "1");
    c.stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped());
    let mut child = c.spawn().unwrap();
    child.stdin.take().unwrap().write_all(stdin.unwrap_or("").as_bytes()).unwrap();
    child.wait_with_output().unwrap()
}

#[test]
fn raw_reads_args_from_stdin() {
    let out = doit("raw", &["raw", "todo.add", "-"], Some(r#"{"text": "From stdin", "parse": false}"#));
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
    assert!(String::from_utf8_lossy(&out.stdout).contains("From stdin"));
}

#[test]
fn unknown_flags_are_errors() {
    let out = doit("flags", &["wait", "abcdef", "--date", "fri"], None);
    assert!(!out.status.success());
    assert!(String::from_utf8_lossy(&out.stderr).contains("--date does not apply"));
    let out = doit("flags", &["done", "abcdef", "--tag", "x"], None);
    assert!(String::from_utf8_lossy(&out.stderr).contains("--tag does not apply"));
    let out = doit("flags", &["add", "ok", "--tag", "x", "--json", "--raw"], None);
    assert!(out.status.success(), "{}", String::from_utf8_lossy(&out.stderr));
}

#[test]
fn daily_upkeep_prunes_stale_snapshot_temp_files() {
    let dir = std::env::temp_dir().join(format!("doit-cli-{}-prune", std::process::id()));
    let backups = dir.join("backups");
    std::fs::create_dir_all(&backups).unwrap();
    let old = backups.join(".doit-2026-01-01.1.tmp");
    let fresh = backups.join(".doit-2026-11-24.2.tmp");
    for p in [&old, &fresh] {
        std::fs::write(p, "x").unwrap();
    }
    let two_days = std::time::SystemTime::now() - std::time::Duration::from_secs(2 * 86_400);
    std::fs::File::options().write(true).open(&old).unwrap().set_modified(two_days).unwrap();
    assert!(doit("prune", &["add", "x", "--raw"], None).status.success());
    assert!(!old.exists() && fresh.exists());
}
