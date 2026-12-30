import AppKit
import TextKit
import XCTest
@testable import Dodo

@MainActor final class StylingTests: XCTestCase {
    func testOnlyNotesCollapseLinks() {
        let source = "[site](https://example.org)"
        for markdown in [false, true] {
            let tv = TextView.make(font: .systemFont(ofSize: 15), markdown: markdown)
            tv.string = source
            let lm = tv.layoutManager!
            lm.ensureLayout(for: tv.textContainer!)
            XCTAssertEqual(lm.propertyForGlyph(at: lm.glyphIndexForCharacter(at: 7)).contains(.null), markdown)
            XCTAssertEqual(tv.string, source)
        }
    }

    func testIncrementalEditsMatchFreshStyling() {
        let live = NSTextStorage(), styler = MarkdownStyler(baseFont: .systemFont(ofSize: 15))
        live.delegate = styler
        live.replaceCharacters(in: NSRange(location: 0, length: 0),
                               with: "# Title\n- **one**\n*two* 🐝\nme@example.org\nlast")
        for (old, new) in [("one", "a\nb"), ("a\nb", "z"), ("**\n*", " "), ("me@", ""), ("last", "\n**end**"), ("# ", ""), ("\n- ", ""), ("end", "🐝")] {
            let range = (live.string as NSString).range(of: old)
            XCTAssertNotEqual(range.location, NSNotFound)
            live.replaceCharacters(in: range, with: new)
            let fresh = NSTextStorage(), check = MarkdownStyler(baseFont: .systemFont(ofSize: 15))
            fresh.delegate = check
            fresh.replaceCharacters(in: NSRange(location: 0, length: 0), with: live.string)
            XCTAssertTrue(live.isEqual(to: fresh), "after replacing \(old.debugDescription)")
        }
    }
}
