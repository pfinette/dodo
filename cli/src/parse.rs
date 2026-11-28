//! Quick-entry grammar over a one-line title: dates, tags, repeats and URLs.
//!
//! Ambiguity rule: weekday abbreviations (fri, sat) and month-day phrases (dec 3, may 3) count as a
//! date only at the end of the text (before tags) or right after on/by/due. Full weekday names follow
//! the same rule. Today, tomorrow, tmr, ISO dates, "next week/month/<day>" and "in N unit" count anywhere. Bare
//! daily/weekly/monthly/yearly count as a repeat only at the end; phrases starting with "every" count
//! anywhere. The last date phrase wins and earlier ones stay in the title. A lone `~`, or a `~` glued
//! to a date ("~fri"), marks the todo waiting.

use crate::dates::Date;
use crate::repeat::Mode;

#[derive(Clone, PartialEq, Debug)]
pub struct Span {
    /// UTF-16 code units, so Swift `NSString` ranges line up.
    pub start: usize,
    pub end: usize,
    /// "date", "tag", "repeat", "url" or "wait".
    pub kind: &'static str,
}

#[derive(Clone, PartialEq, Debug)]
pub struct Repeat {
    pub rule: String,
    pub mode: Mode,
}

#[derive(Clone, PartialEq, Debug)]
pub struct Parsed {
    pub title: String,
    pub date: Option<Date>,
    pub tags: Vec<String>,
    pub repeat: Option<Repeat>,
    pub url: Option<String>,
    pub waiting: bool,
    pub spans: Vec<Span>,
}

const WEEKDAYS: [&str; 7] = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];
const MONTHS: [&str; 12] = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
    "november", "december",
];
const DAY_CODES: [&str; 7] = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"];

/// Weekday index and whether the word is the full name.
fn weekday_of(s: &str) -> Option<(u32, bool)> {
    for (i, n) in WEEKDAYS.iter().enumerate() {
        if s == *n {
            return Some((i as u32, true));
        }
        if s == &n[..3] || (i == 1 && s == "tues") || (i == 3 && (s == "thur" || s == "thurs")) {
            return Some((i as u32, false));
        }
    }
    None
}

fn month_of(s: &str) -> Option<u32> {
    let i = MONTHS.iter().position(|m| s == *m || s == &m[..3] || (s == "sept" && *m == "september"))?;
    Some(i as u32 + 1)
}

/// "15" or "15th".
fn day_num(s: &str) -> Option<u32> {
    let digits = s.trim_end_matches(|c: char| c.is_alphabetic());
    if !matches!(&s[digits.len()..], "" | "st" | "nd" | "rd" | "th") || digits.len() > 2 {
        return None;
    }
    digits.parse().ok().filter(|d| (1..=31).contains(d))
}

fn num(s: &str) -> Option<i64> {
    (s.len() <= 4 && s.bytes().all(|b| b.is_ascii_digit())).then(|| s.parse().ok())?
}

fn year(s: &str) -> Option<i32> {
    (s.len() == 4).then(|| s.parse().ok().filter(|y| *y >= 1970))?
}

fn unit_word(s: &str) -> Option<char> {
    match s {
        "d" | "day" | "days" => Some('d'),
        "w" | "week" | "weeks" => Some('w'),
        "m" | "month" | "months" => Some('m'),
        "y" | "year" | "years" => Some('y'),
        _ => None,
    }
}

/// "3d", "2w", "1y".
fn compact(s: &str) -> Option<(i64, char)> {
    let i = s.len().checked_sub(1)?;
    Some((num(s.get(..i)?)?, unit_word(s.get(i..)?)?))
}

fn add_unit(t: Date, n: i64, u: char) -> Date {
    match u {
        'd' => t.add_days(n),
        'w' => t.add_days(7 * n),
        'm' => t.add_months(n as i32),
        _ => t.add_years(n as i32),
    }
}

fn month_day(today: Date, m: u32, d: u32, y: Option<i32>) -> Option<Date> {
    match y {
        Some(y) => Date::new(y, m, d),
        // Feb 29 can be up to four years out.
        None => Date::new(today.y, m, d).filter(|x| *x >= today).or_else(|| (1..=4).find_map(|k| Date::new(today.y + k, m, d))),
    }
}

