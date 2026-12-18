import Testing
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

    @Test func testRepeatedReadsAreConsistent() throws {
        let p = makeP()
        p.textNodes = ["a  b"]
        #expect(p.text == "a b")
        #expect(p.text == "a b")
        #expect(p.length == 3)
    }
}
