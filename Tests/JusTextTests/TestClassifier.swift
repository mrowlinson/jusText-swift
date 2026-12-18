import Foundation
import Testing
@testable import jusText

@Suite("Classifier")
struct TestClassifier {

    private func makeP(domPath: String = "body.div.p") -> Paragraph {
        Paragraph(domPath: domPath, xpath: "/body[1]/div[1]/p[1]")
    }

    private func classify(_ p: Paragraph, stoplist: Set<String> = [], options: ClassifierOptions = ClassifierOptions()) -> ParagraphClass {
        classifyParagraphs([p], stoplist: stoplist, options: options)
        return p.cfClass
    }

    // --- Context-free branches ---

    @Test func testHighLinkDensity() throws {
        let p = makeP()
        // Force high link density: all chars are link chars
        p.textNodes = ["click here now"]
        p.charsCountInLinks = 14  // length of "click here now"
        let cls = classify(p)
        #expect(cls == .bad)
    }

    @Test func testCopyrightSymbol() throws {
        let p = makeP()
        p.textNodes = [String(repeating: "word ", count: 20) + "\u{00A9}"]
        let cls = classify(p)
        #expect(cls == .bad)
    }

    // P3 (9aa41df): copyright demotes one step instead of force-bad.

    @Test func testCopyrightDemotesGoodToNearGood() throws {
        let stoplist = Set((0...9).map(String.init))
        let base = String(repeating: "0 1 2 3 4 5 6 7 8 9 ", count: 12)
        let plain = makeP(); plain.textNodes = [base]
        let withCopyright = makeP(); withCopyright.textNodes = [base + "\u{00A9} 2020"]
        classifyParagraphs([plain, withCopyright], stoplist: stoplist, options: ClassifierOptions())
        #expect(plain.cfClass == .good)
        #expect(withCopyright.cfClass == .nearGood)
    }

    // SHOULD-11: the literal "&copy" disjunct demotes the same way.
    @Test func testCopyrightLiteralDemotesGoodToNearGood() throws {
        let stoplist = Set((0...9).map(String.init))
        let base = String(repeating: "0 1 2 3 4 5 6 7 8 9 ", count: 12)
        let p = makeP(); p.textNodes = [base + "&copy 2020"]
        let cls = classify(p, stoplist: stoplist)
        #expect(cls == .nearGood)
    }

    @Test func testCopyrightDemotesShortToBad() throws {
        let p = makeP()
        p.textNodes = ["0 1 \u{00A9} 2020"]  // length < lengthLow, no links: base .short
        let cls = classify(p, stoplist: Set((0...9).map(String.init)))
        #expect(cls == .bad)
    }

    @Test func testCopyrightLeavesNearGoodAndBad() throws {
        let stoplist: Set<String> = ["the"]
        let nearBase = (Array(repeating: "the", count: 20) + Array(repeating: "word", count: 5)).joined(separator: " ")
        let near = makeP(); near.textNodes = [nearBase + " \u{00A9}"]
        let bad = makeP(); bad.textNodes = [String(repeating: "zebra ", count: 30) + "\u{00A9}"]
        classifyParagraphs([near, bad], stoplist: stoplist, options: ClassifierOptions())
        #expect(near.cfClass == .nearGood)
        #expect(bad.cfClass == .bad)
    }

    @Test func testCopyrightDoesNotRescueKeywordBad() throws {
        // boilerplateKeywords branch unaffected by P3 demotion (yields .bad)
        let p = makeP()
        let stoplist: Set<String> = ["the", "a", "and", "of", "in"]
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ") + " sign up \u{00A9}"]
        var options = ClassifierOptions()
        options.boilerplateKeywords = ["sign up"]
        classifyParagraphs([p], stoplist: stoplist, options: options)
        #expect(p.cfClass == .bad)
    }

    // P11 (8b9a787 slice): custom stoplist strip+lowercase once in classify.

    @Test func testCustomStoplistIsNormalized() throws {
        let p = makeP()
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ")]
        let stoplist: Set<String> = [" THE ", "A\n", "And", "  ", ""]
        classifyParagraphs([p], stoplist: stoplist, options: ClassifierOptions())
        #expect(p.cfClass == .good)
        #expect(p.computedStopwordDensity > 0.32)
    }

