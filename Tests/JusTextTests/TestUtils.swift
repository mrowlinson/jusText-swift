import Testing
@testable import jusText

@Suite("Utils")
struct TestUtils {

    // P8 (9fa2b06): BOM chars U+FEFF/U+FFFE count as whitespace.
    // Upstream 9fa2b06 changed normalize_whitespace's pattern mid-text too
    // (its test_normalize_byte_order_marks expects the same string below).

    @Test func testBOMStringIsBlank() throws {
        #expect(isBlank("\u{FEFF} \u{FFFE}\t"))
        #expect(isBlank("\u{FEFF}"))
        #expect(!isBlank("a\u{FEFF}"))
        #expect(!isBlank("  #  "))
    }

    @Test func testNormalizeBOMMarks() throws {
        #expect(normalizeWhitespace("hello\u{FEFF}world\u{FFFE}!") == "hello world !")
        #expect(normalizeWhitespace("\u{FEFF}") == " ")
    }
}
