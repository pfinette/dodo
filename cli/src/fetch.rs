// Page titles for pasted links (SPEC 3.14), through /usr/bin/curl so no TLS stack is compiled in.

use std::process::Command;

const TITLE_MAX: usize = 300;

/// The page's `<title>`, or None when the page can't be fetched. `$DOIT_NO_FETCH` skips the network.
pub fn title(url: &str) -> Option<String> {
    if std::env::var_os("DOIT_NO_FETCH").is_some() {
        return None;
    }
    let out = Command::new("/usr/bin/curl")
        .args(["-sgL", "--max-time", "4", "--max-filesize", "2000000", "--proto", "=http,https", "--proto-redir", "=http,https"])
        .args(["-A", "Mozilla/5.0 (Macintosh) doit", "--", url])
        .output()
        .ok()?;
    extract(&String::from_utf8_lossy(&out.stdout))
}

/// The decoded title on one line, without control or bidi characters, at most `TITLE_MAX` characters.
pub fn extract(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let open = lower.find("<title")?;
    let start = open + lower[open..].find('>')? + 1;
    let end = start + lower[start..].find("</title")?;
    let raw = html.get(start..end)?;
    let text: String = decode(raw)
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'))
        .take(TITLE_MAX)
        .collect();
    let text = text.trim();
    (!text.is_empty()).then(|| text.to_string())
}

fn decode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        let Some(semi) = rest.bytes().take(10).position(|b| b == b';') else {
            out.push('&');
            rest = &rest[1..];
            continue;
        };
        let ent = &rest[1..semi];
        let ch = match ent {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" | "#39" => Some('\''),
            "nbsp" => Some(' '),
            "ndash" => Some('–'),
            "mdash" => Some('—'),
            _ => ent
                .strip_prefix("#x")
                .and_then(|h| u32::from_str_radix(h, 16).ok())
                .or_else(|| ent.strip_prefix('#').and_then(|d| d.parse().ok()))
                .and_then(char::from_u32),
        };
        match ch {
            Some(c) => {
                out.push(c);
                rest = &rest[semi + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn extracts_and_decodes() {
        assert_eq!(
            super::extract("<html><TITLE lang=en>\n Tide Tables &mdash; Preview &amp; more&#39;s </title>").as_deref(),
            Some("Tide Tables — Preview & more's")
        );
        assert_eq!(super::extract("<p>no title</p>"), None);
    }

    #[test]
    fn survives_hostile_titles() {
        assert_eq!(super::extract("<title>AT&T 日本語テスト</title>").as_deref(), Some("AT&T 日本語テスト"));
        assert_eq!(super::extract("<title>a&#0;b\u{1b}[31m &#10;c\u{202E}d</title>").as_deref(), Some("ab[31m cd"));
        let long = format!("<title>{}</title>", "é".repeat(1000));
        assert_eq!(super::extract(&long).map(|t| t.chars().count()), Some(super::TITLE_MAX));
        assert!(super::extract(&format!("<title>{}</title>", "&".repeat(200_000))).is_some());
    }
}