    // SHOULD-6: built-in stoplists are already strip+lowercase-normalized
    // (getStoplist trims+lowers), so P11 normalization inside
    // classifyParagraphs cannot change their classes or densities. No other
    // stopwordsDensity caller receives an unnormalized set from classify.
    @Test func testBuiltinStoplistUnaffectedByNormalization() throws {
        let builtin = try getStoplist("English")
        #expect(!builtin.isEmpty)
        #expect(builtin.allSatisfy {
            $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() && !$0.isEmpty
        })
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        let p = makeP(); p.textNodes = [words.joined(separator: " ")]
        let q = makeP(); q.textNodes = [words.joined(separator: " ")]
        classifyParagraphs([p], stoplist: builtin, options: ClassifierOptions())
        classifyParagraphs([q], stoplist: Set(builtin.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }), options: ClassifierOptions())
        #expect(p.cfClass == .good)
        #expect(p.computedStopwordDensity > 0)
        #expect(p.cfClass == q.cfClass)
        #expect(p.computedStopwordDensity == q.computedStopwordDensity)
    }

    // SHOULD-9: select matched on domPath components, not substrings.
    @Test func testSelectSubstringDomPathIsNotSelect() throws {
        let p = Paragraph(domPath: "body.div.selectx", xpath: "/body[1]/div[1]/selectx[1]")
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ")]
        classifyParagraphs([p], stoplist: ["the", "a", "and", "of", "in"], options: ClassifierOptions())
        #expect(p.cfClass == .good)
    }

    @Test func testSelectDomPath() throws {
        let p = Paragraph(domPath: "body.select.option", xpath: "/body[1]/select[1]/option[1]")
        p.textNodes = [String(repeating: "word ", count: 20)]
        let cls = classify(p)
        #expect(cls == .bad)
    }

    @Test func testShortWithNoLinks() throws {
        let p = makeP()
        p.textNodes = ["short"]  // length < 70
        let cls = classify(p)
        #expect(cls == .short)
    }

    @Test func testShortWithLinks() throws {
        let p = makeP()
        p.textNodes = ["short"]
        p.charsCountInLinks = 1
        let cls = classify(p)
        #expect(cls == .bad)
    }

    @Test func testGoodHighStopwordsLongText() throws {
        let p = makeP()
        // Build text with >lengthHigh chars and many stopwords
        let stoplist: Set<String> = ["the", "a", "and", "of", "in"]
        // Make ~210 char text that's mostly stopwords
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ")]  // > 200 chars, high stopword density
        let options = ClassifierOptions()
        classifyParagraphs([p], stoplist: stoplist, options: options)
        #expect(p.cfClass == .good)
    }

    @Test func testNearGoodHighStopwordsShortText() throws {
        let p = makeP()
        let stoplist: Set<String> = ["the", "a", "and"]
        // Text between lengthLow and lengthHigh with high stopword density
        let words = Array(repeating: "the", count: 20) + Array(repeating: "word", count: 5)
        p.textNodes = [words.joined(separator: " ")]
        classifyParagraphs([p], stoplist: stoplist, options: ClassifierOptions())
        #expect(p.cfClass == .nearGood)
    }

    // --- Context-sensitive ---

    @Test func testShortBetweenTwoGoods() throws {
        let p1 = makeP()
        let p2 = makeP()
        let p3 = makeP()
        // p1 = good, p2 = short, p3 = good
        p1.cfClass = .good; p1.classType = .good
        p2.cfClass = .short; p2.classType = .short
        p3.cfClass = .good; p3.classType = .good
        let paragraphs = [p1, p2, p3]
        reviseParagraphClassification(paragraphs, maxHeadingDistance: 200)
        #expect(p2.classType == .good)
    }

    @Test func testShortBetweenTwoBads() throws {
        let p1 = makeP()
        let p2 = makeP()
        let p3 = makeP()
        p1.cfClass = .bad; p1.classType = .bad
        p2.cfClass = .short; p2.classType = .short
        p3.cfClass = .bad; p3.classType = .bad
        let paragraphs = [p1, p2, p3]
        reviseParagraphClassification(paragraphs, maxHeadingDistance: 200)
        #expect(p2.classType == .bad)
    }

    // --- P5 neighbours (23d74b7, b4183bf, 66baa26, 84c251a) ---
    // Semantics (upstream HEAD justext/core.py:29-31,481-498): distance in
    // paragraphs, boundary inclusive (<=), nil = unlimited, 0 = no neighbour.

    private func revisedClasses(_ cfClasses: [ParagraphClass], maxGoodDistance: Int? = nil) -> [ParagraphClass] {
        let paragraphs = cfClasses.map { cls -> Paragraph in
            let p = makeP()
            p.cfClass = cls
            p.classType = cls
            return p
        }
        reviseParagraphClassification(paragraphs, maxHeadingDistance: 200, maxGoodDistance: maxGoodDistance)
        return paragraphs.map(\.classType)
    }

    @Test func testRevisedNeargoodIsNeighbourOfNext() throws {
        // Upstream test_revised_neargood_paragraph_is_neighbour_of_the_next_one:
        // anchor good is within distance 1 of ng1 but beyond ng2, next is bad.
        // LIVE prev revision makes ng2 good; a snapshot prev would leave it bad.
        #expect(revisedClasses([.good, .nearGood, .nearGood, .bad], maxGoodDistance: 1)
            == [.good, .good, .good, .bad])
    }

    @Test func testZeroMaxGoodDistanceFindsNoNeighbour() throws {
        #expect(revisedClasses([.good, .short, .good], maxGoodDistance: 0) == [.good, .bad, .good])
        #expect(revisedClasses([.short, .short], maxGoodDistance: 0) == [.bad, .bad])
    }

    @Test func testExactMaxGoodDistanceIsInclusive() throws {
        // Upstream test_neighbour_exactly_max_good_distance_away_is_found.
        #expect(revisedClasses([.good, .short, .short, .good], maxGoodDistance: 2)
            == [.good, .good, .good, .good])
        #expect(revisedClasses([.good, .short, .short, .good], maxGoodDistance: 1)
            == [.good, .bad, .bad, .good])
    }

    @Test func testNilMaxGoodDistanceIsUnlimited() throws {
        // Upstream test_none_max_good_distance_has_no_limit (150 shorts).
        let cfClasses: [ParagraphClass] = [.good] + Array(repeating: .short, count: 150) + [.good]
        let allGood = Array(repeating: ParagraphClass.good, count: cfClasses.count)
        #expect(revisedClasses(cfClasses, maxGoodDistance: nil) == allGood)
        #expect(revisedClasses(cfClasses) == allGood)  // default is nil/unlimited
    }

    // --- Boilerplate keywords ---

    @Test func testBoilerplateKeywordForcesBad() throws {
        let p = makeP()
        // High stopword density text that would normally be classified as good
        let stoplist: Set<String> = ["the", "a", "and", "of", "in"]
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ") + " sign up for our newsletter"]
        var options = ClassifierOptions()
        options.boilerplateKeywords = ["sign up for our newsletter"]
        classifyParagraphs([p], stoplist: stoplist, options: options)
        #expect(p.cfClass == .bad)
    }

    @Test func testBoilerplateKeywordCaseInsensitive() throws {
        let p = makeP()
        let stoplist: Set<String> = ["the", "a", "and", "of", "in"]
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ") + " SIGN UP FOR OUR NEWSLETTER"]
        var options = ClassifierOptions()
        options.boilerplateKeywords = ["sign up for our newsletter"]
        classifyParagraphs([p], stoplist: stoplist, options: options)
        #expect(p.cfClass == .bad)
    }

    @Test func testEmptyBoilerplateKeywordsNoEffect() throws {
        let p = makeP()
        let stoplist: Set<String> = ["the", "a", "and", "of", "in"]
        let words = Array(repeating: "the", count: 50) + Array(repeating: "word", count: 10)
        p.textNodes = [words.joined(separator: " ")]
        let options = ClassifierOptions()
        // Default empty keywords — should classify as good normally
        classifyParagraphs([p], stoplist: stoplist, options: options)
        #expect(p.cfClass == .good)
    }

    @Test func testKeywordBadDemotesAdjacentShort() throws {
        // keyword-matched bad → short → genuine bad  ⟹  short becomes bad
        let p1 = makeP()
        let p2 = makeP()
        let p3 = makeP()
        // p1: keyword-forced bad
        p1.cfClass = .bad; p1.classType = .bad
        // p2: short paragraph
        p2.cfClass = .short; p2.classType = .short
        // p3: genuine bad
        p3.cfClass = .bad; p3.classType = .bad
        reviseParagraphClassification([p1, p2, p3], maxHeadingDistance: 200)
        #expect(p2.classType == .bad)
    }

    // --- Computed density storage ---

    @Test func testComputedDensitiesStored() throws {
        let p = makeP()
        let stoplist: Set<String> = ["the", "a"]
        p.textNodes = ["the a word other"]
        p.charsCountInLinks = 3
        classifyParagraphs([p], stoplist: stoplist, options: ClassifierOptions())
        #expect(p.computedStopwordDensity == 0.5)  // 2 stopwords / 4 words
        #expect(p.computedLinkDensity == 3.0 / 16.0)  // 3 link chars / 16 total chars
    }
}
