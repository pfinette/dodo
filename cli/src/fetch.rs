// Page titles for pasted links (SPEC 3.14), through /usr/bin/curl so no TLS stack is compiled in.

use std::net::{IpAddr, ToSocketAddrs};
use std::process::Command;
use std::time::{Duration, Instant};

const TITLE_MAX: usize = 300;

/// Redirects followed after the first request.
const REDIRECTS: usize = 3;

/// The page's `<title>`, or None when the page can't be fetched within 4 seconds. `$DODO_NO_FETCH`
/// skips the network. Every hop is checked, so neither a link nor a redirect reaches the local network.
pub fn title(url: &str) -> Option<String> {
    if std::env::var_os("DODO_NO_FETCH").is_some() {
        return None;
    }
    let end = Instant::now() + Duration::from_secs(4);
    let left = || end.checked_duration_since(Instant::now());
    let mut url = url.to_string();
    for _ in 0..=REDIRECTS {
        let ip = public_ip(&url, left()?)?;
        let ip = if ip.is_ipv6() { format!("[{ip}]") } else { ip.to_string() };
        let out = Command::new("/usr/bin/curl")
            .args(["-q", "-sg", "--max-time", &left()?.as_secs_f32().to_string(), "--max-filesize", "2000000", "--proto", "=http,https"])
            // Connects to the checked address whatever curl makes of the URL's host.
            .args(["--noproxy", "*", "--connect-to", &format!("::{ip}:")])
            .args(["-w", "%{stderr}%{redirect_url}", "-A", "Mozilla/5.0 (Macintosh) Dodo", "--", &url])
            .output()
            .ok()?;
        if out.stderr.is_empty() {
            return extract(&String::from_utf8_lossy(&out.stdout));
        }
        url = String::from_utf8(out.stderr).ok()?;
    }
    None
}

/// The address of the URL's host, or None unless every address it has is on the public internet.
fn public_ip(url: &str, wait: Duration) -> Option<IpAddr> {
    let rest = url.split_once("://").map_or(url, |(_, r)| r);
    let auth = rest.split(['/', '?', '#', '\\']).next()?.rsplit('@').next()?;
    let host = match auth.strip_prefix('[') {
        Some(v6) => v6.split(']').next()?,
        None => auth.split(':').next()?,
    }
    .to_string();

    // A lookup has no timeout of its own.
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || tx.send((host.as_str(), 0).to_socket_addrs().map(|a| a.map(|a| a.ip()).collect::<Vec<_>>())));
    let ips = rx.recv_timeout(wait).ok()?.ok()?;
    ips.iter().all(is_public).then(|| ips.first().copied())?
}

fn is_public(ip: &IpAddr) -> bool {
    match ip.to_canonical() {
        IpAddr::V4(a) => {
            let [b0, b1, ..] = a.octets();
            let shared = b0 == 100 && b1 & 0xc0 == 64;
            !(b0 == 0 || shared || a.is_loopback() || a.is_private() || a.is_link_local() || a.is_multicast() || a.is_broadcast())
        }
        // Global unicast, 2000::/3.
        IpAddr::V6(a) => a.segments()[0] & 0xe000 == 0x2000,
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
        let ip = |u: &str| super::public_ip(u, std::time::Duration::from_secs(2));
        for u in ["http://localhost:8080/x", "https://192.168.1.1/", "http://10.0.0.5", "http://172.20.1.1/a", "http://169.254.169.254/", "http://127.0.0.1", "http://[::1]/", "http://[fe80::1]/", "http://[::ffff:10.0.0.1]/", "http://u:p@10.1.1.1/", "http://2130706433/", "http://0x7f.1/", "http://0/", "http://100.100.1.1/", "http://224.0.0.1/", "http:///x"] {
            assert_eq!(ip(u), None, "{u}");
        }
        for u in ["https://93.184.215.14/a?b=http://10.0.0.1", "http://172.32.0.1/", "https://[2606:4700::1]:8443/"] {
            assert!(ip(u).is_some(), "{u}");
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
