import Foundation
import Testing
import os
@testable import jusText

@Suite("Paragraph text cache")
struct TestParagraph {

    private func makeP() -> Paragraph {
        Paragraph(domPath: "body.div.p", xpath: "/body[1]/div[1]/p[1]")
    }

    // P10 (6ecd336): cached text invalidates on ANY textNodes mutation.

    @Test func testTextIncludesTextAppendedAfterRead() throws {
        let p = makeP()
        p.appendText("Hello")
        #expect(p.text == "Hello")
        p.appendText(" world")
        #expect(p.text == "Hello world")
    }

    @Test func testTextInvalidatedByDirectAssignment() throws {
        let p = makeP()
        p.textNodes = ["Hello   world"]
        #expect(p.text == "Hello world")
        p.textNodes = ["Changed"]
        #expect(p.text == "Changed")
    }

    @Test func testTextInvalidatedByDirectAppend() throws {
        let p = makeP()
        p.textNodes = ["Hello"]
        #expect(p.text == "Hello")
        p.textNodes.append(" world")
        #expect(p.text == "Hello world")
    }

    // Opus MUST-FIX 2: concurrent reads of an unwarmed paragraph must be
    // safe (lock-guarded cache). Exercised under TSan in the lane gate.
    @Test func testConcurrentReadsOfUnwarmedParagraph() throws {
        let p = makeP()
        p.textNodes = ["Hello   world"]
        let results = OSAllocatedUnfairLock<[String]>(initialState: [])
        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            let t = p.text
            results.withLock { $0.append(t) }
        }
        #expect(results.withLock { $0 }.allSatisfy { $0 == "Hello world" })
        #expect(p.text == "Hello world")
    }

    // P8 (9fa2b06) + SHOULD-8: Paragraph.text trimCharacterSet covers
    // leading/trailing U+FEFF/U+FFFE and newlines (upstream .strip()).
    @Test func testTextTrimsBOMAndNewlines() throws {
        let p = makeP()
        p.textNodes = ["\u{FEFF}\nHello\n\u{FFFE}"]
        #expect(p.text == "Hello")
        p.textNodes = ["\n\nHello world\n"]
        #expect(p.text == "Hello world")
    }

    // SHOULD-1 + DECISION-4: tokenisation splits on any whitespace
    // (upstream text.split()), so P4's "\n" separator is a word break.
    @Test func testWordsCountSplitsOnAnyWhitespace() throws {
        let p = makeP()
        p.textNodes = ["the\ncat"]
        #expect(p.text == "the\ncat")
        #expect(p.wordsCount == 2)
        #expect(p.stopwordsCount(["the"]) == 1)
        #expect(p.stopwordsDensity(["the"]) == 0.5)
    }

    @Test func testRepeatedReadsAreConsistent() throws {
        let p = makeP()
        p.textNodes = ["a  b"]
        #expect(p.text == "a b")
        #expect(p.text == "a b")
        #expect(p.length == 3)
    }
}
