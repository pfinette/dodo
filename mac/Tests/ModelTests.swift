import XCTest
@testable import WOPR

// Decodes real output of the core into the app's Codable mirrors, so a shape change on either side fails here.
// Needs `cargo build` first. Runs on a temp database.

@MainActor
final class ModelTests: XCTestCase {
    private var db = ""

    override func setUp() {
        db = NSTemporaryDirectory() + "wopr-model-\(UUID().uuidString)/wopr.db"
    }

    private func core(_ args: [String]) throws -> Data {
        let bin = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../target/debug/wopr").standardized
        guard FileManager.default.isExecutableFile(atPath: bin.path) else {
            throw XCTSkip("run cargo build first")
        }
        let p = Process()
        p.executableURL = bin
        p.arguments = args
        p.environment = ["WOPR_DB": db, "WOPR_TODAY": "2026-11-24", "WOPR_NO_FETCH": "1", "WOPR_ACTOR": "pascal"]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, args.joined(separator: " "))
        return out.fileHandleForReading.readDataToEndOfFile()
    }

    private func raw(_ cmd: String, _ args: String = "{}") throws -> Data {
        try core(["raw", cmd, args])
    }

    func testCoreShapesDecode() throws {
        let todo = try Bus.decoder.decode(Todo.self, from: raw("todo.add", #"{"text":"Water the plants every day #call","date":"2026-11-20"}"#))
        XCTAssertEqual(todo.series?.text, "every day")
        _ = try raw("plan.set", #"{"ids":["\#(todo.id)"],"session":"morning"}"#)
        _ = try raw("note.add", #"{"body":"Boat names"}"#)

        let today = try Bus.decoder.decode(ViewResult.self, from: raw("view", #"{"name":"today"}"#))
        XCTAssertEqual(today.plan?.first?.todo.id, todo.id)
        let counts = try Bus.decoder.decode(Counts.self, from: raw("counts"))
        XCTAssertEqual(counts.planTotal, 1)
        _ = try Bus.decoder.decode([Tag].self, from: raw("tag.list"))
        _ = try Bus.decoder.decode([Note].self, from: raw("note.list"))
        _ = try Bus.decoder.decode(Candidates.self, from: raw("plan.candidates", #"{"session":"evening"}"#))
        _ = try Bus.decoder.decode(Plan.self, from: raw("plan.show"))
        _ = try Bus.decoder.decode(SearchResult.self, from: raw("search", #"{"q":"dad"}"#))
        let parsed = try Bus.decoder.decode(ParseResult.self, from: raw("parse", #"{"text":"call Becky fri #call"}"#))
        XCTAssertEqual(parsed.spans.count, 2)
    }
}
