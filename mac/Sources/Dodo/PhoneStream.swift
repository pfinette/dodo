import Foundation

// Phone captures from an ntfy topic (SPEC 3.27). One streaming request replays every message since
// the last import, then stays open and delivers new ones as they arrive.

@MainActor
final class PhoneStream {

    struct Config: Decodable {
        let url: String
        let topic: String
        let token: String
    }

    /// `~/.config/dodo/ntfy.json`. Without it the stream stays off.
    nonisolated static let configFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/dodo/ntfy.json")

    /// The id of the last imported message. ntfy's `since` resumes after it.
    private static let cursorKey = "ntfySince"

    private let config: Config
    private let importer: (String) async -> Bool
    private let onLive: (Bool) -> Void
    private var task: Task<Void, Never>?
    private var pending: [[String: Any]] = []
    private var lastID: String?
    private var importing = false

    /// Seconds before the next connection. Doubles while connecting fails.
    private var delay: UInt64 = 5

    /// Nil when the config file is missing or unreadable.
    init?(importer: @escaping (String) async -> Bool, onLive: @escaping (Bool) -> Void) {
        guard let data = try? Data(contentsOf: Self.configFile),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return nil }
        self.config = config
        self.importer = importer
        self.onLive = onLive
    }

    /// Drops any open connection and connects again. Called on launch and after wake.
    func restart() {
        task?.cancel()
        task = Task { await self.run() }
    }

    private func run() async {
        delay = 5
        while !Task.isCancelled {
            do {
                try await listen()
            } catch {
                if Task.isCancelled { return }
            }
            onLive(false)
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            delay = min(delay * 2, 300)
        }
    }

    private func listen() async throws {
        let since = UserDefaults.standard.string(forKey: Self.cursorKey) ?? "all"
        let base = config.url.hasSuffix("/") ? String(config.url.dropLast()) : config.url
        guard let url = URL(string: "\(base)/\(config.topic)/json?since=\(since)") else { return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")

        // ntfy sends a keepalive every 45 s, so two missed ones mean the connection is dead.
        req.timeoutInterval = 120

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        onLive(true)
        delay = 5
        for try await line in bytes.lines {
            guard let msg = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  msg["event"] as? String == "message", let item = Self.item(msg) else { continue }
            pending.append(item)
            lastID = msg["id"] as? String
            Task { await self.drain() }
        }
    }

    /// Imports what has queued up, one batch at a time. A failed import reconnects after
    /// 30 seconds, and the unmoved cursor replays the batch.
    private func drain() async {

        // Messages replayed on connect arrive together. A short wait sends them as one batch.
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !importing, !pending.isEmpty else { return }
        importing = true
        let batch = pending, cursor = lastID
        pending = []
        let args = String(decoding: (try? JSONSerialization.data(withJSONObject: ["items": batch])) ?? Data(), as: UTF8.self)
        let ok = await importer(args)
        if ok {
            importing = false
            UserDefaults.standard.set(cursor, forKey: Self.cursorKey)
            if !pending.isEmpty { await drain() }
        } else {
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            importing = false
            pending = []
            restart()
        }
    }

    /// A `capture.import` item from an ntfy message. The phone titles each capture
    /// `dodo-<time>` and may send it twice, so that title is the id and it imports once.
    nonisolated static func item(_ msg: [String: Any]) -> [String: Any]? {
        guard let id = msg["id"] as? String, let text = msg["message"] as? String else { return nil }
        let title = msg["title"] as? String ?? ""
        let time = (msg["time"] as? NSNumber)?.int64Value ?? Int64(Date().timeIntervalSince1970)
        return [
            "id": title.hasPrefix("dodo-") ? title : "ntfy-\(id)",
            "text": text.trimmingCharacters(in: .whitespacesAndNewlines),
            "created_at": time * 1000,
        ]
    }
}
