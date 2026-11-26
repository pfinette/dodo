//! Repeat rules: a small RRULE subset stored as text, e.g. `FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH`.

use crate::dates::{days_between, days_in_month, Date};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    Fixed,
    After,
}

impl Mode {
    pub fn as_str(self) -> &'static str {
        match self {
            Mode::Fixed => "fixed",
            Mode::After => "after",
        }
    }

    pub fn parse(s: &str) -> Option<Mode> {
        match s {
            "fixed" => Some(Mode::Fixed),
            "after" => Some(Mode::After),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Freq {
    Day,
    Week,
    Month,
    Year,
}

struct Rule {
    freq: Freq,
    interval: i64,
    /// (nth, weekday); nth is 0 for a plain weekday and -1 for the last one.
    byday: Vec<(i32, u32)>,
    monthday: Option<i32>,
    month: Option<u32>,
    /// First instance of a fixed rule with an interval above 1. Its grid stays put when one instance moves.
    start: Option<Date>,
}

const DAYS: [&str; 7] = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];
const NAMES: [&str; 7] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

fn parse_rule(s: &str) -> Option<Rule> {
    let mut freq = None;
    let mut r = Rule { freq: Freq::Day, interval: 1, byday: vec![], monthday: None, month: None, start: None };
    for part in s.split(';') {
        let (k, v) = part.split_once('=')?;
        match k {
            "FREQ" => {
                freq = Some(match v {
                    "DAILY" => Freq::Day,
                    "WEEKLY" => Freq::Week,
                    "MONTHLY" => Freq::Month,
                    "YEARLY" => Freq::Year,
                    _ => return None,
                })
            }
            "INTERVAL" => r.interval = v.parse().ok().filter(|n| (1..=10_000).contains(n))?,
            "BYDAY" => {
                for x in v.split(',') {
                    let i = x.len().checked_sub(2)?;
                    let wd = DAYS.iter().position(|d| Some(*d) == x.get(i..))? as u32;
                    let n = match x.get(..i)? {
                        "" => 0,
                        n => n.parse().ok()?,
                    };
                    r.byday.push((n, wd));
                }
            }
            "BYMONTHDAY" => r.monthday = Some(v.parse().ok().filter(|d| (1..=31).contains(d) || *d == -1)?),
            "BYMONTH" => r.month = Some(v.parse().ok().filter(|m| (1..=12).contains(m))?),
            "DTSTART" => r.start = Some(Date::parse_iso(v)?),
            _ => return None,
        }
    }
    r.freq = freq?;
    let ok = match r.freq {
        Freq::Week => r.byday.iter().all(|b| b.0 == 0) && r.monthday.is_none() && r.month.is_none(),
        Freq::Month => {
            r.byday.iter().all(|b| b.0 == -1 || (1..=5).contains(&b.0))
                && (r.byday.is_empty() || r.monthday.is_none())
                && r.month.is_none()
        }
        Freq::Year => r.byday.is_empty(),
        Freq::Day => r.byday.is_empty() && r.monthday.is_none() && r.month.is_none(),
    };
    ok.then_some(r)
}

/// Writes the first instance's weekday or day of month into a fixed rule that has none, and its
/// date as `DTSTART` when the interval is above 1. Moving one instance then leaves the schedule
/// alone, and the month-end clamp (Jan 31 → Feb 28) doesn't drag later instances to the 28th.
/// After-completion rules stay as they are, since they count from each completion.
pub fn pin_day(rule: &str, anchor: Date, mode: Mode) -> String {
    let Some(r) = parse_rule(rule) else { return rule.to_string() };
    if mode == Mode::After {
        return rule.to_string();
    }
    let mut out = rule.to_string();
    if r.byday.is_empty() && r.monthday.is_none() {
        match r.freq {
            Freq::Week => out += &format!(";BYDAY={}", DAYS[anchor.weekday() as usize]),
            Freq::Month => out += &format!(";BYMONTHDAY={}", anchor.d),
            Freq::Year if r.month.is_none() => out += &format!(";BYMONTH={};BYMONTHDAY={}", anchor.m, anchor.d),
            Freq::Year => out += &format!(";BYMONTHDAY={}", anchor.d),
            Freq::Day => {}
        }
    }
    if r.interval > 1 && r.start.is_none() {
        out += &format!(";DTSTART={anchor}");
    }
    out
}

pub fn validate(rule: &str) -> bool {
    parse_rule(rule).is_some()
}

fn ordinal(n: i32) -> String {
    let suffix = match (n % 100, n % 10) {
        (11..=13, _) => "th",
        (_, 1) => "st",
        (_, 2) => "nd",
        (_, 3) => "rd",
        _ => "th",
    };
    format!("{n}{suffix}")
}

pub fn describe(rule: &str) -> String {
    let Some(r) = parse_rule(rule) else { return rule.to_string() };
    let n = r.interval;
    let every = |unit: &str| if n == 1 { format!("every {unit}") } else { format!("every {n} {unit}s") };
    match r.freq {
        Freq::Day => every("day"),
        Freq::Year => every("year"),
        Freq::Week if r.byday.is_empty() => every("week"),
        Freq::Week => {
            let mut wds: Vec<u32> = r.byday.iter().map(|b| b.1).collect();
            wds.sort();
            let list = if wds == [0, 1, 2, 3, 4] {
                "weekday".to_string()
            } else {
                wds.iter().map(|w| NAMES[*w as usize]).collect::<Vec<_>>().join(", ")
            };
            if n == 1 { format!("every {list}") } else { format!("every {n} weeks on {list}") }
        }
        Freq::Month if !r.byday.is_empty() => {
            let (nth, wd) = r.byday[0];
            let nth = if nth == -1 { "last".to_string() } else { ordinal(nth) };
            let s = format!("every {nth} {}", NAMES[wd as usize]);
            if n == 1 { s } else { format!("{s} of every {n} months") }
        }
        Freq::Month => match r.monthday {
            None => every("month"),
            Some(d) => {
                let day = if d == -1 { "the last day".to_string() } else { format!("the {}", ordinal(d)) };
                format!("{} on {day}", every("month"))
            }
        },
    }
}

/// Dates for the k-th period of the grid anchored at `a`.
fn candidates(r: &Rule, a: Date, k: i64) -> Vec<Date> {
    let step = k * r.interval;
    let month_day = |y: i32, m: u32, md: i32| {
        let dim = days_in_month(y, m);
        Date { y, m, d: if md < 0 { dim } else { (md as u32).min(dim) } }
    };
    let mut out = match r.freq {
        Freq::Day => vec![a.add_days(step)],
        Freq::Week => {
            let monday = a.add_days(7 * step - a.weekday() as i64);
            let wds: Vec<u32> = if r.byday.is_empty() { vec![a.weekday()] } else { r.byday.iter().map(|b| b.1).collect() };
            wds.iter().map(|w| monday.add_days(*w as i64)).collect()
        }
        Freq::Month => {
            let t = a.y as i64 * 12 + a.m as i64 - 1 + step;
            let (y, m) = (t.div_euclid(12) as i32, t.rem_euclid(12) as u32 + 1);
            if r.byday.is_empty() {
                vec![month_day(y, m, r.monthday.unwrap_or(a.d as i32))]
            } else {
                r.byday.iter().filter_map(|&(n, wd)| nth_weekday(y, m, n, wd)).collect()
            }
        }
        Freq::Year => {
            let y = a.y + step as i32;
            vec![month_day(y, r.month.unwrap_or(a.m), r.monthday.unwrap_or(a.d as i32))]
        }
    };
    out.sort();
    out
}

/// The `n`th (or, for -1, last) weekday `wd` of the month; None when the month has no 5th.
fn nth_weekday(y: i32, m: u32, n: i32, wd: u32) -> Option<Date> {
    let dim = days_in_month(y, m);
    if n > 0 {
        let off = (wd + 7 - Date { y, m, d: 1 }.weekday()) % 7;
        let d = 1 + off + 7 * (n as u32 - 1);
        (d <= dim).then_some(Date { y, m, d })
    } else {
        let off = (Date { y, m, d: dim }.weekday() + 7 - wd) % 7;
        Some(Date { y, m, d: dim - off })
    }
}

/// First occurrence strictly after `after` that is not before `anchor`, on the grid anchored at `anchor`.
fn next_after(r: &Rule, anchor: Date, after: Date) -> Option<Date> {
    let unit = match r.freq {
        Freq::Day => 1,
        Freq::Week => 7,
        Freq::Month => 31,
        Freq::Year => 366,
    };
    // Start one period early so no candidate is skipped.
    let k0 = (days_between(anchor, after) / (unit * r.interval) - 1).max(0);
    (k0..k0 + 400).find_map(|k| candidates(r, anchor, k).into_iter().find(|d| *d > after && *d >= anchor))
}

/// First occurrence on or after `from`, with the interval grid starting at `from`.
pub fn first_on_or_after(rule: &str, from: Date) -> Option<Date> {
    next_after(&parse_rule(rule)?, from, from.add_days(-1))
}

/// Next due date after a completion.
///
/// Fixed: first grid occurrence strictly after max(due, completed_on); the grid is anchored on
/// `DTSTART`, else on `due`.
/// After: the first occurrence on or after completed_on + one interval, with the grid anchored there
/// (exactly that date for rules without a BY* part).
pub fn next(rule: &str, mode: Mode, due: Option<Date>, completed_on: Date) -> Option<Date> {
    let r = parse_rule(rule)?;
    match mode {
        Mode::Fixed => {
            let due = due.unwrap_or(completed_on);
            next_after(&r, r.start.unwrap_or(due), due.max(completed_on))
        }
        Mode::After => {
            let n = r.interval;
            let target = match r.freq {
                Freq::Day => completed_on.add_days(n),
                Freq::Week => completed_on.add_days(7 * n),
                Freq::Month => completed_on.add_months(n as i32),
                Freq::Year => completed_on.add_years(n as i32),
            };
            next_after(&r, target, target.add_days(-1))
        }
    }
}
