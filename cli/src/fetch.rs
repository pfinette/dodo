// Page titles for pasted links (SPEC 3.14), through /usr/bin/curl so no TLS stack is compiled in.

use std::process::Command;

/// The page's `<title>`, or None when the page can't be fetched. `$WOPR_NO_FETCH` skips the network.
pub fn title(url: &str) -> Option<String> {
    if std::env::var_os("WOPR_NO_FETCH").is_some() {
        return None;
    }
    let out = Command::new("/usr/bin/curl")
        .args(["-sgL", "--max-time", "4", "--max-filesize", "2000000", "-A", "Mozilla/5.0 (Macintosh) WOPR", "--", url])
        .output()
        .ok()?;
    extract(&String::from_utf8_lossy(&out.stdout))
}

pub fn extract(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let open = lower.find("<title")?;
    let start = open + lower[open..].find('>')? + 1;
    let end = start + lower[start..].find("</title")?;
    let raw = html.get(start..end)?;
    let text = decode(&raw.split_whitespace().collect::<Vec<_>>().join(" "));
    (!text.is_empty()).then_some(text)
}

fn decode(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        let Some(semi) = rest[..rest.len().min(10)].find(';') else {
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
}
