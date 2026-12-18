import Foundation
import os

public enum ParagraphClass: String, Sendable {
    case good, bad, short, nearGood = "neargood"
}

public final class Paragraph: @unchecked Sendable {
    public let domPath: String
    public let xpath: String
    // P10 (6ecd336): any textNodes mutation (appendText, direct assignment in
    // tests/callers, append) invalidates the cached text via didSet.
    public internal(set) var textNodes: [String] = [] {
        didSet { textCacheLock.withLock { $0 = nil } }
    }
    // Opus MUST-FIX 2: the lazy cache write in `text` raced between
    // concurrent readers of an unwarmed paragraph (Paragraph is
    // @unchecked Sendable). Guard the cache with a lock so concurrent
    // reads are safe warmed or not. (Concurrent mutation of textNodes
    // itself remains the caller's responsibility, as before P10.)
    private let textCacheLock = OSAllocatedUnfairLock<String?>(initialState: nil)
    public internal(set) var charsCountInLinks: Int = 0
    public internal(set) var tagsCount: Int = 0
    public internal(set) var cfClass: ParagraphClass = .bad
    public internal(set) var classType: ParagraphClass = .bad
    public internal(set) var heading: Bool = false
    public internal(set) var computedStopwordDensity: Double = 0
    public internal(set) var computedLinkDensity: Double = 0

    public var isBoilerplate: Bool { classType != .good }

    public var isHeading: Bool {
        domPath.range(of: #"\bh\d\b"#, options: .regularExpression) != nil
    }

    private static let trimCharacterSet: CharacterSet =
        CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}\u{FFFE}"))

    /// Join all textNodes with "", strip leading/trailing whitespace, then normalize whitespace.
    /// P10 (6ecd336): computed once and cached until textNodes mutates.
    /// Trim set includes newlines (upstream .strip()) and BOM chars (P8):
    /// P4 blank separator nodes can leave a trailing newline run here.
    public var text: String {
        textCacheLock.withLock { cached in
            if let cached { return cached }
            let joined = textNodes.joined()
            let computed = normalizeWhitespace(joined.trimmingCharacters(in: Self.trimCharacterSet))
            cached = computed
            return computed
        }
    }

    /// Character count of the normalized text (mirrors Python's __len__).
    public var length: Int { text.count }

    // SHOULD-1 + DECISION-4: split on ANY whitespace like upstream
    // text.split() (justext/paragraph.py:39-40). P4 keeps "\n" separators
    // in text, so space-only splitting undercounted words and skewed
    // stopwordsDensity on pretty-printed HTML ("the\ncat" is 2 words).
    public var wordsCount: Int { text.split(whereSeparator: \.isWhitespace).count }

    /// P4 (3770071): emit gate is normalized-text non-empty, so a paragraph
    /// holding only blank separator nodes is not emitted.
    public func containsText() -> Bool { !text.isEmpty }

    @discardableResult
    public func appendText(_ s: String) -> String {
        let n = normalizeWhitespace(s)
        textNodes.append(n)
        return n
    }

    public func stopwordsCount(_ stopwords: Set<String>) -> Int {
        // Same any-whitespace tokenisation as wordsCount (paragraph.py:51-52).
        text.split(whereSeparator: \.isWhitespace).filter { stopwords.contains(String($0).lowercased()) }.count
    }

    public func stopwordsDensity(_ stopwords: Set<String>) -> Double {
        guard wordsCount > 0 else { return 0 }
        return Double(stopwordsCount(stopwords)) / Double(wordsCount)
    }

    public func linksDensity() -> Double {
        guard length > 0 else { return 0 }
        return Double(charsCountInLinks) / Double(length)
    }

    init(domPath: String, xpath: String) {
        self.domPath = domPath
        self.xpath = xpath
    }
}
