import AppKit

/// Opens the links in titles and notes.
enum Links {
    static func open(_ url: URL) {
        if let mail = thread(url), NSWorkspace.shared.urlForApplication(toOpen: mail) != nil {
            NSWorkspace.shared.open(mail)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    /// Emailer's link for a Gmail thread, such as `https://mail.google.com/mail/#all/18c2f0a9b3d4e5f6`.
    /// Gmail's own address bar shows another kind of id, which only Gmail can open.
    static func thread(_ url: URL) -> URL? {
        guard url.host?.lowercased() == "mail.google.com", let id = url.fragment?.split(separator: "/").last,
              url.fragment?.contains("/") == true, (12...20).contains(id.count), id.allSatisfy(\.isHexDigit) else { return nil }
        return URL(string: "emailer://thread/\(id)")
    }
}
