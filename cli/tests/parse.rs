use dodo::dates::Date;
use dodo::parse::{parse, parse_date, parse_repeat, Span};
use dodo::repeat::Mode;

fn d(s: &str) -> Date {
    Date::parse_iso(s).unwrap()
}

/// 2026-11-24 is a Tuesday.
fn today() -> Date {
    d("2026-11-24")
}

#[test]
fn parse_date_phrases() {
    let cases = [
        ("today", "2026-11-24"),
        ("tod", "2026-11-24"),
        ("Today", "2026-11-24"),
        ("tomorrow", "2026-11-25"),
        ("tmr", "2026-11-25"),
        ("wed", "2026-11-25"),
        ("fri", "2026-11-27"),
        ("friday", "2026-11-27"),
        ("mon", "2026-11-30"),
        ("tue", "2026-12-01"),
        ("tuesday", "2026-12-01"),
        ("thurs", "2026-11-26"),
        ("sun", "2026-11-29"),
        ("next fri", "2026-11-27"),
        ("next week", "2026-11-30"),
        ("next month", "2026-12-01"),
        ("in 3d", "2026-11-27"),
        ("in 3 days", "2026-11-27"),
        ("in 2w", "2026-12-08"),
        ("in 2 weeks", "2026-12-08"),
        ("in 3m", "2027-02-24"),
        ("in 1y", "2027-11-24"),
        ("3d", "2026-11-27"),
        ("2w", "2026-12-08"),
        ("3 days", "2026-11-27"),
        ("dec 3", "2026-12-03"),
        ("3 dec", "2026-12-03"),
        ("december 3", "2026-12-03"),
        ("Dec 3rd", "2026-12-03"),
        ("nov 24", "2026-11-24"),
        ("nov 23", "2027-11-23"),
        ("jan 5", "2027-01-05"),
        ("dec 3 2027", "2027-12-03"),
        ("3 dec 2027", "2027-12-03"),
        ("2026-12-03", "2026-12-03"),
    ];
    for (s, want) in cases {
        assert_eq!(parse_date(s, today()), Some(d(want)), "{s}");
    }
}

#[test]
fn parse_date_rejects() {
    for s in ["", "banana", "dec", "feb 30", "dec 32", "in 3", "next", "2026-13-01", "fri sat", "in 99999d", "in 9999y", "9000y"] {
        assert_eq!(parse_date(s, today()), None, "{s}");
    }
}

#[test]
fn parse_date_year_end() {
    assert_eq!(parse_date("next month", d("2026-12-15")), Some(d("2027-01-01")));
    assert_eq!(parse_date("next week", d("2026-11-23")), Some(d("2026-11-30")));
    assert_eq!(parse_date("in 1m", d("2026-01-31")), Some(d("2026-02-28")));
    assert_eq!(parse_date("feb 29", d("2027-03-01")), Some(d("2028-02-29")));
    assert_eq!(parse_date("feb 29", d("2026-03-01")), Some(d("2028-02-29")));
}

