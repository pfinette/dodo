import XCTest
@testable import Dodo

final class LinksTests: XCTestCase {
    func testGmailThreadsOpenInEmailer() {
        let id = "18c2f0a9b3d4e5f6"
        for s in ["https://mail.google.com/mail/?authuser=me%40example.org#all/\(id)", "https://mail.google.com/mail/u/0/#inbox/\(id)"] {
            XCTAssertEqual(Links.thread(URL(string: s)!)?.absoluteString, "emailer://thread/\(id)")
        }
    }

    func testOtherLinksStayAsTheyAre() {
        for s in ["https://mail.google.com/mail/#inbox", "https://mail.google.com/mail/u/0/#inbox/FMfcgzQbfVxTqkLmNpRs",
                  "https://example.com/mail/#all/18c2f0a9b3d4e5f6", "mailto:lena@example.org"] {
            XCTAssertNil(Links.thread(URL(string: s)!), s)
        }
    }
}
