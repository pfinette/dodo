// dodo: the CLI. Each subcommand builds a protocol request (docs/protocol.md) and calls `cmd::dispatch`,
// the same function `dodo serve` calls for the app.

use serde_json::{json, Map, Value};
use std::cell::RefCell;
use std::collections::HashSet;
use std::process::exit;
use dodo::cmd::{dispatch, Ctx};
use dodo::db;

const HELP: &str = "dodo — Pascal's todos

  dodo [VIEW]                       list a view: today (default), inbox, scheduled, anytime,
                                   waiting, untagged, logbook, trash, tag:NAME
      --tag T --by ACTOR --q TEXT --limit N
  dodo add TEXT [--notes N] [--date D] [--tag T]... [--repeat R] [--raw]
  dodo show ID
  dodo edit ID [--title T] [--notes N] [--date D|none] [--all]
  dodo done|reopen|rm ID...
  dodo date ID... WHEN             WHEN: tomorrow, fri, next week, in 3w, dec 3, none
  dodo wait ID... [WHEN]            waiting, check back WHEN (default in a week)
  dodo wait --off ID...             open again
  dodo tag ID... +NAME -NAME ~NAME [--all]    add, remove, toggle
  dodo repeat ID RULE|none          RULE: \"every 2 weeks\", \"every mon after done\"
  dodo to-note ID...
  dodo search TEXT
  dodo counts
  dodo plan [--date D]              show a day's plan
  dodo plan set ID... [--date D]    plan a day, default tomorrow
  dodo plan candidates [--date D]
  dodo agenda [--date D]            a day's meetings and open time, from Google Calendar
  dodo agenda --login               sign in to Google
  dodo tags                         list tags
  dodo tags add|edit|rm NAME [--letter L|none] [--pin|--unpin] [--rename N] [--sort N]
  dodo tags merge NAME INTO         move NAME's todos and notes to INTO, then delete NAME
  dodo note [list] [--archived] [--q TEXT]
  dodo note add BODY [--title T] [--tag T]...
  dodo note edit ID [--title T] [--body B] [--pin|--unpin] [--archive|--unarchive]
  dodo note rm ID...
  dodo note todo ID
  dodo log [--limit N] [--by ACTOR]
  dodo undo [BATCH] [--force]
  dodo export [--md]
  dodo import things FILE
  dodo parse TEXT
  dodo raw CMD [JSON]               send any protocol command
  dodo serve                        JSON lines on stdin/stdout, for the app

Global: --json  --dry-run  --actor A   ($DODO_DB, $DODO_ACTOR, $DODO_TODAY)";

const BOOL_FLAGS: &[&str] = &[
    "--json", "--dry-run", "--all", "--raw", "--archived", "--pin", "--unpin", "--force", "--md",
    "--archive", "--unarchive", "--help", "--off", "--version", "--login",
];

struct Cli {
    pos: Vec<String>,
    flags: Map<String, Value>,
    tags: Vec<String>,
    // Flags an accessor asked for; the rest are typos or flags the command ignores.
    used: RefCell<HashSet<String>>,
}

impl Cli {
    fn parse(argv: Vec<String>) -> Result<Cli, String> {
        let mut cli = Cli { pos: vec![], flags: Map::new(), tags: vec![], used: RefCell::new(HashSet::new()) };
        let mut it = argv.into_iter();
        while let Some(a) = it.next() {
            if a == "--" {
                cli.pos.extend(it.by_ref());
            } else if BOOL_FLAGS.contains(&a.as_str()) {
                cli.flags.insert(a, json!(true));
            } else if a.starts_with("--") {
                let v = it.next().ok_or(format!("{a} needs a value"))?;
                if a == "--tag" {
                    cli.tags.push(v);
                } else {
                    cli.flags.insert(a, json!(v));
                }
            } else {
                cli.pos.push(a);
            }
        }
        Ok(cli)
    }

    fn has(&self, f: &str) -> bool {
        self.used.borrow_mut().insert(f.into());
        self.flags.contains_key(f)
    }

    fn get(&self, f: &str) -> Option<&str> {
        self.used.borrow_mut().insert(f.into());
        self.flags.get(f).and_then(Value::as_str)
    }

    fn tags(&self) -> &[String] {
        self.used.borrow_mut().insert("--tag".into());
        &self.tags
    }

    /// Errors on the first flag no accessor read.
    fn check_used(&self) -> Result<(), String> {
        let used = self.used.borrow();
        let bad = self.flags.keys().map(String::as_str).chain((!self.tags.is_empty()).then_some("--tag"));
        for f in bad {
            if !used.contains(f) {
                return Err(format!("{f} does not apply to this command"));
            }
        }
        Ok(())
    }