#[test]
fn parse_repeat_phrases() {
    let cases = [
        ("daily", "FREQ=DAILY", Mode::Fixed),
        ("every day", "FREQ=DAILY", Mode::Fixed),
        ("every 3 days", "FREQ=DAILY;INTERVAL=3", Mode::Fixed),
        ("weekly", "FREQ=WEEKLY", Mode::Fixed),
        ("every week", "FREQ=WEEKLY", Mode::Fixed),
        ("every 2 weeks", "FREQ=WEEKLY;INTERVAL=2", Mode::Fixed),
        ("every mon", "FREQ=WEEKLY;BYDAY=MO", Mode::Fixed),
        ("every mon and thu", "FREQ=WEEKLY;BYDAY=MO,TH", Mode::Fixed),
        ("every mon, thu", "FREQ=WEEKLY;BYDAY=MO,TH", Mode::Fixed),
        ("every weekday", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", Mode::Fixed),
        ("every 2 weeks on mon", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", Mode::Fixed),
        ("monthly", "FREQ=MONTHLY", Mode::Fixed),
        ("every month on the 15th", "FREQ=MONTHLY;BYMONTHDAY=15", Mode::Fixed),
        ("monthly on the last day", "FREQ=MONTHLY;BYMONTHDAY=-1", Mode::Fixed),
        ("every 2nd tue", "FREQ=MONTHLY;BYDAY=2TU", Mode::Fixed),
        ("every last fri", "FREQ=MONTHLY;BYDAY=-1FR", Mode::Fixed),
        ("yearly", "FREQ=YEARLY", Mode::Fixed),
        ("every year", "FREQ=YEARLY", Mode::Fixed),
        ("every 3 months", "FREQ=MONTHLY;INTERVAL=3", Mode::Fixed),
        ("Every Day", "FREQ=DAILY", Mode::Fixed),
        ("every week after done", "FREQ=WEEKLY", Mode::After),
        ("daily after completion", "FREQ=DAILY", Mode::After),
        ("every 2 weeks on mon after done", "FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", Mode::After),
    ];
    for (s, rule, mode) in cases {
        let r = parse_repeat(s).unwrap_or_else(|| panic!("{s}"));
        assert_eq!((r.rule.as_str(), r.mode), (rule, mode), "{s}");
    }
    for s in ["", "every", "every 0 days", "every door", "every 2", "sometimes", "after done", "every mon on the 15th"] {
        assert_eq!(parse_repeat(s), None, "{s}");
    }
}

type Case = (&'static str, &'static str, Option<&'static str>, &'static [&'static str], Option<(&'static str, Mode)>);

#[test]
fn parse_titles() {
    let cases: &[Case] = &[
        ("Call Becky fri #call", "Call Becky", Some("2026-11-27"), &["call"], None),
        ("buy milk", "buy milk", None, &[], None),
        ("", "", None, &[], None),
        ("buy milk tomorrow", "buy milk", Some("2026-11-25"), &[], None),
        ("finish report by tomorrow", "finish report", Some("2026-11-25"), &[], None),
        ("renew passport due dec 3", "renew passport", Some("2026-12-03"), &[], None),
        ("meet on sat", "meet", Some("2026-11-28"), &[], None),
        ("friday meeting prep", "friday meeting prep", None, &[], None),
        ("Watch Friday Night Lights", "Watch Friday Night Lights", None, &[], None),
        ("Read Sunday Times", "Read Sunday Times", None, &[], None),
        ("call Becky friday", "call Becky", Some("2026-11-27"), &[], None),
        ("call Becky next friday please", "call Becky please", Some("2026-11-27"), &[], None),
        ("call Becky on friday please", "call Becky please", Some("2026-11-27"), &[], None),
        ("ship in 3 days #work #Work", "ship", Some("2026-11-27"), &["work"], None),
        ("review next week", "review", Some("2026-11-30"), &[], None),
        ("#960 order parts", "order parts", None, &["960"], None),
        ("a#b is not a tag", "a#b is not a tag", None, &[], None),
        ("# alone", "# alone", None, &[], None),
        ("tag #a-b_c, then", "tag then", None, &["a-b_c"], None),
        ("party dec 3 2027", "party", Some("2027-12-03"), &[], None),
        // last date phrase wins; the earlier one stays in the title
        ("dentist tomorrow fri", "dentist tomorrow", Some("2026-11-27"), &[], None),
        // ambiguous words in prose are left alone
        ("I sat down to write", "I sat down to write", None, &[], None),
        ("may I park here", "may I park here", None, &[], None),
        ("march 3 miles a day", "march 3 miles a day", None, &[], None),
        ("sun cream for the trip", "sun cream for the trip", None, &[], None),
        ("fri call Becky", "fri call Becky", None, &[], None),
        ("buy may 3 #x", "buy", Some("2027-05-03"), &["x"], None),
        // repeats
        ("Water the plants daily", "Water the plants", None, &[], Some(("FREQ=DAILY", Mode::Fixed))),
        ("weekly report", "weekly report", None, &[], None),
        ("pay rent monthly on the 1st", "pay rent", None, &[], Some(("FREQ=MONTHLY;BYMONTHDAY=1", Mode::Fixed))),
        ("water plants every 2 weeks on mon", "water plants", None, &[], Some(("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", Mode::Fixed))),
        ("every mon call Becky", "call Becky", None, &[], Some(("FREQ=WEEKLY;BYDAY=MO", Mode::Fixed))),
        ("gym every mon and thu after done", "gym", None, &[], Some(("FREQ=WEEKLY;BYDAY=MO,TH", Mode::After))),
        ("check every door", "check every door", None, &[], None),
        ("Pay Visa #bills every month on the 15th", "Pay Visa", None, &["bills"], Some(("FREQ=MONTHLY;BYMONTHDAY=15", Mode::Fixed))),
        ("trash every last fri", "trash", None, &[], Some(("FREQ=MONTHLY;BYDAY=-1FR", Mode::Fixed))),
        ("stretch every day tomorrow", "stretch", Some("2026-11-25"), &[], Some(("FREQ=DAILY", Mode::Fixed))),
    ];
    for (text, title, date, tags, repeat) in cases {
        let p = parse(text, today());
        assert_eq!(p.title, *title, "{text}");
        assert_eq!(p.date, date.map(d), "{text}");
        assert_eq!(p.tags, *tags, "{text}");
        assert_eq!(p.repeat.as_ref().map(|r| (r.rule.as_str(), r.mode)), *repeat, "{text}");
        assert_eq!(p.url, None, "{text}");
    }
}

#[test]
fn utf16_spans() {
    let p = parse("🛒 milk #buy", today());
    assert_eq!(p.title, "🛒 milk");
    assert_eq!(p.spans, vec![Span { start: 8, end: 12, kind: "tag" }]);

    let p = parse("Call Becky fri #call", today());
    assert_eq!(
        p.spans,
        vec![Span { start: 11, end: 14, kind: "date" }, Span { start: 15, end: 20, kind: "tag" }]
    );

    // emoji between tokens; "on" is part of the date span
    let p = parse("🛒 buy #a 🥛 on sat", today());
    assert_eq!(p.title, "🛒 buy 🥛");
    assert_eq!(
        p.spans,
        vec![Span { start: 7, end: 9, kind: "tag" }, Span { start: 13, end: 19, kind: "date" }]
    );

    let p = parse("gym every mon 🏋️", today());
    assert_eq!(p.title, "gym 🏋️");
    assert_eq!(p.spans, vec![Span { start: 4, end: 13, kind: "repeat" }]);
}

#[test]
fn urls() {
    let p = parse("read https://example.com/fri/notes", today());
    assert_eq!(p.date, None);
    assert_eq!(p.title, "read https://example.com/fri/notes");
    assert_eq!(p.url.as_deref(), Some("https://example.com/fri/notes"));
    assert_eq!(p.spans, vec![Span { start: 5, end: 34, kind: "url" }]);

    // path words never become tokens, but real tokens beside the URL still parse
    let p = parse("see http://x.com/tomorrow/every-day.html#top fri #read", today());
    assert_eq!(p.url.as_deref(), Some("http://x.com/tomorrow/every-day.html#top"));
    assert_eq!(p.date, Some(d("2026-11-27")));
    assert_eq!(p.tags, ["read"]);
    assert_eq!(p.repeat, None);
    assert_eq!(p.title, "see http://x.com/tomorrow/every-day.html#top");

    // trailing punctuation stays out of the URL; only the first URL is reported
    let p = parse("a https://a.com/x, b https://b.com", today());
    assert_eq!(p.url.as_deref(), Some("https://a.com/x"));
    assert_eq!(p.spans.len(), 1);
}

#[test]
fn url_trailing_paren() {
    let u = "https://en.wikipedia.org/wiki/Rust_(programming_language)";
    let p = parse(&format!("read {u}"), today());
    assert_eq!(p.url.as_deref(), Some(u));
    assert_eq!(p.spans, vec![Span { start: 5, end: 5 + u.len(), kind: "url" }]);
    // an unmatched ")" is still trimmed
    let p = parse("(see https://a.com/x)", today());
    assert_eq!(p.url.as_deref(), Some("https://a.com/x"));
}

#[test]
fn tilde_marks_waiting() {
    let p = parse("Becky redline ~", today());
    assert_eq!((p.title.as_str(), p.waiting, p.date), ("Becky redline", true, None));
    let p = parse("Becky redline ~fri", today());
    assert_eq!((p.title.as_str(), p.waiting, p.date), ("Becky redline", true, Some(d("2026-11-27"))));
    let p = parse("Becky ~ redline in 2w", today());
    assert_eq!((p.title.as_str(), p.waiting, p.date), ("Becky redline", true, Some(d("2026-12-08"))));
    let p = parse("takes ~5 min", today());
    assert_eq!((p.title.as_str(), p.waiting), ("takes ~5 min", false));
    assert!(!parse("check ~daily", today()).waiting);
}
