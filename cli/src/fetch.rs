// Page titles for pasted links (SPEC 3.14), through /usr/bin/curl so no TLS stack is compiled in.

use std::process::Command;

const TITLE_MAX: usize = 300;

/// The page's `<title>`, or None when the page can't be fetched. `$DODO_NO_FETCH` skips the network.
pub fn title(url: &str) -> Option<String> {
    if std::env::var_os("DODO_NO_FETCH").is_some() {
        return None;
    }
    if !public_host(url) {
        return None;
    }
    let out = Command::new("/usr/bin/curl")
        .args(["-sgL", "--max-redirs", "3", "--max-time", "4", "--max-filesize", "2000000", "--proto", "=http,https", "--proto-redir", "=http,https"])
        .args(["-A", "Mozilla/5.0 (Macintosh) Dodo", "--", url])
        .output()
        .ok()?;
    extract(&String::from_utf8_lossy(&out.stdout))
}

/// False for localhost, `.local` names and loopback, private or link-local addresses, so a pasted
/// link can't make Dodo probe the local network.
fn public_host(url: &str) -> bool {
    let rest = url.split_once("://").map_or(url, |(_, r)| r);
    let auth = rest.split(['/', '?', '#']).next().unwrap_or("");
    let auth = auth.rsplit('@').next().unwrap_or("");
    let host = match auth.strip_prefix('[') {
        Some(v6) => v6.split(']').next().unwrap_or(""),
        None => auth.split(':').next().unwrap_or(""),
    };
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    if host.is_empty() || host == "localhost" || host.ends_with(".localhost") || host.ends_with(".local") {
        return false;
    }
    match host.parse::<std::net::IpAddr>() {
        Ok(std::net::IpAddr::V4(a)) => !(a.is_loopback() || a.is_private() || a.is_link_local() || a.is_unspecified()),
        Ok(std::net::IpAddr::V6(a)) => {
            let seg = a.segments()[0];
            !(a.is_loopback() || a.is_unspecified() || seg & 0xffc0 == 0xfe80 || seg & 0xfe00 == 0xfc00 || a.to_ipv4_mapped().is_some())
        }
        Err(_) => true,
    }
}

/// The decoded title, cleaned.
pub fn extract(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let open = lower.find("<title")?;
    let start = open + lower[open..].find('>')? + 1;
    let end = start + lower[start..].find("</title")?;
    let raw = html.get(start..end)?;
    let text = clean(&decode(raw));
    (!text.is_empty()).then_some(text)
}

/// Outside text on one line, without control or bidi characters, at most `TITLE_MAX` characters.
pub fn clean(s: &str) -> String {
    let text: String = s
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .filter(|c| !c.is_control() && !matches!(c, '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'))
        .take(TITLE_MAX)
        .collect();
    text.trim().to_string()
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
    fn skips_local_hosts() {
        for u in ["http://localhost:8080/x", "https://192.168.1.1/", "http://10.0.0.5", "http://172.20.1.1/a", "http://169.254.169.254/", "http://127.0.0.1", "http://[::1]/", "http://[fe80::1]/", "http://printer.local/", "http://u:p@10.1.1.1/"] {
            assert!(!super::public_host(u), "{u}");
        }
        for u in ["https://example.com/a?b=http://10.0.0.1", "http://172.32.0.1/", "https://[2606:4700::1]/"] {
            assert!(super::public_host(u), "{u}");
        }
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