    fn arg(&self, i: usize, what: &str) -> Result<&str, String> {
        self.pos.get(i).map(String::as_str).ok_or(format!("missing {what}"))
    }

    fn rest(&self, from: usize) -> String {
        self.pos.get(from..).unwrap_or(&[]).join(" ")
    }

    /// Copies `--flag value` pairs into request args under new names.
    fn copy(&self, args: &mut Value, pairs: &[(&str, &str)]) {
        for (flag, key) in pairs {
            self.used.borrow_mut().insert((*flag).into());
            if let Some(v) = self.flags.get(*flag) {
                args[*key] = v.clone();
            }
        }
    }
}

fn main() {
    let argv: Vec<String> = std::env::args().skip(1).collect();
    match run(argv) {
        Ok(()) => {}
        Err(e) => {
            eprintln!("dodo: {e}");
            exit(1);
        }
    }
}

fn run(argv: Vec<String>) -> Result<(), String> {
    let cli = Cli::parse(argv)?;
    if cli.has("--help") || cli.pos.first().map(String::as_str) == Some("help") {
        println!("{HELP}");
        return Ok(());
    }
    if cli.has("--version") {
        println!("dodo {}", env!("CARGO_PKG_VERSION").replace('+', "."));
        return Ok(());
    }
    let actor = cli
        .get("--actor")
        .map(String::from)
        .or_else(|| std::env::var("DODO_ACTOR").ok())
        .unwrap_or_else(|| {
            if std::env::var("CLAUDECODE").as_deref() == Ok("1") { "claude".into() } else { "cli".into() }
        });
    let path = db::default_path();
    if cli.pos.first().map(String::as_str) == Some("serve") {
        let actor = cli.get("--actor").unwrap_or("pascal");
        return dodo::serve::run(&path, actor).map_err(|e| e.0);
    }
    if cli.pos.first().map(String::as_str) == Some("agenda") && cli.has("--login") {
        return dodo::agenda::login().map_err(|e| e.0);
    }
    let (cmd, mut args) = request(&cli)?;
    let json_out = cli.has("--json");
    let dry = cli.has("--dry-run");
    cli.check_used()?;
    if dry {
        let Some(m) = args.as_object_mut() else { return Err("args must be a JSON object".into()) };
        m.insert("dry_run".into(), json!(true));
    }
    let mut conn = db::open(&path).map_err(|e| e.0)?;
    let out = dispatch(&mut conn, &Ctx { actor }, &cmd, &args).map_err(|e| e.0)?;
    if json_out || cli.pos.first().map(String::as_str) == Some("raw") {
        println!("{}", serde_json::to_string_pretty(&out).unwrap_or_default());
    } else {
        print_human(&cmd, &out, dry);
    }
    Ok(())
}

