import XCTest
@testable import Dodo

// Reads a temp folder the way the app reads the iCloud Drive capture folder.

final class CaptureFolderTests: XCTestCase {
    func testReadsVisibleTextFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dodo-capture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try "buy milk #errand\n".write(to: dir.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "x".write(to: dir.appendingPathComponent(".hidden"), atomically: true, encoding: .utf8)

        let (files, args) = Store.readCaptures(in: dir)
        XCTAssertEqual(files.map(\.lastPathComponent), ["a.txt"])
        let items = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(args.utf8)) as? [String: Any])?["items"] as? [[String: Any]])
        XCTAssertEqual(items.first?["text"] as? String, "buy milk #errand")
        XCTAssertTrue((items.first?["id"] as? String)?.hasPrefix("a.txt@") == true)

        XCTAssertTrue(Store.readCaptures(in: dir.appendingPathComponent("missing")).0.isEmpty)
    }

    func testBackupFileSharesItsMessageID() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dodo-capture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "call Becky".write(to: dir.appendingPathComponent("dodo-20261211-093000-123.txt"), atomically: true, encoding: .utf8)

        let (_, args) = Store.readCaptures(in: dir)
        let items = try XCTUnwrap((try JSONSerialization.jsonObject(with: Data(args.utf8)) as? [String: Any])?["items"] as? [[String: Any]])
        let msg: [String: Any] = ["id": "abc", "event": "message", "time": 1_796_900_000, "message": "call Becky\n", "title": "dodo-20261211-093000-123.txt"]
        XCTAssertEqual(items.first?["id"] as? String, "dodo-20261211-093000-123")
        XCTAssertEqual(PhoneStream.item(msg)?["id"] as? String, "dodo-20261211-093000-123")
    }

    func testMessageWithoutBackupNameUsesNtfyID() throws {
        let item = try XCTUnwrap(PhoneStream.item(["id": "abc", "time": 1_796_900_000, "message": " buy milk "]))
        XCTAssertEqual(item["id"] as? String, "ntfy-abc")
        XCTAssertEqual(item["text"] as? String, "buy milk")
        XCTAssertEqual(item["created_at"] as? Int64, 1_796_900_000_000)
    }
}