/// Matches a lowercase phrase of 1 to 3 words. The flag marks phrases that need context in prose.
/// `inline` is false for `parse_date`, which also takes "tod" and bare "3d".
/// Dates past 9999 are refused, since they don't fit `YYYY-MM-DD`.
fn date_phrase(w: &[&str], today: Date, inline: bool) -> Option<(Date, bool)> {
    let next_wd = |wd: u32| today.add_days(((wd + 6 - today.weekday()) % 7 + 1) as i64);
    let found = match *w {
        [a] => {
            if a == "today" || (!inline && a == "tod") {
                Some((today, false))
            } else if a == "tomorrow" || a == "tmr" {
                Some((today.add_days(1), false))
            } else if let Some(d) = Date::parse_iso(a) {
                Some((d, false))
            } else if let Some((wd, _)) = weekday_of(a) {
                Some((next_wd(wd), true))
            } else if !inline {
                compact(a).map(|(n, u)| (add_unit(today, n, u), false))
            } else {
                None
            }
        }
        [a, b] => {
            if a == "next" && b == "week" {
                Some((today.add_days(7 - today.weekday() as i64), false))
            } else if a == "next" && b == "month" {
                Some((Date { d: 1, ..today }.add_months(1), false))
            } else if let (true, Some((wd, _))) = (a == "next", weekday_of(b)) {
                Some((next_wd(wd), false))
            } else if let (true, Some((n, u))) = (a == "in", compact(b)) {
                Some((add_unit(today, n, u), false))
            } else if let (Some(m), Some(d)) = (month_of(a), day_num(b)) {
                month_day(today, m, d, None).map(|x| (x, true))
            } else if let (Some(d), Some(m)) = (day_num(a), month_of(b)) {
                month_day(today, m, d, None).map(|x| (x, true))
            } else if let (false, Some(n), Some(u)) = (inline, num(a), unit_word(b)) {
                Some((add_unit(today, n, u), false))
            } else {
                None
            }
        }
        [a, b, c] => {
            if let (true, Some(n), Some(u)) = (a == "in", num(b), unit_word(c)) {
                Some((add_unit(today, n, u), false))
            } else if let (Some(m), Some(d), Some(y)) = (month_of(a), day_num(b), year(c)) {
                month_day(today, m, d, Some(y)).map(|x| (x, true))
            } else if let (Some(d), Some(m), Some(y)) = (day_num(a), month_of(b), year(c)) {
                month_day(today, m, d, Some(y)).map(|x| (x, true))
            } else {
                None
            }
        }
        _ => None,
    };
    found.filter(|(d, _)| d.y <= 9999)
}

/// A whole phrase as a date, for reschedule.
pub fn parse_date(phrase: &str, today: Date) -> Option<Date> {
    let lower = phrase.to_lowercase();
    let w: Vec<&str> = lower.split_whitespace().collect();
    date_phrase(&w, today, false).map(|x| x.0)
}

/// "1st", "2nd", "last" and so on as a BYDAY prefix.
fn nth(s: &str) -> Option<&'static str> {
    Some(match s {
        "1st" | "first" => "1",
        "2nd" | "second" => "2",
        "3rd" | "third" => "3",
        "4th" | "fourth" => "4",
        "5th" | "fifth" => "5",
        "last" => "-1",
        _ => return None,
    })
}