/// Maps argv to a protocol command and its args.
fn request(cli: &Cli) -> Result<(String, Value), String> {
    let first = cli.pos.first().map(String::as_str).unwrap_or("today");
    let ids = |from: usize| -> Result<Value, String> {
        let ids: Vec<&String> = cli.pos.get(from..).unwrap_or(&[]).iter().collect();
        if ids.is_empty() {
            return Err("missing todo id".into());
        }
        Ok(json!(ids))
    };
    let mut args = json!({});
    let cmd = match first {
        "add" => {
            args["text"] = json!(cli.rest(1));
            args["tags"] = json!(cli.tags());
            args["parse"] = json!(!cli.has("--raw"));
            cli.copy(&mut args, &[("--notes", "notes"), ("--date", "date"), ("--repeat", "repeat")]);
            "todo.add"
        }
        "show" => {
            args["id"] = json!(cli.arg(1, "todo id")?);
            "todo.show"
        }
        "edit" => {
            args["id"] = json!(cli.arg(1, "todo id")?);
            cli.copy(&mut args, &[("--title", "title"), ("--notes", "notes"), ("--date", "date")]);
            if cli.has("--all") {
                args["scope"] = json!("all");
            }
            "todo.edit"
        }
        "done" => { args["ids"] = ids(1)?; "todo.complete" }
        "reopen" => { args["ids"] = ids(1)?; "todo.reopen" }
        "rm" => { args["ids"] = ids(1)?; "todo.delete" }
        "date" => {
            // Leading words shaped like ids are ids, so WHEN can be several words without quotes.
            let rest = cli.pos.get(1..).unwrap_or(&[]);
            let n = rest.iter().take_while(|p| is_id(p)).count();
            if n == 0 || n == rest.len() {
                return Err("usage: dodo date ID... WHEN".into());
            }
            let when = rest[n..].join(" ");
            args["ids"] = json!(rest[..n]);
            args["date"] = if when == "none" { Value::Null } else { json!(when) };
            "todo.date"
        }
        "wait" => {
            let rest = cli.pos.get(1..).unwrap_or(&[]);
            let n = rest.iter().take_while(|p| is_id(p)).count();
            if n == 0 {
                return Err("usage: dodo wait ID... [WHEN]".into());
            }
            args["ids"] = json!(rest[..n]);
            args["on"] = json!(!cli.has("--off"));
            if n < rest.len() {
                args["date"] = json!(rest[n..].join(" "));
            }
            "todo.wait"
        }
        "tag" => {
            let (mut ids, mut add, mut remove, mut toggle) = (vec![], vec![], vec![], vec![]);
            for p in &cli.pos[1..] {
                match p.chars().next() {
                    Some('+') => add.push(&p[1..]),
                    Some('-') => remove.push(&p[1..]),
                    Some('~') => toggle.push(&p[1..]),
                    _ => ids.push(p.as_str()),
                }
            }
            args = json!({ "ids": ids, "add": add, "remove": remove, "toggle": toggle });
            if cli.has("--all") {
                args["scope"] = json!("all");
            }
            "todo.tag"
        }
        "repeat" => {
            args["id"] = json!(cli.arg(1, "todo id")?);
            let rule = cli.rest(2);
            args["repeat"] = if rule == "none" || rule.is_empty() { Value::Null } else { json!(rule) };
            "todo.repeat"
        }
        "to-note" => { args["ids"] = ids(1)?; "todo.to_note" }
        "search" => { args["q"] = json!(cli.rest(1)); "search" }
        "counts" => { args["tags"] = json!(cli.tags()); "counts" }
        "agenda" => { cli.copy(&mut args, &[("--date", "date")]); "agenda" }
        "parse" => { args["text"] = json!(cli.rest(1)); "parse" }
        "log" => {
            cli.copy(&mut args, &[("--limit", "limit"), ("--by", "actor")]);
            "log"
        }
        "undo" => {
            if let Some(b) = cli.pos.get(1) {
                args["batch"] = json!(b.parse::<i64>().map_err(|_| format!("bad batch '{b}'"))?);
            }
            args["force"] = json!(cli.has("--force"));
            "undo"
        }
        "export" => { args["format"] = json!(if cli.has("--md") { "md" } else { "json" }); "export" }
        "import" => {
            if cli.arg(1, "source")? != "things" {
                return Err("usage: dodo import things FILE".into());
            }
            args["path"] = json!(cli.arg(2, "file")?);
            "import.things"
        }
        "plan" => match cli.pos.get(1).map(String::as_str) {
            None | Some("show") => {
                cli.copy(&mut args, &[("--date", "date")]);
                "plan.show"
            }
            Some("set") => {
                args["ids"] = json!(cli.pos.get(2..).unwrap_or(&[]));
                cli.copy(&mut args, &[("--date", "date")]);
                "plan.set"
            }
            Some("candidates") => {
                cli.copy(&mut args, &[("--date", "date")]);
                "plan.candidates"
            }
            Some(other) => return Err(format!("unknown plan command '{other}'")),
        },
        "tags" => {
            let pin = |args: &mut Value| {
                if cli.has("--pin") { args["pinned"] = json!(true) }
                if cli.has("--unpin") { args["pinned"] = json!(false) }
            };
            match cli.pos.get(1).map(String::as_str) {
                None | Some("list") => "tag.list",
                Some(sub @ ("add" | "edit")) => {
                    args["name"] = json!(cli.arg(2, "tag name")?);
                    if let Some(l) = cli.get("--letter") {
                        args["letter"] = if l == "none" { Value::Null } else { json!(l) };
                    }
                    cli.copy(&mut args, &[("--rename", "rename"), ("--sort", "sort")]);
                    pin(&mut args);
                    if sub == "add" { "tag.add" } else { "tag.edit" }
                }
                Some("rm") => { args["name"] = json!(cli.arg(2, "tag name")?); "tag.delete" }
                Some("merge") => {
                    args["name"] = json!(cli.arg(2, "tag name")?);
                    args["into"] = json!(cli.arg(3, "tag to merge into")?);
                    "tag.merge"
                }
                Some(other) => return Err(format!("unknown tags command '{other}'")),
            }
        }
        "note" => match cli.pos.get(1).map(String::as_str) {
            None | Some("list") => {
                args["archived"] = json!(cli.has("--archived"));
                cli.copy(&mut args, &[("--q", "q")]);
                "note.list"
            }
            Some("add") => {
                args["body"] = json!(cli.rest(2));
                args["tags"] = json!(cli.tags());
                cli.copy(&mut args, &[("--title", "title")]);
                "note.add"
            }
            Some("edit") => {
                args["id"] = json!(cli.arg(2, "note id")?);
                cli.copy(&mut args, &[("--title", "title"), ("--body", "body")]);
                if cli.has("--pin") { args["pinned"] = json!(true) }
                if cli.has("--unpin") { args["pinned"] = json!(false) }
                if cli.has("--archive") { args["archived"] = json!(true) }
                if cli.has("--unarchive") { args["archived"] = json!(false) }
                if !cli.tags().is_empty() { args["tags"] = json!(cli.tags()) }
                "note.edit"
            }
            Some("rm") => {
                args["ids"] = json!(cli.pos.get(2..).unwrap_or(&[]));
                "note.delete"
            }
            Some("todo") => { args["id"] = json!(cli.arg(2, "note id")?); "note.to_todo" }
            Some(other) => return Err(format!("unknown note command '{other}'")),
        },
        "raw" => {
            let cmd = cli.arg(1, "command")?.to_string();
            let a = match cli.pos.get(2) {
                Some(s) if s == "-" => {
                    let mut buf = String::new();
                    std::io::Read::read_to_string(&mut std::io::stdin(), &mut buf).map_err(|e| format!("stdin: {e}"))?;
                    serde_json::from_str(&buf).map_err(|e| format!("bad JSON args: {e}"))?
                }
                Some(s) => serde_json::from_str(s).map_err(|e| format!("bad JSON args: {e}"))?,
                None => json!({}),
            };
            return Ok((cmd, a));
        }
        view => {
            args["name"] = json!(if view == "list" { cli.pos.get(1).map(String::as_str).unwrap_or("today") } else { view });
            args["tags"] = json!(cli.tags());
            cli.copy(&mut args, &[("--by", "source"), ("--q", "q"), ("--limit", "limit")]);
            "view"
        }
    };
    Ok((cmd.to_string(), args))
}

