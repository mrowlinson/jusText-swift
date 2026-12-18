import Testing
import SwiftSoup
@testable import jusText

@Suite("ParagraphMaker")
struct TestParagraphMaker {

    private func makeParagraphs(html: String) throws -> [Paragraph] {
        let body = try preprocessHTML(html)
        return try ParagraphMaker.makeParagraphs(from: body)
    }

    @Test func testNoParagraphs() throws {
        let paragraphs = try makeParagraphs(html: "<html><body></body></html>")
        #expect(paragraphs.count == 0)
    }

    @Test func testBasic() throws {
        // h1 + p (with em and span inline) + p  →  3 paragraphs
        let html = """
        <html><body>
        <h1>Header</h1>
        <p><em>text</em> and <span>some other words</span> that I have in my head now</p>
        <p>Second paragraph</p>
        </body></html>
        """
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 3)

        let h1 = paragraphs[0]
        #expect(h1.text == "Header")
        #expect(h1.wordsCount == 1)
        // h1 is a paragraphTag so it's not counted in tagsCount; em and span are counted
        // but the h1 itself is not, so tagsCount should be 0 for h1 text (no inline tags in h1)
        #expect(h1.tagsCount == 0)

        let p1 = paragraphs[1]
        #expect(p1.text == "text and some other words that I have in my head now")
        #expect(p1.wordsCount == 12)
        // em and span are inline tags, each counted once
        #expect(p1.tagsCount == 2)
    }

    @Test func testWhitespaceHandling() throws {
        // Adjacent inline elements should not have extra spaces inserted between them
        let html = "<html><body><p><span>pre</span><span>in</span><span>post</span></p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 1)
        #expect(paragraphs[0].text == "preinpost")
    }

    @Test func testMultipleLineBreak() throws {
        // <br><br> should create two paragraphs
        let html = "<html><body><p>First<br><br>Second</p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 2)
        #expect(paragraphs[0].text == "First")
        #expect(paragraphs[1].text == "Second")
    }

    // P4 (3770071): blank text node kept as word separator.

    @Test func testInlineWhitespaceSeparatesWords() throws {
        let html = "<html><body><p><b>Hello</b> <i>world</i></p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 1)
        #expect(paragraphs[0].text == "Hello world")
        #expect(paragraphs[0].wordsCount == 2)
    }

    @Test func testBlankOnlyParagraphIsNotEmitted() throws {
        let html = "<html><body><p>First</p><p> </p><p>Second</p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.map(\.text) == ["First", "Second"])
    }

    @Test func testBrNewlineBrStillSplits() throws {
        let html = "<html><body><p>First<br>\n<br>Second</p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.map(\.text) == ["First", "Second"])
    }

    @Test func testWhitespaceBetweenLinksSeparatesButIsNotLinkText() throws {
        let html = "<html><body><p><a href='#'>Home</a>\n<a href='#'>About</a></p></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 1)
        #expect(paragraphs[0].text == "Home\nAbout")
        #expect(paragraphs[0].charsCountInLinks == 9)  // "Home" + "About"; "\n" not counted
    }

    // P2 (2d94ada, 99b013d): paragraph tags 32 -> 48.

    @Test func testBlockElementsSeparateTextAroundIt() throws {
        for tag in ["article", "section", "aside", "header", "main", "ol",
                    "address", "figure", "details", "summary", "hgroup", "search", "dir"] {
            let html = "<html><body><div>Hello<\(tag)>world</\(tag)>again</div></body></html>"
            let paragraphs = try makeParagraphs(html: html)
            #expect(paragraphs.map(\.text) == ["Hello", "world", "again"], "tag \(tag)")
        }
    }

    @Test func testHrSeparatesTextAroundIt() throws {
        let paragraphs = try makeParagraphs(html: "<html><body><div>Hello<hr>world</div></body></html>")
        #expect(paragraphs.map(\.text) == ["Hello", "world"])
    }

    @Test func testFigcaptionIsNotGluedToFollowingText() throws {
        let html = "<html><body><div><figure><figcaption>Photo of a cat</figcaption></figure>Actual article text.</div></body></html>"
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.map(\.text) == ["Photo of a cat", "Actual article text."])
    }

    // P1 (8a96691, 1e1cf39, ab4c03d, 99b013d, 3f3676c): preprocessor HEAD sets.

    @Test func testIframeRawTextIsReparsedNotLeaked() throws {
        // MUST-FIX 3: SwiftSoup iframe content is RAWTEXT; re-parsed as a
        // fragment, so no literal markup reaches paragraph text.
        let paragraphs = try makeParagraphs(html: "<html><body><div>a<iframe><p>b</p></iframe>c</div></body></html>")
        #expect(paragraphs.map(\.text) == ["a", "b", "c"])
        for p in paragraphs {
            #expect(!p.text.contains("<") && !p.text.contains(">"))
        }
    }

    @Test func testUnwrapKeepsContent() throws {
        let form = try makeParagraphs(html: "<html><body><div>Hello <form>beautiful</form> world</div></body></html>")
        #expect(form.map(\.text) == ["Hello beautiful world"])
        let object = try makeParagraphs(html: "<html><body><div>Hello <object>beautiful</object> world</div></body></html>")
        #expect(object.map(\.text) == ["Hello beautiful world"])
    }

    @Test func testEmptyDivRetagPreservesBoundary() throws {
        // MUST-FIX 4: nav/menu/dialog -> empty <div> (boundary kept, content gone).
        for tag in ["nav", "menu", "dialog"] {
            let paragraphs = try makeParagraphs(html: "<html><body><div>Hello<\(tag)>x</\(tag)>again</div></body></html>")
            #expect(paragraphs.map(\.text) == ["Hello", "again"], "tag \(tag)")
        }
    }

    @Test func testBlockquoteFooterIsKept() throws {
        let paragraphs = try makeParagraphs(html: "<html><body><blockquote><p>q</p><footer>— A</footer></blockquote></body></html>")
        #expect(paragraphs.map(\.text) == ["q", "— A"])
    }

    @Test func testFooterOutsideBlockquoteBecomesEmptyDiv() throws {
        let paragraphs = try makeParagraphs(html: "<html><body><div>T<footer>© x</footer>u</div></body></html>")
        #expect(paragraphs.map(\.text) == ["T", "u"])
    }

    @Test func testRemovedWithContentTags() throws {
        for tag in ["script", "style", "noscript", "svg", "canvas", "audio", "video",
                    "template", "applet", "button", "select", "textarea"] {
            let paragraphs = try makeParagraphs(html: "<html><body><div>keep<\(tag)>drop</\(tag)>after</div></body></html>")
            #expect(paragraphs.map(\.text) == ["keepafter"], "tag \(tag)")
        }
        for html in ["<html><body><div>keep<input value='x'>after</div></body></html>",
                     "<html><body><div>keep<base href='/'>after</div></body></html>"] {
            let paragraphs = try makeParagraphs(html: html)
            #expect(paragraphs.map(\.text) == ["keepafter"], "html: \(html)")
        }
    }

    @Test func testStylesheetLinkCommentAndParamRemoved() throws {
        let html = "<html><head><link rel='stylesheet' href='x.css'></head><body><div>keep<!-- secret --><param name='n'>after</div></body></html>"
        let body = try preprocessHTML(html)
        let rendered = try body.html()
        #expect(!rendered.contains("stylesheet"))
        #expect(!rendered.contains("secret"))
        #expect(!rendered.contains("param"))
        let paragraphs = try ParagraphMaker.makeParagraphs(from: body)
        #expect(paragraphs.map(\.text) == ["keepafter"])
    }

    @Test func testLinks() throws {
        let html = """
        <html><body><p>Visit <a href="#">click here</a> for more.</p></body></html>
        """
        let paragraphs = try makeParagraphs(html: html)
        #expect(paragraphs.count == 1)
        let p = paragraphs[0]
        // "click here" is 10 chars; link chars should be counted
        #expect(p.charsCountInLinks == 10)
    }
}