fn rule_of(w: &[&str]) -> Option<String> {
    let (first, rest) = w.split_first()?;
    let (n, unit, tail): (u32, &str, &[&str]) = match *first {
        "daily" => (1, "day", rest),
        "weekly" => (1, "week", rest),
        "monthly" => (1, "month", rest),
        "yearly" | "annually" => (1, "year", rest),
        "every" => match rest {
            ["weekday"] => return Some("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR".into()),
            [o, d] if nth(o).is_some() && weekday_of(d).is_some() => {
                return Some(format!("FREQ=MONTHLY;BYDAY={}{}", nth(o)?, DAY_CODES[weekday_of(d)?.0 as usize]));
            }
            _ if !rest.is_empty() && rest.iter().all(|d| weekday_of(d).is_some()) => {
                return Some(format!("FREQ=WEEKLY;BYDAY={}", by_days(rest)?));
            }
            _ => {
                let (n, r) = match rest.first()?.parse::<u32>() {
                    Ok(n) => (n, &rest[1..]),
                    Err(_) => (1, rest),
                };
                let (u, t) = r.split_first()?;
                (n, u.trim_end_matches('s'), t)
            }
        },
        _ => return None,
    };
    if n == 0 || n > 10_000 {
        return None;
    }
    let iv = if n == 1 { String::new() } else { format!(";INTERVAL={n}") };
    let tail: Vec<&str> = tail.iter().copied().filter(|x| *x != "the").collect();
    match (unit, &tail[..]) {
        ("day", []) => Some(format!("FREQ=DAILY{iv}")),
        ("week", []) => Some(format!("FREQ=WEEKLY{iv}")),
        ("week", ["on", days @ ..]) if !days.is_empty() => Some(format!("FREQ=WEEKLY{iv};BYDAY={}", by_days(days)?)),
        ("month", []) => Some(format!("FREQ=MONTHLY{iv}")),
        ("month", ["on", "last", "day"]) => Some(format!("FREQ=MONTHLY{iv};BYMONTHDAY=-1")),
        ("month", ["on", d]) => Some(format!("FREQ=MONTHLY{iv};BYMONTHDAY={}", day_num(d)?)),
        ("year", []) => Some(format!("FREQ=YEARLY{iv}")),
        _ => None,
    }
}

fn by_days(days: &[&str]) -> Option<String> {
    let codes: Option<Vec<&str>> = days.iter().map(|d| Some(DAY_CODES[weekday_of(d)?.0 as usize])).collect();
    Some(codes?.join(","))
}

/// A whole phrase as a repeat. A trailing "after done" or "after completion" sets After mode.
pub fn parse_repeat(phrase: &str) -> Option<Repeat> {
    let lower = phrase.to_lowercase().replace(',', " ");
    let mut w: Vec<&str> = lower.split_whitespace().filter(|x| *x != "and").collect();
    let mut mode = Mode::Fixed;
    if w.len() >= 3 && w[w.len() - 2] == "after" && matches!(w[w.len() - 1], "done" | "completion" | "completing") {
        mode = Mode::After;
        w.truncate(w.len() - 2);
    }
    Some(Repeat { rule: rule_of(&w)?, mode })
}

#[derive(Clone)]
struct Word {
    start: usize,
    /// End without trailing punctuation.
    core_end: usize,
    end: usize,
    /// Lowercase text up to `core_end`.
    low: String,
}

fn words(text: &str) -> Vec<Word> {
    let mut out = vec![];
    let mut begin = None;
    for (b, c) in text.char_indices().chain([(text.len(), ' ')]) {
        if !c.is_whitespace() {
            begin.get_or_insert(b);
        } else if let Some(s) = begin.take() {
            let mut core = &text[s..b];
            // A ")" stays when the word has a matching "(".
            while let Some(c) = core.chars().next_back().filter(|c| ",.;:!?)".contains(*c)) {
                if c == ')' && core.matches('(').count() >= core.matches(')').count() {
                    break;
                }
                core = &core[..core.len() - 1];
            }
            out.push(Word { start: s, core_end: s + core.len(), end: b, low: core.to_lowercase() });
        }
    }
    out
}

/// Last repeat phrase among unclaimed words. Bare keywords must be followed only by claimed words.
fn find_repeat(ws: &[Word], claimed: &[Option<&str>], bare: bool) -> Option<(usize, usize, Repeat)> {
    let n = ws.len();
    let mut best = None;
    let mut i = 0;
    while i < n {
        let kw = &ws[i].low[..];
        let is_kw = if bare { matches!(kw, "daily" | "weekly" | "monthly" | "yearly" | "annually") } else { kw == "every" };
        if is_kw && claimed[i].is_none() {
            let limit = (i..n).find(|k| claimed[*k].is_some() && *k > i).unwrap_or(n).min(i + 10);
            for j in (i + 1..=limit).rev() {
                let phrase = ws[i..j].iter().map(|w| &w.low[..]).collect::<Vec<_>>().join(" ");
                let tail_ok = !bare || claimed[j..].iter().all(|c| c.is_some());
                if let (Some(r), true) = (parse_repeat(&phrase), tail_ok) {
                    best = Some((i, j, r));
                    i = j - 1;
                    break;
                }
            }
        }
        i += 1;
    }
    best
}