/// Six characters of the id alphabet (`db::new_id`). The 6-letter date words (monday, friday,
/// sunday, august) each hold an i, o or u, which ids never use.
fn is_id(s: &str) -> bool {
    s.len() == 6 && s.bytes().all(|b| b"0123456789abcdefghjkmnpqrstvwxyz".contains(&b))
}

// Human output

fn todo_line(t: &Value) -> String {
    let mut s = format!("{}  ", t["id"].as_str().unwrap_or(""));
    s.push_str(match t["state"].as_str() {
        Some("done") => "✓ ",
        Some("deleted") => "✗ ",
        Some("waiting") => "… ",
        _ => "  ",
    });
    s.push_str(&format!("{:<10}  ", t["date"].as_str().unwrap_or("")));
    s.push_str(t["title"].as_str().unwrap_or(""));
    if let Some(tags) = t["tags"].as_array().filter(|a| !a.is_empty()) {
        let tags: Vec<String> = tags.iter().filter_map(Value::as_str).map(|t| format!("#{t}")).collect();
        s.push_str(&format!("  {}", tags.join(" ")));
    }
    if let Some(text) = t["series"]["text"].as_str().filter(|_| t["series"]["active"] == true) {
        s.push_str(&format!("  ↻ {text}"));
    }
    let overdue = t["overdue_days"].as_i64().unwrap_or(0);
    if overdue > 0 && t["state"] == "open" {
        s.push_str(&format!("  ({overdue}d overdue)"));
    }
    let carried = t["carried"].as_i64().unwrap_or(0);
    if carried > 0 {
        s.push_str(&format!("  carried {carried}×"));
    }
    s
}

fn print_todos(v: &Value) {
    for t in v.as_array().into_iter().flatten() {
        println!("{}", todo_line(t));
    }
}

fn print_plan(items: &Value) {
    for i in items.as_array().into_iter().flatten() {
        println!("{}. {}", i["rank"], todo_line(&i["todo"]));
    }
}

