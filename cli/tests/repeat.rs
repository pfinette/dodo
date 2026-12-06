use dodo::dates::Date;
use dodo::repeat::{describe, first_on_or_after, next, validate, Mode};

fn d(s: &str) -> Date {
    Date::parse_iso(s).unwrap()
}

const FIXED: Mode = Mode::Fixed;
const AFTER: Mode = Mode::After;

#[test]
fn mode_text() {
    assert_eq!(Mode::Fixed.as_str(), "fixed");
    assert_eq!(Mode::After.as_str(), "after");
    assert_eq!(Mode::parse("after"), Some(Mode::After));
    assert_eq!(Mode::parse("fixed"), Some(Mode::Fixed));
    assert_eq!(Mode::parse("x"), None);
}

#[test]
fn validate_rules() {
    let cases = [
        ("FREQ=DAILY", true),
        ("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH", true),
        ("FREQ=MONTHLY;BYDAY=2TU", true),
        ("FREQ=MONTHLY;BYDAY=-1FR", true),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", true),
        ("FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=3", true),
        ("FREQ=HOURLY", false),
        ("INTERVAL=2", false),
        ("FREQ=DAILY;INTERVAL=0", false),
        ("FREQ=WEEKLY;BYDAY=XX", false),
        ("FREQ=WEEKLY;BYDAY=2TU", false),
        ("FREQ=MONTHLY;BYDAY=TU", false),
        ("FREQ=MONTHLY;BYMONTHDAY=0", false),
        ("FREQ=MONTHLY;BYMONTHDAY=32", false),
        ("FREQ=DAILY;BYDAY=MO", false),
        ("FREQ=DAILY;FOO=1", false),
        ("", false),
        ("FREQ", false),
        ("FREQ=WEEKLY;BYDAY=é", false),
    ];
    for (rule, ok) in cases {
        assert_eq!(validate(rule), ok, "{rule}");
    }
}