fn find_date(ws: &[Word], claimed: &[Option<&str>], today: Date) -> Option<(usize, usize, Date)> {
    let is_prep = |k: usize| claimed[k].is_none() && matches!(&ws[k].low[..], "on" | "by" | "due");
    for e in (0..ws.len()).rev() {
        for len in (1..=3.min(e + 1)).rev() {
            let s = e + 1 - len;
            if claimed[s..=e].iter().any(|c| c.is_some()) {
                continue;
            }
            let phrase: Vec<&str> = ws[s..=e].iter().map(|w| &w.low[..]).collect();
            let Some((date, needs_context)) = date_phrase(&phrase, today, true) else { continue };
            let prep = s > 0 && is_prep(s - 1);
            if needs_context && !prep && !claimed[e + 1..].iter().all(|c| c.is_some()) {
                continue;
            }
            return Some((if prep { s - 1 } else { s }, e, date));
        }
    }
    None
}

pub fn parse(text: &str, today: Date) -> Parsed {
    let ws = words(text);
    let n = ws.len();
    let mut claimed: Vec<Option<&'static str>> = vec![None; n];
    // (first word, last word, kind); one entry per reported span
    let mut groups: Vec<(usize, usize, &'static str)> = vec![];
    let mut url = None;
    let mut tags: Vec<String> = vec![];
    let mut waiting = false;

    for (i, w) in ws.iter().enumerate() {
        if w.low == "~" {
            claimed[i] = Some("wait");
            groups.push((i, i, "wait"));
            waiting = true;
        } else if w.low.starts_with("http://") || w.low.starts_with("https://") {
            claimed[i] = Some("url");
            if url.is_none() {
                url = Some(text[w.start..w.core_end].to_string());
                groups.push((i, i, "url"));
            }
        } else if let Some(t) = w.low.strip_prefix('#') {
            if !t.is_empty() && t.chars().all(|c| c.is_alphanumeric() || c == '-' || c == '_') {
                claimed[i] = Some("tag");
                groups.push((i, i, "tag"));
                if !tags.iter().any(|x| x == t) {
                    tags.push(t.to_string());
                }
            }
        }
    }

    let mut repeat = find_repeat(&ws, &claimed, false);
    if let Some((i, j, _)) = &repeat {
        claimed[*i..*j].fill(Some("repeat"));
    }
    // Date matching reads through a glued `~`, which then marks the todo waiting.
    let dws: Vec<Word> = ws
        .iter()
        .map(|w| match w.low.strip_prefix('~') {
            Some(r) if r.starts_with(char::is_alphanumeric) => Word { low: r.into(), ..*w },
            _ => w.clone(),
        })
        .collect();
    let date = find_date(&dws, &claimed, today);
    if let Some((s, e, _)) = &date {
        claimed[*s..=*e].fill(Some("date"));
        groups.push((*s, *e, "date"));
        waiting |= (*s..=*e).any(|k| ws[k].low != dws[k].low);
    }
    if repeat.is_none() {
        repeat = find_repeat(&ws, &claimed, true);
        if let Some((i, j, _)) = &repeat {
            claimed[*i..*j].fill(Some("repeat"));
        }
    }
    if let Some((i, j, _)) = &repeat {
        groups.push((*i, *j - 1, "repeat"));
    }
    groups.sort();

    let u16_at = |b: usize| text[..b].encode_utf16().count();
    let spans = groups
        .iter()
        .map(|&(f, l, kind)| Span { start: u16_at(ws[f].start), end: u16_at(ws[l].core_end), kind })
        .collect();
    let title = (0..n)
        .filter(|i| matches!(claimed[*i], None | Some("url")))
        .map(|i| &text[ws[i].start..ws[i].end])
        .collect::<Vec<_>>()
        .join(" ");

    Parsed { title, date: date.map(|d| d.2), tags, repeat: repeat.map(|r| r.2), url, waiting, spans }
}