fn print_human(cmd: &str, out: &Value, dry_run: bool) {
    match cmd {
        "view" => {
            if let Some(plan) = out.get("plan").filter(|p| p.as_array().is_some_and(|a| !a.is_empty())) {
                println!("PLAN");
                print_plan(plan);
                println!();
            }
            print_todos(&out["todos"]);
        }
        "todo.show" | "todo.add" | "todo.edit" | "todo.repeat" | "note.to_todo" => {
            println!("{}", todo_line(out));
            if let Some(n) = out["notes"].as_str().filter(|n| !n.is_empty()) {
                println!("\n{n}");
            }
        }
        "todo.complete" | "todo.delete" | "todo.reopen" | "todo.date" | "todo.tag" | "todo.wait" => {
            print_todos(&out["todos"]);
            if let Some(next) = out["next"].as_array().filter(|a| !a.is_empty()) {
                println!("next:");
                print_todos(&Value::Array(next.clone()));
            }
        }
        "plan.show" | "plan.set" => {
            println!("plan {}", out["date"].as_str().unwrap_or(""));
            print_plan(&out["items"]);
        }
        "plan.candidates" => {
            println!("candidates for {}", out["date"].as_str().unwrap_or(""));
            for g in out["groups"].as_array().into_iter().flatten() {
                if g["todos"].as_array().is_some_and(|a| !a.is_empty()) {
                    println!("\n{}", g["key"].as_str().unwrap_or("").to_uppercase());
                    print_todos(&g["todos"]);
                }
            }
        }
        "agenda" => {
            println!("agenda {}", out["date"].as_str().unwrap_or(""));
            let clock = |v: &Value| v.as_i64().map_or(String::new(), |m| format!("{:02}:{:02}", m / 60, m % 60));
            for e in out["events"].as_array().into_iter().flatten() {
                println!("{}–{}  {}", clock(&e["start"]), clock(&e["end"]), e["title"].as_str().unwrap_or(""));
            }
            println!("open {}, longest stretch {}", clock(&out["open"]), clock(&out["longest"]));
        }
        "search" => {
            print_todos(&out["todos"]);
            for n in out["notes"].as_array().into_iter().flatten() {
                println!("{}  note  {}", n["id"].as_str().unwrap_or(""), note_label(n));
            }
        }
        "note.list" => {
            for n in out.as_array().into_iter().flatten() {
                let pin = if n["pinned"] == true { "📌 " } else { "" };
                println!("{}  {pin}{}", n["id"].as_str().unwrap_or(""), note_label(n));
            }
        }
        "todo.to_note" => {
            for n in out["notes"].as_array().into_iter().flatten() {
                println!("{}  {}", n["id"].as_str().unwrap_or(""), note_label(n));
            }
        }
        "note.add" | "note.edit" => {
            println!("{}  {}", out["id"].as_str().unwrap_or(""), note_label(out));
        }
        "tag.list" => out.as_array().into_iter().flatten().for_each(|t| println!("{}", tag_line(t))),
        "tag.add" | "tag.edit" | "tag.merge" => println!("{}", tag_line(out)),
        "tag.delete" | "note.delete" => {}
        "log" => {
            for b in out.as_array().into_iter().flatten() {
                println!(
                    "{:>5}  {:<7}  {}",
                    b["id"],
                    b["actor"].as_str().unwrap_or(""),
                    b["summary"].as_str().unwrap_or("")
                );
            }
        }
        "export" => print!("{}", out["text"].as_str().unwrap_or("")),
        "undo" => println!("{}", out["summary"].as_str().unwrap_or("")),
        _ => println!("{}", serde_json::to_string_pretty(out).unwrap_or_default()),
    }
    if dry_run {
        println!("(dry run: nothing saved)");
    }
}

fn tag_line(t: &Value) -> String {
    let letter = t["letter"].as_str().map(|l| format!("[{l}]")).unwrap_or("   ".into());
    let pin = if t["pinned"] == true { "  pinned" } else { "" };
    format!("{letter} {:<12} {:>3}{pin}", t["name"].as_str().unwrap_or(""), t["count"])
}

fn note_label(n: &Value) -> String {
    let title = n["title"].as_str().unwrap_or("");
    if title.is_empty() {
        n["body"].as_str().unwrap_or("").lines().next().unwrap_or("").to_string()
    } else {
        title.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn date_takes_a_phrase_after_the_ids() {
        let req = |args: &[&str]| request(&Cli::parse(args.iter().map(|s| s.to_string()).collect()).unwrap());
        let (cmd, args) = req(&["date", "ab12cd", "x7k9mq", "next", "week"]).unwrap();
        assert_eq!((cmd.as_str(), &args["ids"], &args["date"]), ("todo.date", &json!(["ab12cd", "x7k9mq"]), &json!("next week")));
        assert_eq!(req(&["date", "ab12cd", "monday"]).unwrap().1["date"], json!("monday"));
        assert_eq!(req(&["date", "ab12cd", "none"]).unwrap().1["date"], Value::Null);
        assert!(req(&["date", "next", "week"]).is_err());
        assert!(req(&["date", "ab12cd"]).is_err());
    }
}
