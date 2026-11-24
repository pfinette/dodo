use wopr::dates::{days_between, days_in_month, Date};

fn d(y: i32, m: u32, dd: u32) -> Date {
    Date::new(y, m, dd).unwrap()
}

#[test]
fn new_validates() {
    let cases = [
        (2026, 2, 29, false),
        (2028, 2, 29, true),
        (1900, 2, 29, false),
        (2000, 2, 29, true),
        (2026, 13, 1, false),
        (2026, 0, 1, false),
        (2026, 4, 31, false),
        (2026, 12, 31, true),
        (2026, 1, 0, false),
    ];
    for (y, m, dd, ok) in cases {
        assert_eq!(Date::new(y, m, dd).is_some(), ok, "{y}-{m}-{dd}");
    }
}

#[test]
fn iso_roundtrip() {
    let cases = [
        ("2026-11-24", Some(d(2026, 11, 24))),
        ("2026-2-24", None),
        ("2026-02-30", None),
        ("26-02-03", None),
        ("2026-02-03x", None),
        ("+026-02-03", None),
        ("", None),
    ];
    for (s, want) in cases {
        assert_eq!(Date::parse_iso(s), want, "{s}");
    }
    assert_eq!(d(2026, 1, 5).to_string(), "2026-01-05");
}

#[test]
fn days_known_values() {
    let cases = [
        (d(1970, 1, 1), 0),
        (d(1970, 1, 2), 1),
        (d(1969, 12, 31), -1),
        (d(2000, 3, 1), 11017),
        (d(2026, 11, 24), 20781),
    ];
    for (date, n) in cases {
        assert_eq!(date.to_days(), n, "{date}");
        assert_eq!(Date::from_days(n), date);
    }
}

#[test]
fn days_roundtrip_wide() {
    for n in (-800_000..800_000).step_by(37) {
        assert_eq!(Date::from_days(n).to_days(), n);
    }
}

#[test]
fn weekday_values() {
    let cases = [
        (d(1970, 1, 1), 3),
        (d(2026, 11, 24), 1),
        (d(2026, 11, 23), 0),
        (d(2026, 11, 29), 6),
        (d(1969, 12, 28), 6),
    ];
    for (date, wd) in cases {
        assert_eq!(date.weekday(), wd, "{date}");
    }
}

#[test]
fn add_months_clamps() {
    let cases = [
        (d(2026, 1, 31), 1, d(2026, 2, 28)),
        (d(2028, 1, 31), 1, d(2028, 2, 29)),
        (d(2026, 3, 31), -1, d(2026, 2, 28)),
        (d(2026, 11, 15), 3, d(2027, 2, 15)),
        (d(2026, 1, 15), -2, d(2025, 11, 15)),
        (d(2026, 12, 31), 12, d(2027, 12, 31)),
        (d(2026, 8, 31), 1, d(2026, 9, 30)),
    ];
    for (from, n, want) in cases {
        assert_eq!(from.add_months(n), want, "{from} {n}");
    }
}

#[test]
fn add_years_and_days() {
    assert_eq!(d(2028, 2, 29).add_years(1), d(2029, 2, 28));
    assert_eq!(d(2028, 2, 29).add_years(4), d(2032, 2, 29));
    assert_eq!(d(2026, 12, 31).add_days(1), d(2027, 1, 1));
    assert_eq!(d(2028, 3, 1).add_days(-1), d(2028, 2, 29));
}

#[test]
fn month_lengths_and_between() {
    assert_eq!(days_in_month(2026, 2), 28);
    assert_eq!(days_in_month(2028, 2), 29);
    assert_eq!(days_in_month(2026, 4), 30);
    assert_eq!(days_in_month(2026, 12), 31);
    assert_eq!(days_between(d(2026, 11, 24), d(2026, 12, 1)), 7);
    assert_eq!(days_between(d(2026, 12, 1), d(2026, 11, 24)), -7);
}

#[test]
fn unix_ms() {
    // 2026-11-24T23:30:00Z
    let ms = d(2026, 11, 24).to_days() * 86_400_000 + 23 * 3_600_000 + 30 * 60_000;
    assert_eq!(Date::from_unix_ms(ms, 0), d(2026, 11, 24));
    assert_eq!(Date::from_unix_ms(ms, 3600), d(2026, 11, 25));
    assert_eq!(Date::from_unix_ms(ms, -86_400), d(2026, 11, 23));
    assert_eq!(Date::from_unix_ms(-1, 0), d(1969, 12, 31));
}
