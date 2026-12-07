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
}
