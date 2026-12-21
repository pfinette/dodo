import XCTest
@testable import Dodo

// What reaches the app from the phone: message ids, and links in shared text.

final class PhoneTests: XCTestCase {
    func testResentMessageKeepsItsID() throws {
        let msg: [String: Any] = ["id": "abc", "event": "message", "time": 1_796_900_000, "message": " call Becky\n", "title": "dodo-20261211-093000-123"]
        let item = try XCTUnwrap(PhoneStream.item(msg))
        XCTAssertEqual(item["id"] as? String, "dodo-20261211-093000-123")
        XCTAssertEqual(item["text"] as? String, "call Becky")
        XCTAssertEqual(item["created_at"] as? Int64, 1_796_900_000_000)
        XCTAssertEqual(PhoneStream.item(["id": "abc", "message": "buy milk"])?["id"] as? String, "ntfy-abc")
    }

    func testOnlyWebMailAndPhoneLinksOpen() {
        func links(_ text: String) -> [String] {
            let s = NSTextStorage(string: text)
            MarkdownStyler(baseFont: .systemFont(ofSize: 15)).style(s)
            var out: [String] = []
            s.enumerateAttribute(.linkURL, in: NSRange(location: 0, length: s.length)) { v, _, _ in
                if let u = v as? URL { out.append(u.absoluteString) }
            }
            return out
        }
        XCTAssertEqual(links("[a](https://example.com/x) me@example.com"), ["https://example.com/x", "mailto:me@example.com"])
        for bad in ["file:///Applications/Calculator.app", "smb://example.com/share", "shortcuts://run"] {
            XCTAssertEqual(links("[tide tables](\(bad)) and \(bad)"), [], bad)
        }
    }
}