#[test]
fn describe_rules() {
    let cases = [
        ("FREQ=DAILY", "every day"),
        ("FREQ=DAILY;INTERVAL=3", "every 3 days"),
        ("FREQ=WEEKLY", "every week"),
        ("FREQ=WEEKLY;INTERVAL=2", "every 2 weeks"),
        ("FREQ=WEEKLY;BYDAY=MO,TH", "every Mon, Thu"),
        ("FREQ=WEEKLY;BYDAY=TH,MO", "every Mon, Thu"),
        ("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "every weekday"),
        ("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO", "every 2 weeks on Mon"),
        ("FREQ=MONTHLY", "every month"),
        ("FREQ=MONTHLY;INTERVAL=3", "every 3 months"),
        ("FREQ=MONTHLY;BYMONTHDAY=15", "every month on the 15th"),
        ("FREQ=MONTHLY;BYMONTHDAY=1", "every month on the 1st"),
        ("FREQ=MONTHLY;BYMONTHDAY=22", "every month on the 22nd"),
        ("FREQ=MONTHLY;BYMONTHDAY=23", "every month on the 23rd"),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", "every month on the last day"),
        ("FREQ=MONTHLY;BYDAY=2TU", "every 2nd Tue"),
        ("FREQ=MONTHLY;BYDAY=-1FR", "every last Fri"),
        ("FREQ=YEARLY", "every year"),
        ("FREQ=YEARLY;INTERVAL=2", "every 2 years"),
        ("garbage", "garbage"),
    ];
    for (rule, want) in cases {
        assert_eq!(describe(rule), want, "{rule}");
    }
}

#[test]
fn first_on_or_after_cases() {
    // 2026-11-24 is a Tuesday.
    let from = d("2026-11-24");
    let cases = [
        ("FREQ=DAILY", "2026-11-24"),
        ("FREQ=WEEKLY;INTERVAL=2", "2026-11-24"),
        ("FREQ=MONTHLY", "2026-11-24"),
        ("FREQ=YEARLY", "2026-11-24"),
        ("FREQ=WEEKLY;BYDAY=FR", "2026-11-27"),
        ("FREQ=WEEKLY;BYDAY=TU", "2026-11-24"),
        ("FREQ=WEEKLY;BYDAY=MO,TH", "2026-11-26"),
        ("FREQ=MONTHLY;BYMONTHDAY=15", "2026-12-15"),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", "2026-11-30"),
        ("FREQ=MONTHLY;BYDAY=2TU", "2026-12-08"),
        ("FREQ=MONTHLY;BYDAY=-1FR", "2026-11-27"),
        ("FREQ=YEARLY;BYMONTH=3;BYMONTHDAY=1", "2027-03-01"),
    ];
    for (rule, want) in cases {
        assert_eq!(first_on_or_after(rule, from), Some(d(want)), "{rule}");
    }
    assert_eq!(first_on_or_after("bad", from), None);
}

#[test]
fn fixed_next() {
    let cases = [
        // (rule, due, completed, want)
        ("FREQ=DAILY", Some("2026-11-24"), "2026-11-24", "2026-11-25"),
        // 3.54: a missed daily yields one instance
        ("FREQ=DAILY", Some("2026-11-20"), "2026-11-24", "2026-11-25"),
        // completed early stays on the grid, after the due date
        ("FREQ=DAILY", Some("2026-11-30"), "2026-11-24", "2026-12-01"),
        ("FREQ=DAILY", None, "2026-11-24", "2026-11-25"),
        ("FREQ=DAILY;INTERVAL=3", Some("2026-11-01"), "2026-11-24", "2026-11-25"),
        ("FREQ=DAILY;INTERVAL=3", Some("2026-11-01"), "2026-11-25", "2026-11-28"),
        // every 2 weeks stays on its cadence
        ("FREQ=WEEKLY;INTERVAL=2", Some("2026-11-23"), "2026-11-23", "2026-12-07"),
        ("FREQ=WEEKLY;INTERVAL=2", Some("2026-11-23"), "2026-11-25", "2026-12-07"),
        ("FREQ=WEEKLY;INTERVAL=2", Some("2026-11-23"), "2026-12-10", "2026-12-21"),
        ("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH", Some("2026-11-23"), "2026-11-23", "2026-11-26"),
        ("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH", Some("2026-11-26"), "2026-11-26", "2026-12-07"),
        ("FREQ=WEEKLY", Some("2026-11-23"), "2026-11-25", "2026-11-30"),
        ("FREQ=WEEKLY;BYDAY=MO,TH", Some("2026-11-23"), "2026-11-23", "2026-11-26"),
        ("FREQ=WEEKLY;BYDAY=MO,TH", Some("2026-11-26"), "2026-11-26", "2026-11-30"),
        ("FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", Some("2026-11-27"), "2026-11-27", "2026-11-30"),
        // month-end clamping
        ("FREQ=MONTHLY", Some("2026-01-31"), "2026-01-31", "2026-02-28"),
        ("FREQ=MONTHLY", Some("2026-02-28"), "2026-02-28", "2026-03-28"),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", Some("2026-01-31"), "2026-01-31", "2026-02-28"),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", Some("2028-01-31"), "2028-01-31", "2028-02-29"),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", Some("2026-02-28"), "2026-02-28", "2026-03-31"),
        ("FREQ=MONTHLY;BYMONTHDAY=31", Some("2026-04-30"), "2026-04-30", "2026-05-31"),
        ("FREQ=MONTHLY;BYMONTHDAY=15", Some("2026-11-15"), "2026-11-15", "2026-12-15"),
        ("FREQ=MONTHLY;INTERVAL=3", Some("2026-11-15"), "2026-11-15", "2027-02-15"),
        // nth weekday across months (Nov 2026 starts on a Sunday)
        ("FREQ=MONTHLY;BYDAY=2TU", Some("2026-11-10"), "2026-11-10", "2026-12-08"),
        ("FREQ=MONTHLY;BYDAY=2TU", Some("2026-12-08"), "2026-12-08", "2027-01-12"),
        ("FREQ=MONTHLY;BYDAY=-1FR", Some("2026-11-27"), "2026-11-27", "2026-12-25"),
        ("FREQ=MONTHLY;BYDAY=-1FR", Some("2026-12-25"), "2026-12-25", "2027-01-29"),
        ("FREQ=MONTHLY;BYDAY=1MO", Some("2026-11-02"), "2026-11-20", "2026-12-07"),
        // a 5th weekday skips months without one
        ("FREQ=MONTHLY;BYDAY=5MO", Some("2026-11-30"), "2026-11-30", "2027-03-29"),
        // leap years
        ("FREQ=YEARLY", Some("2028-02-29"), "2028-02-29", "2029-02-28"),
        ("FREQ=YEARLY;INTERVAL=4", Some("2028-02-29"), "2028-02-29", "2032-02-29"),
        ("FREQ=YEARLY", Some("2026-12-03"), "2026-12-03", "2027-12-03"),
        ("FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=3", Some("2026-12-03"), "2026-12-04", "2027-12-03"),
    ];
    for (rule, due, done, want) in cases {
        let got = next(rule, FIXED, due.map(d), d(done));
        assert_eq!(got, Some(d(want)), "{rule} due {due:?} done {done}");
    }
}

#[test]
fn after_next() {
    let cases = [
        ("FREQ=DAILY", "2026-11-24", "2026-11-25"),
        ("FREQ=DAILY;INTERVAL=3", "2026-11-24", "2026-11-27"),
        // 3.52: weekly dated Monday, completed Wednesday, next is the following Wednesday
        ("FREQ=WEEKLY", "2026-11-25", "2026-12-02"),
        ("FREQ=WEEKLY;INTERVAL=2", "2026-11-25", "2026-12-09"),
        ("FREQ=MONTHLY", "2026-01-31", "2026-02-28"),
        ("FREQ=MONTHLY;INTERVAL=3", "2026-11-24", "2027-02-24"),
        ("FREQ=YEARLY", "2028-02-29", "2029-02-28"),
        // BY* rules land on the first match at or after the interval date
        ("FREQ=WEEKLY;BYDAY=MO", "2026-11-25", "2026-12-07"),
        ("FREQ=MONTHLY;BYMONTHDAY=15", "2026-11-24", "2027-01-15"),
    ];
    for (rule, done, want) in cases {
        let due = Some(d("2026-11-23"));
        assert_eq!(next(rule, AFTER, due, d(done)), Some(d(want)), "{rule} done {done}");
    }
}

#[test]
fn bad_rule_has_no_next() {
    assert_eq!(next("nope", FIXED, None, d("2026-11-24")), None);
    assert_eq!(next("nope", AFTER, None, d("2026-11-24")), None);
}
