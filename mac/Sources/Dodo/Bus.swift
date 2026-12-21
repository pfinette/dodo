import Foundation

// Runs `dodo serve` as a child process and speaks docs/protocol.md over its stdin and stdout.

extension Notification.Name {
    /// Another process wrote to the database, or this app's own write finished.
    static let coreChanged = Notification.Name("coreChanged")
}

struct CoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class Bus: ObservableObject {
    static let shared = Bus()

    @Published private(set) var online = false

    private var process: Process?
    private var stdin: FileHandle?
    private let writer = DispatchQueue(label: "dodo.bus.write")
    private var buffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var timeouts: [Int: Task<Void, Never>] = [:]

    /// Timeouts since the last reply. Two in a row mean the core is stuck, so it gets killed.
    private var missed = 0

    /// Restarts since the last reply. Each one doubles the wait before the next start, up to 30 s.
    private var failures = 0

    /// A request is waiting on the core.
    var busy: Bool { !pending.isEmpty }

    private init() { start() }

    private struct Reply<T: Decodable>: Decodable { let ok: T }

    /// Sends one command and returns its decoded `ok` value.
    func call<T: Decodable>(_ cmd: String, _ args: [String: Any] = [:], as type: T.Type) async throws -> T {
        try Self.decoder.decode(Reply<T>.self, from: try await send(cmd, args)).ok
    }

    /// Sends a write and tells every view to refetch once it lands.
    @discardableResult
    func write(_ cmd: String, _ args: [String: Any] = [:]) async throws -> Data {
        let line = try await send(cmd, args)
        NotificationCenter.default.post(name: .coreChanged, object: nil)
        return line
    }

    /// A write whose decoded `ok` value the caller needs.
    func write<T: Decodable>(_ cmd: String, _ args: [String: Any] = [:], as type: T.Type) async throws -> T {
        try Self.decoder.decode(Reply<T>.self, from: try await write(cmd, args)).ok
    }

    /// Sends one command and returns its reply line. Fails after 30 s, so a lost reply can't hang a caller.
    private func send(_ cmd: String, _ args: [String: Any]) async throws -> Data {
        guard let stdin else { throw CoreError(message: "Dodo's core isn't answering") }
        let id = nextID
        nextID += 1
        let line = try JSONSerialization.data(withJSONObject: ["id": id, "cmd": cmd, "args": args])
        timeouts[id] = Task {
            do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
            guard let cont = take(id) else { return }
            cont.resume(throwing: CoreError(message: "Dodo's core took too long"))
            missed += 1
            if missed >= 2 { process?.terminate() }
        }
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont

            // Off the main actor, since a stuck core with a full pipe would block the write and freeze the app.
            // The serial queue keeps requests in order, and the throwing write avoids the uncatchable exception on a dead pipe.
            writer.async {
                do { try stdin.write(contentsOf: line + Data([0x0A])) } catch {
                    Task { @MainActor in self.take(id)?.resume(throwing: CoreError(message: "Dodo's core isn't answering")) }
                }
            }
        }
    }

    /// Removes a request's continuation and cancels its timeout.
    @discardableResult
    private func take(_ id: Int) -> CheckedContinuation<Data, Error>? {
        timeouts.removeValue(forKey: id)?.cancel()
        return pending.removeValue(forKey: id)
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: Child process

    private func start() {
        let p = Process()
        p.executableURL = Self.binary()
        p.arguments = ["serve"]
        let input = Pipe()
        let output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.standardError
        let tag = ObjectIdentifier(p)
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData

            // Empty means the core closed its end. Without this the handler spins forever.
            guard !chunk.isEmpty else { h.readabilityHandler = nil; return }
            Task { @MainActor in self?.receive(chunk, from: tag) }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.restart() }
        }
        do {
            try p.run()
            process = p
            stdin = input.fileHandleForWriting
            online = true

            // A restarted core may have missed changes, so every view refetches.
            NotificationCenter.default.post(name: .coreChanged, object: nil)
        } catch {
            NSLog("Dodo: can't start core at \(p.executableURL?.path ?? "?"): \(error)")
            scheduleRestart()
        }
    }

    private func restart() {
        online = false
        stdin = nil
        process = nil
        buffer.removeAll()
        let failed = pending
        pending.removeAll()
        timeouts.values.forEach { $0.cancel() }
        timeouts.removeAll()
        missed = 0
        for cont in failed.values { cont.resume(throwing: CoreError(message: "Dodo's core isn't answering")) }
        scheduleRestart()
    }

    private func scheduleRestart() {
        let delay = min(30, 1 << min(failures, 5))
        failures += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay)) { [weak self] in self?.start() }
    }

    private func receive(_ chunk: Data, from tag: ObjectIdentifier) {
        // A late chunk from a dead core would corrupt the new core's first line.
        guard let process, ObjectIdentifier(process) == tag else { return }
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if obj["event"] != nil {
                NotificationCenter.default.post(name: .coreChanged, object: nil)
                continue
            }
            missed = 0
            failures = 0
            guard let id = obj["id"] as? Int, let cont = take(id) else { continue }
            if let err = obj["err"] as? String {
                cont.resume(throwing: CoreError(message: err))
            } else {
                cont.resume(returning: Data(line))
            }
        }
    }

    /// `$DODO_BIN`, then the copy inside the app bundle, then `~/.local/bin/dodo`.
    static func binary() -> URL {
        if let env = ProcessInfo.processInfo.environment["DODO_BIN"] {
            return URL(fileURLWithPath: env)
        }
        if let bundled = Bundle.main.url(forResource: "dodo", withExtension: nil) {
            return bundled
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/dodo")
    }
}
